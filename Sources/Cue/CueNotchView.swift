import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct CueNotchView: View {
    @ObservedObject var model: CueModel

    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let maximumActivityContentHeight: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredPlatformHeaderID: String?
    @StateObject private var platformDrag = PlatformDragCoordinator()
    @State private var activeDropPlatformID: String?
    @State private var activeDropEdge: PlatformInsertionEdge?
    @State private var activityScrollMetrics = ActivityScrollMetrics()
    @State private var isActivityRegionHovered = false
    @State private var pendingSourceRemoval: SourceRemovalRequest?

    var body: some View {
        ZStack(alignment: .top) {
            islandBackground

            if model.isExpanded {
                Group {
                    if model.isControlCenterPresented {
                        controlCenterContent
                            .transition(.opacity)
                    } else {
                        expandedContent
                            .transition(.opacity)
                    }
                }
                .transition(.opacity)
            } else {
                collapsedContent
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .animation(
            reduceMotion
                ? .linear(duration: 0.01)
                : .easeOut(duration: 0.14),
            value: model.isExpanded
        )
        .animation(
            reduceMotion
                ? .linear(duration: 0.01)
                : .easeInOut(duration: 0.2),
            value: model.isControlCenterPresented
        )
    }

    @ViewBuilder
    private var islandBackground: some View {
        if model.isExpanded {
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 22,
                bottomTrailingRadius: 22,
                topTrailingRadius: 0,
                style: .continuous
            )
            .fill(Color(red: 0.022, green: 0.022, blue: 0.021))
            .overlay {
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 22,
                    bottomTrailingRadius: 22,
                    topTrailingRadius: 0,
                    style: .continuous
                )
                .fill(expandedLightFalloff)
            }
            .overlay(alignment: .bottom) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 22,
                    bottomTrailingRadius: 22,
                    topTrailingRadius: 0,
                    style: .continuous
                )
                .strokeBorder(Color.white.opacity(0.055), lineWidth: 0.5)
            }
        } else {
            Color.clear
        }
    }

    private var expandedLightFalloff: RadialGradient {
        let colors = expandedAmbientColors

        return RadialGradient(
            stops: [
                .init(
                    color: colors.primary,
                    location: 0
                ),
                .init(
                    color: colors.secondary,
                    location: 0.42
                ),
                .init(color: Color.clear, location: 1)
            ],
            center: .top,
            startRadius: 0,
            endRadius: 330
        )
    }

    private var expandedAmbientColors: (primary: Color, secondary: Color) {
        (
            Color.white.opacity(0.055),
            Color.white.opacity(0.018)
        )
    }

    private var collapsedContent: some View {
        ZStack(alignment: .top) {
            Color.clear

            AmbientStatusMark(state: model.ambientState)
                .padding(.top, notchHeight + 1)
                .opacity(model.ambientState == .idle ? 0 : 1)
        }
        .frame(height: notchHeight + 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(collapsedAccessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .animation(
            reduceMotion
                ? .linear(duration: 0.01)
                : .easeOut(duration: 0.24),
            value: model.ambientState
        )
    }

    private var collapsedAccessibilityLabel: String {
        switch model.ambientState {
        case .idle:
            return "Cue, 새로운 상태 없음"
        case .working:
            return "Cue, Codex 작업 중"
        case .attention:
            let attentionCount = model.sourceSummaries
                .filter { $0.state == .attention || $0.state == .permission }
                .count
            return "Cue, 확인할 소스 \(attentionCount)개"
        }
    }

    private var expandedContent: some View {
        let contentHeight = CueExpandedLayout.contentHeight(for: model)
        let viewportHeight = min(
            contentHeight,
            maximumActivityContentHeight
        )

        return VStack(spacing: 0) {
            Color.clear
                .frame(height: max(42, notchHeight + 8))

            Group {
                if contentHeight > maximumActivityContentHeight {
                    scrollableActivitySections(contentHeight: contentHeight)
                } else {
                    activitySections
                }
            }
            .frame(height: viewportHeight, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(
            reduceMotion
                ? .linear(duration: 0.01)
                : .snappy(duration: 0.28, extraBounce: 0.04),
            value: model.platformOrder
        )
    }

    private func scrollableActivitySections(
        contentHeight: CGFloat
    ) -> some View {
        GeometryReader { viewportProxy in
            ScrollView(.vertical) {
                activitySections
            }
            .scrollIndicators(.never)
            .background {
                NativeScrollOffsetObserver(
                    offset: $activityScrollMetrics.offset
                )
            }
            .overlay(alignment: .trailing) {
                ActivityScrollIndicator(
                    metrics: ActivityScrollMetrics(
                        offset: activityScrollMetrics.offset,
                        contentHeight: contentHeight,
                        viewportHeight: viewportProxy.size.height
                    ),
                    isHovered: isActivityRegionHovered
                )
                    .padding(.trailing, 9)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active:
                isActivityRegionHovered = true
            case .ended:
                isActivityRegionHovered = false
            }
        }
    }

    private var activitySections: some View {
        VStack(spacing: 0) {
            expandedSections

            Color.clear
                .frame(height: CueExpandedLayout.bottomInset)
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var expandedSections: some View {
        if !model.hasExpandedContent {
            HStack(spacing: 7) {
                Circle()
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 4, height: 4)

                Text("조용함")
                    .font(.custom("Pretendard-Light", size: 12))
                    .foregroundStyle(Color.white.opacity(0.42))
            }
            .frame(height: CueExpandedLayout.quietRowHeight)
        } else {
            ForEach(
                Array(model.orderedVisiblePlatformIDs.enumerated()),
                id: \.element
            ) { index, platformID in
                if index > 0 {
                    sectionDivider
                }

                expandedPlatformSection(platformID)
            }
        }
    }

    @ViewBuilder
    private func expandedPlatformSection(_ platformID: String) -> some View {
        VStack(spacing: 0) {
            if platformID == CueModel.codexPlatformID {
                platformSectionHeader(
                    platformID: platformID,
                    kind: .chatgpt,
                    title: "Codex"
                )

                platformRowsDisclosure(
                    platformID: platformID,
                    expandedHeight: CGFloat(model.sessions.count)
                        * CueExpandedLayout.sessionRowHeight
                ) {
                    Group {
                        ForEach(model.sessions) { session in
                            sessionRow(session)
                        }
                    }
                }
            } else if platformID == CueModel.mattermostPlatformID {
                platformSectionHeader(
                    platformID: platformID,
                    kind: .mattermost,
                    title: "Mattermost"
                )

                platformRowsDisclosure(
                    platformID: platformID,
                    expandedHeight: model.mattermostNeedsFullDiskAccess
                        ? CueExpandedLayout.permissionRowHeight
                        : CGFloat(model.mattermostPreviews.count)
                            * CueExpandedLayout.mattermostRowHeight
                ) {
                    Group {
                        if model.mattermostNeedsFullDiskAccess {
                            mattermostPermissionRow
                        } else {
                            ForEach(model.mattermostPreviews) { preview in
                                mattermostRow(preview)
                            }
                        }
                    }
                }
            } else if platformID == CueModel.notificationAccessPlatformID {
                notificationPermissionSectionHeader(platformID: platformID)

                platformRowsDisclosure(
                    platformID: platformID,
                    expandedHeight: CueExpandedLayout.permissionRowHeight
                ) {
                    notificationPermissionRow
                }
            } else if let preview = model.notificationPreviews.first(
                where: { $0.sourceID == platformID }
            ) {
                notificationSectionHeader(
                    preview,
                    platformID: platformID
                )

                platformRowsDisclosure(
                    platformID: platformID,
                    expandedHeight: CGFloat(
                        model.notificationPreviews.filter {
                            $0.sourceID == platformID
                        }.count
                    ) * CueExpandedLayout.notificationRowHeight
                ) {
                    Group {
                        ForEach(
                            model.notificationPreviews.filter {
                                $0.sourceID == platformID
                            }
                        ) { item in
                            notificationRow(item)
                        }
                    }
                }
            }
        }
        .onDrop(
            of: [UTType.plainText],
            delegate: PlatformReorderDropDelegate(
                targetID: platformID,
                model: model,
                coordinator: platformDrag,
                activeTargetID: $activeDropPlatformID,
                activeEdge: $activeDropEdge,
                scope: .visiblePlatforms
            )
        )
    }

    private func platformSectionHeader(
        platformID: String,
        kind: BuiltInSourceKind,
        title: String
    ) -> some View {
        interactivePlatformHeader(
            platformID: platformID,
            title: title
        ) {
            if let applicationPath = installedApplicationPath(for: kind) {
                NotificationAppGlyph(
                    applicationPath: applicationPath,
                    iconSize: 15
                )
                .opacity(0.58)
            } else {
                Image(systemName: kind.fallbackSystemName)
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.46))
                    .frame(width: 16, height: 16)
            }
        }
    }

    private func installedApplicationPath(
        for kind: BuiltInSourceKind
    ) -> String? {
        let preferredPath: String
        let bundleIdentifiers: [String]

        switch kind {
        case .chatgpt:
            preferredPath = "/Applications/ChatGPT.app"
            bundleIdentifiers = ["com.openai.codex"]
        case .mattermost:
            preferredPath = "/Applications/Mattermost.app"
            bundleIdentifiers = [
                "Mattermost.Desktop",
                "com.mattermost.desktop"
            ]
        }

        if FileManager.default.fileExists(atPath: preferredPath) {
            return preferredPath
        }

        for bundleIdentifier in bundleIdentifiers {
            if let applicationURL = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: bundleIdentifier
            ) {
                return applicationURL.path
            }
        }

        return nil
    }

    private func notificationPermissionSectionHeader(
        platformID: String
    ) -> some View {
        interactivePlatformHeader(
            platformID: platformID,
            title: "알림"
        ) {
            Image(systemName: "bell")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Color.white.opacity(0.46))
                .frame(width: 16, height: 16)
        }
    }

    private func notificationSectionHeader(
        _ preview: CueModel.NotificationPreview,
        platformID: String
    ) -> some View {
        interactivePlatformHeader(
            platformID: platformID,
            title: preview.sourceName
        ) {
            NotificationAppGlyph(
                applicationPath: notificationApplicationPath(
                    for: preview.sourceID
                ),
                iconSize: 15
            )
            .opacity(0.58)
        }
    }

    private func interactivePlatformHeader<Icon: View>(
        platformID: String,
        title: String,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        let isExpanded = model.isPlatformExpanded(platformID)

        return ZStack(alignment: .top) {
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    icon()

                    Text(title)
                        .font(.custom("Pretendard-Regular", size: 11))
                        .foregroundStyle(Color.white.opacity(0.43))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .contentShape(Rectangle())
                .onDrag {
                    platformDrag.draggedID = platformID
                    activeDropPlatformID = nil
                    activeDropEdge = nil
                    return NSItemProvider(object: platformID as NSString)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .help("드래그하여 플랫폼 순서 변경")

                Spacer(minLength: 8)

                if hoveredPlatformHeaderID == platformID {
                    Image(
                        systemName: model.isPlatformExpanded(platformID)
                            ? "chevron.up"
                            : "chevron.down"
                    )
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.34))
                    .frame(
                        width: CueExpandedLayout.platformControlWidth,
                        height: CueExpandedLayout.platformControlWidth
                    )
                    .accessibilityHidden(true)
                    .transition(.opacity)
                } else {
                    PlatformStateMark(
                        state: model.stateForPlatform(platformID)
                    )
                    .frame(
                        width: CueExpandedLayout.platformControlWidth,
                        height: CueExpandedLayout.platformControlWidth
                    )
                    .transition(.opacity)
                }
            }
            .frame(height: CueExpandedLayout.sectionHeaderHeight)
            .padding(.leading, 20)
            .padding(
                .trailing,
                CueExpandedLayout.platformControlTrailingInset
            )
        }
        .frame(height: CueExpandedLayout.sectionHeaderHeight)
        .animation(
            reduceMotion
                ? .linear(duration: 0.01)
                : .easeOut(duration: 0.10),
            value: isExpanded
        )
        .background {
            RoundedRectangle(
                cornerRadius: 10,
                style: .continuous
            )
                .fill(
                    Color.white.opacity(
                        activeDropPlatformID == platformID
                            ? 0.052
                            : (
                                hoveredPlatformHeaderID == platformID
                                    ? 0.018
                                    : 0
                            )
                    )
                )
                .padding(.horizontal, 10)
        }
        .overlay(
            alignment: activeDropEdge == .before
                ? .top
                : .bottom
        ) {
            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(height: 0.5)
                .padding(.horizontal, 20)
                .opacity(activeDropPlatformID == platformID ? 1 : 0)
        }
        .onHover { hovering in
            if hovering {
                hoveredPlatformHeaderID = platformID
            } else if hoveredPlatformHeaderID == platformID {
                hoveredPlatformHeaderID = nil
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            model.togglePlatformExpanded(platformID)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(
            model.isPlatformExpanded(platformID)
                ? "펼쳐짐"
                : "접힘"
        )
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityAction {
            model.togglePlatformExpanded(platformID)
        }
        .help(
            model.isPlatformExpanded(platformID)
                ? "클릭하여 접기 · 드래그하여 순서 변경"
                : "클릭하여 펼치기 · 드래그하여 순서 변경"
        )
    }

    private func platformRowsDisclosure<Content: View>(
        platformID: String,
        expandedHeight: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isExpanded = model.isPlatformExpanded(platformID)

        return VStack(spacing: 0) {
            content()
        }
        .frame(height: expandedHeight, alignment: .top)
        .frame(
            height: isExpanded ? expandedHeight : 0,
            alignment: .top
        )
        .clipped()
        .opacity(isExpanded ? 1 : 0)
        .allowsHitTesting(isExpanded)
        .accessibilityHidden(!isExpanded)
        .animation(
            reduceMotion
                ? .linear(duration: 0.01)
                : (
                    isExpanded
                        ? .timingCurve(
                            0.22,
                            0.80,
                            0.20,
                            1,
                            duration: CueExpandedLayout.platformExpandDuration
                        )
                        : .easeOut(
                            duration: CueExpandedLayout
                                .platformCollapseDuration
                        )
                ),
            value: isExpanded
        )
    }

    private func sessionRow(_ session: CueModel.Session) -> some View {
        Button {
            model.openCodex(session)
        } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.title)
                        .font(.custom("Pretendard-Regular", size: 12))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(session.detail)
                        .font(.custom("Pretendard-Regular", size: 11))
                        .foregroundStyle(Color.white.opacity(0.56))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 10)

                rowMeta(
                    session.elapsed,
                    fontSize: 11,
                    opacity: 0.4
                ) {
                    SessionStateMark(state: session.state)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(session.title), "
                + "\(session.detail), "
                + "\(session.state == .running ? "작업 중" : "확인 필요"), "
                + "\(session.elapsed)"
        )
        .accessibilityAddTraits(.isButton)
        .help("해당 Codex 작업으로 이동")
        .padding(.leading, 51)
        .padding(
            .trailing,
            CueExpandedLayout.statusColumnTrailingInset
        )
        .frame(height: CueExpandedLayout.sessionRowHeight)
    }

    private var mattermostPermissionRow: some View {
        Button(action: model.openMattermost) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("로컬 접근 필요")
                        .font(.custom("Pretendard-Regular", size: 13))
                        .foregroundStyle(Color.white.opacity(0.9))

                    Text("Cue에 한 번만 허용")
                        .font(.custom("Pretendard-Regular", size: 11))
                        .foregroundStyle(Color.white.opacity(0.4))
                }

                Spacer(minLength: 0)

                AttentionStatusDot()
                    .frame(
                        width: CueExpandedLayout.statusColumnWidth,
                        height: CueExpandedLayout.statusColumnWidth
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 51)
        .padding(
            .trailing,
            CueExpandedLayout.statusColumnTrailingInset
        )
        .frame(height: CueExpandedLayout.permissionRowHeight)
    }

    private func mattermostRow(
        _ preview: CueModel.MattermostPreview
    ) -> some View {
        Button {
            model.openMattermost(preview)
        } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(preview.context)
                        .font(.custom("Pretendard-Regular", size: 12))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(mattermostPreviewLine(preview))
                        .font(.custom("Pretendard-Regular", size: 11))
                        .foregroundStyle(Color.white.opacity(0.56))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 10)

                rowMeta(preview.age) {
                    AttentionStatusDot()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(preview.context), 미확인 \(preview.messageCount)개, "
                + "\(mattermostPreviewLine(preview)), \(preview.age)"
        )
        .accessibilityAddTraits(.isButton)
        .help(
            preview.destinationURL == nil
                ? "Mattermost 열기"
                : "해당 Mattermost 대화로 이동"
        )
        .padding(.leading, 51)
        .padding(
            .trailing,
            CueExpandedLayout.statusColumnTrailingInset
        )
        .frame(height: CueExpandedLayout.mattermostRowHeight)
    }

    private var notificationPermissionRow: some View {
        Button(action: model.openFullDiskAccessSettings) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("알림 접근 필요")
                        .font(.custom("Pretendard-Regular", size: 13))
                        .foregroundStyle(Color.white.opacity(0.9))

                    Text("Cue에 한 번만 허용 · 앱별 승인 없음")
                        .font(.custom("Pretendard-Regular", size: 11))
                        .foregroundStyle(Color.white.opacity(0.4))
                }

                Spacer(minLength: 0)

                AttentionStatusDot()
                    .frame(
                        width: CueExpandedLayout.statusColumnWidth,
                        height: CueExpandedLayout.statusColumnWidth
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 51)
        .padding(
            .trailing,
            CueExpandedLayout.statusColumnTrailingInset
        )
        .frame(height: CueExpandedLayout.permissionRowHeight)
    }

    private func notificationRow(
        _ preview: CueModel.NotificationPreview
    ) -> some View {
        Button {
            model.openNotification(preview)
        } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(preview.title)
                        .font(.custom("Pretendard-Regular", size: 12))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(preview.body)
                        .font(.custom("Pretendard-Regular", size: 11))
                        .foregroundStyle(Color.white.opacity(0.56))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 10)

                rowMeta(preview.age) {
                    AttentionStatusDot()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(preview.sourceName), 미확인 \(preview.unreadCount)개, "
                + "\(notificationPreviewLine(preview)), \(preview.age)"
        )
        .accessibilityAddTraits(.isButton)
        .help(
            preview.destinationURL == nil
                ? "\(preview.sourceName) 열기"
                : "해당 알림으로 이동"
        )
        .padding(.leading, 51)
        .padding(
            .trailing,
            CueExpandedLayout.statusColumnTrailingInset
        )
        .frame(height: CueExpandedLayout.notificationRowHeight)
    }

    private func rowMeta<Mark: View>(
        _ text: String,
        fontSize: CGFloat = 10,
        opacity: Double = 0.36,
        @ViewBuilder mark: () -> Mark
    ) -> some View {
        HStack(spacing: 7) {
            Text(text)
                .font(.custom("Pretendard-Light", size: fontSize))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(opacity))
                .frame(minWidth: 38, alignment: .trailing)

            mark()
                .frame(
                    width: CueExpandedLayout.statusColumnWidth,
                    height: CueExpandedLayout.statusColumnWidth
                )
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var controlCenterContent: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: max(42, notchHeight + 8))

            HStack(spacing: 8) {
                Text("Cue")
                    .font(.custom("Pretendard-Medium", size: 15))
                    .foregroundStyle(Color.white.opacity(0.94))

                Text("로컬")
                    .font(.custom("Pretendard-Medium", size: 9))
                    .foregroundStyle(Color.white.opacity(0.44))
                    .padding(.horizontal, 7)
                    .frame(height: 18)
                    .background {
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.055))
                    }
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5)
                    }

                Spacer(minLength: 0)

                Button("완료") {
                    model.dismissControlCenter()
                }
                .font(.custom("Pretendard-Medium", size: 11))
                .foregroundStyle(Color.white.opacity(0.7))
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.06))
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 42)

            Rectangle()
                .fill(Color.white.opacity(0.07))
                .frame(height: 0.5)
                .padding(.horizontal, 18)

            HStack(spacing: 7) {
                Text("소스")
                    .font(.custom("Pretendard-Medium", size: 11))
                    .foregroundStyle(Color.white.opacity(0.72))

                Text("\(controlSourceCount)")
                    .font(.custom("Pretendard-Light", size: 10))
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.32))

                Spacer(minLength: 0)

                Button {
                    model.addNotificationSource()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 9, weight: .medium))

                        Text("앱 추가")
                            .font(.custom("Pretendard-Medium", size: 10))
                    }
                    .foregroundStyle(Color.white.opacity(0.7))
                    .padding(.horizontal, 9)
                    .frame(height: 25)
                    .background {
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.055))
                    }
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .frame(height: 38)

            Group {
                if controlSourceCount > 5 {
                    ScrollView(.vertical) {
                        controlSourceRows
                    }
                    .scrollIndicators(.hidden)
                } else {
                    VStack(spacing: 0) {
                        controlSourceRows
                    }
                }
            }
            .frame(height: controlSourceListHeight)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.025))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.05), lineWidth: 0.5)
            }
            .padding(.horizontal, 16)

            HStack(spacing: 0) {
                Text("데이터는 이 Mac에서만 처리됩니다")
                    .font(.custom("Pretendard-Light", size: 10))
                    .foregroundStyle(Color.white.opacity(0.3))

                Spacer(minLength: 0)

                Button("Cue 종료") {
                    model.quit()
                }
                .font(.custom("Pretendard-Regular", size: 10))
                .foregroundStyle(Color.white.opacity(0.42))
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .frame(height: 38)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var controlSourceRows: some View {
        if controlSourceCount == 0 {
            controlSourceEmptyState
        } else {
            LazyVStack(spacing: 0) {
                ForEach(
                    Array(model.orderedConfiguredSourceIDs.enumerated()),
                    id: \.element
                ) { index, sourceID in
                    if index > 0 {
                        controlSourceDivider
                    }

                    reorderableControlSourceRow(sourceID)
                }
            }
            .animation(
                reduceMotion
                    ? .linear(duration: 0.01)
                    : .snappy(duration: 0.22, extraBounce: 0),
                value: model.platformOrder
            )
        }
    }

    @ViewBuilder
    private func controlSourceRow(_ sourceID: String) -> some View {
        if sourceID == CueModel.codexPlatformID {
            builtInSourceControlRow(
                platformID: CueModel.codexPlatformID,
                kind: .chatgpt,
                title: "Codex",
                isEnabled: model.isCodexSourceEnabled,
                openAction: model.openCodex
            )
        } else if sourceID == CueModel.mattermostPlatformID {
            builtInSourceControlRow(
                platformID: CueModel.mattermostPlatformID,
                kind: .mattermost,
                title: "Mattermost",
                isEnabled: model.isMattermostSourceEnabled,
                openAction: model.openMattermost
            )
        } else if let source = model.notificationSources.first(
            where: { $0.id == sourceID }
        ) {
            notificationSourceControlRow(source)
        }
    }

    private func reorderableControlSourceRow(
        _ sourceID: String
    ) -> some View {
        controlSourceRow(sourceID)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        Color.white.opacity(
                            activeDropPlatformID == sourceID
                                ? 0.026
                                : 0
                        )
                    )
                    .padding(.horizontal, 3)
            }
            .overlay(
                alignment: activeDropEdge == .before
                    ? .top
                    : .bottom
            ) {
                Rectangle()
                    .fill(Color.white.opacity(0.18))
                    .frame(height: 0.5)
                    .padding(.horizontal, 11)
                    .opacity(
                        activeDropPlatformID == sourceID
                            ? 1
                            : 0
                    )
            }
            .contentShape(Rectangle())
            .onDrag {
                pendingSourceRemoval = nil
                platformDrag.draggedID = sourceID
                activeDropPlatformID = nil
                activeDropEdge = nil
                return NSItemProvider(object: sourceID as NSString)
            }
            .onDrop(
                of: [UTType.plainText],
                delegate: PlatformReorderDropDelegate(
                    targetID: sourceID,
                    model: model,
                    coordinator: platformDrag,
                    activeTargetID: $activeDropPlatformID,
                    activeEdge: $activeDropEdge,
                    scope: .configuredSources
                )
            )
    }

    private var controlSourceEmptyState: some View {
        VStack(spacing: 4) {
            Text("연결된 소스가 없습니다")
                .font(.custom("Pretendard-Regular", size: 11))
                .foregroundStyle(Color.white.opacity(0.58))

            Text("앱 추가로 시작하세요")
                .font(.custom("Pretendard-Light", size: 9))
                .foregroundStyle(Color.white.opacity(0.28))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 78)
        .accessibilityElement(children: .combine)
    }

    private var controlSourceDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.055))
            .frame(height: 0.5)
            .padding(.leading, 48)
    }

    private func builtInSourceControlRow(
        platformID: String,
        kind: BuiltInSourceKind,
        title: String,
        isEnabled: Bool,
        openAction: @escaping () -> Void
    ) -> some View {
        let removalRequest = SourceRemovalRequest(
            id: platformID,
            title: title,
            kind: .builtIn
        )
        let isConfirmingRemoval = pendingSourceRemoval?.id == platformID

        return HStack(spacing: 9) {
            if isConfirmingRemoval {
                HStack(spacing: 9) {
                    NotificationSourceIcon(
                        applicationPath: installedApplicationPath(for: kind),
                        isEnabled: isEnabled
                    )

                    Text("\(title) 제거할까요?")
                        .font(.custom("Pretendard-Regular", size: 10))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            } else {
                Button(action: openAction) {
                    HStack(spacing: 9) {
                        NotificationSourceIcon(
                            applicationPath: installedApplicationPath(for: kind),
                            isEnabled: isEnabled
                        )

                        Text(title)
                            .font(.custom("Pretendard-Regular", size: 11))
                            .foregroundStyle(
                                Color.white.opacity(isEnabled ? 0.76 : 0.38)
                            )
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 8)

            if isConfirmingRemoval {
                sourceRemovalConfirmationControls(removalRequest)
            } else {
                sourceToggleControl(isEnabled: isEnabled) {
                    model.toggleBuiltInSource(platformID)
                }
                .accessibilityLabel(
                    "\(title) \(isEnabled ? "끔" : "켬")"
                )

                sourceRemovalButton(removalRequest)
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 42)
        .animation(
            reduceMotion
                ? .linear(duration: 0.01)
                : .easeOut(duration: 0.12),
            value: isConfirmingRemoval
        )
    }

    private func sourceToggleControl(
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack(
                alignment: isEnabled ? .trailing : .leading
            ) {
                Capsule(style: .continuous)
                    .fill(
                        isEnabled
                            ? Color(red: 0.32, green: 0.57, blue: 0.80)
                                .opacity(0.75)
                            : Color.white.opacity(0.10)
                    )

                Circle()
                    .fill(Color.white.opacity(isEnabled ? 0.92 : 0.48))
                    .frame(width: 12, height: 12)
                    .padding(2)
            }
            .frame(width: 28, height: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func notificationSourceControlRow(
        _ source: NotificationSourceConfiguration
    ) -> some View {
        let removalRequest = SourceRemovalRequest(
            id: source.id,
            title: source.displayName,
            kind: .notification
        )
        let isConfirmingRemoval = pendingSourceRemoval?.id == source.id

        return HStack(spacing: 9) {
            NotificationSourceIcon(
                applicationPath: source.applicationPath,
                isEnabled: source.isEnabled
            )

            Text(
                isConfirmingRemoval
                    ? "\(source.displayName) 제거할까요?"
                    : source.displayName
            )
                .font(
                    .custom(
                        "Pretendard-Regular",
                        size: isConfirmingRemoval ? 10 : 11
                    )
                )
                .foregroundStyle(
                    Color.white.opacity(
                        isConfirmingRemoval
                            ? 0.72
                            : (source.isEnabled ? 0.76 : 0.38)
                    )
                )
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            if isConfirmingRemoval {
                sourceRemovalConfirmationControls(removalRequest)
            } else {
                sourceToggleControl(isEnabled: source.isEnabled) {
                    model.toggleNotificationSource(source.id)
                }
                .accessibilityLabel(
                    "\(source.displayName) 알림 \(source.isEnabled ? "끔" : "켬")"
                )

                sourceRemovalButton(removalRequest)
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 42)
        .animation(
            reduceMotion
                ? .linear(duration: 0.01)
                : .easeOut(duration: 0.12),
            value: isConfirmingRemoval
        )
    }

    private func sourceRemovalButton(
        _ request: SourceRemovalRequest
    ) -> some View {
        Button {
            pendingSourceRemoval = request
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.28))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(request.title) 제거")
        .help("\(request.title) 제거")
    }

    private func sourceRemovalConfirmationControls(
        _ request: SourceRemovalRequest
    ) -> some View {
        HStack(spacing: 5) {
            Button("취소") {
                pendingSourceRemoval = nil
            }
            .font(.custom("Pretendard-Regular", size: 9))
            .foregroundStyle(Color.white.opacity(0.5))
            .buttonStyle(.plain)
            .padding(.horizontal, 7)
            .frame(height: 23)
            .background {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.045))
            }
            .keyboardShortcut(.cancelAction)

            Button("제거") {
                confirmSourceRemoval(request)
            }
            .font(.custom("Pretendard-Medium", size: 9))
            .foregroundStyle(
                Color(red: 1.0, green: 0.38, blue: 0.40).opacity(0.82)
            )
            .buttonStyle(.plain)
            .padding(.horizontal, 7)
            .frame(height: 23)
            .background {
                Capsule(style: .continuous)
                    .fill(
                        Color(red: 1.0, green: 0.23, blue: 0.25)
                            .opacity(0.07)
                    )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .contain)
    }

    private func confirmSourceRemoval(
        _ request: SourceRemovalRequest
    ) {
        pendingSourceRemoval = nil

        switch request.kind {
        case .builtIn:
            model.removeBuiltInSource(request.id)
        case .notification:
            model.removeNotificationSource(request.id)
        }
    }

    private var controlSourceCount: Int {
        model.configuredSourceCount
    }

    private var controlSourceListHeight: CGFloat {
        controlSourceCount == 0
            ? 78
            : CGFloat(min(controlSourceCount, 5)) * 42
    }

    private func mattermostPreviewLine(
        _ preview: CueModel.MattermostPreview
    ) -> String {
        guard let sender = preview.sender else {
            return preview.body
        }
        return "\(sender) · \(preview.body)"
    }

    private func notificationPreviewLine(
        _ preview: CueModel.NotificationPreview
    ) -> String {
        if preview.title == preview.sourceName {
            return preview.body
        }
        return "\(preview.title) · \(preview.body)"
    }

    private func notificationApplicationPath(for sourceID: String) -> String? {
        model.notificationSources.first { $0.id == sourceID }?.applicationPath
    }

    private var sectionDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.05))
            .frame(height: CueExpandedLayout.dividerLineHeight)
            .padding(.leading, 20)
            .padding(.trailing, 20)
            .frame(height: CueExpandedLayout.sectionDividerHeight)
            .accessibilityHidden(true)
    }

}

private struct SourceRemovalRequest: Equatable {
    enum Kind: Equatable {
        case builtIn
        case notification
    }

    let id: String
    let title: String
    let kind: Kind
}

private struct ActivityScrollMetrics: Equatable {
    var offset: CGFloat = 0
    var contentHeight: CGFloat = 0
    var viewportHeight: CGFloat = 0
}

private struct ActivityScrollIndicator: View {
    let metrics: ActivityScrollMetrics
    let isHovered: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isActive = false
    @State private var fadeTask: Task<Void, Never>?

    var body: some View {
        let trackHeight = max(0, metrics.viewportHeight - 16)
        let contentHeight = max(metrics.contentHeight, metrics.viewportHeight)
        let thumbHeight = max(
            24,
            trackHeight * metrics.viewportHeight / max(contentHeight, 1)
        )
        let maximumOffset = max(
            contentHeight - metrics.viewportHeight,
            1
        )
        let progress = min(max(-metrics.offset / maximumOffset, 0), 1)
        let travel = max(0, trackHeight - thumbHeight)
        let isScrollable = metrics.contentHeight > metrics.viewportHeight + 1
        let isVisible = isScrollable && (isHovered || isActive)

        Capsule(style: .continuous)
            .fill(Color.white.opacity(isActive ? 0.34 : 0.22))
            .frame(width: 2.5, height: thumbHeight)
            .offset(y: travel * progress)
            .frame(width: 8, height: trackHeight, alignment: .top)
            .opacity(isVisible ? 1 : 0)
            .animation(
                reduceMotion
                    ? .linear(duration: 0.01)
                    : .easeOut(duration: 0.16),
                value: isActive
            )
            .animation(
                reduceMotion
                    ? .linear(duration: 0.01)
                    : .easeOut(duration: 0.16),
                value: isHovered
            )
            .onChange(of: metrics.offset) { _, _ in
                revealTemporarily()
            }
            .onDisappear {
                fadeTask?.cancel()
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func revealTemporarily() {
        fadeTask?.cancel()
        isActive = true

        fadeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            isActive = false
        }
    }
}

private struct NativeScrollOffsetObserver: NSViewRepresentable {
    @Binding var offset: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(offset: $offset)
    }

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(
        _ nsView: ProbeView,
        context: Context
    ) {
        context.coordinator.offset = $offset
        context.coordinator.scheduleAttachment(from: nsView)
    }

    @MainActor
    final class Coordinator: NSObject {
        var offset: Binding<CGFloat>
        private weak var scrollView: NSScrollView?

        init(offset: Binding<CGFloat>) {
            self.offset = offset
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func scheduleAttachment(from probe: NSView) {
            DispatchQueue.main.async { [weak self, weak probe] in
                guard
                    let self,
                    let probe,
                    let contentView = probe.window?.contentView,
                    let scrollView = self.closestScrollView(
                        to: probe,
                        inside: contentView
                    )
                else {
                    return
                }

                self.attach(to: scrollView)
            }
        }

        private func attach(to scrollView: NSScrollView) {
            guard self.scrollView !== scrollView else {
                publishOffset()
                return
            }

            NotificationCenter.default.removeObserver(
                self,
                name: NSView.boundsDidChangeNotification,
                object: self.scrollView?.contentView
            )

            self.scrollView = scrollView
            scrollView.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(scrollBoundsDidChange(_:)),
                name: NSView.boundsDidChangeNotification,
                object: scrollView.contentView
            )
            publishOffset()
        }

        @objc
        private func scrollBoundsDidChange(_ notification: Notification) {
            publishOffset()
        }

        private func publishOffset() {
            guard let scrollView else { return }
            let nextOffset = -scrollView.contentView.bounds.origin.y
            if abs(offset.wrappedValue - nextOffset) > 0.5 {
                offset.wrappedValue = nextOffset
            }
        }

        private func closestScrollView(
            to probe: NSView,
            inside root: NSView
        ) -> NSScrollView? {
            let probeCenter = probe.convert(
                CGPoint(x: probe.bounds.midX, y: probe.bounds.midY),
                to: nil
            )
            let candidates = scrollViews(inside: root)

            return candidates.first { scrollView in
                scrollView.convert(scrollView.bounds, to: nil)
                    .contains(probeCenter)
            } ?? candidates.first
        }

        private func scrollViews(inside view: NSView) -> [NSScrollView] {
            var result: [NSScrollView] = []
            if let scrollView = view as? NSScrollView {
                result.append(scrollView)
            }

            for subview in view.subviews {
                result.append(contentsOf: scrollViews(inside: subview))
            }
            return result
        }
    }

    final class ProbeView: NSView {
        weak var coordinator: Coordinator?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            coordinator?.scheduleAttachment(from: self)
        }
    }
}

