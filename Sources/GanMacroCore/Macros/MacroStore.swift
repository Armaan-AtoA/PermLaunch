import Foundation

@MainActor
public final class MacroStore: ObservableObject {
    @Published public private(set) var macros: [CubeMacro] = []

    private let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("PermLaunch", isDirectory: true)
            self.fileURL = dir.appendingPathComponent("macros.json")
        }
        load()
    }

    public func add(_ macro: CubeMacro) {
        macros.append(macro)
        save()
    }

    public func update(_ macro: CubeMacro) {
        guard let idx = macros.firstIndex(where: { $0.id == macro.id }) else { return }
        macros[idx] = macro
        save()
    }

    public func delete(id: UUID) {
        macros.removeAll { $0.id == id }
        save()
    }

    public func toggleEnabled(id: UUID) {
        guard let idx = macros.firstIndex(where: { $0.id == id }) else { return }
        macros[idx].isEnabled.toggle()
        save()
    }

    /// Exact sequence match against saved macros (optionally excluding an ID when editing).
    public func findExactMatch(for moves: [String], excludingID: UUID? = nil, enabledOnly: Bool = false) -> CubeMacro? {
        guard !moves.isEmpty else { return nil }
        return macros.first { macro in
            if let excludingID, macro.id == excludingID { return false }
            if enabledOnly && !macro.isEnabled { return false }
            return macro.moves == moves
        }
    }

    /// Returns true if any saved macro has `moves` as a strict prefix (i.e. a longer macro could still be completed).
    public func hasLongerPrefixMatch(for moves: [String], enabledOnly: Bool = false, toggleOnly: Bool = false) -> Bool {
        guard !moves.isEmpty else { return false }
        return macros.contains { macro in
            if enabledOnly && !macro.isEnabled { return false }
            if toggleOnly && !macro.actions.contains(.toggleDetection) { return false }
            return macro.moves.count > moves.count && Array(macro.moves.prefix(moves.count)) == moves
        }
    }

    /// Returns true if any enabled macro contains `.toggleDetection`.
    public func hasEnabledToggleMacro() -> Bool {
        macros.contains { $0.isEnabled && $0.actions.contains(.toggleDetection) }
    }

    public func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            macros = []
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            macros = try decoder.decode([CubeMacro].self, from: data)
        } catch {
            macros = []
        }
    }

    public func save() {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(macros)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Silently ignore write error or surface in future diagnostics
        }
    }
}
