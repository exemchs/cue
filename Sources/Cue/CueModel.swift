import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class CueModel: ObservableObject {
    enum SessionState: Equatable {
        case running
        case waiting
    }

    struct Session: Identifiable, Equatable {
        let id: String
        let title: String
        let detail: String
        let elapsed: String
        let state: SessionState
        let eventTimestamp: TimeInterval
    }

    struct MattermostPreview: Identifiable, Equatable {
        let id: String
        let body: String
        let context: String
        let sender: String?
        let messageCount: Int
        let age: String
        let deliveredTimestamp: TimeInterval
        let destinationURL: String?
    }

    struct NotificationPreview: Identifiable, Equatable {
        let id: String
        let sourceID: String
        let sourceName: String
        let title: String
        let body: String
        let unreadCount: Int
        let age: String
        let deliveredTimestamp: TimeInterval
        let destinationURL: String?
    }

    @Published var isExpanded: Bool
    @Published var isControlCenterPresented = false
    @Published private(set) var sessions: [Session]
    @Published private(set) var mattermostCount: Int
    @Published private(set) var mattermostPreviews: [MattermostPreview]
    @Published private(set) var notificationSources: [NotificationSourceConfiguration]
    @Published private(set) var notificationPreviews: [NotificationPreview]
    @Published private(set) var codexConnected = false
    @Published private(set) var mattermostConnected = false
    @Published private(set) var mattermostNeedsFullDiskAccess = false
    @Published private(set) var notificationCenterNeedsFullDiskAccess = false
    @Published private(set) var platformOrder: [String]
    @Published private(set) var collapsedPlatformIDs: Set<String>
    @Published private(set) var installedBuiltInSourceIDs: Set<String>
    @Published private(set) var disabledBuiltInSourceIDs: Set<String>

    private enum DefaultsKey {
        // v2 drops acknowledgements that may have been recorded while the
        // legacy ChatGPT Classic app was in the foreground.
        static let codexAcknowledged = "cue.codexAcknowledged.v2"
        static let mattermostSeenAt = "cue.mattermostSeenAt.v1"
        static let notificationSources = "cue.notificationSources.v1"
        static let notificationSeenAt = "cue.notificationSeenAt.v1"
        static let platformOrder = "cue.platformOrder.v1"
        static let collapsedPlatforms = "cue.collapsedPlatforms.v1"
        static let sourceSetupVersion = "cue.sourceSetupVersion.v1"
        static let installedBuiltInSources = "cue.installedBuiltInSources.v1"
        static let disabledBuiltInSources = "cue.disabledBuiltInSources.v1"
    }

    static let codexPlatformID = "codex"
    static let mattermostPlatformID = "mattermost"
    static let notificationAccessPlatformID = "cue.notification-access"

    private enum CodexApplication {
        static let bundleIdentifier = "com.openai.codex"
        static let installedURL = URL(
            fileURLWithPath: "/Applications/ChatGPT.app"
        )
    }

    private var hoverTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var notificationRefreshTask: Task<Void, Never>?
    private var notificationDatabaseWatcher: NotificationDatabaseWatcher?
    private let localMonitor = LocalActivityMonitor()
    private let mattermostBridge = MattermostBridgeSupervisor()
    private let locksExpandedState: Bool
    private let locksCollapsedState: Bool
    private let usesDemoData: Bool
    private var codexAcknowledged: [String: TimeInterval]
    private var mattermostSeenAt: TimeInterval
    private var notificationSeenAt: [String: TimeInterval]

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        let previewsExpanded = arguments.contains("--preview-expanded")
        let previewsControlCenter = arguments.contains(
            "--preview-control-center"
        )
        let previewsSessionOverflow = arguments.contains(
            "--preview-session-overflow"
        )
        let previewsExpandedWorking = arguments.contains(
            "--preview-expanded-working"
        )
        let previewsExpandedIdle = arguments.contains(
            "--preview-expanded-idle"
        )
        let previewsWorking = arguments.contains("--preview-collapsed-working")
        let previewsAttention = arguments.contains("--preview-collapsed-attention")
        let previewsFlatReference = arguments.contains(
            "--preview-flat-reference"
        )
        let previewsManyPlatforms = arguments.contains(
            "--preview-many-platforms"
        )
        let previewsEmptySources = arguments.contains(
            "--preview-empty-sources"
        )
        let previewsUseDemoData = previewsExpanded
            || previewsControlCenter
            || previewsSessionOverflow
            || previewsExpandedWorking
            || previewsExpandedIdle
            || previewsWorking
            || previewsAttention
            || previewsManyPlatforms
            || previewsEmptySources
        usesDemoData = previewsUseDemoData
        locksExpandedState = previewsExpanded
            || previewsControlCenter
            || previewsSessionOverflow
            || previewsExpandedWorking
            || previewsExpandedIdle
            || previewsManyPlatforms
            || arguments.contains("--live-expanded")
        locksCollapsedState = previewsWorking || previewsAttention
        isExpanded = locksExpandedState
        isControlCenterPresented = previewsControlCenter
        codexAcknowledged = Self.loadCodexAcknowledgements()
        let loadedNotificationSources = Self.loadNotificationSources()
        notificationSources = loadedNotificationSources
        let builtInSourceState = Self.loadBuiltInSourceState(
            usesDemoData: previewsUseDemoData,
            previewsEmptySources: previewsEmptySources
        )
        installedBuiltInSourceIDs = builtInSourceState.installed
        disabledBuiltInSourceIDs = builtInSourceState.disabled
        platformOrder = Self.loadPlatformOrder(
            notificationSources: loadedNotificationSources,
            installedBuiltInSourceIDs: builtInSourceState.installed
        )
        var initialCollapsedPlatformIDs = previewsUseDemoData
            ? []
            : Self.loadCollapsedPlatformIDs()
        if arguments.contains("--preview-collapsed-codex") {
            initialCollapsedPlatformIDs.insert(Self.codexPlatformID)
        }
        if arguments.contains("--preview-collapsed-mattermost") {
            initialCollapsedPlatformIDs.insert(Self.mattermostPlatformID)
        }
        collapsedPlatformIDs = initialCollapsedPlatformIDs
        notificationSeenAt = Self.loadTimestampDictionary(
            forKey: DefaultsKey.notificationSeenAt
        )

        if UserDefaults.standard.object(forKey: DefaultsKey.mattermostSeenAt) == nil {
            mattermostSeenAt = Date()
                .addingTimeInterval(-10 * 60)
                .timeIntervalSince1970
        } else {
            mattermostSeenAt = UserDefaults.standard.double(
                forKey: DefaultsKey.mattermostSeenAt
            )
        }

        if usesDemoData {
            let attention = !previewsWorking
                && !previewsExpandedWorking
                && !previewsExpandedIdle
            if previewsEmptySources {
                sessions = []
                mattermostCount = 0
                mattermostPreviews = []
                notificationSources = []
                notificationPreviews = []
            } else if previewsExpandedIdle {
                sessions = []
                mattermostCount = 0
                mattermostPreviews = []
            } else {
                if previewsFlatReference {
                    sessions = [Self.demoFlatReferenceSession()]
                } else if previewsSessionOverflow {
                    sessions = Self.demoOverflowSessions(attention: attention)
                } else {
                    sessions = Self.demoSessions(attention: attention)
                }
                mattermostCount = attention
                    ? (previewsFlatReference ? 4 : 3)
                    : 0
                mattermostPreviews = attention
                    ? Self.demoMattermostPreviews()
                    : []
            }
            if previewsEmptySources {
                notificationSources = []
                notificationPreviews = []
            } else if previewsManyPlatforms {
                let demo = Self.demoManyNotifications()
                notificationSources = demo.sources
                notificationPreviews = demo.previews
            } else if previewsControlCenter {
                notificationSources = [
                    NotificationSourceConfiguration(
                        id: "demo.figma",
                        displayName: "Figma",
                        bundleIdentifier: "com.figma.Desktop",
                        applicationPath: "/Applications/Figma.app",
                        isEnabled: true
                    ),
                    NotificationSourceConfiguration(
                        id: "demo.kakaotalk",
                        displayName: "카카오톡",
                        bundleIdentifier: "com.kakao.KakaoTalkMac",
                        applicationPath: "/Applications/KakaoTalk.app",
                        isEnabled: true
                    ),
                    NotificationSourceConfiguration(
                        id: "demo.mail",
                        displayName: "Mail",
                        bundleIdentifier: "com.apple.mail",
                        applicationPath: "/System/Applications/Mail.app",
                        isEnabled: true
                    ),
                    NotificationSourceConfiguration(
                        id: "demo.calendar",
                        displayName: "캘린더",
                        bundleIdentifier: "com.apple.iCal",
                        applicationPath: "/System/Applications/Calendar.app",
                        isEnabled: false
                    ),
                    NotificationSourceConfiguration(
                        id: "demo.chrome",
                        displayName: "Chrome",
                        bundleIdentifier: "com.google.Chrome",
                        applicationPath: "/Applications/Google Chrome.app",
                        isEnabled: true
                    )
                ]
                notificationPreviews = []
            } else if arguments.contains("--preview-generic") {
                let appPath = previewsFlatReference
                    ? "/Applications/KakaoTalk.app"
                    : "/System/Applications/Mail.app"
                let previewSource = NotificationSourceConfiguration(
                    id: previewsFlatReference
                        ? "demo.kakaotalk"
                        : "demo.mail",
                    displayName: previewsFlatReference
                        ? "카카오톡"
                        : "Mail",
                    bundleIdentifier: previewsFlatReference
                        ? "com.kakao.KakaoTalkMac"
                        : "com.apple.mail",
                    applicationPath: appPath,
                    isEnabled: true
                )
                notificationSources = [previewSource]
                notificationPreviews = [
                    NotificationPreview(
                        id: previewSource.id,
                        sourceID: previewSource.id,
                        sourceName: previewSource.displayName,
                        title: previewsFlatReference
                            ? "민지"
                            : "주간 디자인 리뷰",
                        body: previewsFlatReference
                            ? "곧 도착해"
                            : "최종 시안에 의견을 남겼습니다",
                        unreadCount: 2,
                        age: previewsFlatReference ? "방금" : "4분",
                        deliveredTimestamp: Date()
                            .addingTimeInterval(-240)
                            .timeIntervalSince1970,
                        destinationURL: nil
                    )
                ]
            } else {
                notificationPreviews = []
            }
            codexConnected = true
            mattermostConnected = true
        } else {
            sessions = []
            mattermostCount = 0
            mattermostPreviews = []
            notificationPreviews = []
        }

        let notificationSeed = Date().timeIntervalSince1970
        var seededNotificationCursor = false
        for configuration in notificationSources
        where notificationSeenAt[configuration.id] == nil {
            notificationSeenAt[configuration.id] = notificationSeed
            seededNotificationCursor = true
        }
        if seededNotificationCursor {
            UserDefaults.standard.set(
                notificationSeenAt,
                forKey: DefaultsKey.notificationSeenAt
            )
        }

        if !usesDemoData {
            if isMattermostSourceEnabled {
                mattermostBridge.start()
            }
            startMonitoring()
            updateNotificationDatabaseWatcher()
        }

    }

    var isPreviewMode: Bool {
        usesDemoData
    }

    var visibleMattermostPreviews: ArraySlice<MattermostPreview> {
        mattermostPreviews.prefix(2)
    }

    var mattermostOverflowCount: Int {
        max(0, mattermostPreviews.count - visibleMattermostPreviews.count)
    }

    var visibleNotificationPreviews: ArraySlice<NotificationPreview> {
        notificationPreviews.prefix(2)
    }

    var notificationOverflowCount: Int {
        max(0, notificationPreviews.count - visibleNotificationPreviews.count)
    }

    var genericUnreadCount: Int {
        notificationPreviews.reduce(0) { $0 + $1.unreadCount }
    }

    var isCodexSourceInstalled: Bool {
        installedBuiltInSourceIDs.contains(Self.codexPlatformID)
    }

    var isMattermostSourceInstalled: Bool {
        installedBuiltInSourceIDs.contains(Self.mattermostPlatformID)
    }

    var isCodexSourceEnabled: Bool {
        isCodexSourceInstalled
            && !disabledBuiltInSourceIDs.contains(Self.codexPlatformID)
    }

    var isMattermostSourceEnabled: Bool {
        isMattermostSourceInstalled
            && !disabledBuiltInSourceIDs.contains(Self.mattermostPlatformID)
    }

    var configuredSourceCount: Int {
        installedBuiltInSourceIDs.count + notificationSources.count
    }

    var orderedConfiguredSourceIDs: [String] {
        let configured = [
            Self.codexPlatformID,
            Self.mattermostPlatformID
        ].filter(installedBuiltInSourceIDs.contains)
            + notificationSources.map(\.id)
        let configuredSet = Set(configured)
        let ordered = platformOrder.filter(configuredSet.contains)
        return ordered + configured.filter { !ordered.contains($0) }
    }

    var hasWaitingSession: Bool {
        sessions.contains { $0.state == .waiting }
    }

    var hasRunningSession: Bool {
        sessions.contains { $0.state == .running }
    }

    var showsChatGPTWing: Bool {
        isCodexSourceEnabled && !sessions.isEmpty
    }

    var showsMattermostWing: Bool {
        isMattermostSourceEnabled
            && (mattermostCount > 0 || mattermostNeedsFullDiskAccess)
    }

    var showsNotificationArea: Bool {
        !notificationPreviews.isEmpty
            || (notificationCenterNeedsFullDiskAccess
                && !notificationSources.filter(\.isEnabled).isEmpty
                && !mattermostNeedsFullDiskAccess)
    }

    var hasExpandedContent: Bool {
        showsChatGPTWing || showsMattermostWing || showsNotificationArea
    }

    var orderedVisiblePlatformIDs: [String] {
        var visible: [String] = []

        if showsChatGPTWing {
            visible.append(Self.codexPlatformID)
        }
        if showsMattermostWing {
            visible.append(Self.mattermostPlatformID)
        }
        if showsNotificationArea {
            if notificationCenterNeedsFullDiskAccess
                && !mattermostNeedsFullDiskAccess {
                visible.append(Self.notificationAccessPlatformID)
            } else {
                for preview in notificationPreviews
                where !visible.contains(preview.sourceID) {
                    visible.append(preview.sourceID)
                }
            }
        }

        let visibleSet = Set(visible)
        let ordered = platformOrder.filter(visibleSet.contains)
        return ordered + visible.filter { !ordered.contains($0) }
    }

    var sourceSummaries: [CueSourceSummary] {
        var summaries: [CueSourceSummary] = []

        if isCodexSourceEnabled {
            summaries.append(CueSourceSummary(
                id: "codex",
                name: "Codex",
                kind: .codex,
                state: hasWaitingSession
                    ? .attention
                    : (hasRunningSession ? .working : .idle),
                count: sessions.count
            ))
        }

        if isMattermostSourceEnabled {
            summaries.append(CueSourceSummary(
                id: "mattermost",
                name: "Mattermost",
                kind: .mattermost,
                state: mattermostNeedsFullDiskAccess
                    ? .permission
                    : (mattermostCount > 0 ? .attention : .idle),
                count: mattermostCount
            ))
        }

        summaries.append(contentsOf: notificationSources
            .filter(\.isEnabled)
            .map { configuration in
                let count = notificationPreviews
                    .first { $0.sourceID == configuration.id }?
                    .unreadCount ?? 0
                return CueSourceSummary(
                    id: configuration.id,
                    name: configuration.displayName,
                    kind: .notification,
                    state: notificationCenterNeedsFullDiskAccess
                        ? .permission
                        : (count > 0 ? .attention : .idle),
                    count: count
                )
            })
        return summaries
    }

    var ambientState: CueAmbientState {
        if sourceSummaries.contains(where: {
            $0.state == .attention || $0.state == .permission
        }) {
            return .attention
        }
        if sourceSummaries.contains(where: { $0.state == .working }) {
            return .working
        }
        return .idle
    }

    var isVisible: Bool {
        ambientState != .idle || isExpanded
    }

    func setHovering(_ hovering: Bool) {
        if isControlCenterPresented {
            hoverTask?.cancel()
            isExpanded = true
            return
        }
        if locksCollapsedState {
            isExpanded = false
            return
        }
        if locksExpandedState {
            isExpanded = true
            return
        }
        hoverTask?.cancel()

        hoverTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let delay: UInt64 = hovering ? 95_000_000 : 260_000_000

            do {
                try await Task.sleep(nanoseconds: delay)
            } catch {
                return
            }

            guard !Task.isCancelled else { return }
            isExpanded = hovering
        }
    }

    func isPlatformExpanded(_ platformID: String) -> Bool {
        !collapsedPlatformIDs.contains(platformID)
    }

    func stateForPlatform(_ platformID: String) -> CueSourceState {
        switch platformID {
        case Self.codexPlatformID:
            return hasWaitingSession
                ? .attention
                : (hasRunningSession ? .working : .idle)
        case Self.mattermostPlatformID:
            return mattermostNeedsFullDiskAccess
                ? .permission
                : (mattermostCount > 0 ? .attention : .idle)
        case Self.notificationAccessPlatformID:
            return .permission
        default:
            return notificationPreviews.contains {
                $0.sourceID == platformID
            } ? .attention : .idle
        }
    }

    func togglePlatformExpanded(_ platformID: String) {
        var updatedPlatformIDs = collapsedPlatformIDs
        if updatedPlatformIDs.contains(platformID) {
            updatedPlatformIDs.remove(platformID)
        } else {
            updatedPlatformIDs.insert(platformID)
        }
        collapsedPlatformIDs = updatedPlatformIDs
        persistCollapsedPlatformIDs()
    }

    func movePlatform(
        _ draggedID: String,
        relativeTo targetID: String,
        placeAfterTarget: Bool
    ) {
        guard draggedID != targetID else { return }

        var order = platformOrder
        for id in orderedVisiblePlatformIDs where !order.contains(id) {
            order.append(id)
        }
        guard
            order.contains(draggedID),
            let originalTargetIndex = order.firstIndex(of: targetID)
        else {
            return
        }

        order.removeAll { $0 == draggedID }
        let adjustedTargetIndex = order.firstIndex(of: targetID)
            ?? min(originalTargetIndex, order.count)
        let insertionIndex = min(
            order.count,
            adjustedTargetIndex + (placeAfterTarget ? 1 : 0)
        )
        order.insert(draggedID, at: insertionIndex)

        platformOrder = order
        persistPlatformOrder()
    }

    func toggleControlCenter() {
        hoverTask?.cancel()
        isControlCenterPresented.toggle()
        isExpanded = true
    }

    func dismissControlCenter() {
        isControlCenterPresented = false
    }

    func refreshNow() {
        guard !usesDemoData else { return }
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            await self?.refreshLocalState()
        }
    }

    func openCodex() {
        acknowledgeCodexCompletions()
        openCodexApplication()
    }

    func openCodex(_ session: Session) {
        if session.state == .waiting {
            recordAcknowledgements([session])
            sessions.removeAll { $0.id == session.id }
        }

        var components = URLComponents()
        components.scheme = "codex"
        components.host = "threads"
        components.path = "/\(session.id)"

        guard let url = components.url, NSWorkspace.shared.open(url) else {
            openCodexApplication()
            return
        }
    }

    func openMattermost() {
        if mattermostNeedsFullDiskAccess {
            openFullDiskAccessSettings()
            return
        }

        acknowledgeMattermost()
        openApplication(bundleIdentifiers: [
            "Mattermost.Desktop",
            "com.mattermost.desktop"
        ], names: ["Mattermost"])
    }

    func openMattermost(_ preview: MattermostPreview) {
        if mattermostNeedsFullDiskAccess {
            openFullDiskAccessSettings()
            return
        }

        acknowledgeMattermost()
        if openDestination(preview.destinationURL) {
            return
        }
        openApplication(bundleIdentifiers: [
            "Mattermost.Desktop",
            "com.mattermost.desktop"
        ], names: ["Mattermost"])
    }

    func openNotificationSource(_ sourceID: String) {
        guard let configuration = notificationSources.first(where: {
            $0.id == sourceID
        }) else {
            return
        }

        acknowledgeNotificationSource(sourceID)
        let applicationURL = URL(fileURLWithPath: configuration.applicationPath)
        if FileManager.default.fileExists(atPath: applicationURL.path) {
            NSWorkspace.shared.openApplication(
                at: applicationURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
            return
        }

        openApplication(
            bundleIdentifiers: [configuration.bundleIdentifier],
            names: [configuration.displayName]
        )
    }

    func openNotification(_ preview: NotificationPreview) {
        acknowledgeNotificationSource(preview.sourceID)
        if openDestination(preview.destinationURL) {
            return
        }
        openNotificationSource(preview.sourceID)
    }

    func addNotificationSource() {
        let panel = NSOpenPanel()
        panel.title = "알림 앱 추가"
        panel.message = "Cue가 이 앱의 macOS 알림을 로컬에서 확인합니다."
        panel.prompt = "추가"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        panel.allowedContentTypes = [.applicationBundle]

        guard panel.runModal() == .OK, let url = panel.url,
              let bundle = Bundle(url: url),
              let rawIdentifier = bundle.bundleIdentifier else {
            return
        }

        let bundleIdentifier = rawIdentifier.lowercased()
        if let platformID = Self.builtInPlatformID(
            for: bundleIdentifier
        ) {
            installBuiltInSource(platformID)
            return
        }

        if let index = notificationSources.firstIndex(where: {
            $0.bundleIdentifier.lowercased() == bundleIdentifier
        }) {
            notificationSources[index].isEnabled = true
            notificationSeenAt[notificationSources[index].id] = Date()
                .timeIntervalSince1970
            persistNotificationConfiguration()
            updateNotificationDatabaseWatcher()
            refreshNow()
            return
        }

        let displayName = (
            bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
        )
        let configuration = NotificationSourceConfiguration(
            id: bundleIdentifier,
            displayName: displayName,
            bundleIdentifier: rawIdentifier,
            applicationPath: url.path,
            isEnabled: true
        )
        notificationSources.append(configuration)
        notificationSources.sort {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
        if !platformOrder.contains(configuration.id) {
            platformOrder.append(configuration.id)
            persistPlatformOrder()
        }
        notificationSeenAt[configuration.id] = Date().timeIntervalSince1970
        persistNotificationConfiguration()
        updateNotificationDatabaseWatcher()
        refreshNow()
    }

    func toggleBuiltInSource(_ platformID: String) {
        guard installedBuiltInSourceIDs.contains(platformID) else {
            return
        }

        var updatedDisabledIDs = disabledBuiltInSourceIDs
        let isDisabling: Bool
        if updatedDisabledIDs.contains(platformID) {
            updatedDisabledIDs.remove(platformID)
            isDisabling = false
        } else {
            updatedDisabledIDs.insert(platformID)
            isDisabling = true
        }
        disabledBuiltInSourceIDs = updatedDisabledIDs

        if isDisabling {
            clearBuiltInSourceState(platformID)
        } else if platformID == Self.mattermostPlatformID {
            mattermostBridge.start()
        }

        persistBuiltInSourceConfiguration()
        updateNotificationDatabaseWatcher()
        refreshNow()
    }

    func removeBuiltInSource(_ platformID: String) {
        guard installedBuiltInSourceIDs.contains(platformID) else {
            return
        }

        var updatedInstalledIDs = installedBuiltInSourceIDs
        updatedInstalledIDs.remove(platformID)
        installedBuiltInSourceIDs = updatedInstalledIDs

        var updatedDisabledIDs = disabledBuiltInSourceIDs
        updatedDisabledIDs.remove(platformID)
        disabledBuiltInSourceIDs = updatedDisabledIDs

        platformOrder.removeAll { $0 == platformID }
        var updatedCollapsedIDs = collapsedPlatformIDs
        updatedCollapsedIDs.remove(platformID)
        collapsedPlatformIDs = updatedCollapsedIDs

        clearBuiltInSourceState(platformID)
        persistBuiltInSourceConfiguration()
        persistPlatformOrder()
        persistCollapsedPlatformIDs()
        updateNotificationDatabaseWatcher()
    }

    func toggleNotificationSource(_ sourceID: String) {
        guard let index = notificationSources.firstIndex(where: {
            $0.id == sourceID
        }) else {
            return
        }
        var updatedSources = notificationSources
        updatedSources[index].isEnabled.toggle()
        notificationSources = updatedSources
        notificationSeenAt[sourceID] = Date().timeIntervalSince1970
        notificationPreviews.removeAll { $0.sourceID == sourceID }
        persistNotificationConfiguration()
        updateNotificationDatabaseWatcher()
        refreshNow()
    }

    func removeNotificationSource(_ sourceID: String) {
        notificationSources.removeAll { $0.id == sourceID }
        notificationPreviews.removeAll { $0.sourceID == sourceID }
        notificationSeenAt.removeValue(forKey: sourceID)
        platformOrder.removeAll { $0 == sourceID }
        var updatedCollapsedIDs = collapsedPlatformIDs
        updatedCollapsedIDs.remove(sourceID)
        collapsedPlatformIDs = updatedCollapsedIDs
        persistNotificationConfiguration()
        persistPlatformOrder()
        persistCollapsedPlatformIDs()
        updateNotificationDatabaseWatcher()
    }

    func showWorkingDemo() {
        sessions = Self.demoSessions(attention: false)
        mattermostCount = 0
        mattermostPreviews = []
    }

    func showAttentionDemo() {
        sessions = Self.demoSessions(attention: true)
        mattermostCount = max(3, mattermostCount)
        mattermostPreviews = Self.demoMattermostPreviews()
    }

    func clearDemo() {
        sessions = []
        mattermostCount = 0
        mattermostPreviews = []
        notificationPreviews = []
        isExpanded = false
    }

    func quit() {
        NSApplication.shared.terminate(nil)
    }

    func stop() {
        hoverTask?.cancel()
        monitorTask?.cancel()
        refreshTask?.cancel()
        notificationRefreshTask?.cancel()
        notificationDatabaseWatcher?.stop()
        notificationDatabaseWatcher = nil
        mattermostBridge.stop()
    }

    private func startMonitoring() {
        monitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshLocalState()

                do {
                    try await Task.sleep(for: .seconds(1.25))
                } catch {
                    return
                }
            }
        }
    }

    private var needsNotificationDatabaseWatcher: Bool {
        isMattermostSourceEnabled
            || notificationSources.contains(where: \.isEnabled)
    }

    private func updateNotificationDatabaseWatcher() {
        guard !usesDemoData else { return }

        guard needsNotificationDatabaseWatcher else {
            notificationRefreshTask?.cancel()
            notificationRefreshTask = nil
            notificationDatabaseWatcher?.stop()
            notificationDatabaseWatcher = nil
            return
        }

        guard notificationDatabaseWatcher == nil else { return }
        let watcher = NotificationDatabaseWatcher { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleNotificationDatabaseRefresh()
            }
        }
        notificationDatabaseWatcher = watcher
        watcher.start()
    }

    private func scheduleNotificationDatabaseRefresh() {
        guard !usesDemoData, needsNotificationDatabaseWatcher else { return }
        notificationRefreshTask?.cancel()
        notificationRefreshTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(20))
            } catch {
                return
            }
            await self?.refreshLocalState()
        }
    }

    private func refreshLocalState() async {
        let frontmostIdentifier = NSWorkspace.shared.frontmostApplication?
            .bundleIdentifier
        let normalizedFrontmostIdentifier = frontmostIdentifier?.lowercased()
        let mattermostIsFrontmost = isMattermostSourceEnabled && [
            "Mattermost.Desktop",
            "com.mattermost.desktop"
        ].contains(frontmostIdentifier)

        if mattermostIsFrontmost {
            mattermostSeenAt = Date().timeIntervalSince1970
            persistMattermostSeenAt()
        }

        var notificationCursorChanged = false
        for configuration in notificationSources where configuration.isEnabled {
            guard configuration.bundleIdentifier.lowercased()
                    == normalizedFrontmostIdentifier else {
                continue
            }
            notificationSeenAt[configuration.id] = Date().timeIntervalSince1970
            notificationCursorChanged = true
        }
        if notificationCursorChanged {
            persistNotificationSeenAt()
        }

        let snapshot = await localMonitor.snapshot(
            codexEnabled: isCodexSourceEnabled,
            mattermostEnabled: isMattermostSourceEnabled,
            codexAcknowledged: codexAcknowledged,
            mattermostSeenAt: mattermostSeenAt,
            notificationSources: notificationSources,
            notificationSeenAt: notificationSeenAt
        )
        guard !Task.isCancelled else { return }

        codexConnected = isCodexSourceEnabled && snapshot.codexAvailable
        mattermostConnected =
            isMattermostSourceEnabled && snapshot.mattermostAvailable
        mattermostNeedsFullDiskAccess =
            isMattermostSourceEnabled
                && snapshot.mattermostNeedsFullDiskAccess
        notificationCenterNeedsFullDiskAccess =
            snapshot.notificationCenterNeedsFullDiskAccess

        var refreshedSessions = snapshot.codexActivities.map { activity in
            Session(
                id: activity.id,
                title: activity.title,
                detail: activity.detail,
                elapsed: activity.elapsed,
                state: activity.state == .running ? .running : .waiting,
                eventTimestamp: activity.eventDate.timeIntervalSince1970
            )
        }

        let chatGPTIsFrontmost = isCodexSourceEnabled
            && frontmostIdentifier == CodexApplication.bundleIdentifier

        if chatGPTIsFrontmost {
            let waiting = refreshedSessions.filter { $0.state == .waiting }
            recordAcknowledgements(waiting)
            refreshedSessions.removeAll { $0.state == .waiting }
        }
        sessions = isCodexSourceEnabled ? refreshedSessions : []

        if !isMattermostSourceEnabled {
            mattermostCount = 0
            mattermostPreviews = []
        } else if mattermostIsFrontmost {
            mattermostCount = 0
            mattermostPreviews = []
        } else {
            mattermostCount = snapshot.mattermostUnreadCount
            mattermostPreviews = snapshot.mattermostActivities.map { activity in
                MattermostPreview(
                    id: activity.id,
                    body: activity.body,
                    context: activity.context,
                    sender: activity.sender,
                    messageCount: activity.messageCount,
                    age: activity.age,
                    deliveredTimestamp: activity.deliveredAt.timeIntervalSince1970,
                    destinationURL: activity.destinationURL
                )
            }
        }

        notificationPreviews = snapshot.notificationActivities.map { activity in
            NotificationPreview(
                id: activity.id,
                sourceID: activity.sourceID,
                sourceName: activity.displayName,
                title: activity.title,
                body: activity.body,
                unreadCount: activity.unreadCount,
                age: activity.age,
                deliveredTimestamp: activity.deliveredAt.timeIntervalSince1970,
                destinationURL: activity.destinationURL
            )
        }
    }

    private func acknowledgeCodexCompletions() {
        let waiting = sessions.filter { $0.state == .waiting }
        recordAcknowledgements(waiting)
        sessions.removeAll { $0.state == .waiting }
    }

    private func recordAcknowledgements(_ waiting: [Session]) {
        guard !waiting.isEmpty else { return }
        for session in waiting {
            codexAcknowledged[session.id] = max(
                codexAcknowledged[session.id, default: 0],
                session.eventTimestamp
            )
        }
        UserDefaults.standard.set(
            codexAcknowledged,
            forKey: DefaultsKey.codexAcknowledged
        )
    }

    private func acknowledgeMattermost() {
        let latestVisible = mattermostPreviews
            .map(\.deliveredTimestamp)
            .max() ?? 0
        mattermostSeenAt = max(
            mattermostSeenAt,
            latestVisible,
            Date().timeIntervalSince1970
        )
        persistMattermostSeenAt()
        mattermostCount = 0
        mattermostPreviews = []
    }

    private func persistMattermostSeenAt() {
        UserDefaults.standard.set(
            mattermostSeenAt,
            forKey: DefaultsKey.mattermostSeenAt
        )
    }

    private func acknowledgeNotificationSource(_ sourceID: String) {
        let latestVisible = notificationPreviews
            .filter { $0.sourceID == sourceID }
            .map(\.deliveredTimestamp)
            .max() ?? 0
        notificationSeenAt[sourceID] = max(
            notificationSeenAt[sourceID, default: 0],
            latestVisible,
            Date().timeIntervalSince1970
        )
        notificationPreviews.removeAll { $0.sourceID == sourceID }
        persistNotificationSeenAt()
    }

    private func persistNotificationConfiguration() {
        if let data = try? JSONEncoder().encode(notificationSources) {
            UserDefaults.standard.set(
                data,
                forKey: DefaultsKey.notificationSources
            )
        }
        persistNotificationSeenAt()
    }

    private func persistNotificationSeenAt() {
        UserDefaults.standard.set(
            notificationSeenAt,
            forKey: DefaultsKey.notificationSeenAt
        )
    }

    private func installBuiltInSource(_ platformID: String) {
        var updatedInstalledIDs = installedBuiltInSourceIDs
        updatedInstalledIDs.insert(platformID)
        installedBuiltInSourceIDs = updatedInstalledIDs

        var updatedDisabledIDs = disabledBuiltInSourceIDs
        updatedDisabledIDs.remove(platformID)
        disabledBuiltInSourceIDs = updatedDisabledIDs

        if !platformOrder.contains(platformID) {
            platformOrder.append(platformID)
            persistPlatformOrder()
        }

        if platformID == Self.mattermostPlatformID {
            mattermostBridge.start()
        }

        persistBuiltInSourceConfiguration()
        updateNotificationDatabaseWatcher()
        refreshNow()
    }

    private func clearBuiltInSourceState(_ platformID: String) {
        switch platformID {
        case Self.codexPlatformID:
            sessions = []
            codexConnected = false
        case Self.mattermostPlatformID:
            mattermostBridge.stop()
            mattermostCount = 0
            mattermostPreviews = []
            mattermostConnected = false
            mattermostNeedsFullDiskAccess = false
        default:
            break
        }
    }

    private func persistBuiltInSourceConfiguration() {
        guard !usesDemoData else { return }
        UserDefaults.standard.set(
            Array(installedBuiltInSourceIDs).sorted(),
            forKey: DefaultsKey.installedBuiltInSources
        )
        UserDefaults.standard.set(
            Array(disabledBuiltInSourceIDs).sorted(),
            forKey: DefaultsKey.disabledBuiltInSources
        )
        UserDefaults.standard.set(
            1,
            forKey: DefaultsKey.sourceSetupVersion
        )
    }

    private func persistPlatformOrder() {
        guard !usesDemoData else { return }
        UserDefaults.standard.set(
            platformOrder,
            forKey: DefaultsKey.platformOrder
        )
    }

    private func persistCollapsedPlatformIDs() {
        guard !usesDemoData else { return }
        UserDefaults.standard.set(
            Array(collapsedPlatformIDs).sorted(),
            forKey: DefaultsKey.collapsedPlatforms
        )
    }

    func openFullDiskAccessSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        ) else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private static func loadCodexAcknowledgements() -> [String: TimeInterval] {
        loadTimestampDictionary(forKey: DefaultsKey.codexAcknowledged)
    }

    private static func loadTimestampDictionary(
        forKey key: String
    ) -> [String: TimeInterval] {
        guard let raw = UserDefaults.standard.dictionary(
            forKey: key
        ) else {
            return [:]
        }

        var result: [String: TimeInterval] = [:]
        for (key, value) in raw {
            if let number = value as? NSNumber {
                result[key] = number.doubleValue
            }
        }
        return result
    }

    private static func loadNotificationSources() -> [NotificationSourceConfiguration] {
        guard
            let data = UserDefaults.standard.data(
                forKey: DefaultsKey.notificationSources
            ),
            let configurations = try? JSONDecoder().decode(
                [NotificationSourceConfiguration].self,
                from: data
            )
        else {
            return []
        }
        return configurations
    }

    private static func loadBuiltInSourceState(
        usesDemoData: Bool,
        previewsEmptySources: Bool
    ) -> (installed: Set<String>, disabled: Set<String>) {
        if usesDemoData {
            return previewsEmptySources
                ? ([], [])
                : (
                    [codexPlatformID, mattermostPlatformID],
                    []
                )
        }

        let defaults = UserDefaults.standard
        let validIDs: Set<String> = [
            codexPlatformID,
            mattermostPlatformID
        ]

        if defaults.object(forKey: DefaultsKey.sourceSetupVersion) != nil {
            let installed = Set(
                defaults.stringArray(
                    forKey: DefaultsKey.installedBuiltInSources
                ) ?? []
            ).intersection(validIDs)
            let disabled = Set(
                defaults.stringArray(
                    forKey: DefaultsKey.disabledBuiltInSources
                ) ?? []
            ).intersection(installed)
            return (installed, disabled)
        }

        let legacyKeys = [
            DefaultsKey.codexAcknowledged,
            DefaultsKey.mattermostSeenAt,
            DefaultsKey.notificationSources,
            DefaultsKey.platformOrder,
            DefaultsKey.collapsedPlatforms
        ]
        let hasLegacyState = legacyKeys.contains {
            defaults.object(forKey: $0) != nil
        }
        let installed: Set<String> = hasLegacyState
            ? validIDs
            : []

        defaults.set(
            Array(installed).sorted(),
            forKey: DefaultsKey.installedBuiltInSources
        )
        defaults.set(
            [String](),
            forKey: DefaultsKey.disabledBuiltInSources
        )
        defaults.set(1, forKey: DefaultsKey.sourceSetupVersion)
        return (installed, [])
    }

    private static func builtInPlatformID(
        for normalizedBundleIdentifier: String
    ) -> String? {
        switch normalizedBundleIdentifier {
        case CodexApplication.bundleIdentifier:
            return codexPlatformID
        case "mattermost.desktop", "com.mattermost.desktop":
            return mattermostPlatformID
        default:
            return nil
        }
    }

    private static func loadPlatformOrder(
        notificationSources: [NotificationSourceConfiguration],
        installedBuiltInSourceIDs: Set<String>
    ) -> [String] {
        let builtInDefaults = [
            codexPlatformID,
            mattermostPlatformID
        ].filter(installedBuiltInSourceIDs.contains)
        let defaults = builtInDefaults + notificationSources.map(\.id) + [
            notificationAccessPlatformID
        ]
        let saved = UserDefaults.standard.stringArray(
            forKey: DefaultsKey.platformOrder
        ) ?? []
        let allowedIDs = Set(defaults)

        var result: [String] = []
        for id in saved + defaults
        where allowedIDs.contains(id) && !result.contains(id) {
            result.append(id)
        }
        return result
    }

    private static func loadCollapsedPlatformIDs() -> Set<String> {
        Set(
            UserDefaults.standard.stringArray(
                forKey: DefaultsKey.collapsedPlatforms
            ) ?? []
        )
    }

    private static func demoSessions(attention: Bool) -> [Session] {
        let now = Date().timeIntervalSince1970
        return [
            Session(
                id: "demo-1",
                title: "노치 상태 전환 구현",
                detail: "상태 머신 설계 및 전환 로직 반영",
                elapsed: "1분",
                state: .running,
                eventTimestamp: now - 102
            ),
            Session(
                id: "demo-2",
                title: "로컬 watcher 연결",
                detail: "파일 변경 감지 및 리로드 연결 완료",
                elapsed: "방금",
                state: attention ? .waiting : .running,
                eventTimestamp: now - 28
            ),
            Session(
                id: "demo-3",
                title: "멀티모니터 배치 검증",
                detail: "노치 위치와 외부 화면 동작 확인",
                elapsed: "방금",
                state: .running,
                eventTimestamp: now - 11
            )
        ]
    }

    private static func demoOverflowSessions(attention: Bool) -> [Session] {
        let now = Date().timeIntervalSince1970
        return demoSessions(attention: attention) + [
            Session(
                id: "demo-4",
                title: "프로덕션 빌드 검증",
                detail: "서명과 로컬 권한 유지 상태 확인",
                elapsed: "방금",
                state: .running,
                eventTimestamp: now - 8
            ),
            Session(
                id: "demo-5",
                title: "Mattermost 딥링크 정리",
                detail: "알림에서 원래 대화로 이동하도록 연결",
                elapsed: "방금",
                state: .running,
                eventTimestamp: now - 4
            )
        ]
    }

    private static func demoFlatReferenceSession() -> Session {
        Session(
            id: "demo-reference-1",
            title: "문체 학습",
            detail: "최근 대화에서 표현 방식과 문장 리듬 정리",
            elapsed: "2분",
            state: .running,
            eventTimestamp: Date().timeIntervalSince1970 - 161
        )
    }

    private static func demoManyNotifications() -> (
        sources: [NotificationSourceConfiguration],
        previews: [NotificationPreview]
    ) {
        let now = Date().timeIntervalSince1970
        let definitions = [
            (
                id: "demo.kakaotalk",
                name: "카카오톡",
                bundleID: "com.kakao.KakaoTalkMac",
                path: "/Applications/KakaoTalk.app",
                title: "가족",
                body: "오늘 저녁에 내려갈게요.",
                unread: 2,
                age: "방금",
                offset: -32.0
            ),
            (
                id: "demo.figma",
                name: "Figma",
                bundleID: "com.figma.Desktop",
                path: "/Applications/Figma.app",
                title: "디자인 리뷰",
                body: "히어로 섹션 레이아웃 개선 의견 부탁드려요.",
                unread: 1,
                age: "3분",
                offset: -180.0
            ),
            (
                id: "demo.mail",
                name: "Mail",
                bundleID: "com.apple.mail",
                path: "/System/Applications/Mail.app",
                title: "메일 검토",
                body: "주간 리포트 및 회의록 확인 부탁드립니다.",
                unread: 3,
                age: "8분",
                offset: -480.0
            ),
            (
                id: "demo.calendar",
                name: "캘린더",
                bundleID: "com.apple.iCal",
                path: "/System/Applications/Calendar.app",
                title: "디자인 싱크",
                body: "회의가 10분 후 시작됩니다.",
                unread: 1,
                age: "12분",
                offset: -720.0
            ),
            (
                id: "demo.chrome",
                name: "Chrome",
                bundleID: "com.google.Chrome",
                path: "/Applications/Google Chrome.app",
                title: "다운로드 완료",
                body: "프로토타입 자료를 열어볼 수 있습니다.",
                unread: 1,
                age: "1시간",
                offset: -3_600.0
            )
        ]

        let sources = definitions.map { item in
            NotificationSourceConfiguration(
                id: item.id,
                displayName: item.name,
                bundleIdentifier: item.bundleID,
                applicationPath: item.path,
                isEnabled: true
            )
        }
        let previews = definitions.map { item in
            NotificationPreview(
                id: item.id,
                sourceID: item.id,
                sourceName: item.name,
                title: item.title,
                body: item.body,
                unreadCount: item.unread,
                age: item.age,
                deliveredTimestamp: now + item.offset,
                destinationURL: nil
            )
        }
        return (sources, previews)
    }

    private static func demoMattermostPreviews() -> [MattermostPreview] {
        let now = Date().timeIntervalSince1970
        return [
            MattermostPreview(
                id: "demo-mattermost-1",
                body: "리더 회의 자료, 마지막 의견만 주세요",
                context: "브랜드마케팅팀",
                sender: "김민지",
                messageCount: 2,
                age: "2분",
                deliveredTimestamp: now - 120,
                destinationURL: nil
            ),
            MattermostPreview(
                id: "demo-mattermost-2",
                body: "질문지 정리본 한번 확인 부탁드립니다",
                context: "프로덕트팀",
                sender: "이준호",
                messageCount: 1,
                age: "6분",
                deliveredTimestamp: now - 360,
                destinationURL: nil
            )
        ]
    }

    private func openCodexApplication() {
        // The current Codex desktop experience is packaged as ChatGPT.app.
        // Open its exact path first so an installed ChatGPT Classic.app can
        // never be selected as the target.
        if FileManager.default.fileExists(
            atPath: CodexApplication.installedURL.path
        ) {
            NSWorkspace.shared.openApplication(
                at: CodexApplication.installedURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
            return
        }

        openApplication(
            bundleIdentifiers: [CodexApplication.bundleIdentifier],
            names: ["ChatGPT"]
        )
    }

    private func openApplication(bundleIdentifiers: [String], names: [String]) {
        for identifier in bundleIdentifiers {
            if let url = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: identifier
            ) {
                NSWorkspace.shared.openApplication(
                    at: url,
                    configuration: NSWorkspace.OpenConfiguration()
                )
                return
            }
        }

        for name in names {
            let url = URL(fileURLWithPath: "/Applications/\(name).app")
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.openApplication(
                    at: url,
                    configuration: NSWorkspace.OpenConfiguration()
                )
                return
            }
        }
    }

    private func openDestination(_ rawURL: String?) -> Bool {
        guard let rawURL, let url = URL(string: rawURL) else { return false }
        return NSWorkspace.shared.open(url)
    }

    private func showInformation(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "확인")
        alert.runModal()
    }
}
