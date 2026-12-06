import Foundation

public enum PlayerState: String, Sendable, Equatable {
    case playing, paused, stopped
    /// Music.app is not running. XM5 Studio never launches it on its own.
    case notRunning
}

public enum RepeatMode: String, CaseIterable, Sendable, Codable {
    case off, one, all
    public var next: RepeatMode { self == .off ? .all : (self == .all ? .one : .off) }
}

/// Metadata for one track, as reported by the Music app's scripting interface.
public struct TrackInfo: Equatable, Hashable, Sendable, Identifiable {
    public var persistentID: String
    public var title: String
    public var artist: String
    public var album: String
    public var albumArtist: String
    public var genre: String
    public var year: Int?
    public var trackNumber: Int?
    public var trackCount: Int?
    public var duration: Double?
    public var favorited: Bool?
    public var sampleRate: Int?
    public var bitRate: Int?
    public var kind: String
    /// Name of the Music app's own per-track EQ preset, if one is set.
    public var trackEQ: String

    public var id: String { persistentID.isEmpty ? "\(title)|\(artist)|\(album)" : persistentID }

    public init(persistentID: String = "", title: String = "", artist: String = "", album: String = "", albumArtist: String = "",
                genre: String = "", year: Int? = nil, trackNumber: Int? = nil, trackCount: Int? = nil, duration: Double? = nil,
                favorited: Bool? = nil, sampleRate: Int? = nil, bitRate: Int? = nil, kind: String = "", trackEQ: String = "") {
        self.persistentID = persistentID; self.title = title; self.artist = artist; self.album = album
        self.albumArtist = albumArtist; self.genre = genre; self.year = year; self.trackNumber = trackNumber
        self.trackCount = trackCount; self.duration = duration; self.favorited = favorited
        self.sampleRate = sampleRate; self.bitRate = bitRate; self.kind = kind; self.trackEQ = trackEQ
    }
}

public struct PlayerSnapshot: Equatable, Sendable {
    public var state: PlayerState
    public var position: Double
    public var volume: Int
    public var shuffle: Bool
    public var repeatMode: RepeatMode
    public var track: TrackInfo?
    /// The Music app's own equaliser. If on, it stacks with XM5 Studio's EQ.
    public var musicEQEnabled: Bool
    public var musicEQPreset: String
    public var capturedAt: Date

    public init(state: PlayerState, position: Double = 0, volume: Int = 0, shuffle: Bool = false, repeatMode: RepeatMode = .off,
                track: TrackInfo? = nil, musicEQEnabled: Bool = false, musicEQPreset: String = "", capturedAt: Date = Date()) {
        self.state = state; self.position = position; self.volume = volume; self.shuffle = shuffle
        self.repeatMode = repeatMode; self.track = track; self.musicEQEnabled = musicEQEnabled
        self.musicEQPreset = musicEQPreset; self.capturedAt = capturedAt
    }

    public static let notRunning = PlayerSnapshot(state: .notRunning)

    /// Position extrapolated from the last sync, so the UI can tick without polling Music.
    public func position(at date: Date) -> Double {
        guard state == .playing else { return position }
        let p = position + date.timeIntervalSince(capturedAt)
        if let d = track?.duration, d > 0 { return min(p, d) }
        return p
    }
}

public struct PlaylistInfo: Identifiable, Hashable, Sendable {
    public var persistentID: String
    public var name: String
    public var specialKind: String
    public var isSmart: Bool
    public var trackCount: Int
    public var duration: Double
    public var id: String { persistentID }
}

/// One row of the in-memory library index (never persisted; rebuilt on refresh).
public struct LibraryTrack: Identifiable, Hashable, Sendable {
    public var persistentID: String
    public var title: String
    public var artist: String
    public var albumArtist: String
    public var album: String
    public var genre: String
    public var year: Int
    public var duration: Double
    public var playedCount: Int
    public var playedDate: Date?
    public var dateAdded: Date?
    public var favorited: Bool
    public var id: String { persistentID }

    public var albumKey: String { "\(albumArtist.isEmpty ? artist : albumArtist)\u{1F}\(album)" }
    public var displayArtist: String { albumArtist.isEmpty ? artist : albumArtist }

    public init(persistentID: String, title: String, artist: String, albumArtist: String = "", album: String, genre: String = "",
                year: Int = 0, duration: Double = 0, playedCount: Int = 0, playedDate: Date? = nil, dateAdded: Date? = nil, favorited: Bool = false) {
        self.persistentID = persistentID; self.title = title; self.artist = artist; self.albumArtist = albumArtist
        self.album = album; self.genre = genre; self.year = year; self.duration = duration; self.playedCount = playedCount
        self.playedDate = playedDate; self.dateAdded = dateAdded; self.favorited = favorited
    }
}

public struct AlbumSummary: Identifiable, Hashable, Sendable {
    public var artist: String
    public var album: String
    public var year: Int
    public var trackCount: Int
    public var playedCount: Int
    public var dateAdded: Date?
    public var id: String { "\(artist)\u{1F}\(album)" }
}

public struct ArtistSummary: Identifiable, Hashable, Sendable {
    public var name: String
    public var trackCount: Int
    public var albumCount: Int
    public var playedCount: Int
    public var id: String { name }
}

public enum MusicBridgeError: Error, Equatable, CustomStringConvertible {
    case notRunning
    case notPermitted
    case script(code: Int, message: String)
    case timeout

    public var description: String {
        switch self {
        case .notRunning: "The Music app isn't running."
        case .notPermitted: "XM5 Studio isn't allowed to control Music. Enable it in System Settings › Privacy & Security › Automation."
        case .script(let code, let message): "Music scripting error \(code): \(message)"
        case .timeout: "The Music app didn't respond in time."
        }
    }
}
