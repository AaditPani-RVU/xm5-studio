import AppKit
import CoreServices
import Foundation

public enum MusicAutomationStatus: Equatable, Sendable {
    case granted, denied, notDetermined, musicNotRunning
    case unknown(Int32)
}

/// Talks to the native Music app through its public AppleScript dictionary (Apple Events).
///
/// * All Apple Events run on one dedicated script thread (`execute`), so the UI never waits on Music.
///   `NSAppleScript` instances are created and used only on that thread.
/// * A now-playing refresh is two Apple Events (app + track `properties` records).
/// * Bulk library reads run `osascript` in a background process.
/// * Nothing here launches Music implicitly: read calls check that it is running first.
public final class MusicAppBridge: @unchecked Sendable {
    public static let bundleID = "com.apple.Music"

    private var compiled: [String: NSAppleScript] = [:]   // script thread only
    private let thread = ScriptThread()

    public init() { thread.start() }

    /// Runs `work` on the script thread and returns its result.
    public func execute<T: Sendable>(_ work: @escaping @Sendable (MusicAppBridge) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { cont in
            thread.enqueue { [self] in
                do { cont.resume(returning: try work(self)) } catch { cont.resume(throwing: error) }
            }
        }
    }

    public static var isMusicRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    // MARK: Permission

