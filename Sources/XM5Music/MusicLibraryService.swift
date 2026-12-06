import Foundation

/// Reads the user's local Music library through Music.app's scripting dictionary.
///
/// Queries run in an `osascript` child process (background, cancellable, never blocks the UI).
/// Properties are fetched column-wise with "property of every track" — a handful of Apple Events
/// for the whole library rather than one per track. Results are kept in memory only.
public struct MusicLibraryService: Sendable {
    public init() {}

    static let unitSep = "\u{1F}"
    static let recordSep = "\u{1E}"

    /// Shared AppleScript helpers: converts dates to minutes since 1970 (local time) because
    /// AppleScript integers overflow above 2^29 and date→text is locale-dependent.
    private static let helpers = """
    on mins(dl)
        set epoch to current date
        set year of epoch to 1970
        set month of epoch to 1
        set day of epoch to 1
        set time of epoch to 0
        set out to {}
        repeat with d in dl
            set v to contents of d
            if class of v is date then
                set end of out to ((v - epoch) div 60)
            else
                set end of out to ""
            end if
        end repeat
        return out
    end mins
    on joinCols(cols)
        set AppleScript's text item delimiters to (character id 31)
        set parts to {}
        repeat with c in cols
            set end of parts to (contents of c) as text
        end repeat
        set AppleScript's text item delimiters to (character id 30)
        set r to parts as text
        set AppleScript's text item delimiters to ""
        return r
    end joinCols
    """ + "\n"   // a multi-line literal drops its last newline; without this the next script is glued onto `end joinCols`

    // MARK: Library index

    public func libraryIndex() async throws -> [LibraryTrack] {
        let script = Self.helpers + """
        tell application id "com.apple.Music"
            set lib to library playlist 1
            set c1 to persistent ID of every track of lib
            set c2 to name of every track of lib
            set c3 to artist of every track of lib
            set c4 to album artist of every track of lib
            set c5 to album of every track of lib
            set c6 to genre of every track of lib
            set c7 to year of every track of lib
            set c8 to duration of every track of lib
            set c9 to played count of every track of lib
            set c10 to played date of every track of lib
            set c11 to date added of every track of lib
            set c12 to favorited of every track of lib
        end tell
        return joinCols({c1, c2, c3, c4, c5, c6, c7, c8, c9, my mins(c10), my mins(c11), c12})
        """
        let cols = try await Self.columns(try await Self.runOSA(script), expected: 12)
        return Self.parseTracks(cols)
    }

    static func parseTracks(_ c: [[String]]) -> [LibraryTrack] {
        let n = c[0].count
        guard c.allSatisfy({ $0.count == n }) else { return [] }
        var out: [LibraryTrack] = []
        out.reserveCapacity(n)
        for i in 0..<n where !c[0][i].isEmpty {
            out.append(LibraryTrack(persistentID: c[0][i], title: c[1][i], artist: clean(c[2][i]), albumArtist: clean(c[3][i]),
                                    album: clean(c[4][i]), genre: clean(c[5][i]), year: Int(c[6][i]) ?? 0,
                                    duration: number(c[7][i]) ?? 0, playedCount: Int(c[8][i]) ?? 0,
                                    playedDate: date(c[9][i]), dateAdded: date(c[10][i]), favorited: c[11][i] == "true"))
        }
        return out
    }

    // MARK: Playlists

    public func playlists() async throws -> [PlaylistInfo] {
        let script = Self.helpers + """
        tell application id "com.apple.Music"
            set ps to every user playlist
            set c1 to persistent ID of every user playlist
            set c2 to name of every user playlist
            set kinds to special kind of every user playlist
            set c4 to smart of every user playlist
            set c6 to duration of every user playlist
            set c3 to {}
            repeat with k in kinds
                set end of c3 to ((contents of k) as text)
            end repeat
            set c5 to {}
            repeat with p in ps
                set end of c5 to (count of tracks of p)
            end repeat
        end tell
        return joinCols({c1, c2, c3, c4, c5, c6})
        """
        let c = try await Self.columns(try await Self.runOSA(script), expected: 6)
        let n = c[0].count
        guard c.allSatisfy({ $0.count == n }) else { return [] }
        return (0..<n).compactMap { i in
            guard !c[0][i].isEmpty, c[2][i] != "folder" else { return nil }
            return PlaylistInfo(persistentID: c[0][i], name: c[1][i], specialKind: c[2][i], isSmart: c[3][i] == "true",
                                trackCount: Int(c[4][i]) ?? 0, duration: Self.number(c[5][i]) ?? 0)
        }
    }

