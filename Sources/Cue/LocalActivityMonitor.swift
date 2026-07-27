import CryptoKit
import Foundation
import SQLite3

struct LocalActivitySnapshot: Sendable {
    let codexActivities: [CodexLocalActivity]
    let mattermostActivities: [MattermostLocalActivity]
    let notificationActivities: [GenericNotificationLocalActivity]
    let mattermostUnreadCount: Int
    let latestMattermostDelivery: Date?
    let codexAvailable: Bool
    let mattermostAvailable: Bool
    let mattermostNeedsFullDiskAccess: Bool
    let notificationCenterNeedsFullDiskAccess: Bool
}

struct CodexLocalActivity: Sendable {
    enum State: Sendable {
        case running
        case waiting
    }

    let id: String
    let title: String
    let detail: String
    let state: State
    let eventDate: Date
    let elapsed: String
}

struct MattermostLocalActivity: Sendable {
    let id: String
    let body: String
    let context: String
    let sender: String?
    let messageCount: Int
    let deliveredAt: Date
    let age: String
    let destinationURL: String?
}

struct GenericNotificationLocalActivity: Sendable {
    let id: String
    let sourceID: String
    let bundleIdentifier: String
    let displayName: String
    let title: String
    let body: String
    let unreadCount: Int
    let deliveredAt: Date
    let age: String
    let destinationURL: String?
}

