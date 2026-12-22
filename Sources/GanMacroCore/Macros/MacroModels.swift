import Foundation

public enum MacroAction: Codable, Equatable, Sendable {
    case launchApp(appPath: String, appName: String)
    case openURL(urlString: String)
    case typeText(text: String)
    case runShortcut(name: String)
    case runAppleScript(script: String)
    case simulateKeystroke(
        keyCode: UInt16,
        modifiers: UInt64,
        displayString: String,
        holdDurationMs: Int = 20,
        repeatCount: Int = 1,
        delayBetweenMs: Int = 50
    )
    case toggleDetection

    public var kindTitle: String {
        switch self {
        case .launchApp: return "Open App"
        case .openURL: return "Open Website"
        case .typeText: return "Type Text"
        case .runShortcut: return "Run Shortcut"
        case .runAppleScript: return "Run AppleScript"
        case .simulateKeystroke: return "Simulate Keystroke"
        case .toggleDetection: return "Pause / Unpause"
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
        case .simulateKeystroke(_, _, let displayString, let holdMs, let repeats, _):
            var extra: [String] = []
            if repeats > 1 { extra.append("\(repeats)×") }
            if holdMs != 20 { extra.append("\(holdMs)ms") }
            let suffix = extra.isEmpty ? "" : " (\(extra.joined(separator: ", ")))"
            return "Keystroke: \(displayString)\(suffix)"
        case .toggleDetection:
            return "Pause / Unpause Detection"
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
        case .toggleDetection: return "pause.circle"
        }
    }
}

public struct CubeMacro: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var moves: [String]
    public var actions: [MacroAction]
    public var isEnabled: Bool
    public let createdAt: Date

    /// Convenience accessor for the first action.
    public var action: MacroAction {
        actions.first ?? .runAppleScript(script: "")
    }

    public init(
        id: UUID = UUID(),
        name: String,
        moves: [String],
        actions: [MacroAction],
        isEnabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.moves = moves
        self.actions = actions
        self.isEnabled = isEnabled
        self.createdAt = createdAt
    }

    public init(
        id: UUID = UUID(),
        name: String,
        moves: [String],
        action: MacroAction,
        isEnabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.init(id: id, name: name, moves: moves, actions: [action], isEnabled: isEnabled, createdAt: createdAt)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, moves, actions, action, isEnabled, createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        moves = try container.decode([String].self, forKey: .moves)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()

        if let decodedActions = try container.decodeIfPresent([MacroAction].self, forKey: .actions) {
            actions = decodedActions
        } else if let legacyAction = try container.decodeIfPresent(MacroAction.self, forKey: .action) {
            actions = [legacyAction]
        } else {
            actions = []
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(moves, forKey: .moves)
        try container.encode(actions, forKey: .actions)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(createdAt, forKey: .createdAt)
    }

    public var algorithmDisplay: String {
        moves.joined(separator: " ")
    }

    public var actionsSummary: String {
        if actions.isEmpty { return "No actions" }
        if actions.count == 1 { return actions[0].summary }
        return "\(actions[0].summary) (+\(actions.count - 1) more)"
    }
}
