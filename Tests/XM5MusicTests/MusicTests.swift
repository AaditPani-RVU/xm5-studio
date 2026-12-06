import AppKit
import Foundation
import Testing
@testable import XM5Music
import XM5Core

@Suite("Genre classification and auto-EQ policy")
struct GenreTests {
    @Test(arguments: [
        ("Electronic", GenreCategory.electronic), ("Dance", .electronic), ("Deep House", .house),
        ("Hip-Hop/Rap", .hipHop), ("Rap", .hipHop), ("R&B/Soul", .rnb), ("Alternative", .altRock),
        ("Hard Rock", .rock), ("Pop Punk", .punk), ("Classical", .classical), ("Opera", .opera),
        ("Jazz", .jazz), ("Blues", .blues), ("Singer/Songwriter", .acoustic), ("Country", .country),
        ("Pop", .pop), ("K-Pop", .asianPop), ("", .other), ("Podcast", .speech), ("Soundtrack", .cinematic),
        // Niche genres land on their own category.
        ("Techno", .techno), ("Psytrance", .trance), ("Drum & Bass", .dnb), ("Dubstep", .dubstep),
        ("Synthwave", .synthwave), ("Lo-Fi Hip Hop", .lofi), ("Trap", .trap), ("UK Drill", .trap),
        ("Neo-Soul", .soul), ("Funk", .funkDisco), ("Nu Disco", .funkDisco), ("Heavy Metal", .metal),
        ("Industrial", .metal), ("Hardcore Punk", .punk), ("Shoegaze", .shoegaze), ("Dream Pop", .shoegaze), ("Post-Punk", .postPunk), ("Post-Rock", .postRock), ("Grunge", .altRock), ("Indie Pop", .indie),
        ("Classic Rock", .classicRock), ("Progressive Rock", .classicRock), ("Bollywood", .indian),
        ("Hindustani Classical", .indian), ("Reggaeton", .latin), ("Latin Hip Hop", .latin),
        ("Afrobeats", .afrobeats), ("Amapiano", .afrobeats), ("Reggae", .reggae), ("Dancehall", .reggae),
        ("Bluegrass", .country), ("Alt-Country", .country), ("Smooth Jazz", .lounge), ("Gospel", .gospel),
        ("Christian & Gospel", .gospel), ("Oldies", .vintage), ("Rockabilly", .vintage), ("Ambient", .ambient),
        ("Garage Rock", .rock), ("UK Garage", .house), ("Folk Rock", .classicRock), ("Indie Folk", .acoustic),
        ("Electropop", .pop), ("J-Pop", .asianPop), ("Audiobooks", .speech), ("Hardstyle", .edm),
        // Whole-word matching: substrings inside unrelated words must not trigger a category.
        ("Skate Punk", .punk), ("Therapy Sessions", .other), ("Demo", .other), ("Spanish Pop", .latin),
    ])
    func classify(genre: String, expected: GenreCategory) {
        #expect(GenreCategory.classify(genre) == expected)
    }

    @Test func artistContextRefinesGenericTags() {
        #expect(GenreCategory.classify(genre: "Alternative", artist: "Slowdive") == .shoegaze)
        #expect(GenreCategory.classify(genre: "Rock", artist: "Slowdive") == .shoegaze)
        #expect(GenreCategory.classify(genre: "Alternative", artist: "The Cure") == .postPunk)
        #expect(GenreCategory.classify(genre: "Rock", artist: "Mogwai") == .postRock)
        #expect(GenreCategory.classify(genre: "Alternative", artist: "The Jesus and Mary Chain") == .shoegaze)
        #expect(GenreCategory.classify(genre: "Alternative", artist: "Radiohead") == .altRock)
        // A specific tag is not overridden by the artist hint.
        #expect(GenreCategory.classify(genre: "Electronic", artist: "Slowdive") == .electronic)
    }

