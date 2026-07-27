import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

const port = Number(process.argv[2] || 49371);
const outputPath = process.argv[3];
const parentPID = Number(process.argv[4]);
const endpoint = `http://127.0.0.1:${port}`;
const bindingName = '__cueMattermostNotify';
const maximumRecords = 400;

if (!outputPath) {
    process.exit(2);
}

if (Number.isInteger(parentPID) && parentPID > 1) {
    setInterval(() => {
        try {
            process.kill(parentPID, 0);
        } catch {
            process.exit(0);
        }
    }, 2000).unref();
}

const wait = (milliseconds) => new Promise((resolve) => {
    setTimeout(resolve, milliseconds);
});

function normalizeText(value) {
    return String(value || '')
        .split(/\s+/u)
        .filter(Boolean)
        .join(' ')
        .trim();
}

function bodyFingerprint(value) {
    return crypto
        .createHash('sha256')
        .update(normalizeText(value), 'utf8')
        .digest('hex');
}

function appendRecord(payload) {
    let value;
    try {
        value = JSON.parse(payload);
    } catch {
        return;
    }

    const destinationURL = String(value.destinationURL || '');
    const body = normalizeText(value.body);
    const capturedAt = Number(value.capturedAt);
    if (!body || !destinationURL.startsWith('mattermost://')
        || !Number.isFinite(capturedAt)) {
        return;
    }

    const record = {
        bodyFingerprint: bodyFingerprint(body),
        destinationURL,
        capturedAt
    };

    fs.mkdirSync(path.dirname(outputPath), {recursive: true, mode: 0o700});
    if (fs.existsSync(outputPath) && fs.statSync(outputPath).size > 512 * 1024) {
        const lines = fs.readFileSync(outputPath, 'utf8')
            .split('\n')
            .filter(Boolean)
            .slice(-maximumRecords);
        fs.writeFileSync(
            outputPath,
            lines.length ? `${lines.join('\n')}\n` : '',
            {encoding: 'utf8', mode: 0o600}
        );
    }
    fs.appendFileSync(
        outputPath,
        `${JSON.stringify(record)}\n`,
        {encoding: 'utf8', mode: 0o600}
    );
}

async function findMattermostTarget() {
    const response = await fetch(`${endpoint}/json/list`, {
        signal: AbortSignal.timeout(1200)
    });
    const targets = await response.json();
    return targets.find((target) => target.type === 'page'
        && /^https:\/\//u.test(target.url)
        && target.webSocketDebuggerUrl);
}

function injectionSource() {
    return `(() => {
        const bridgeName = ${JSON.stringify(bindingName)};
        const chunks = window.webpackChunkmattermost_webapp;
        if (!Array.isArray(chunks) || typeof window[bridgeName] !== 'function') {
            return {status: 'waiting'};
        }

        let webpackRequire;
        chunks.push([[Math.random()], {}, (runtime) => {
            webpackRequire = runtime;
        }]);
        if (!webpackRequire) {
            return {status: 'waiting'};
        }

        let adapter;
        for (const chunk of chunks) {
            for (const [moduleID, factory] of Object.entries(chunk[1] || {})) {
                const source = String(factory);
                if (!source.includes('dispatchNotification')
                    || !source.includes('sendNotification')) {
                    continue;
                }
                try {
                    const exports = webpackRequire(moduleID);
                    adapter = Object.values(exports || {}).find((candidate) =>
                        candidate
                        && typeof candidate === 'object'
                        && typeof candidate.dispatchNotification === 'function'
                    );
                } catch {
                    adapter = undefined;
                }
                if (adapter) {
                    break;
                }
            }
            if (adapter) {
                break;
            }
        }

        if (!adapter) {
            return {status: 'waiting'};
        }
        if (adapter.__cueMattermostWrapped) {
            return {status: 'wrapped'};
        }

        const original = adapter.dispatchNotification.bind(adapter);
        Object.defineProperty(adapter, '__cueMattermostWrapped', {
            value: true,
            configurable: false,
            enumerable: false,
            writable: false
        });
        adapter.dispatchNotification = async (...args) => {
            const [title, body, channelID, teamID, silent, soundName, route] = args;
            try {
                const state = window.store?.getState?.();
                const team = state?.entities?.teams?.teams?.[teamID];
                const channel = state?.entities?.channels?.channels?.[channelID];
                let destinationURL;
                if (typeof route === 'string' && route.length > 0) {
                    const parsed = new URL(route, window.location.origin);
                    if (/\\/(pl|channels|messages)\\//u.test(parsed.pathname)) {
                        parsed.protocol = 'mattermost:';
                        destinationURL = parsed.href;
                    }
                }
                if (!destinationURL && team?.name && channel?.name) {
                    const parsed = new URL(
                        '/' + encodeURIComponent(team.name)
                            + '/channels/' + encodeURIComponent(channel.name),
                        window.location.origin
                    );
                    parsed.protocol = 'mattermost:';
                    destinationURL = parsed.href;
                }
                if (destinationURL) {
                    window[bridgeName](JSON.stringify({
                        title,
                        body,
                        destinationURL,
                        capturedAt: Date.now() / 1000
                    }));
                }
            } catch {
                // Notification delivery must never be affected by Cue.
            }
            return original(...args);
        };
        return {status: 'wrapped'};
    })()`;
}

async function connect(target) {
    const socket = new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((resolve, reject) => {
        socket.addEventListener('open', resolve, {once: true});
        socket.addEventListener('error', reject, {once: true});
    });

    let nextID = 1;
    const pending = new Map();
    const call = (method, params = {}) => new Promise((resolve, reject) => {
        const id = nextID++;
        const timeout = setTimeout(() => {
            pending.delete(id);
            reject(new Error(`CDP timeout: ${method}`));
        }, 2500);
        pending.set(id, (message) => {
            clearTimeout(timeout);
            resolve(message);
        });
        socket.send(JSON.stringify({id, method, params}));
    });

    socket.addEventListener('message', (event) => {
        const message = JSON.parse(event.data);
        if (message.id && pending.has(message.id)) {
            pending.get(message.id)(message);
            pending.delete(message.id);
            return;
        }
        if (message.method === 'Runtime.bindingCalled'
            && message.params?.name === bindingName) {
            appendRecord(message.params.payload);
        }
    });

    await call('Runtime.enable');
    await call('Page.enable');
    await call('Runtime.addBinding', {name: bindingName});

    while (socket.readyState === WebSocket.OPEN) {
        try {
            await call('Runtime.evaluate', {
                expression: injectionSource(),
                returnByValue: true,
                awaitPromise: false
            });
        } catch {
            break;
        }
        await wait(2500);
    }

    try {
        socket.close();
    } catch {
        // The browser already closed the connection.
    }
}

while (true) {
    try {
        const target = await findMattermostTarget();
        if (target) {
            await connect(target);
        }
    } catch {
        // Mattermost may be starting, reloading, or intentionally closed.
    }
    await wait(1200);
}
