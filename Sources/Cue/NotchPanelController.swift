import AppKit
import Combine
import SwiftUI

@MainActor
final class NotchPanelController {
    private enum Metrics {
        static let fallbackNotchWidth: CGFloat = 196
        static let fallbackNotchHeight: CGFloat = 34
        static let collapsedSideInset: CGFloat = 18
        static let collapsedBottomInset: CGFloat = 6
        static let expandedWidth: CGFloat = 404
    }

    private let model: CueModel
    private let panel: NotchPanel
    private var cancellables = Set<AnyCancellable>()
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var pointerWasInside = false
    private var isAnimatingFrame = false
    private var frameAnimationGeneration = 0
    private var platformResizeTask: Task<Void, Never>?
    private var previousCollapsedPlatformIDs: Set<String>
    private var screen: NSScreen
    private var notchWidth: CGFloat
    private var notchHeight: CGFloat
    private let usesRegularPreviewActivation: Bool

    init(model: CueModel) {
        self.model = model
        self.screen = Self.preferredNotchScreen()
        self.notchWidth = Self.resolveNotchWidth(on: screen)
        self.notchHeight = Self.resolveNotchHeight(on: screen)
        self.previousCollapsedPlatformIDs = model.collapsedPlatformIDs
        self.usesRegularPreviewActivation =
            ProcessInfo.processInfo.arguments.contains("--preview-regular-app")

        let initialSize = CGSize(
            width: notchWidth + Metrics.collapsedSideInset * 2,
            height: notchHeight + Metrics.collapsedBottomInset
        )

        panel = NotchPanel(
            contentRect: CGRect(origin: .zero, size: initialSize),
            styleMask: usesRegularPreviewActivation
                ? [.titled, .fullSizeContentView]
                : [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.allowsPreviewActivation = usesRegularPreviewActivation

        configurePanel()
        installContent()
        observeModel()
        installMouseMonitoring()
    }

    func show() {
        updateFrame(expanded: model.isExpanded, animated: false)
        if usesRegularPreviewActivation {
            panel.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
        } else {
            panel.orderFrontRegardless()
        }
    }

    private func configurePanel() {
        panel.level = NSWindow.Level(
            rawValue: NSWindow.Level.statusBar.rawValue + 1
        )
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.secondaryClickHandler = { [weak self] in
            guard let self else { return }
            self.pointerWasInside = true
            self.model.toggleControlCenter()
        }
    }

    private func installContent() {
        let root = CueNotchView(
            model: model,
            notchWidth: notchWidth,
            notchHeight: notchHeight,
            maximumActivityContentHeight: maximumActivityContentHeight
        )
        let hostingView = NSHostingView(rootView: root)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView
    }

    private func observeModel() {
        model.$isExpanded
            .removeDuplicates()
            .sink { [weak self] expanded in
                guard let self else { return }
                if !expanded {
                    self.platformResizeTask?.cancel()
                }
                self.updateFrame(expanded: expanded, animated: true)
            }
            .store(in: &cancellables)

        model.$isControlCenterPresented
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.updateFrame(
                        expanded: self.model.isExpanded,
                        animated: true
                    )
                }
            }
            .store(in: &cancellables)

        Publishers.CombineLatest3(
            model.$sessions.map(\.count).removeDuplicates(),
            model.$mattermostPreviews.map(\.count).removeDuplicates(),
            model.$mattermostNeedsFullDiskAccess.removeDuplicates()
        )
            .dropFirst()
            .sink { [weak self] _, _, _ in
                guard let self, self.model.isExpanded else { return }
                self.updateFrame(expanded: true, animated: true)
            }
            .store(in: &cancellables)

        Publishers.CombineLatest3(
            model.$notificationPreviews.map(\.count).removeDuplicates(),
            model.$notificationCenterNeedsFullDiskAccess.removeDuplicates(),
            model.$notificationSources
                .map { $0.filter(\.isEnabled).count }
                .removeDuplicates()
        )
            .dropFirst()
            .sink { [weak self] _, _, _ in
                guard let self, self.model.isExpanded else { return }
                self.updateFrame(expanded: true, animated: true)
            }
            .store(in: &cancellables)

        Publishers.CombineLatest(
            model.$notificationSources
                .map(\.count)
                .removeDuplicates(),
            model.$installedBuiltInSourceIDs
                .map(\.count)
                .removeDuplicates()
        )
            .dropFirst()
            .sink { [weak self] _, _ in
                guard
                    let self,
                    self.model.isExpanded,
                    self.model.isControlCenterPresented
                else {
                    return
                }
                self.updateFrame(expanded: true, animated: true)
            }
            .store(in: &cancellables)

        model.$collapsedPlatformIDs
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] collapsedPlatformIDs in
                guard let self else { return }
                let wasCollapsing =
                    collapsedPlatformIDs.count
                        > self.previousCollapsedPlatformIDs.count
                self.previousCollapsedPlatformIDs = collapsedPlatformIDs
                self.platformResizeTask?.cancel()

                guard
                    self.model.isExpanded,
                    !self.model.isControlCenterPresented
                else {
                    return
                }