    @Test func everyCategoryHasADefaultPresetThatExists() {
        let names = Set(BuiltInPresets.all.map(\.name))
        for c in GenreCategory.allCases {
            if c == .other { #expect(c.defaultPresetName == nil); continue }
            #expect(c.defaultPresetName.map(names.contains) == true, "\(c.rawValue) → \(c.defaultPresetName ?? "nil")")
        }
        for name in GenreCategory.legacyDefaultPresetNames.values { #expect(names.contains(name)) }
    }

    @Test func migrationAddsNewCategoriesAndKeepsUserChoices() {
        let ids = Dictionary(BuiltInPresets.all.map { ($0.name, $0.id) }, uniquingKeysWith: { a, _ in a })
        // Fresh install: every category except "other" is mapped.
        var fresh = MusicSettings()
        fresh.migrateMapping(presetIDByName: ids)
        #expect(fresh.genreMapping.count == GenreCategory.allCases.count - 1)
        #expect(fresh.genreMapping[GenreCategory.techno.rawValue] == ids["Techno"])
        // Old file: untouched default → upgraded, user's own pick → kept, cleared original → stays cleared.
        var old = MusicSettings()
        old.genreMapping = [GenreCategory.hipHop.rawValue: ids["Extra Bass"]!,
                            GenreCategory.rock.rawValue: ids["Warm"]!,
                            GenreCategory.pop.rawValue: ids["Balanced"]!]
        old.migrateMapping(presetIDByName: ids)
        #expect(old.genreMapping[GenreCategory.hipHop.rawValue] == ids["Hip-Hop"])
        #expect(old.genreMapping[GenreCategory.pop.rawValue] == ids["Pop"])
        #expect(old.genreMapping[GenreCategory.rock.rawValue] == ids["Warm"])
        #expect(old.genreMapping[GenreCategory.classical.rawValue] == nil)
        #expect(old.genreMapping[GenreCategory.metal.rawValue] == ids["Metal"])
        // Idempotent.
        let once = old
        old.migrateMapping(presetIDByName: ids)
        #expect(old == once)
    }

    @Test func policyPrefersTrackOverride() {
        let rock = UUID(), mine = UUID()
        let policy = AutoEQPolicy(mapping: [.rock: rock], trackOverrides: ["ABC": mine])
        let t = TrackInfo(persistentID: "ABC", title: "x", genre: "Rock")
        #expect(policy.preset(for: t, isValid: { _ in true }) == (mine, .trackOverride))
        let t2 = TrackInfo(persistentID: "DEF", title: "y", genre: "Rock")
        #expect(policy.preset(for: t2, isValid: { _ in true }) == (rock, .genre(.rock)))
        let t3 = TrackInfo(persistentID: "GHI", title: "z", genre: "Spoken Word")
        #expect(policy.preset(for: t3, isValid: { _ in true }).0 == nil)
        // A deleted preset is ignored rather than applied.
        #expect(policy.preset(for: t2, isValid: { $0 != rock }).0 == nil)
    }
}

@Suite("Listening history")
struct HistoryTests {
    @Test func accumulatorCountsOnlyPlayingTime() {
        var acc = ListeningAccumulator()
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let a = TrackInfo(persistentID: "A", title: "A", genre: "Rock")
        let b = TrackInfo(persistentID: "B", title: "B", genre: "Jazz")
        #expect(acc.observe(track: a, playing: true, at: t0) == nil)
        #expect(acc.observe(track: a, playing: false, at: t0.addingTimeInterval(20)) == nil) // 20 s played, now paused
        #expect(acc.observe(track: a, playing: true, at: t0.addingTimeInterval(80)) == nil)  // paused 60 s: not counted
        let r = acc.observe(track: b, playing: true, at: t0.addingTimeInterval(105))         // +25 s played, then switch
        #expect(r?.persistentID == "A")
        #expect(abs((r?.seconds ?? 0) - 45) < 0.001)
    }

    @Test func storeIsOptInSizedAndClearable() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xm5-hist-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = ListeningHistoryStore(directory: dir)
        s.append(ListenRecord(startedAt: Date(), seconds: 10, persistentID: "x", title: "short", artist: "", album: "", genre: ""))
        #expect(s.records.isEmpty) // under the 30 s threshold
        s.append(ListenRecord(startedAt: Date(), seconds: 200, persistentID: "y", title: "long", artist: "Art", album: "Alb", genre: "Rock"))
        #expect(ListeningHistoryStore(directory: dir).records.count == 1) // persisted
        s.clear()
        #expect(ListeningHistoryStore(directory: dir).records.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: s.fileURL.path))
    }

    @Test func dailyBuckets() {
        let cal = Calendar(identifier: .gregorian)
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 17, hour: 12))!
        let rec = { (d: Int, s: Double) in
            ListenRecord(startedAt: cal.date(byAdding: .day, value: -d, to: now)!, seconds: s, persistentID: "", title: "", artist: "a", album: "", genre: "Pop")
        }
        let days = HistoryAnalytics.dailySeconds([rec(0, 100), rec(0, 50), rec(2, 30), rec(20, 999)], days: 7, now: now, calendar: cal)
        #expect(days.count == 7)
        #expect(days.last?.1 == 150)
        #expect(days[4].1 == 30)
        #expect(days.map(\.1).reduce(0, +) == 180)
    }
}