    public func tracks(inPlaylist playlistID: String) async throws -> [LibraryTrack] {
        guard playlistID.allSatisfy(\.isHexDigit), !playlistID.isEmpty else { return [] }
        let script = Self.helpers + """
        tell application id "com.apple.Music"
            set p to (some playlist whose persistent ID is "\(playlistID)")
            set c1 to persistent ID of every track of p
            set c2 to name of every track of p
            set c3 to artist of every track of p
            set c4 to album artist of every track of p
            set c5 to album of every track of p
            set c6 to genre of every track of p
            set c7 to year of every track of p
            set c8 to duration of every track of p
            set c9 to played count of every track of p
            set c10 to played date of every track of p
            set c11 to date added of every track of p
            set c12 to favorited of every track of p
        end tell
        return joinCols({c1, c2, c3, c4, c5, c6, c7, c8, c9, my mins(c10), my mins(c11), c12})
        """
        let raw = try await Self.runOSA(script)
        if raw.isEmpty { return [] }
        return Self.parseTracks(try await Self.columns(raw, expected: 12))
    }

    // MARK: Parsing helpers

    static func columns(_ raw: String, expected: Int) async throws -> [[String]] {
        let cols = raw.components(separatedBy: recordSep).map { $0.components(separatedBy: unitSep) }
        guard cols.count == expected else {
            // An empty library yields a single empty column per field.
            if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return Array(repeating: [], count: expected) }
            throw MusicBridgeError.script(code: -2, message: "Unexpected library response (\(cols.count) columns)")
        }
        return cols
    }

    static func clean(_ s: String) -> String { s == "missing value" ? "" : s }

    static func number(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "."))
    }

    static func date(_ s: String) -> Date? {
        guard let m = Double(s.replacingOccurrences(of: ",", with: ".")) else { return nil }
        // Minutes since 1970-01-01 00:00 *local time* → absolute date.
        let local = m * 60
        let offset = Double(TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: local)))
        return Date(timeIntervalSince1970: local - offset)
    }

    // MARK: osascript

    static func runOSA(_ script: String, timeout: TimeInterval = 90) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-"]
                let input = Pipe(), output = Pipe(), errPipe = Pipe()
                p.standardInput = input; p.standardOutput = output; p.standardError = errPipe
                do { try p.run() } catch {
                    cont.resume(throwing: MusicBridgeError.script(code: -3, message: error.localizedDescription)); return
                }
                input.fileHandleForWriting.write(Data(script.utf8))
                try? input.fileHandleForWriting.close()
                let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
                let out = output.fileHandleForReading.readDataToEndOfFile()
                let err = errPipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                timer.cancel()
                if p.terminationReason == .uncaughtSignal { cont.resume(throwing: MusicBridgeError.timeout); return }
                if p.terminationStatus != 0 {
                    let msg = String(decoding: err, as: UTF8.self)
                    if msg.contains("-1743") { cont.resume(throwing: MusicBridgeError.notPermitted); return }
                    if msg.contains("-600") { cont.resume(throwing: MusicBridgeError.notRunning); return }
                    cont.resume(throwing: MusicBridgeError.script(code: Int(p.terminationStatus), message: msg.trimmingCharacters(in: .whitespacesAndNewlines)))
                    return
                }
                var s = String(decoding: out, as: UTF8.self)
                if s.hasSuffix("\n") { s.removeLast() }
                cont.resume(returning: s)
            }
        }
    }
}

// MARK: - Derived views of the library (pure, unit-tested)

public enum LibraryAnalytics {
    public static func recentlyAdded(_ t: [LibraryTrack], limit: Int = 100) -> [LibraryTrack] {
        Array(t.filter { $0.dateAdded != nil }.sorted { $0.dateAdded! > $1.dateAdded! }.prefix(limit))
    }