                if wasCollapsing {
                    let resizeDelay: Duration =
                        NSWorkspace.shared
                            .accessibilityDisplayShouldReduceMotion
                        ? .milliseconds(10)
                        : .milliseconds(
                            Int(
                                CueExpandedLayout
                                    .platformCollapseDuration * 1_000
                            )
                        )
                    self.platformResizeTask = Task { @MainActor [weak self] in
                        do {
                            try await Task.sleep(for: resizeDelay)
                        } catch {
                            return
                        }
                        guard
                            let self,
                            !Task.isCancelled,
                            self.model.isExpanded,
                            !self.model.isControlCenterPresented
                        else {
                            return
                        }
                        self.updateFrame(expanded: true, animated: false)
                    }
                } else {
                    self.updateFrame(expanded: true, animated: false)
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                self?.screenParametersChanged()
            }
            .store(in: &cancellables)
    }

    private func installMouseMonitoring() {
        let movementMask: NSEvent.EventTypeMask = [
            .mouseMoved,
            .leftMouseDragged,
            .rightMouseDragged,
            .otherMouseDragged
        ]

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: movementMask
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluatePointerPosition()
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: movementMask
        ) { [weak self] event in
            guard let self else { return event }
            self.evaluatePointerPosition()
            return event
        }

        Timer.publish(every: 0.08, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.evaluatePointerPosition()
            }
            .store(in: &cancellables)
    }

    private func evaluatePointerPosition() {
        guard !isAnimatingFrame else { return }

        let pointer = NSEvent.mouseLocation
        let isInside = panel.frame.contains(pointer)
        guard isInside != pointerWasInside else { return }
        pointerWasInside = isInside
        model.setHovering(isInside)
    }

    private func screenParametersChanged() {
        screen = Self.preferredNotchScreen()
        notchWidth = Self.resolveNotchWidth(on: screen)
        notchHeight = Self.resolveNotchHeight(on: screen)
        installContent()
        updateFrame(expanded: model.isExpanded, animated: false)
    }

    private func updateFrame(
        expanded: Bool,
        animated: Bool,
        duration: Double? = nil
    ) {
        let size = expanded
            ? CGSize(width: Metrics.expandedWidth, height: expandedHeight)
            : CGSize(
                width: notchWidth + Metrics.collapsedSideInset * 2,
                height: notchHeight + Metrics.collapsedBottomInset
            )
        let frame = CGRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )

        if panel.frame.integral == frame.integral {
            return
        }

        guard animated else {
            frameAnimationGeneration += 1
            isAnimatingFrame = false
            panel.setFrame(frame, display: true)
            return
        }

        frameAnimationGeneration += 1
        let generation = frameAnimationGeneration
        isAnimatingFrame = true

        NSAnimationContext.runAnimationGroup(
            { context in
                context.duration = duration ?? (expanded ? 0.34 : 0.22)
                context.timingFunction = CAMediaTimingFunction(
                    controlPoints: expanded ? 0.22 : 0.3,
                    expanded ? 0.82 : 0.0,
                    expanded ? 0.24 : 0.7,
                    1.0
                )
                panel.animator().setFrame(frame, display: true)
            },
            completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard
                        let self,
                        self.frameAnimationGeneration == generation
                    else {
                        return
                    }
                    self.isAnimatingFrame = false
                    self.evaluatePointerPosition()
                }
            }
        )
    }

    private var expandedHeight: CGFloat {
        if model.isControlCenterPresented {
            return controlCenterHeight
        }

        let topClearance = max(42, notchHeight + 8)

        return max(
            92,
            topClearance + min(
                CueExpandedLayout.contentHeight(for: model),
                maximumActivityContentHeight
            )
        )
    }

    private var maximumActivityContentHeight: CGFloat {
        if ProcessInfo.processInfo.arguments.contains(
            "--preview-short-content"
        ) {
            return 420
        }

        let topClearance = max(42, notchHeight + 8)
        return max(
            180,
            screen.frame.height - topClearance - 24
        )
    }

    private var controlCenterHeight: CGFloat {
        let topClearance = max(42, notchHeight + 8)
        let header: CGFloat = 42
        let divider: CGFloat = 0.5
        let sourceHeader: CGFloat = 38
        let sourceRows = model.configuredSourceCount == 0
            ? 78
            : CGFloat(min(model.configuredSourceCount, 5)) * 42
        let footer: CGFloat = 38
        let bottomInset: CGFloat = 8

        return topClearance
            + header
            + divider
            + sourceHeader
            + sourceRows
            + footer
            + bottomInset
    }

    private static func resolveNotchWidth(on screen: NSScreen) -> CGFloat {
        guard
            let left = screen.auxiliaryTopLeftArea,
            let right = screen.auxiliaryTopRightArea
        else {
            return Metrics.fallbackNotchWidth
        }
        let measured = right.minX - left.maxX
        guard screen.safeAreaInsets.top > 0, measured > 80, measured < 420 else {
            return Metrics.fallbackNotchWidth
        }
        return measured
    }

    private static func resolveNotchHeight(on screen: NSScreen) -> CGFloat {
        let measured = screen.safeAreaInsets.top
        guard measured > 0, measured < 80 else {
            return Metrics.fallbackNotchHeight
        }
        return measured
    }

    private static func preferredNotchScreen() -> NSScreen {
        if let notchedDisplay = NSScreen.screens.first(where: {
            $0.safeAreaInsets.top > 0
                && $0.auxiliaryTopLeftArea != nil
                && $0.auxiliaryTopRightArea != nil
        }) {
            return notchedDisplay
        }

        return NSScreen.main ?? NSScreen.screens[0]
    }
}

private final class NotchPanel: NSPanel {
    var secondaryClickHandler: (() -> Void)?
    var allowsPreviewActivation = false

    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown {
            secondaryClickHandler?()
            return
        }
        super.sendEvent(event)
    }

    override func constrainFrameRect(
        _ frameRect: NSRect,
        to screen: NSScreen?
    ) -> NSRect {
        frameRect
    }

    override var canBecomeKey: Bool { allowsPreviewActivation }
    override var canBecomeMain: Bool { allowsPreviewActivation }
}