private struct SessionStateMark: View {
    let state: CueModel.SessionState

    var body: some View {
        switch state {
        case .running:
            RunningActivityDot(diameter: 5)
        case .waiting:
            AttentionStatusDot()
        }
    }
}

private struct PlatformStateMark: View {
    let state: CueSourceState

    var body: some View {
        switch state {
        case .working:
            RunningActivityDot(diameter: 5)
        case .attention, .permission:
            AttentionStatusDot()
        case .idle:
            Circle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 4, height: 4)
                .accessibilityHidden(true)
        }
    }
}

private struct NotificationAppGlyph: View {
    let applicationPath: String?
    var iconSize: CGFloat = 20

    var body: some View {
        Group {
            if let icon = NotificationAppIconStore.icon(
                at: applicationPath
            ) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
            } else {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                    .overlay {
                        Image(systemName: "app")
                            .font(.system(size: 10, weight: .light))
                            .foregroundStyle(Color.white.opacity(0.66))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(0.08),
                                lineWidth: 0.5
                            )
                    }
            }
        }
        .frame(width: iconSize, height: iconSize)
        .saturation(0.82)
        .opacity(0.92)
        .frame(width: iconSize + 2, height: iconSize + 2)
        .accessibilityHidden(true)
    }
}

private struct AttentionStatusDot: View {
    var body: some View {
        Circle()
            .fill(Color(red: 0.96, green: 0.23, blue: 0.25))
            .frame(width: 5, height: 5)
            .shadow(
                color: Color(red: 0.96, green: 0.23, blue: 0.25)
                    .opacity(0.28),
                radius: 2
            )
            .accessibilityHidden(true)
    }
}

