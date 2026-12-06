import AppKit
import CoreImage
import Foundation
import Observation
import SwiftUI
import XM5Core
import XM5Music

/// Glue between the isolated XM5Music module and the app. The DSP engine knows nothing about
/// Music: auto-EQ only *selects a preset* through AppModel, exactly as a user click would.
@MainActor
@Observable
final class MusicController {
    static let shared = MusicController(model: .shared)

    let monitor = NowPlayingMonitor()
    private(set) var settings: MusicSettings
    private(set) var library: [LibraryTrack] = []
    private(set) var libraryLoadedAt: Date?
    private(set) var libraryLoading = false
    private(set) var libraryError: String?
    private(set) var playlists: [PlaylistInfo] = []
    private(set) var playlistTracks: [String: [LibraryTrack]] = [:]
    private(set) var playlistsLoading = false
    private(set) var autoStatus: String?
    private(set) var artworkTint: Color = Theme.electric
    private(set) var historyRevision = 0

    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored let history = ListeningHistoryStore()
    @ObservationIgnored private var accumulator = ListeningAccumulator()
    @ObservationIgnored private let settingsURL: URL
    @ObservationIgnored private var lastArtworkID: String?

    private init(model: AppModel) {
        self.model = model
        settingsURL = StateStore().directory.appendingPathComponent("music.json")
        var s = MusicSettings.load(from: settingsURL) ?? MusicSettings()
        let needsMigration = s.mappingVersion != MusicSettings.currentMappingVersion
        s.migrateMapping(presetIDByName: Dictionary(BuiltInPresets.all.map { ($0.name, $0.id) }, uniquingKeysWith: { a, _ in a }))
        settings = s
        if needsMigration { settings.save(to: settingsURL) }

        monitor.onTrackChange = { [weak self] t in self?.trackChanged(t) }
        monitor.onSnapshot = { [weak self] s in self?.observe(s) }
        model.onUserPresetSelection = { [weak self] id in self?.userSelectedPreset(id) }
        if settings.integrationEnabled { monitor.start() }
    }

    var snapshot: PlayerSnapshot { monitor.snapshot }
    var isConnected: Bool { settings.integrationEnabled && monitor.automation == .granted && snapshot.state != .notRunning }

    // MARK: Settings

    func update(_ f: (inout MusicSettings) -> Void) {
        let old = settings
        f(&settings)
        guard settings != old else { return }
        settings.save(to: settingsURL)
        if old.integrationEnabled != settings.integrationEnabled {
            if settings.integrationEnabled {
                monitor.start()
                monitor.requestPermission()
            } else {
                monitor.stop()
                model.restoreDevicePreset()
                autoStatus = nil
            }
        }
        if old.autoEQEnabled != settings.autoEQEnabled || old.genreMapping != settings.genreMapping {
            if settings.autoEQEnabled { applyAutoEQ(monitor.snapshot.track) } else { model.restoreDevicePreset(); autoStatus = nil }
        }
        if old.historyEnabled && !settings.historyEnabled { accumulator = ListeningAccumulator() }
    }

    func setMapping(_ c: GenreCategory, preset: UUID?) {
        update { s in if let preset { s.genreMapping[c.rawValue] = preset } else { s.genreMapping.removeValue(forKey: c.rawValue) } }
    }

    func forgetOverride(for trackID: String) {
        update { $0.trackOverrides.removeValue(forKey: trackID) }
        applyAutoEQ(monitor.snapshot.track)
    }

    func clearOverrides() { update { $0.trackOverrides.removeAll() } }

    // MARK: Auto-EQ

    private var applyingAuto = false

    private func trackChanged(_ t: TrackInfo?) {
        updateArtworkTint()
        if settings.autoEQEnabled { applyAutoEQ(t) }
    }

