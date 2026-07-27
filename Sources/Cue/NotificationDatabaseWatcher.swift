import Darwin
import Dispatch
import Foundation

/// Watches the local macOS Notification Center database for changes.
///
/// SQLite writes normally land in the WAL, but macOS can create, remove, or
/// replace any of the database files. Watching the containing directory as well
/// as the individual files keeps the watcher attached across those transitions.
final class NotificationDatabaseWatcher: @unchecked Sendable {
    private final class WatchToken {
        let source: DispatchSourceFileSystemObject

        init(source: DispatchSourceFileSystemObject) {
            self.source = source
        }
    }

    private static let directoryKey = "directory"
    private static let databaseFileNames = ["db", "db-wal", "db-shm"]

    private let queue = DispatchQueue(
        label: "app.cue.notification-database-watcher",
        qos: .utility
    )
    private let databaseDirectoryURL: URL
    private let debounceInterval: DispatchTimeInterval
    private let onChange: @Sendable () -> Void

    private var isRunning = false
    private var watchTokens: [String: WatchToken] = [:]
    private var debounceWorkItem: DispatchWorkItem?
    private var retryWorkItem: DispatchWorkItem?

    init(
        databaseDirectoryURL: URL = FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Group Containers/group.com.apple.usernoted/db2",
                isDirectory: true
            ),
        debounceInterval: DispatchTimeInterval = .milliseconds(80),
        onChange: @escaping @Sendable () -> Void
    ) {
        self.databaseDirectoryURL = databaseDirectoryURL
        self.debounceInterval = debounceInterval
        self.onChange = onChange
    }

    func start() {
        queue.sync {
            guard !isRunning else { return }
            isRunning = true
            reconcileWatchers()
        }
    }

    func stop() {
        queue.sync {
            guard isRunning else { return }
            isRunning = false
            debounceWorkItem?.cancel()
            debounceWorkItem = nil
            retryWorkItem?.cancel()
            retryWorkItem = nil

            for token in watchTokens.values {
                token.source.cancel()
            }
            watchTokens.removeAll()
        }
    }

    private func reconcileWatchers() {
        guard isRunning else { return }

        if watchTokens[Self.directoryKey] == nil {
            installWatcher(
                key: Self.directoryKey,
                url: databaseDirectoryURL,
                eventMask: [
                    .write,
                    .attrib,
                    .rename,
                    .delete,
                    .revoke
                ]
            )
        }

        for fileName in Self.databaseFileNames {
            let fileURL = databaseDirectoryURL.appendingPathComponent(fileName)
            let fileExists = FileManager.default.fileExists(
                atPath: fileURL.path
            )

            if fileExists, watchTokens[fileName] == nil {
                installWatcher(
                    key: fileName,
                    url: fileURL,
                    eventMask: [
                        .write,
                        .extend,
                        .attrib,
                        .rename,
                        .delete,
                        .revoke
                    ]
                )
            } else if !fileExists,
                      let token = watchTokens.removeValue(forKey: fileName) {
                token.source.cancel()
            }
        }

        if watchTokens[Self.directoryKey] == nil
            || watchTokens["db"] == nil {
            scheduleRetry()
        } else {
            retryWorkItem?.cancel()
            retryWorkItem = nil
        }
    }

    private func installWatcher(
        key: String,
        url: URL,
        eventMask: DispatchSource.FileSystemEvent
    ) {
        let fileDescriptor = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return Int32(-1) }
            return open(path, O_EVTONLY)
        }
        guard fileDescriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: eventMask,
            queue: queue
        )
        source.setEventHandler { [weak self] in
            self?.handleEvent(for: key)
        }
        source.setCancelHandler {
            close(fileDescriptor)
        }
        watchTokens[key] = WatchToken(source: source)
        source.resume()
    }

    private func handleEvent(for key: String) {
        guard isRunning, let token = watchTokens[key] else { return }
        let events = token.source.data
        scheduleChangeCallback()

        if key == Self.directoryKey || events.contains(.write) {
            reconcileWatchers()
        }

        let invalidationEvents: DispatchSource.FileSystemEvent = [
            .rename,
            .delete,
            .revoke
        ]
        if !events.intersection(invalidationEvents).isEmpty {
            watchTokens.removeValue(forKey: key)?.source.cancel()
            scheduleReconciliation()
        }
    }

    private func scheduleChangeCallback() {
        debounceWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning else { return }
            self.onChange()
        }
        debounceWorkItem = workItem
        queue.asyncAfter(
            deadline: .now() + debounceInterval,
            execute: workItem
        )
    }

    private func scheduleReconciliation() {
        queue.asyncAfter(deadline: .now() + .milliseconds(100)) { [weak self] in
            self?.reconcileWatchers()
        }
    }

    private func scheduleRetry() {
        guard retryWorkItem == nil else { return }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning else { return }
            self.retryWorkItem = nil
            self.reconcileWatchers()
        }
        retryWorkItem = workItem
        queue.asyncAfter(deadline: .now() + .seconds(2), execute: workItem)
    }
}
