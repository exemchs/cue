import CoreGraphics

@MainActor
enum CueExpandedLayout {
    static let sectionHeaderHeight: CGFloat = 30
    static let sessionRowHeight: CGFloat = 50
    static let mattermostRowHeight: CGFloat = 50
    static let notificationRowHeight: CGFloat = 52
    static let permissionRowHeight: CGFloat = 65
    static let quietRowHeight: CGFloat = 38
    static let sectionDividerHeight: CGFloat = 12
    static let dividerLineHeight: CGFloat = 0.5
    static let bottomInset: CGFloat = 10
    static let statusColumnWidth: CGFloat = 12
    static let statusColumnTrailingInset: CGFloat = 20
    static let platformControlWidth: CGFloat = 24
    static let platformControlTrailingInset: CGFloat =
        statusColumnTrailingInset
        + statusColumnWidth / 2
        - platformControlWidth / 2
    static let platformExpandDuration = 0.20
    static let platformCollapseDuration = 0.16

    static func contentHeight(for model: CueModel) -> CGFloat {
        let platformIDs = model.orderedVisiblePlatformIDs
        guard !platformIDs.isEmpty else {
            return quietRowHeight + bottomInset
        }

        let sections = platformIDs.reduce(CGFloat.zero) { height, platformID in
            var result = height + sectionHeaderHeight
            guard model.isPlatformExpanded(platformID) else {
                return result
            }

            switch platformID {
            case CueModel.codexPlatformID:
                result += CGFloat(model.sessions.count) * sessionRowHeight
            case CueModel.mattermostPlatformID:
                result += model.mattermostNeedsFullDiskAccess
                    ? permissionRowHeight
                    : CGFloat(model.mattermostPreviews.count)
                        * mattermostRowHeight
            case CueModel.notificationAccessPlatformID:
                result += permissionRowHeight
            default:
                let rowCount = model.notificationPreviews.filter {
                    $0.sourceID == platformID
                }.count
                result += CGFloat(rowCount) * notificationRowHeight
            }
            return result
        }

        let dividers = CGFloat(max(0, platformIDs.count - 1))
            * sectionDividerHeight
        return sections + dividers + bottomInset
    }
}