private struct RunningActivityDot: View {
    let diameter: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    private let color = Color(red: 0.40, green: 0.68, blue: 0.95)

    var body: some View {
        ZStack {
            if !reduceMotion {
                Circle()
                    .stroke(color.opacity(0.42), lineWidth: 0.75)
                    .frame(width: diameter, height: diameter)
                    .scaleEffect(isPulsing ? 1.9 : 1)
                    .opacity(isPulsing ? 0 : 0.5)
            }

            Circle()
                .fill(color.opacity(0.92))
                .frame(width: diameter, height: diameter)
                .shadow(color: color.opacity(0.24), radius: 2.5)
        }
        .frame(width: diameter, height: diameter)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(
                .easeOut(duration: 1.6)
                    .repeatForever(autoreverses: false)
            ) {
                isPulsing = true
            }
        }
        .onChange(of: reduceMotion) { _, newValue in
            if newValue {
                isPulsing = false
            }
        }
        .accessibilityHidden(true)
    }
}

private struct AmbientStatusMark: View {
    let state: CueAmbientState

    var body: some View {
        switch state {
        case .idle:
            Color.clear
                .frame(width: 4, height: 4)
        case .working:
            Capsule(style: .continuous)
                .fill(Color(red: 0.40, green: 0.68, blue: 0.95).opacity(0.82))
                .frame(width: 28, height: 2)
                .shadow(
                    color: Color(red: 0.40, green: 0.68, blue: 0.95)
                        .opacity(0.32),
                    radius: 3
                )
        case .attention:
            Capsule(style: .continuous)
                .fill(Color(red: 0.96, green: 0.23, blue: 0.25))
                .frame(width: 28, height: 2)
                .shadow(
                    color: Color(red: 0.96, green: 0.23, blue: 0.25)
                        .opacity(0.32),
                    radius: 3
                )
        }
    }
}