    public static func recentlyPlayed(_ t: [LibraryTrack], limit: Int = 100) -> [LibraryTrack] {
        Array(t.filter { $0.playedDate != nil }.sorted { $0.playedDate! > $1.playedDate! }.prefix(limit))
    }

    public static func favourites(_ t: [LibraryTrack]) -> [LibraryTrack] {
        t.filter(\.favorited).sorted { ($0.displayArtist, $0.album, $0.title) < ($1.displayArtist, $1.album, $1.title) }
    }

    public static func albums(_ t: [LibraryTrack]) -> [AlbumSummary] {
        var map: [String: AlbumSummary] = [:]
        for x in t where !x.album.isEmpty {
            var a = map[x.albumKey] ?? AlbumSummary(artist: x.displayArtist, album: x.album, year: x.year, trackCount: 0, playedCount: 0, dateAdded: x.dateAdded)
            a.trackCount += 1
            a.playedCount += x.playedCount
            if let d = x.dateAdded, d > (a.dateAdded ?? .distantPast) { a.dateAdded = d }
            if a.year == 0 { a.year = x.year }
            map[x.albumKey] = a
        }
        return map.values.sorted { ($0.artist.lowercased(), $0.album.lowercased()) < ($1.artist.lowercased(), $1.album.lowercased()) }
    }

    public static func recentlyAddedAlbums(_ t: [LibraryTrack], limit: Int = 30) -> [AlbumSummary] {
        Array(albums(t).filter { $0.dateAdded != nil }.sorted { $0.dateAdded! > $1.dateAdded! }.prefix(limit))
    }

    public static func artists(_ t: [LibraryTrack]) -> [ArtistSummary] {
        var tracks: [String: Int] = [:], plays: [String: Int] = [:], albums: [String: Set<String>] = [:]
        for x in t {
            let a = x.displayArtist.isEmpty ? "Unknown Artist" : x.displayArtist
            tracks[a, default: 0] += 1
            plays[a, default: 0] += x.playedCount
            albums[a, default: []].insert(x.album)
        }
        return tracks.keys.map { ArtistSummary(name: $0, trackCount: tracks[$0]!, albumCount: albums[$0]!.count, playedCount: plays[$0]!) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    public static func search(_ t: [LibraryTrack], _ q: String, limit: Int = 200) -> [LibraryTrack] {
        let terms = q.lowercased().split(separator: " ").map(String.init)
        guard !terms.isEmpty else { return [] }
        return Array(t.filter { x in
            let hay = "\(x.title) \(x.artist) \(x.album) \(x.albumArtist) \(x.genre)".lowercased()
            return terms.allSatisfy { hay.contains($0) }
        }.prefix(limit))
    }

    // Statistics from the play counts Music itself keeps ("Apple-provided").
    public static func topTracks(_ t: [LibraryTrack], limit: Int = 10) -> [LibraryTrack] {
        Array(t.filter { $0.playedCount > 0 }.sorted { $0.playedCount > $1.playedCount }.prefix(limit))
    }

    public static func topArtists(_ t: [LibraryTrack], limit: Int = 10) -> [(String, Int)] {
        top(t, limit: limit) { $0.displayArtist.isEmpty ? "Unknown Artist" : $0.displayArtist }
    }

    public static func topAlbums(_ t: [LibraryTrack], limit: Int = 10) -> [(String, Int)] {
        top(t.filter { !$0.album.isEmpty }, limit: limit) { "\($0.album) — \($0.displayArtist)" }
    }

    public static func genreDistribution(_ t: [LibraryTrack], limit: Int = 8) -> [(String, Int)] {
        top(t, limit: limit) { $0.genre.isEmpty ? "Unknown" : $0.genre }
    }

    /// Lower bound on listening time: play count × track length.
    public static func estimatedListeningSeconds(_ t: [LibraryTrack]) -> Double {
        t.reduce(0) { $0 + Double($1.playedCount) * $1.duration }
    }

    private static func top(_ t: [LibraryTrack], limit: Int, key: (LibraryTrack) -> String) -> [(String, Int)] {
        var m: [String: Int] = [:]
        for x in t where x.playedCount > 0 { m[key(x), default: 0] += x.playedCount }
        return Array(m.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit)).map { ($0.key, $0.value) }
    }
}
