import AppKit
import Foundation

@MainActor
final class MattermostBridgeSupervisor {
    private enum Configuration {
        static let port = 49_371
        static let bundleIdentifier = "Mattermost.Desktop"
        static let applicationURL = URL(
            fileURLWithPath: "/Applications/Mattermost.app"
        )
    }

    private var supervisionTask: Task<Void, Never>?
    private var helperProcess: Process?
    private var lastRelaunchAttempt = Date.distantPast

    func start() {
        guard supervisionTask == nil else { return }
        supervisionTask = Task { [weak self] in
            await self?.supervise()
        }
    }

    func stop() {
        supervisionTask?.cancel()
        supervisionTask = nil
        stopHelper()
    }

    private func supervise() async {
        while !Task.isCancelled {
            let mattermostIsRunning = !NSRunningApplication
                .runningApplications(
                    withBundleIdentifier: Configuration.bundleIdentifier
                )
                .isEmpty

            if await endpointIsAvailable() {
                startHelperIfNeeded()
            } else {
                stopHelper()
                if mattermostIsRunning,
                   Date().timeIntervalSince(lastRelaunchAttempt) > 30 {
                    await relaunchMattermostWithLocalBridge()
                }
            }

            do {
                try await Task.sleep(for: .seconds(5))
            } catch {
                return
            }
        }
    }

    private func endpointIsAvailable() async -> Bool {
        guard let url = URL(
            string: "http://127.0.0.1:\(Configuration.port)/json/version"
        ) else {
            return false
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 0.75
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    private func relaunchMattermostWithLocalBridge() async {
        lastRelaunchAttempt = Date()
        let runningApplications = NSRunningApplication.runningApplications(
            withBundleIdentifier: Configuration.bundleIdentifier
        )
        for application in runningApplications {
            application.terminate()
        }

        for _ in 0..<30 {
            let stillRunning = !NSRunningApplication.runningApplications(
                withBundleIdentifier: Configuration.bundleIdentifier
            ).isEmpty
            if !stillRunning { break }
            do {
                try await Task.sleep(for: .milliseconds(150))
            } catch {
                return
            }
        }

        guard FileManager.default.fileExists(
            atPath: Configuration.applicationURL.path
        ) else {
            return
        }
        let launchConfiguration = NSWorkspace.OpenConfiguration()
        launchConfiguration.activates = false
        launchConfiguration.addsToRecentItems = false
        launchConfiguration.arguments = [
            "--remote-debugging-address=127.0.0.1",
            "--remote-debugging-port=\(Configuration.port)"
        ]
        NSWorkspace.shared.openApplication(
            at: Configuration.applicationURL,
            configuration: launchConfiguration,
            completionHandler: nil
        )
    }

    private func startHelperIfNeeded() {
        if let helperProcess, helperProcess.isRunning {
            return
        }

        guard
            let nodeURL = firstExistingURL([
                URL(fileURLWithPath: "/opt/homebrew/bin/node"),
                URL(fileURLWithPath: "/usr/local/bin/node")
            ]),
            let scriptURL = Bundle.main.url(
                forResource: "MattermostBridge",
                withExtension: "mjs"
            ) ?? Bundle.module.url(
                forResource: "MattermostBridge",
                withExtension: "mjs"
            )
        else {
            return
        }

        let recordsURL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cue", isDirectory: true)
            .appendingPathComponent("mattermost-destinations.jsonl")
        let process = Process()
        process.executableURL = nodeURL
        process.arguments = [
            scriptURL.path,
            String(Configuration.port),
            recordsURL.path,
            String(ProcessInfo.processInfo.processIdentifier)
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            helperProcess = process
        } catch {
            helperProcess = nil
        }
    }

    private func stopHelper() {
        if let helperProcess, helperProcess.isRunning {
            helperProcess.terminate()
        }
        helperProcess = nil
    }

    private func firstExistingURL(_ candidates: [URL]) -> URL? {
        candidates.first {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }
}