@MainActor
private final class PlatformDragCoordinator: ObservableObject {
    var draggedID: String?
}

private enum PlatformInsertionEdge {
    case before
    case after
}

private enum PlatformReorderScope {
    case visiblePlatforms
    case configuredSources
}

@MainActor
private struct PlatformReorderDropDelegate: DropDelegate {
    let targetID: String
    let model: CueModel
    let coordinator: PlatformDragCoordinator
    @Binding var activeTargetID: String?
    @Binding var activeEdge: PlatformInsertionEdge?
    let scope: PlatformReorderScope

    func validateDrop(info: DropInfo) -> Bool {
        guard let draggedID = coordinator.draggedID else { return false }
        return draggedID != targetID
    }

    func dropEntered(info: DropInfo) {
        guard
            let draggedID = coordinator.draggedID,
            draggedID != targetID
        else {
            return
        }

        activeTargetID = targetID
        let order: [String]
        switch scope {
        case .visiblePlatforms:
            order = model.orderedVisiblePlatformIDs
        case .configuredSources:
            order = model.orderedConfiguredSourceIDs
        }
        guard
            let draggedIndex = order.firstIndex(of: draggedID),
            let targetIndex = order.firstIndex(of: targetID)
        else {
            return
        }

        let placeAfterTarget = draggedIndex < targetIndex
        activeEdge = placeAfterTarget ? .after : .before
        model.movePlatform(
            draggedID,
            relativeTo: targetID,
            placeAfterTarget: placeAfterTarget
        )
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if coordinator.draggedID != targetID {
            activeTargetID = targetID
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if activeTargetID == targetID {
            activeTargetID = nil
            activeEdge = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        coordinator.draggedID = nil
        activeTargetID = nil
        activeEdge = nil
        return true
    }
}

private struct NotificationSourceIcon: View {
    let applicationPath: String?
    let isEnabled: Bool

    private let iconSize: CGFloat = 20

    var body: some View {
        Group {
            if let icon = NotificationAppIconStore.icon(
                at: applicationPath
            ) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
            } else {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                    .overlay {
                        Image(systemName: "app")
                            .font(.system(size: 10, weight: .light))
                            .foregroundStyle(Color.white.opacity(0.62))
                    }
            }
        }
        .frame(width: iconSize, height: iconSize)
        .saturation(isEnabled ? 0.82 : 0)
        .opacity(isEnabled ? 0.9 : 0.38)
        .overlay {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Color.white.opacity(0.065), lineWidth: 0.5)
        }
        .accessibilityHidden(true)
    }
}

@MainActor
private enum NotificationAppIconStore {
    private static var cache: [String: NSImage] = [:]

    static func icon(at applicationPath: String?) -> NSImage? {
        guard let applicationPath,
              FileManager.default.fileExists(atPath: applicationPath) else {
            return nil
        }

        if let cached = cache[applicationPath] {
            return cached
        }

        let workspaceIcon = NSWorkspace.shared.icon(forFile: applicationPath)
        let icon = (workspaceIcon.copy() as? NSImage) ?? workspaceIcon
        icon.size = NSSize(width: 64, height: 64)
        cache[applicationPath] = icon
        return icon
    }
}
