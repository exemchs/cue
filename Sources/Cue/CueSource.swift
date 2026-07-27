import Foundation

enum BuiltInSourceKind {
    case chatgpt
    case mattermost

    var fallbackSystemName: String {
        switch self {
        case .chatgpt:
            return "sparkles"
        case .mattermost:
            return "bubble.left"
        }
    }
}

enum CueAmbientState: Equatable {
    case idle
    case working
    case attention
}

enum CueSourceState: Equatable {
    case idle
    case working
    case attention
    case permission
}

struct CueSourceSummary: Identifiable, Equatable {
    enum Kind: Equatable {
        case codex
        case mattermost
        case notification
    }

    let id: String
    let name: String
    let kind: Kind
    let state: CueSourceState
    let count: Int
}

struct NotificationSourceConfiguration: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let displayName: String
    let bundleIdentifier: String
    let applicationPath: String
    var isEnabled: Bool
}