    private func applyAutoEQ(_ t: TrackInfo?) {
        guard settings.integrationEnabled, settings.autoEQEnabled, let t else { return }
        let lib = PresetLibrary(customPresets: model.presets.filter { !$0.isBuiltIn })
        let (id, reason) = settings.policy.preset(for: t, isValid: { lib.preset($0) != nil })
        let presetName = id.flatMap { lib.preset($0)?.name }
        switch reason {
        case .trackOverride: autoStatus = "Your choice for this track · \(presetName ?? "")"
        case .genre(let c): autoStatus = "Genre “\(t.genre)” → \(c.displayName) → \(presetName ?? "")"
        case .none: autoStatus = t.genre.isEmpty ? "No genre tag · using device preset" : "Genre “\(t.genre)” has no mapping · using device preset"
        }
        applyingAuto = true
        defer { applyingAuto = false }
        if let id {
            if id != model.selectedPresetID || model.autoPresetReason == nil { model.selectPreset(id, origin: .auto, reason: autoStatus) }
        } else {
            model.restoreDevicePreset()
        }
    }

    /// A manual preset pick during auto-EQ is remembered for the current track.
    private func userSelectedPreset(_ id: UUID) {
        guard !applyingAuto, settings.integrationEnabled, settings.autoEQEnabled,
              let pid = monitor.snapshot.track?.persistentID, !pid.isEmpty, monitor.snapshot.state == .playing else { return }
        update { $0.trackOverrides[pid] = id }
        autoStatus = "Your choice for this track · \(model.presets.first { $0.id == id }?.name ?? "")"
    }

    // MARK: History (opt-in)

    private func observe(_ s: PlayerSnapshot) {
        guard settings.historyEnabled else { return }
        if let r = accumulator.observe(track: s.track, playing: s.state == .playing, at: Date()) {
            history.append(r)
            historyRevision += 1
        }
    }

    func clearHistory() {
        history.clear()
        accumulator = ListeningAccumulator()
        historyRevision += 1
    }

    // MARK: Library

    func refreshLibrary() {
        guard !libraryLoading else { return }
        libraryLoading = true
        libraryError = nil
        Task {
            do {
                let t = try await MusicLibraryService().libraryIndex()
                library = t
                libraryLoadedAt = Date()
            } catch {
                libraryError = (error as? MusicBridgeError)?.description ?? error.localizedDescription
            }
            libraryLoading = false
        }
    }

    func refreshPlaylists() {
        guard !playlistsLoading else { return }
        playlistsLoading = true
        Task {
            do { playlists = try await MusicLibraryService().playlists() } catch {
                libraryError = (error as? MusicBridgeError)?.description ?? error.localizedDescription
            }
            playlistsLoading = false
        }
    }

    func loadTracks(for playlist: PlaylistInfo, force: Bool = false) {
        if !force, playlistTracks[playlist.id] != nil { return }
        Task {
            do { playlistTracks[playlist.id] = try await MusicLibraryService().tracks(inPlaylist: playlist.id) } catch {
                libraryError = (error as? MusicBridgeError)?.description ?? error.localizedDescription
            }
        }
    }

    func createPlaylist(named name: String) {
        monitor.perform { _ = try $0.createPlaylist(named: name) }
        refreshPlaylists()
    }

    // MARK: Artwork colour

    private func updateArtworkTint() {
        // Called on track change; artwork loads synchronously in the monitor right after.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.monitor.artworkTrackID != self.lastArtworkID else { return }
            self.lastArtworkID = self.monitor.artworkTrackID
            self.artworkTint = self.monitor.artwork.flatMap(Self.averageColor) ?? Theme.electric
        }
    }

    private static let ciContext = CIContext(options: [.workingColorSpace: NSNull()])

    /// Average artwork colour (Core Image area average), brightened so it reads as an accent on navy.
    static func averageColor(_ image: NSImage) -> Color? {
        guard let tiff = image.tiffRepresentation, let ci = CIImage(data: tiff),
              let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)]),
              let out = f.outputImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        ciContext.render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        let ns = NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.usingColorSpace(.sRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: Double(min(1, s * 1.2 + 0.15)), brightness: Double(max(0.75, b)))
    }
}