actor LocalActivityMonitor {
    private struct MattermostBridgeRecord: Decodable {
        let bodyFingerprint: String
        let destinationURL: String
        let capturedAt: TimeInterval
    }

    private struct ThreadRecord {
        let id: String
        let fallbackTitle: String
        let rolloutPath: String
        let updatedAt: Date
    }

    private struct RolloutState {
        var offset: UInt64 = 0
        var trailingData = Data()
        var lastStarted: Date?
        var lastCompleted: Date?
        var latestDetail: String?
        var latestDetailDate: Date?
    }

    private let homeURL = FileManager.default.homeDirectoryForCurrentUser
    private let completionVisibility: TimeInterval = 30 * 60
    private let runningFreshness: TimeInterval = 24 * 60 * 60
    private var rolloutStates: [String: RolloutState] = [:]
    private var threadNames: [String: String] = [:]
    private var threadIndexModificationDate: Date?

    private lazy var timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [
            .withInternetDateTime,
            .withFractionalSeconds
        ]
        return formatter
    }()

    func snapshot(
        codexEnabled: Bool,
        mattermostEnabled: Bool,
        codexAcknowledged: [String: TimeInterval],
        mattermostSeenAt: TimeInterval,
        notificationSources: [NotificationSourceConfiguration],
        notificationSeenAt: [String: TimeInterval],
        now: Date = Date()
    ) -> LocalActivitySnapshot {
        let codexResult = codexEnabled
            ? readCodex(
                acknowledged: codexAcknowledged,
                now: now
            )
            : (activities: [], available: false)
        let mattermostResult = mattermostEnabled
            ? readMattermost(
                seenAt: mattermostSeenAt,
                now: now
            )
            : (
                activities: [],
                unreadCount: 0,
                latestDelivery: nil,
                available: false,
                needsFullDiskAccess: false
            )
        let notificationResult = readGenericNotifications(
            configurations: notificationSources,
            seenAt: notificationSeenAt,
            now: now
        )

        return LocalActivitySnapshot(
            codexActivities: codexResult.activities,
            mattermostActivities: mattermostResult.activities,
            notificationActivities: notificationResult.activities,
            mattermostUnreadCount: mattermostResult.unreadCount,
            latestMattermostDelivery: mattermostResult.latestDelivery,
            codexAvailable: codexResult.available,
            mattermostAvailable: mattermostResult.available,
            mattermostNeedsFullDiskAccess: mattermostResult.needsFullDiskAccess,
            notificationCenterNeedsFullDiskAccess: notificationResult.needsFullDiskAccess
        )
    }

    private func readCodex(
        acknowledged: [String: TimeInterval],
        now: Date
    ) -> (activities: [CodexLocalActivity], available: Bool) {
        guard let databaseURL = firstExistingURL([
            homeURL.appendingPathComponent(".codex/state_5.sqlite"),
            homeURL.appendingPathComponent(".codex/sqlite/state_5.sqlite")
        ]), let database = SQLiteReadOnlyDatabase(url: databaseURL) else {
            return ([], false)
        }

        refreshThreadNamesIfNeeded()

        let rows = database.rows(
            """
            SELECT id, title, rollout_path,
                   COALESCE(updated_at_ms, updated_at * 1000)
            FROM threads
            WHERE archived = 0
              AND source = 'vscode'
              AND thread_source = 'user'
              AND COALESCE(updated_at_ms, updated_at * 1000) >= ?
            ORDER BY COALESCE(updated_at_ms, updated_at * 1000) DESC
            LIMIT 12
            """,
            doubles: [
                now.addingTimeInterval(-runningFreshness)
                    .timeIntervalSince1970 * 1000
            ]
        )

        var activities: [CodexLocalActivity] = []
        var activePaths = Set<String>()

        for row in rows {
            guard
                let id = row.text(at: 0),
                let fallbackTitle = row.text(at: 1),
                let rolloutPath = row.text(at: 2)
            else {
                continue
            }

            let updatedMilliseconds = row.double(at: 3) ?? 0
            let record = ThreadRecord(
                id: id,
                fallbackTitle: fallbackTitle,
                rolloutPath: rolloutPath,
                updatedAt: Date(
                    timeIntervalSince1970: updatedMilliseconds / 1000
                )
            )
            activePaths.insert(rolloutPath)

            guard let state = refreshRolloutState(for: record) else {
                continue
            }

            let lastStarted = state.lastStarted
            let lastCompleted = state.lastCompleted
            let isRunning: Bool
            if let lastStarted {
                isRunning = lastCompleted == nil || lastStarted > lastCompleted!
            } else {
                isRunning = false
            }

            let activityState: CodexLocalActivity.State
            let eventDate: Date

            if isRunning, let lastStarted,
               now.timeIntervalSince(record.updatedAt) <= runningFreshness {
                activityState = .running
                eventDate = lastStarted
            } else if let lastCompleted,
                      now.timeIntervalSince(lastCompleted) <= completionVisibility,
                      acknowledged[id, default: 0] < lastCompleted.timeIntervalSince1970 {
                activityState = .waiting
                eventDate = lastCompleted
            } else {
                continue
            }

            let rawTitle = threadNames[id] ?? fallbackTitle
            activities.append(
                CodexLocalActivity(
                    id: id,
                    title: cleanText(rawTitle, fallback: "Codex 작업"),
                    detail: state.latestDetail ?? (
                        activityState == .running
                            ? "최근 진행 내용을 준비하고 있어요"
                            : "최종 응답이 도착했습니다"
                    ),
                    state: activityState,
                    eventDate: eventDate,
                    elapsed: compactElapsed(from: eventDate, to: now)
                )
            )
        }

        rolloutStates = rolloutStates.filter { activePaths.contains($0.key) }

        activities.sort { left, right in
            if left.state != right.state {
                return left.state == .waiting
            }
            return left.eventDate > right.eventDate
        }

        return (activities, true)
    }

    private func refreshRolloutState(
        for record: ThreadRecord
    ) -> RolloutState? {
        let url = URL(fileURLWithPath: record.rolloutPath)
        guard
            let attributes = try? FileManager.default.attributesOfItem(
                atPath: url.path
            ),
            let sizeNumber = attributes[.size] as? NSNumber
        else {
            return nil
        }

        let fileSize = sizeNumber.uint64Value
        var state: RolloutState

        if let cached = rolloutStates[record.rolloutPath],
           cached.offset <= fileSize {
            state = cached
        } else {
            guard let initial = initialRolloutState(
                at: url,
                fileSize: fileSize
            ) else {
                return nil
            }
            rolloutStates[record.rolloutPath] = initial
            return initial
        }

        guard state.offset < fileSize else {
            return state
        }

        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        defer { try? handle.close() }

        do {
            let requestedCount = Int(fileSize - state.offset)
            try handle.seek(toOffset: state.offset)
            let appended = try handle.read(upToCount: requestedCount) ?? Data()
            state.offset += UInt64(appended.count)

            var combined = state.trailingData
            combined.append(appended)
            let endsWithNewline = combined.last == 0x0A
            let parts = combined.split(
                separator: 0x0A,
                omittingEmptySubsequences: true
            )
            let completeCount = endsWithNewline ? parts.count : max(0, parts.count - 1)

            for part in parts.prefix(completeCount) {
                _ = applyEvent(Data(part), to: &state)
            }

            if endsWithNewline || parts.isEmpty {
                state.trailingData = Data()
            } else if let last = parts.last {
                state.trailingData = Data(last)
            }

            rolloutStates[record.rolloutPath] = state
            return state
        } catch {
            return nil
        }
    }

    private func initialRolloutState(
        at url: URL,
        fileSize: UInt64
    ) -> RolloutState? {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        defer { try? handle.close() }

        let chunkSize: UInt64 = 512 * 1024
        let maximumCarryBytes = 512 * 1024
        var cursor = fileSize
        var carry = Data()
        var state = RolloutState(offset: fileSize)

        do {
            while cursor > 0 {
                let start = cursor > chunkSize ? cursor - chunkSize : 0
                let count = Int(cursor - start)
                try handle.seek(toOffset: start)
                let chunk = try handle.read(upToCount: count) ?? Data()

                var combined = chunk
                combined.append(carry)
                let parts = combined.split(
                    separator: 0x0A,
                    omittingEmptySubsequences: true
                )
                let firstCompleteIndex = start == 0 ? 0 : 1

                if parts.count > firstCompleteIndex {
                    for index in stride(
                        from: parts.count - 1,
                        through: firstCompleteIndex,
                        by: -1
                    ) {
                        if applyEvent(Data(parts[index]), to: &state) {
                            return state
                        }
                    }
                }

                if start > 0, let first = parts.first,
                   first.count <= maximumCarryBytes {
                    carry = Data(first)
                } else {
                    carry = Data()
                }
                cursor = start
            }

            return state
        } catch {
            return nil
        }
    }

    @discardableResult
    private func applyEvent(
        _ data: Data,
        to state: inout RolloutState
    ) -> Bool {
        let prefix = String(
            decoding: data.prefix(384),
            as: UTF8.self
        )
        guard
            prefix.contains("\"type\":\"event_msg\""),
            prefix.contains("\"type\":\"task_started\"")
                || prefix.contains("\"type\":\"task_complete\"")
                || prefix.contains("\"type\":\"turn_aborted\"")
                || prefix.contains("\"type\":\"agent_message\"")
        else {
            return false
        }

        guard
            let object = try? JSONSerialization.jsonObject(with: data),
            let root = object as? [String: Any],
            root["type"] as? String == "event_msg",
            let payload = root["payload"] as? [String: Any],
            let eventType = payload["type"] as? String,
            let timestamp = root["timestamp"] as? String,
            let date = timestampFormatter.date(from: timestamp)
        else {
            return false
        }

        switch eventType {
        case "task_started":
            state.lastStarted = max(state.lastStarted ?? .distantPast, date)
        case "task_complete":
            state.lastCompleted = max(state.lastCompleted ?? .distantPast, date)
            updateCodexDetail(
                payload["last_agent_message"] as? String,
                at: date,
                state: &state
            )
        case "turn_aborted":
            state.lastCompleted = max(state.lastCompleted ?? .distantPast, date)
        case "agent_message":
            updateCodexDetail(
                payload["message"] as? String,
                at: date,
                state: &state
            )
            return false
        default:
            return false
        }
        return true
    }

    private func updateCodexDetail(
        _ value: String?,
        at date: Date,
        state: inout RolloutState
    ) {
        guard
            state.latestDetailDate == nil || date > state.latestDetailDate!,
            let detail = compactCodexDetail(value)
        else {
            return
        }
        state.latestDetail = detail
        state.latestDetailDate = date
    }

    private func compactCodexDetail(_ value: String?) -> String? {
        guard let value else { return nil }

        for rawLine in value.split(whereSeparator: \.isNewline) {
            var line = String(rawLine)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            line = line.replacingOccurrences(
                of: #"^\[[^\]]+\]\([^)]+\)\s*"#,
                with: "",
                options: .regularExpression
            )
            line = line.replacingOccurrences(
                of: #"^[#>*\-\s]+"#,
                with: "",
                options: .regularExpression
            )
            line = line
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "`", with: "")

            let cleaned = cleanText(line, fallback: "")
            guard !cleaned.isEmpty else { continue }

            let maximumCharacters = 96
            if cleaned.count > maximumCharacters {
                return String(cleaned.prefix(maximumCharacters)) + "…"
            }
            return cleaned
        }
        return nil
    }

    private func refreshThreadNamesIfNeeded() {
        let indexURL = homeURL.appendingPathComponent(".codex/session_index.jsonl")
        guard
            let attributes = try? FileManager.default.attributesOfItem(
                atPath: indexURL.path
            ),
            let modificationDate = attributes[.modificationDate] as? Date,
            modificationDate != threadIndexModificationDate,
            let data = try? Data(contentsOf: indexURL),
            let text = String(data: data, encoding: .utf8)
        else {
            return
        }

        var names: [String: String] = [:]
        text.enumerateLines { line, _ in
            guard
                let lineData = line.data(using: .utf8),
                let object = try? JSONSerialization.jsonObject(with: lineData),
                let item = object as? [String: Any],
                let id = item["id"] as? String,
                let name = item["thread_name"] as? String
            else {
                return
            }
            names[id] = name
        }

        threadNames = names
        threadIndexModificationDate = modificationDate
    }

    private func readMattermost(
        seenAt: TimeInterval,
        now: Date
    ) -> (
        activities: [MattermostLocalActivity],
        unreadCount: Int,
        latestDelivery: Date?,
        available: Bool,
        needsFullDiskAccess: Bool
    ) {
        let databaseURL = homeURL.appendingPathComponent(
            "Library/Group Containers/group.com.apple.usernoted/db2/db"
        )
        guard let database = SQLiteReadOnlyDatabase(url: databaseURL) else {
            let mattermostInstalled = FileManager.default.fileExists(
                atPath: "/Applications/Mattermost.app"
            )
            return ([], 0, nil, false, mattermostInstalled)
        }

        let latestRows = database.rows(
            """
            SELECT MAX(r.delivered_date)
            FROM record r
            JOIN app a ON a.app_id = r.app_id
            WHERE lower(a.identifier) = 'mattermost.desktop'
            """
        )
        let latestReferenceTime = latestRows.first?.double(at: 0)
        let latestDelivery = latestReferenceTime.map {
            Date(timeIntervalSinceReferenceDate: $0)
        }

        let seenReferenceTime = seenAt - Date.timeIntervalBetween1970AndReferenceDate
        let rows = database.rows(
            """
            SELECT r.data, r.delivered_date
            FROM record r
            JOIN app a ON a.app_id = r.app_id
            WHERE lower(a.identifier) = 'mattermost.desktop'
              AND r.delivered_date > ?
            ORDER BY r.delivered_date DESC
            LIMIT 99
            """,
            doubles: [seenReferenceTime]
        )

        struct GroupedNotification {
            let id: String
            let body: String
            let context: String
            let sender: String?
            let deliveredAt: Date
            let destinationURL: String?
            var messageCount: Int
        }

        var grouped: [String: GroupedNotification] = [:]
        var groupOrder: [String] = []
        var unreadCount = 0
        let bridgeRecords = readMattermostBridgeRecords()

        for row in rows {
            guard
                let blob = row.data(at: 0),
                let deliveredReferenceTime = row.double(at: 1),
                let content = decodeMattermostNotification(blob)
            else {
                continue
            }

            unreadCount += 1
            let deliveredAt = Date(
                timeIntervalSinceReferenceDate: deliveredReferenceTime
            )
            let rawContext = cleanMattermostContext(content.title)
            let parsedBody = parseMattermostBody(content.body)
            let isDirectMessage = rawContext == "개인 메시지"
            let context = isDirectMessage
                ? parsedBody.sender ?? rawContext
                : rawContext
            let sender = isDirectMessage ? nil : parsedBody.sender
            let groupID = isDirectMessage
                ? "direct:\(context.lowercased())"
                : "channel:\(context.lowercased())"

            if var existing = grouped[groupID] {
                existing.messageCount += 1
                grouped[groupID] = existing
                continue
            }

            let destinationURL = content.destinationURL
                ?? bridgedMattermostDestination(
                    body: content.body,
                    deliveredAt: deliveredAt,
                    records: bridgeRecords
                )
            grouped[groupID] = GroupedNotification(
                id: groupID,
                body: cleanText(parsedBody.message, fallback: "새 메시지"),
                context: context,
                sender: sender,
                deliveredAt: deliveredAt,
                destinationURL: destinationURL,
                messageCount: 1
            )
            groupOrder.append(groupID)
        }

        let activities = groupOrder.compactMap { id -> MattermostLocalActivity? in
            guard let item = grouped[id] else { return nil }
            return MattermostLocalActivity(
                id: item.id,
                body: item.body,
                context: item.context,
                sender: item.sender,
                messageCount: item.messageCount,
                deliveredAt: item.deliveredAt,
                age: compactAge(from: item.deliveredAt, to: now),
                destinationURL: item.destinationURL
            )
        }

        return (
            activities,
            unreadCount,
            latestDelivery,
            true,
            false
        )
    }

    private func decodeMattermostNotification(
        _ data: Data
    ) -> (title: String, body: String, destinationURL: String?)? {
        guard
            let root = try? PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            ) as? [String: Any],
            let request = root["req"] as? [String: Any],
            let body = request["body"] as? String
        else {
            return nil
        }

        let serverURL = mattermostServerURL()
        let destinationURL = destinationStrings(in: request)
            .compactMap {
                normalizedMattermostDestination(
                    from: $0,
                    serverURL: serverURL
                )
            }
            .first

        return (
            request["titl"] as? String ?? "Mattermost",
            body,
            destinationURL
        )
    }

    private func readMattermostBridgeRecords() -> [MattermostBridgeRecord] {
        let recordsURL = homeURL.appendingPathComponent(
            "Library/Application Support/Cue/mattermost-destinations.jsonl"
        )
        guard
            let data = try? Data(contentsOf: recordsURL),
            let text = String(data: data, encoding: .utf8)
        else {
            return []
        }

        let decoder = JSONDecoder()
        return text.split(separator: "\n")
            .suffix(400)
            .compactMap { line in
                try? decoder.decode(
                    MattermostBridgeRecord.self,
                    from: Data(line.utf8)
                )
            }
    }

    private func bridgedMattermostDestination(
        body: String,
        deliveredAt: Date,
        records: [MattermostBridgeRecord]
    ) -> String? {
        let fingerprint = mattermostBodyFingerprint(body)
        return records
            .filter {
                $0.bodyFingerprint == fingerprint
                    && abs($0.capturedAt - deliveredAt.timeIntervalSince1970) <= 180
            }
            .min {
                abs($0.capturedAt - deliveredAt.timeIntervalSince1970)
                    < abs($1.capturedAt - deliveredAt.timeIntervalSince1970)
            }?
            .destinationURL
    }

    private func mattermostBodyFingerprint(_ body: String) -> String {
        let normalized = cleanText(body, fallback: "")
        let digest = SHA256.hash(data: Data(normalized.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func readGenericNotifications(
        configurations: [NotificationSourceConfiguration],
        seenAt: [String: TimeInterval],
        now: Date
    ) -> (
        activities: [GenericNotificationLocalActivity],
        needsFullDiskAccess: Bool
    ) {
        let enabled = configurations.filter(\.isEnabled)
        guard !enabled.isEmpty else {
            return ([], false)
        }

        let databaseURL = homeURL.appendingPathComponent(
            "Library/Group Containers/group.com.apple.usernoted/db2/db"
        )
        guard let database = SQLiteReadOnlyDatabase(url: databaseURL) else {
            return ([], true)
        }

        var activities: [GenericNotificationLocalActivity] = []
        activities.reserveCapacity(enabled.count)

        for configuration in enabled {
            let cursor = seenAt[configuration.id, default: now.timeIntervalSince1970]
                - Date.timeIntervalBetween1970AndReferenceDate
            let rows = database.rows(
                """
                SELECT r.data, r.delivered_date
                FROM record r
                JOIN app a ON a.app_id = r.app_id
                WHERE lower(a.identifier) = lower(?)
                  AND r.delivered_date > ?
                ORDER BY r.delivered_date DESC
                LIMIT 99
                """,
                bindings: [
                    .text(configuration.bundleIdentifier),
                    .double(cursor)
                ]
            )

            var newest: (
                title: String,
                body: String,
                deliveredAt: Date,
                destinationURL: String?
            )?
            var unreadCount = 0

            for row in rows {
                guard
                    let data = row.data(at: 0),
                    let deliveredReferenceTime = row.double(at: 1),
                    let content = decodeGenericNotification(
                        data,
                        fallbackTitle: configuration.displayName
                    )
                else {
                    continue
                }

                unreadCount += 1
                if newest == nil {
                    newest = (
                        content.title,
                        content.body,
                        Date(timeIntervalSinceReferenceDate: deliveredReferenceTime),
                        content.destinationURL
                    )
                }
            }

            guard unreadCount > 0, let newest else { continue }
            activities.append(
                GenericNotificationLocalActivity(
                    id: configuration.id,
                    sourceID: configuration.id,
                    bundleIdentifier: configuration.bundleIdentifier,
                    displayName: configuration.displayName,
                    title: newest.title,
                    body: newest.body,
                    unreadCount: unreadCount,
                    deliveredAt: newest.deliveredAt,
                    age: compactAge(from: newest.deliveredAt, to: now),
                    destinationURL: newest.destinationURL
                )
            )
        }

        activities.sort { $0.deliveredAt > $1.deliveredAt }
        return (activities, false)
    }

    private func decodeGenericNotification(
        _ data: Data,
        fallbackTitle: String
    ) -> (title: String, body: String, destinationURL: String?)? {
        guard
            let root = try? PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            ) as? [String: Any],
            let request = root["req"] as? [String: Any]
        else {
            return nil
        }

        let title = cleanText(
            request["titl"] as? String ?? fallbackTitle,
            fallback: fallbackTitle
        )
        let body = cleanText(
            request["body"] as? String
                ?? request["subt"] as? String
                ?? "새 알림",
            fallback: "새 알림"
        )
        let destinationURL = destinationStrings(in: request)
            .compactMap(normalizedGenericDestination)
            .first
        return (title, body, destinationURL)
    }

    private func destinationStrings(
        in value: Any,
        parentKey: String? = nil
    ) -> [String] {
        let contentKeys: Set<String> = [
            "body", "message", "subt", "subtitle", "text", "titl", "title"
        ]

        if let parentKey, contentKeys.contains(parentKey.lowercased()) {
            return []
        }

        if let string = value as? String {
            let routingKey = parentKey?.lowercased() ?? ""
            let routingFragments = [
                "click", "deep", "dest", "launch", "link", "open", "route",
                "target", "uri", "url"
            ]
            var results = routingFragments.contains(where: routingKey.contains)
                ? [string]
                : []
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            if (trimmed.hasPrefix("{") || trimmed.hasPrefix("[")),
               let data = trimmed.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) {
                results.append(contentsOf: destinationStrings(in: object))
            }
            return results
        }

        if let data = value as? Data {
            if let object = try? PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            ) {
                return destinationStrings(in: object)
            }
            if let object = try? JSONSerialization.jsonObject(with: data) {
                return destinationStrings(in: object)
            }
            return []
        }

        if let dictionary = value as? [String: Any] {
            return dictionary.flatMap { key, nestedValue in
                destinationStrings(in: nestedValue, parentKey: key)
            }
        }

        if let dictionary = value as? [AnyHashable: Any] {
            return dictionary.flatMap { key, nestedValue in
                destinationStrings(
                    in: nestedValue,
                    parentKey: String(describing: key)
                )
            }
        }

        if let array = value as? [Any] {
            return array.flatMap {
                destinationStrings(in: $0, parentKey: parentKey)
            }
        }

        return []
    }

    private func normalizedMattermostDestination(
        from rawValue: String,
        serverURL: URL?
    ) -> String? {
        let raw = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        if let url = URL(string: raw),
           url.scheme?.lowercased() == "mattermost" {
            return url.absoluteString
        }

        if let url = URL(string: raw),
           ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
           isMattermostRoute(url.path),
           var components = URLComponents(
               url: url,
               resolvingAgainstBaseURL: false
           ) {
            components.scheme = "mattermost"
            return components.url?.absoluteString
        }

        let relative = raw.hasPrefix("/") ? raw : "/\(raw)"
        guard isMattermostRoute(relative),
              let serverURL,
              var components = URLComponents(
                  url: serverURL,
                  resolvingAgainstBaseURL: false
              ) else {
            return nil
        }

        let relativeComponents = URLComponents(string: relative)
        components.scheme = "mattermost"
        components.path = relativeComponents?.path ?? relative
        components.query = relativeComponents?.query
        components.fragment = relativeComponents?.fragment
        return components.url?.absoluteString
    }

    private func isMattermostRoute(_ path: String) -> Bool {
        let components = path.split(separator: "/").map(String.init)
        guard components.count >= 3 else { return false }
        return components.dropFirst().dropLast().contains {
            ["channels", "messages", "pl"].contains($0.lowercased())
        }
    }

    private func normalizedGenericDestination(_ rawValue: String) -> String? {
        let raw = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              !["about", "data", "file", "javascript"].contains(scheme) else {
            return nil
        }
        return url.absoluteString
    }

    private func mattermostServerURL() -> URL? {
        let configURL = homeURL.appendingPathComponent(
            "Library/Containers/Mattermost.Desktop/Data/Library/Application Support/Mattermost/config.json"
        )
        guard
            let data = try? Data(contentsOf: configURL),
            let root = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
            let servers = root["servers"] as? [[String: Any]],
            !servers.isEmpty
        else {
            return nil
        }

        let activeIndex = root["lastActiveServer"] as? Int ?? 0
        let activeServer = servers.indices.contains(activeIndex)
            ? servers[activeIndex]
            : servers[0]
        guard let rawURL = activeServer["url"] as? String else { return nil }
        return URL(string: rawURL)
    }

    private func firstExistingURL(_ candidates: [URL]) -> URL? {
        candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func cleanMattermostContext(_ value: String) -> String {
        cleanText(value, fallback: "Mattermost")
    }

    private func parseMattermostBody(
        _ value: String
    ) -> (sender: String?, message: String) {
        let cleaned = cleanText(value, fallback: "새 메시지")
        guard
            cleaned.hasPrefix("@"),
            let separator = cleaned.firstIndex(of: ":")
        else {
            return (nil, cleaned)
        }

        let senderStart = cleaned.index(after: cleaned.startIndex)
        let sender = String(cleaned[senderStart..<separator])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let messageStart = cleaned.index(after: separator)
        let message = String(cleaned[messageStart...])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !sender.isEmpty, !message.isEmpty, sender.count <= 40 else {
            return (nil, cleaned)
        }
        return (sender, message)
    }

    private func cleanText(_ value: String, fallback: String) -> String {
        let collapsed = value
            .split(whereSeparator: \Character.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return collapsed.isEmpty ? fallback : collapsed
    }

    private func compactElapsed(from start: Date, to end: Date) -> String {
        compactAge(from: start, to: end)
    }

    private func compactAge(from start: Date, to end: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        if seconds < 60 {
            return "방금"
        }
        if seconds < 3600 {
            return "\(seconds / 60)분"
        }
        if seconds < 86_400 {
            return "\(seconds / 3600)시간"
        }
        return "\(seconds / 86_400)일"
    }
}

private enum SQLiteBinding {
    case text(String)
    case double(Double)
}

private final class SQLiteReadOnlyDatabase {
    struct Row {
        fileprivate let statement: OpaquePointer

        func text(at index: Int32) -> String? {
            guard let value = sqlite3_column_text(statement, index) else {
                return nil
            }
            return String(cString: value)
        }

        func double(at index: Int32) -> Double? {
            guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
                return nil
            }
            return sqlite3_column_double(statement, index)
        }

        func data(at index: Int32) -> Data? {
            guard
                sqlite3_column_type(statement, index) != SQLITE_NULL,
                let bytes = sqlite3_column_blob(statement, index)
            else {
                return nil
            }
            return Data(
                bytes: bytes,
                count: Int(sqlite3_column_bytes(statement, index))
            )
        }
    }

    private var handle: OpaquePointer?

    init?(url: URL) {
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK else {
            if let handle {
                sqlite3_close(handle)
            }
            return nil
        }
        sqlite3_busy_timeout(handle, 250)
    }

    deinit {
        if let handle {
            sqlite3_close(handle)
        }
    }

    func rows(_ sql: String, doubles: [Double] = []) -> [CapturedRow] {
        rows(sql, bindings: doubles.map(SQLiteBinding.double))
    }

    func rows(
        _ sql: String,
        bindings: [SQLiteBinding]
    ) -> [CapturedRow] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            return []
        }
        defer { sqlite3_finalize(statement) }

        for (offset, binding) in bindings.enumerated() {
            let index = Int32(offset + 1)
            switch binding {
            case .double(let value):
                sqlite3_bind_double(statement, index, value)
            case .text(let value):
                _ = value.withCString { pointer in
                    sqlite3_bind_text(
                        statement,
                        index,
                        pointer,
                        -1,
                        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                    )
                }
            }
        }

        var captured: [CapturedRow] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let count = sqlite3_column_count(statement)
            var values: [CapturedValue] = []
            values.reserveCapacity(Int(count))

            for index in 0..<count {
                switch sqlite3_column_type(statement, index) {
                case SQLITE_TEXT:
                    if let text = Row(statement: statement).text(at: index) {
                        values.append(.text(text))
                    } else {
                        values.append(.null)
                    }
                case SQLITE_INTEGER, SQLITE_FLOAT:
                    values.append(.number(sqlite3_column_double(statement, index)))
                case SQLITE_BLOB:
                    if let data = Row(statement: statement).data(at: index) {
                        values.append(.data(data))
                    } else {
                        values.append(.null)
                    }
                default:
                    values.append(.null)
                }
            }
            captured.append(CapturedRow(values: values))
        }
        return captured
    }
}

private enum CapturedValue {
    case text(String)
    case number(Double)
    case data(Data)
    case null
}

private struct CapturedRow {
    let values: [CapturedValue]

    func text(at index: Int) -> String? {
        guard values.indices.contains(index), case .text(let value) = values[index] else {
            return nil
        }
        return value
    }

    func double(at index: Int) -> Double? {
        guard values.indices.contains(index), case .number(let value) = values[index] else {
            return nil
        }
        return value
    }

    func data(at index: Int) -> Data? {
        guard values.indices.contains(index), case .data(let value) = values[index] else {
            return nil
        }
        return value
    }
}
