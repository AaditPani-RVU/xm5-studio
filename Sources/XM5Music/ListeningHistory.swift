import Foundation

/// One listening session recorded by XM5 Studio (only when the user has opted in).
public struct ListenRecord: Codable, Hashable, Sendable {
    public var startedAt: Date
    public var seconds: Double
    public var persistentID: String
    public var title: String
    public var artist: String
    public var album: String
    public var genre: String
}

/// Opt-in, local-only listening log. Lives in ~/Library/Application Support/XM5 Studio and is
/// never transmitted. `clear()` deletes it.
public final class ListeningHistoryStore: @unchecked Sendable {
    public let fileURL: URL
    public private(set) var records: [ListenRecord] = []
    public static let minimumSeconds = 30.0

    public init(directory: URL? = nil) {
        let dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("XM5 Studio", isDirectory: true)
        fileURL = dir.appendingPathComponent("listening-history.json")
        if let data = try? Data(contentsOf: fileURL),
           let r = try? JSONDecoder.history.decode([ListenRecord].self, from: data) {
            records = r
        }
    }

    public func append(_ r: ListenRecord) {
        guard r.seconds >= Self.minimumSeconds else { return }
        records.append(r)
        save()
    }

    public func clear() {
        records.removeAll()
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func save() {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder.history.encode(records).write(to: fileURL, options: .atomic)
    }
}

/// Tracks how long the current track has actually been playing (wall-clock, pauses excluded).
public struct ListeningAccumulator: Sendable {
    public private(set) var track: TrackInfo?
    public private(set) var seconds: Double = 0
    private var startedAt: Date?
    private var lastTick: Date?
    private var playing = false

    public init() {}

    /// Feed every state observation. Returns a finished record when the track changes or stops.
    public mutating func observe(track newTrack: TrackInfo?, playing nowPlaying: Bool, at now: Date) -> ListenRecord? {
        if playing, let last = lastTick { seconds += max(0, min(now.timeIntervalSince(last), 30)) }
        lastTick = now
        var finished: ListenRecord?
        if newTrack?.persistentID != track?.persistentID {
            finished = flush()
            track = newTrack
            seconds = 0
            startedAt = newTrack == nil ? nil : now
        }
        playing = nowPlaying && newTrack != nil
        return finished
    }

    public mutating func flush() -> ListenRecord? {
        guard let t = track, let s = startedAt, seconds > 0 else { return nil }
        let r = ListenRecord(startedAt: s, seconds: seconds, persistentID: t.persistentID, title: t.title,
                             artist: t.artist, album: t.album, genre: t.genre)
        seconds = 0
        return r
    }
}

public enum HistoryAnalytics {
    public static func totalSeconds(_ r: [ListenRecord]) -> Double { r.reduce(0) { $0 + $1.seconds } }

    /// Listening time per calendar day for the last `days` days (oldest first).
    public static func dailySeconds(_ r: [ListenRecord], days: Int = 14, now: Date = Date(), calendar: Calendar = .current) -> [(Date, Double)] {
        let today = calendar.startOfDay(for: now)
        var buckets: [Date: Double] = [:]
        for x in r { buckets[calendar.startOfDay(for: x.startedAt), default: 0] += x.seconds }
        return (0..<days).reversed().map { i in
            let d = calendar.date(byAdding: .day, value: -i, to: today)!
            return (d, buckets[d] ?? 0)
        }
    }

    public static func top(_ r: [ListenRecord], limit: Int = 10, key: (ListenRecord) -> String) -> [(String, Double)] {
        var m: [String: Double] = [:]
        for x in r { m[key(x), default: 0] += x.seconds }
        return Array(m.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit)).map { ($0.key, $0.value) }
    }

    public static func genreShare(_ r: [ListenRecord]) -> [(GenreCategory, Double)] {
        var m: [GenreCategory: Double] = [:]
        for x in r { m[GenreCategory.classify(genre: x.genre, artist: x.artist), default: 0] += x.seconds }
        return m.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }
}

extension JSONEncoder {
    static var history: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }
}
extension JSONDecoder {
    static var history: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}

/// Music-integration preferences (kept separate from the EQ state file).
public struct MusicSettings: Codable, Equatable, Sendable {
    public var integrationEnabled = false
    public var autoEQEnabled = false
    public var genreMapping: [String: UUID] = [:]      // GenreCategory.rawValue → preset ID
    public var trackOverrides: [String: UUID] = [:]    // persistent ID → preset ID
    /// Which generation of default genre mappings this file has been migrated to (nil = pre-expansion).
    public var mappingVersion: Int?
    public var historyEnabled = false
    public var miniPlayerFloats = true
    public init() {}

    public static let currentMappingVersion = 3

    /// Brings `genreMapping` up to date with the current categories and default presets.
    /// - Empty mapping (fresh install): every category gets its default preset.
    /// - Existing mapping: categories added since then get their default; a category that still points at
    ///   its *old* default preset is upgraded to the new one; anything the user changed is left untouched,
    ///   including an original category they deliberately cleared.
    public mutating func migrateMapping(presetIDByName: [String: UUID]) {
        func def(_ c: GenreCategory) -> UUID? { c.defaultPresetName.flatMap { presetIDByName[$0] } }
        if genreMapping.isEmpty && mappingVersion == nil {
            for c in GenreCategory.allCases { if let id = def(c) { genreMapping[c.rawValue] = id } }
        } else if (mappingVersion ?? 1) < Self.currentMappingVersion {
            let original: Set<GenreCategory> = [.electronic, .hipHop, .rnb, .rock, .classical, .jazz, .acoustic, .pop, .other]
            for c in GenreCategory.allCases {
                if let cur = genreMapping[c.rawValue] {
                    if let legacy = GenreCategory.legacyDefaultPresetNames[c].flatMap({ presetIDByName[$0] }), cur == legacy, let new = def(c) {
                        genreMapping[c.rawValue] = new
                    }
                } else if !original.contains(c), let id = def(c) {
                    genreMapping[c.rawValue] = id
                }
            }
        }
        mappingVersion = Self.currentMappingVersion
    }

    public var policy: AutoEQPolicy {
        AutoEQPolicy(mapping: Dictionary(uniqueKeysWithValues: genreMapping.compactMap { k, v in GenreCategory(rawValue: k).map { ($0, v) } }),
                     trackOverrides: trackOverrides)
    }

    public static func load(from url: URL) -> MusicSettings? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(MusicSettings.self, from: d)
    }

    public func save(to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(self).write(to: url, options: .atomic)
    }
}
