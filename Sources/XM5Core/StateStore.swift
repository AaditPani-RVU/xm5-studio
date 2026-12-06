import Foundation

/// JSON persistence in ~/Library/Application Support/XM5 Studio. Local only; nothing leaves the Mac.
public final class StateStore: @unchecked Sendable {
    public let directory: URL
    public var fileURL: URL { directory.appendingPathComponent("state.json") }

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.directory = base.appendingPathComponent("XM5 Studio", isDirectory: true)
        }
    }

    public func load() -> PersistedState? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        guard var state = try? decoder.decode(PersistedState.self, from: data) else {
            // Keep the unreadable file for inspection rather than silently overwriting it.
            try? FileManager.default.moveItem(at: fileURL, to: directory.appendingPathComponent("state.corrupt-\(Int(Date().timeIntervalSince1970)).json"))
            return nil
        }
        // Factory presets always come from code; drop any stale copies.
        state.customPresets.removeAll { BuiltInPresets.isFactory($0.id) }
        return state
    }

    public func save(_ state: PersistedState) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: fileURL, options: .atomic)
    }
}

/// Pure preset-library operations, kept free of UI so they are unit-testable.
public struct PresetLibrary: Sendable {
    public private(set) var presets: [EQPreset]

    public init(customPresets: [EQPreset]) {
        var list = BuiltInPresets.all
        for p in customPresets {
            if let i = list.firstIndex(where: { $0.id == p.id }) { list[i] = p } else { list.append(p) }
        }
        presets = list
    }

    public var customPresets: [EQPreset] { presets.filter { !$0.isBuiltIn } }

    public func preset(_ id: UUID) -> EQPreset? { presets.first { $0.id == id } }

    public func canDelete(_ id: UUID) -> Bool {
        guard let p = preset(id) else { return false }
        return !p.isBuiltIn && id != BuiltInPresets.customID
    }

    public func canRename(_ id: UUID) -> Bool { canDelete(id) }

    public func uniqueName(_ base: String) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = trimmed.isEmpty ? "Untitled" : trimmed
        guard presets.contains(where: { $0.name == root }) else { return root }
        var n = 2
        while presets.contains(where: { $0.name == "\(root) \(n)" }) { n += 1 }
        return "\(root) \(n)"
    }

    @discardableResult
    public mutating func add(_ preset: EQPreset) -> EQPreset {
        var p = preset
        p.isBuiltIn = false
        p.name = uniqueName(p.name)
        presets.append(p)
        return p
    }

    @discardableResult
    public mutating func duplicate(_ id: UUID) -> EQPreset? {
        guard let src = preset(id) else { return nil }
        return add(src.copy(named: "\(src.name) Copy"))
    }

    @discardableResult
    public mutating func rename(_ id: UUID, to name: String) -> Bool {
        guard canRename(id), let i = presets.firstIndex(where: { $0.id == id }) else { return false }
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        presets[i].name = presets.contains(where: { $0.name == t && $0.id != id }) ? uniqueName(t) : t
        return true
    }

    @discardableResult
    public mutating func delete(_ id: UUID) -> Bool {
        guard canDelete(id) else { return false }
        presets.removeAll { $0.id == id }
        return true
    }

    /// Writes edits back. Factory presets are immutable and are rejected.
    @discardableResult
    public mutating func update(_ preset: EQPreset) -> Bool {
        guard let i = presets.firstIndex(where: { $0.id == preset.id }), !presets[i].isBuiltIn else { return false }
        presets[i] = preset
        return true
    }
}