    /// Checks (and optionally requests) the Automation permission for controlling Music.
    /// With `ask: true` this may show the system consent prompt and block, so call it off the main thread.
    public static func automationStatus(ask: Bool) -> MusicAutomationStatus {
        guard isMusicRunning else { return .musicNotRunning }
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return .unknown(-1) }
        let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
        switch status {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notDetermined
        case OSStatus(procNotFound): return .musicNotRunning
        default: return .unknown(status)
        }
    }

    @MainActor public static func openAutomationSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(u)
        }
    }

    public static func launchMusic() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    // MARK: Script execution

    @discardableResult
    func run(_ source: String, cache: Bool = true) throws -> NSAppleEventDescriptor {
        let script: NSAppleScript
        if cache, let s = compiled[source] {
            script = s
        } else {
            guard let s = NSAppleScript(source: source) else { throw MusicBridgeError.script(code: -1, message: "compile") }
            var err: NSDictionary?
            s.compileAndReturnError(&err)
            if let err { throw Self.error(from: err) }
            if cache { compiled[source] = s }
            script = s
        }
        var err: NSDictionary?
        let result = script.executeAndReturnError(&err)
        if let err { throw Self.error(from: err) }
        return result
    }

    private static func error(from dict: NSDictionary) -> MusicBridgeError {
        let code = (dict[NSAppleScript.errorNumber] as? Int) ?? 0
        let message = (dict[NSAppleScript.errorMessage] as? String) ?? "unknown error"
        switch code {
        case -1743: return .notPermitted
        case -600, -609: return .notRunning
        case -1712: return .timeout
        default: return .script(code: code, message: message)
        }
    }

    /// Escapes a Swift string for inclusion in an AppleScript string literal.
    static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Persistent IDs are 16 hex digits; anything else is rejected rather than interpolated.
    static func safeID(_ id: String) -> String? {
        id.count <= 32 && !id.isEmpty && id.allSatisfy(\.isHexDigit) ? id : nil
    }

    // MARK: Now playing

    /// Two Apple Events per refresh: `properties` of the app and of the current track. All field
    /// access below works on those local records (no further round trips to Music).
    private static let nowPlayingScript = """
    tell application id "com.apple.Music"
        set ap to properties
        set pState to (player state of ap) as text
        set vol to sound volume of ap
        set sh to shuffle enabled of ap
        set rp to (song repeat of ap) as text
        set eqOn to EQ enabled of ap
        set eqName to ""
        if eqOn then
            try
                set eqName to name of (current EQ preset of ap)
            end try
        end if
        if pState is "stopped" then return {pState, vol, sh, rp, eqOn, eqName}
        set pos to 0
        try
            set pos to player position of ap
        end try
        try
            set tp to properties of current track
        on error
            return {pState, vol, sh, rp, eqOn, eqName, pos}
        end try
        set f to {"", "", "", "", "", "", 0, 0, 0, 0, false, 0, 0, "", ""}
        try
            set item 1 of f to persistent ID of tp
        end try
        try
            set item 2 of f to name of tp
        end try
        try
            set item 3 of f to artist of tp
        end try
        try
            set item 4 of f to album of tp
        end try
        try
            set item 5 of f to album artist of tp
        end try
        try
            set item 6 of f to genre of tp
        end try
        try
            set item 7 of f to year of tp
        end try
        try
            set item 8 of f to track number of tp
        end try
        try
            set item 9 of f to track count of tp
        end try
        try
            set item 10 of f to duration of tp
        end try
        try
            set item 11 of f to favorited of tp
        end try
        try
            set item 12 of f to sample rate of tp
        end try
        try
            set item 13 of f to bit rate of tp
        end try
        try
            set item 14 of f to kind of tp
        end try
        try
            set item 15 of f to EQ of tp
        end try
        return {pState, vol, sh, rp, eqOn, eqName, pos} & f
    end tell
    """

    public func nowPlaying() throws -> PlayerSnapshot {
        guard Self.isMusicRunning else { return .notRunning }
        let d = try run(Self.nowPlayingScript)
        return Self.parseNowPlaying(d)
    }

    static func parseNowPlaying(_ d: NSAppleEventDescriptor, at date: Date = Date()) -> PlayerSnapshot {
        func str(_ i: Int) -> String { i <= d.numberOfItems ? (d.atIndex(i)?.stringValue ?? "") : "" }
        func num(_ i: Int) -> Double? {
            guard i <= d.numberOfItems, let item = d.atIndex(i) else { return nil }
            let v = item.doubleValue
            return v.isFinite ? v : nil
        }
        func int(_ i: Int) -> Int? { num(i).map { Int($0) }.flatMap { $0 > 0 ? $0 : nil } }
        func bool(_ i: Int) -> Bool { i <= d.numberOfItems ? (d.atIndex(i)?.booleanValue ?? false) : false }

        var snap = PlayerSnapshot(state: PlayerState(rawValue: str(1)) ?? .stopped,
                                  position: num(7) ?? 0,
                                  volume: Int(num(2) ?? 0),
                                  shuffle: bool(3),
                                  repeatMode: RepeatMode(rawValue: str(4)) ?? .off,
                                  musicEQEnabled: bool(5),
                                  musicEQPreset: str(6),
                                  capturedAt: date)
        if d.numberOfItems >= 22 {
            let title = str(9)
            if !title.isEmpty || !str(8).isEmpty {
                snap.track = TrackInfo(persistentID: str(8), title: title, artist: str(10), album: str(11), albumArtist: str(12),
                                       genre: str(13), year: int(14), trackNumber: int(15), trackCount: int(16),
                                       duration: num(17).flatMap { $0 > 0 ? $0 : nil }, favorited: bool(18),
                                       sampleRate: int(19), bitRate: int(20), kind: str(21), trackEQ: str(22))
            }
        }
        return snap
    }

    // MARK: Artwork

    private static let artworkScript = """
    tell application id "com.apple.Music"
        try
            return raw data of artwork 1 of current track
        end try
        try
            return data of artwork 1 of current track
        end try
        return ""
    end tell
    """

    /// Raw image bytes of the current track's first artwork, or nil if Music has none to give.
    public func currentArtwork() throws -> Data? {
        guard Self.isMusicRunning else { return nil }
        let d = try run(Self.artworkScript)
        let data = d.data
        guard data.count > 64, NSImage(data: data) != nil else { return nil }
        return data
    }

    // MARK: Transport

    private func command(_ body: String) throws {
        try run("tell application id \"com.apple.Music\" to \(body)")
    }

    public func playPause() throws {
        if !Self.isMusicRunning { DispatchQueue.main.async { Self.launchMusic() }; return }
        try command("playpause")
    }
    public func nextTrack() throws { try command("next track") }
    public func previousTrack() throws { try command("previous track") }
    public func seek(to seconds: Double) throws {
        try run("tell application id \"com.apple.Music\" to set player position to \(String(format: "%.2f", max(0, seconds)))", cache: false)
    }
    public func setVolume(_ v: Int) throws {
        try run("tell application id \"com.apple.Music\" to set sound volume to \(min(max(v, 0), 100))", cache: false)
    }
    public func setShuffle(_ on: Bool) throws { try command("set shuffle enabled to \(on)") }
    public func setRepeat(_ m: RepeatMode) throws { try command("set song repeat to \(m.rawValue)") }
    public func setFavorited(_ on: Bool) throws { try command("set favorited of current track to \(on)") }

    public func play(trackID: String) throws {
        guard let id = Self.safeID(trackID) else { return }
        try run("tell application id \"com.apple.Music\" to play (some track of library playlist 1 whose persistent ID is \"\(id)\")", cache: false)
    }

    public func play(playlistID: String) throws {
        guard let id = Self.safeID(playlistID) else { return }
        try run("tell application id \"com.apple.Music\" to play (some playlist whose persistent ID is \"\(id)\")", cache: false)
    }

    /// Creates a user playlist (supported by Music's dictionary). Returns its persistent ID.
    public func createPlaylist(named name: String) throws -> String {
        let d = try run("""
        tell application id "com.apple.Music"
            set p to make new user playlist with properties {name:\(Self.quote(name))}
            return persistent ID of p
        end tell
        """, cache: false)
        return d.stringValue ?? ""
    }

    /// Adds the currently playing track to a user playlist.
    public func addCurrentTrack(toPlaylist playlistID: String) throws {
        guard let id = Self.safeID(playlistID) else { return }
        try run("""
        tell application id "com.apple.Music"
            duplicate current track to (some user playlist whose persistent ID is "\(id)")
        end tell
        """, cache: false)
    }
}

/// A long-lived thread that runs queued jobs in order (keeps NSAppleScript on one thread).
final class ScriptThread: Thread, @unchecked Sendable {
    private let condition = NSCondition()
    private var jobs: [() -> Void] = []

    override init() {
        super.init()
        name = "studio.xm5.music-scripting"
        qualityOfService = .userInitiated
    }

    func enqueue(_ job: @escaping () -> Void) {
        condition.lock()
        jobs.append(job)
        condition.signal()
        condition.unlock()
    }

    override func main() {
        while true {
            condition.lock()
            while jobs.isEmpty { condition.wait() }
            let job = jobs.removeFirst()
            condition.unlock()
            autoreleasepool { job() }
        }
    }
}
