import AppKit
import Foundation
import Observation

/// Keeps a live `PlayerSnapshot` of the Music app with minimal Apple Event traffic.
///
/// Change detection, in order of preference:
/// 1. `com.apple.Music.playerInfo` distributed notification — posted by Music on play / pause /
///    track change. It isn't formally documented, so it is used only as a *trigger* to re-read
///    state through the documented scripting interface, never as the data source.
/// 2. `NSWorkspace` launch/terminate notifications for Music.
/// 3. A slow fallback poll (every 5 s while Music runs) in case (1) stops being delivered.
/// Playback position is extrapolated locally between syncs; there is no per-second polling.
@MainActor
@Observable
public final class NowPlayingMonitor {
    public private(set) var snapshot: PlayerSnapshot = .notRunning
    public private(set) var artwork: NSImage?
    public private(set) var artworkTrackID: String?
    public private(set) var lastError: MusicBridgeError?
    public private(set) var automation: MusicAutomationStatus = .notDetermined
    public private(set) var notificationsSeen = 0

    /// Called on every track change (new persistent ID) with the new track.
    @ObservationIgnored public var onTrackChange: ((TrackInfo?) -> Void)?
    /// Called after every successful refresh.
    @ObservationIgnored public var onSnapshot: ((PlayerSnapshot) -> Void)?

    @ObservationIgnored public let bridge = MusicAppBridge()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var pendingRefresh: DispatchWorkItem?
    @ObservationIgnored private var lastTrackID: String?
    @ObservationIgnored private var refreshInFlight = false
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private(set) var running = false

    public init() {}

    public func start() {
        guard !running else { return }
        running = true
        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.notificationsSeen += 1
                self?.scheduleRefresh(after: 0.15)
            }
        })
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == MusicAppBridge.bundleID else { return }
                MainActor.assumeIsolated { self?.scheduleRefresh(after: 1.0) }
            })
        }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refreshPermission(ask: false)
        refresh()
    }

    public func stop() {
        running = false
        observers.forEach {
            DistributedNotificationCenter.default().removeObserver($0)
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
        observers.removeAll()
        pollTimer?.invalidate(); pollTimer = nil
        snapshot = .notRunning
        artwork = nil
    }

    /// Requests Automation permission (shows the system prompt once). Runs off the main thread.
    public func requestPermission() {
        Task.detached {
            let s = MusicAppBridge.automationStatus(ask: true)
            await MainActor.run { [weak self] in
                self?.automation = s
                self?.refresh()
            }
        }
    }

    public func refreshPermission(ask: Bool) {
        if ask { requestPermission() } else { automation = MusicAppBridge.automationStatus(ask: false) }
    }

    private func scheduleRefresh(after delay: TimeInterval) {
        pendingRefresh?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.refresh() } }
        pendingRefresh = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    public func refresh() {
        guard running else { return }
        guard MusicAppBridge.isMusicRunning else {
            if snapshot.state != .notRunning { snapshot = .notRunning; artwork = nil; artworkTrackID = nil; trackChanged(nil) }
            return
        }
        // Don't trigger the consent prompt from a background refresh; wait for the user to ask.
        if automation == .notDetermined || automation == .musicNotRunning {
            automation = MusicAppBridge.automationStatus(ask: false)
            if automation == .notDetermined { return }
        }
        if refreshInFlight { refreshAgain = true; return }
        refreshInFlight = true
        Task { @MainActor in
            defer {
                refreshInFlight = false
                if refreshAgain { refreshAgain = false; refresh() }
            }
            do {
                let s = try await bridge.execute { try $0.nowPlaying() }
                lastError = nil
                if automation != .granted { automation = .granted }
                let id = s.track?.persistentID
                let newArtwork = id != nil && id != artworkTrackID
                if newArtwork { artworkTrackID = id }
                let art: Data? = newArtwork ? (try? await bridge.execute { try $0.currentArtwork() }) ?? nil : nil
                if newArtwork { artwork = art.flatMap { NSImage(data: $0) } }
                if id == nil && artworkTrackID != nil { artworkTrackID = nil; artwork = nil }
                snapshot = s
                if id != lastTrackID { trackChanged(s.track) }
                onSnapshot?(s)
            } catch let e as MusicBridgeError {
                lastError = e
                if e == .notPermitted { automation = .denied }
            } catch {
                lastError = .script(code: -1, message: error.localizedDescription)
            }
        }
    }

    private func trackChanged(_ t: TrackInfo?) {
        lastTrackID = t?.persistentID
        onTrackChange?(t)
    }


    // MARK: Commands (each re-syncs immediately so the UI reflects the result)

    public func perform(_ action: @escaping @Sendable (MusicAppBridge) throws -> Void) {
        Task { @MainActor in
            do {
                try await bridge.execute(action)
                lastError = nil
            } catch let e as MusicBridgeError {
                lastError = e
                if e == .notPermitted { automation = .denied }
            } catch {
                lastError = .script(code: -1, message: error.localizedDescription)
            }
            scheduleRefresh(after: 0.12)
        }
    }
}
