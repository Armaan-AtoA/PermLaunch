import Foundation

public enum MacroAction: Codable, Equatable, Sendable {
    case launchApp(appPath: String, appName: String)
    case openURL(urlString: String)
    case typeText(text: String)
    case runShortcut(name: String)
    case runAppleScript(script: String)
    case simulateKeystroke(keyCode: UInt16, modifiers: UInt64, displayString: String)

    public var kindTitle: String {
        switch self {
        case .launchApp: return "Open App"
        case .openURL: return "Open Website"
        case .typeText: return "Type Text"
        case .runShortcut: return "Run Shortcut"
        case .runAppleScript: return "Run AppleScript"
        case .simulateKeystroke: return "Simulate Keystroke"
        }
    }

    public var summary: String {
        switch self {
        case .launchApp(_, let appName):
            return "Open \(appName)"
        case .openURL(let urlString):
            return "Open \(urlString)"
        case .typeText(let text):
            let preview = text.replacingOccurrences(of: "\n", with: " ")
            let clipped = preview.count > 36 ? String(preview.prefix(36)) + "…" : preview
            return "Type \"\(clipped)\""
        case .runShortcut(let name):
            return "Shortcut: \(name)"
        case .runAppleScript(let script):
            let firstLine = script.split(separator: "\n").first.map(String.init) ?? "AppleScript"
            return firstLine.count > 36 ? String(firstLine.prefix(36)) + "…" : firstLine
        case .simulateKeystroke(_, _, let displayString):
            return "Keystroke: \(displayString)"
        }
    }

    public var systemImageName: String {
        switch self {
        case .launchApp: return "app.badge"
        case .openURL: return "safari"
        case .typeText: return "text.cursor"
        case .runShortcut: return "bolt.circle"
        case .runAppleScript: return "applescript"
        case .simulateKeystroke: return "keyboard"
        }
    }
}

public struct CubeMacro: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var moves: [String]
    public var action: MacroAction
    public var isEnabled: Bool
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        moves: [String],
        action: MacroAction,
        isEnabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.moves = moves
        self.action = action
        self.isEnabled = isEnabled
        self.createdAt = createdAt
    }

    public var algorithmDisplay: String {
        moves.joined(separator: " ")
    }
}