@Suite("Music.app response parsing")
struct ParsingTests {
    @Test func parsesNowPlayingDescriptor() {
        let list = NSAppleEventDescriptor.list()
        let items: [NSAppleEventDescriptor] = [
            .init(string: "playing"), .init(int32: 65), .init(boolean: true), .init(string: "all"), .init(boolean: true),
            .init(string: "Bass Booster"), .init(double: 42.5),
            .init(string: "1A2B3C4D5E6F7788"), .init(string: "Title"), .init(string: "Artist"), .init(string: "Album"),
            .init(string: "Album Artist"), .init(string: "Electronic"), .init(int32: 2021), .init(int32: 3), .init(int32: 12),
            .init(double: 245.2), .init(boolean: false), .init(int32: 44100), .init(int32: 256), .init(string: "Apple Music AAC audio file"),
            .init(string: ""),
        ]
        for (i, d) in items.enumerated() { list.insert(d, at: i + 1) }
        let s = MusicAppBridge.parseNowPlaying(list)
        #expect(s.state == .playing)
        #expect(s.volume == 65)
        #expect(s.shuffle)
        #expect(s.repeatMode == .all)
        #expect(s.musicEQEnabled && s.musicEQPreset == "Bass Booster")
        #expect(s.position == 42.5)
        #expect(s.track?.title == "Title")
        #expect(s.track?.year == 2021)
        #expect(s.track?.duration == 245.2)
        #expect(s.track?.sampleRate == 44100)
    }

    @Test func stoppedHasNoTrack() {
        let list = NSAppleEventDescriptor.list()
        for (i, d) in [NSAppleEventDescriptor(string: "stopped"), .init(int32: 50), .init(boolean: false), .init(string: "off"),
                       .init(boolean: false), .init(string: "")].enumerated() { list.insert(d, at: i + 1) }
        let s = MusicAppBridge.parseNowPlaying(list)
        #expect(s.state == .stopped)
        #expect(s.track == nil)
    }

    @Test func positionExtrapolatesOnlyWhilePlaying() {
        let t0 = Date()
        var s = PlayerSnapshot(state: .playing, position: 10, track: TrackInfo(title: "x", duration: 100), capturedAt: t0)
        #expect(abs(s.position(at: t0.addingTimeInterval(5)) - 15) < 1e-9)
        #expect(s.position(at: t0.addingTimeInterval(500)) == 100)
        s.state = .paused
        #expect(s.position(at: t0.addingTimeInterval(5)) == 10)
    }

    @Test func parsesLibraryColumns() async throws {
        let us = MusicLibraryService.unitSep, rs = MusicLibraryService.recordSep
        let cols = [["A1", "B2"], ["One", "Two"], ["Art", "Art"], ["", "missing value"], ["Alb", "Alb"], ["Rock", "Jazz"],
                    ["2020", "0"], ["200,5", "100.25"], ["3", "0"], ["29000000", ""], ["28000000", "28500000"], ["true", "false"]]
        let raw = cols.map { $0.joined(separator: us) }.joined(separator: rs)
        let tracks = MusicLibraryService.parseTracks(try await MusicLibraryService.columns(raw, expected: 12))
        #expect(tracks.count == 2)
        #expect(tracks[0].duration == 200.5)
        #expect(tracks[1].duration == 100.25)
        #expect(tracks[0].playedDate != nil && tracks[1].playedDate == nil)
        #expect(tracks[1].albumArtist == "")
        #expect(tracks[0].favorited && !tracks[1].favorited)
        #expect(LibraryAnalytics.topTracks(tracks).map(\.title) == ["One"])
        #expect(LibraryAnalytics.albums(tracks).first?.trackCount == 2)
        #expect(LibraryAnalytics.recentlyAdded(tracks).first?.title == "Two")
        #expect(LibraryAnalytics.search(tracks, "two jazz").map(\.title) == ["Two"])
    }

    @Test func rejectsUnsafeIDs() {
        #expect(MusicAppBridge.safeID("1A2B3C") == "1A2B3C")
        #expect(MusicAppBridge.safeID("\" & do shell script \"x") == nil)
        #expect(MusicAppBridge.quote("a\"b\\c") == "\"a\\\"b\\\\c\"")
    }
}
