import AppKit
import Foundation
import Observation
import os
import ServiceManagement
import SwiftUI
import XM5Audio
import XM5Core
import XM5DSP

enum Section: String, CaseIterable, Identifiable, Hashable {
    case dashboard, equalizer, presets, music, library, playlists, analyzer, statistics, devices, settings
    /// Declared last so the ⌘1…⌘9 numbering of the existing sections is unchanged.
    case headphones
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .equalizer: "Equalizer"
        case .presets: "Presets"
        case .music: "Music"
        case .library: "Library"
        case .playlists: "Playlists"
        case .analyzer: "Visualiser"
        case .statistics: "Statistics"
        case .devices: "Devices"
        case .settings: "Settings"
        case .headphones: "Headphones"
        }
    }
    var symbol: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.33percent"
        case .equalizer: "slider.vertical.3"
        case .presets: "square.stack.3d.up"
        case .music: "play.circle"
        case .library: "music.note.list"
        case .playlists: "list.bullet.rectangle"
        case .analyzer: "waveform.path.ecg"
        case .statistics: "chart.bar.xaxis"
        case .devices: "headphones"
        case .settings: "gearshape"
        case .headphones: "dot.radiowaves.left.and.right"
        }
    }
    /// Sidebar group headings.
    var group: String {
        switch self {
        case .dashboard, .equalizer, .presets, .headphones: "Sound"
        case .music, .library, .playlists, .analyzer, .statistics: "Music"
        case .devices, .settings: "System"
        }
    }
    /// ⌘1…⌘9 for the first nine sections; Settings uses the standard ⌘, and Headphone Control ⌘0.
    var shortcut: KeyEquivalent {
        if self == .settings { return "," }
        if self == .headphones { return "0" }
        return KeyEquivalent(Character("\((Section.allCases.firstIndex(of: self) ?? 0) + 1)"))
    }
}

enum PresetOrigin { case user, auto }

enum EngineState: Equatable {
    case stopped
    case starting
    case running(RouterSession)
    case failed(String)
    case deviceDisconnected(String)
}

/// What the status LEDs show. Derived only from facts the engine can verify.
enum RoutingIndicator: Equatable {
    case systemWideActive, bypassed, testSignalOnly, starting, stopped, stalled, armed
    case permissionRequired, unavailable(String), deviceDisconnected(String)

    var title: String {
        switch self {
        case .systemWideActive: "SYSTEM-WIDE EQ ACTIVE"
        case .bypassed: "PROCESSING BYPASSED"
        case .testSignalOnly: "TEST SIGNAL ONLY"
        case .starting: "STARTING ENGINE"
        case .stopped: "ENGINE OFF"
        case .stalled: "ENGINE STALLED"
        case .armed: "ARMED · WAITING FOR AUDIO"
        case .permissionRequired: "PERMISSION REQUIRED"
        case .unavailable: "AUDIO ROUTING UNAVAILABLE"
        case .deviceDisconnected: "OUTPUT DEVICE DISCONNECTED"
        }
    }

    var detail: String {
        switch self {
        case .systemWideActive: "All app audio is passing through the DSP engine."
        case .bypassed: "Audio passes through the engine unprocessed (EQ off)."
        case .testSignalOnly: "Only the test generator is processed; app audio is not captured."
        case .starting: "Creating the system tap and processing device…"
        case .stopped: "Apps play directly to the output. No processing."
        case .stalled: "No audio callbacks from Core Audio. If you declined System Audio Recording, allow XM5 Studio in Privacy & Security › Screen & System Audio Recording, then press Retry."
        case .armed: "Routing is set up. Processing starts the moment any app plays audio."
        case .permissionRequired: "Allow XM5 Studio under System Settings › Privacy & Security › Screen & System Audio Recording."
        case .unavailable(let why): why
        case .deviceDisconnected(let name): "\(name) is not connected."
        }
    }

    var isProcessing: Bool { self == .systemWideActive }

    var color: Color {
        switch self {
        case .systemWideActive: Theme.lcdGreen
        case .bypassed, .testSignalOnly, .starting, .armed: Theme.cyan
        case .stopped: Theme.graphiteLight
        default: Theme.violet
        }
    }
}

struct MeterSnapshot {
    var peakL: Float = 0, peakR: Float = 0, rmsL: Float = 0, rmsR: Float = 0
    var inputPeak: Float = 0
    var limiterDB: Float = 0
}

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()
    static let snapshotMode = CommandLine.arguments.contains("--snapshot")
    @ObservationIgnored let log = Logger(subsystem: "studio.xm5.XM5Studio", category: "engine")

    // MARK: Persisted state
    private(set) var library: PresetLibrary
    private(set) var selectedPresetID: UUID
    /// The preset currently driving the DSP (may contain unsaved edits to a factory preset).
    private(set) var working: EQPreset
    private(set) var isModified = false
    private(set) var deviceProfiles: [String: DeviceProfile]
    var settings: AppSettings { didSet { settingsChanged(from: oldValue) } }

    // MARK: Runtime state
    var section: Section = .dashboard
    private(set) var devices: [AudioOutputDevice] = []
    private(set) var engine: EngineState = .stopped
    private(set) var stalled = false
    private(set) var permission: CapturePermission = .unknown
    var generator = GeneratorSettings() { didSet { generatorChanged(from: oldValue) } }
    private(set) var dspLoad: Double = 0
    private(set) var dspLoadPeak: Double = 0
    private(set) var overloads: UInt64 = 0
    private(set) var signalPresent = false
    private(set) var launchAtLogin = false
    private(set) var loginItemMessage: String?

    @ObservationIgnored var meters = MeterSnapshot()
    @ObservationIgnored let processor = DSPProcessor(sampleRate: 48000, maxFrames: 4096)
    @ObservationIgnored private(set) lazy var router = SystemAudioRouter(processor: processor)
    @ObservationIgnored private let deviceManager = AudioDeviceManager()
    @ObservationIgnored private let store = StateStore()
    @ObservationIgnored private let routerQueue = DispatchQueue(label: "studio.xm5.router", qos: .userInitiated)
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var meterTimer: Timer?
    @ObservationIgnored private var statusTimer: Timer?
    @ObservationIgnored private var lastCallbackCount: UInt64 = 0
    @ObservationIgnored private var lastCallbackAdvance = Date()
    @ObservationIgnored private var signalHoldUntil = Date.distantPast
    @ObservationIgnored private var startGeneration = 0
    /// True while a wait-for-audio session hasn't received IO callbacks recently (Mac is silent).
    private(set) var awaitingFirstAudio = false

    private init() {
        let state = StateStore().load() ?? PersistedState()
        let lib = PresetLibrary(customPresets: state.customPresets)
        library = lib
        deviceProfiles = Dictionary(state.deviceProfiles.map { ($0.deviceUID, $0) }, uniquingKeysWith: { a, _ in a })
        settings = state.settings
        let initial = state.lastPresetID.flatMap { lib.preset($0) } ?? lib.preset(BuiltInPresets.xm5WarmBassID)!
        selectedPresetID = initial.id
        working = initial

        router.onDeviceLost = { [weak self] in self?.refreshDevices() }
        deviceManager.onChange = { [weak self] in self?.refreshDevices() }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        permission = CapturePermission.current()

        devices = deviceManager.outputDevices()
        if let target = targetDevice { applyProfile(for: target) }
        pushDSP()
        startTimers()
        if !Self.snapshotMode { restartEngine() }
    }

    // MARK: Derived

    var sampleRate: Double {
        if case .running(let s) = engine { return s.sampleRate }
        return targetDevice?.sampleRate ?? 48000
    }

    var session: RouterSession? {
        if case .running(let s) = engine { return s }
        return nil
    }

    var targetDevice: AudioOutputDevice? {
        switch settings.outputSelection {
        case .followSystemDefault: devices.first(where: \.isDefaultOutput)
        case .device(let uid): devices.first { $0.uid == uid }
        }
    }

    var currentProfile: DeviceProfile? { targetDevice.flatMap { deviceProfiles[$0.uid] } }

    var indicator: RoutingIndicator {
        switch engine {
        case .stopped: return .stopped
        case .starting: return .starting
        case .failed(let why): return .unavailable(why)
        case .deviceDisconnected(let name): return .deviceDisconnected(name)
        case .running(let s):
            if stalled { return .stalled }
            if s.mode == .testSignalOnly { return .testSignalOnly }
            if awaitingFirstAudio { return .armed }
            if permission == .denied { return .permissionRequired }
            return settings.eqEnabled ? .systemWideActive : .bypassed
        }
    }

    var filterSpecs: [FilterSpec] { DSPCompiler.filters(for: working) }

    var effectivePreamp: Double {
        DSPCompiler.effectivePreamp(for: working, autoHeadroom: settings.autoHeadroom, sampleRate: sampleRate)
    }

    var latencyMs: Double? {
        guard let s = session else { return nil }
        return Double(s.estimatedLatencyFrames) / s.sampleRate * 1000
    }

    var presets: [EQPreset] { library.presets }

    // MARK: Preset editing

    func edit(_ mutate: (inout EQPreset) -> Void) {
        var p = working
        mutate(&p)
        guard p != working else { return }
        working = p
        if library.update(p) { isModified = false } else { isModified = true }
        pushDSP()
        scheduleSave()
    }

    func setGraphicGain(_ index: Int, _ value: Double) {
        edit { $0.graphicGains[index] = (min(max(value, EQPreset.gainRange.lowerBound), EQPreset.gainRange.upperBound) * 10).rounded() / 10 }
    }

    func resetEQ() {
        edit {
            $0.graphicGains = Array(repeating: 0, count: 10)
            for i in $0.parametricBands.indices { $0.parametricBands[i].gainDB = 0 }
            $0.preampDB = 0
            $0.clearBassDB = 0
        }
    }

    func addParametricBand() {
        edit {
            guard $0.parametricBands.count < EQPreset.maxParametricBands else { return }
            let used = Set($0.parametricBands.map { Int($0.frequency) })
            let f = [1500.0, 600, 6000, 150, 3000, 300, 12000, 80, 800, 4500].first { !used.contains(Int($0)) } ?? 1000
            $0.parametricBands.append(ParametricBand(type: .peaking, frequency: f, q: 1))
        }
    }

    func removeParametricBand(_ id: UUID) { edit { $0.parametricBands.removeAll { $0.id == id } } }

    /// Called after a user-initiated preset change (Music auto-EQ uses it to remember overrides).
    @ObservationIgnored var onUserPresetSelection: ((UUID) -> Void)?
    /// Set while a preset was chosen automatically (e.g. by genre); shown in the UI.
    private(set) var autoPresetReason: String?

    func selectPreset(_ id: UUID, origin: PresetOrigin = .user, reason: String? = nil) {
        guard let p = library.preset(id) else { return }
        selectedPresetID = id
        working = p
        isModified = false
        autoPresetReason = origin == .auto ? reason : nil
        if origin == .auto {
            // Automatic choices are temporary: they never overwrite the device's saved preset.
            pushDSP()
            return
        }
        onUserPresetSelection?(id)
        if let uid = targetDevice?.uid {
            var prof = deviceProfiles[uid] ?? DeviceProfile(deviceUID: uid, lastKnownName: targetDevice?.name ?? uid)
            prof.presetID = id
            deviceProfiles[uid] = prof
        }
        pushDSP()
        scheduleSave()
    }

    /// Returns to the preset saved for the current output device (ends any automatic choice).
    func restoreDevicePreset() {
        guard autoPresetReason != nil else { return }
        let id = currentProfile?.presetID ?? selectedPresetID
        autoPresetReason = nil
        if let p = library.preset(id) {
            selectedPresetID = id; working = p; isModified = false; pushDSP()
        }
    }

    func stepPreset(_ delta: Int) {
        let list = presets
        guard let i = list.firstIndex(where: { $0.id == selectedPresetID }), !list.isEmpty else { return }
        selectPreset(list[(i + delta + list.count) % list.count].id)
    }

    /// Discard unsaved edits to a factory preset.
    func revertWorking() { selectPreset(selectedPresetID) }

    @discardableResult
    func saveWorkingAsNew(named name: String) -> EQPreset {
        var p = working.copy(named: name)
        p.notes = ""
        let added = library.add(p)
        selectPreset(added.id)
        return added
    }

    func duplicatePreset(_ id: UUID) {
        if let p = library.duplicate(id) { selectPreset(p.id) }
    }

    func renamePreset(_ id: UUID, to name: String) {
        guard library.rename(id, to: name) else { return }
        if id == working.id, let p = library.preset(id) { working.name = p.name }
        scheduleSave()
    }

    func deletePreset(_ id: UUID) {
        guard library.delete(id) else { return }
        for (uid, var prof) in deviceProfiles where prof.presetID == id {
            prof.presetID = nil
            deviceProfiles[uid] = prof
        }
        if selectedPresetID == id { selectPreset(BuiltInPresets.sonyReferenceID) }
        scheduleSave()
    }

    func canModify(_ id: UUID) -> Bool { library.canDelete(id) }

    // MARK: Devices

    func refreshDevices() {
        devices = deviceManager.outputDevices()
        for d in devices where deviceProfiles[d.uid] != nil { deviceProfiles[d.uid]?.lastKnownName = d.name }
        let target = targetDevice
        switch engine {
        case .running(let s):
            if target?.uid != s.outputUID {
                if let target { applyProfile(for: target) }
                restartEngine()
            }
        case .deviceDisconnected, .failed, .stopped:
            if let target { applyProfile(for: target) }
            restartEngine()
        case .starting:
            break
        }
    }

    func assign(_ kind: DeviceKind, to device: AudioOutputDevice) {
        var prof = deviceProfiles[device.uid] ?? DeviceProfile(deviceUID: device.uid, lastKnownName: device.name)
        let wasAssigned = prof.kind
        prof.kind = kind
        // A first-time XM5 assignment gets the XM5 starting preset; later changes keep the user's choice.
        if kind.isXM5, wasAssigned != kind, prof.presetID == nil || prof.presetID == BuiltInPresets.sonyReferenceID {
            prof.presetID = BuiltInPresets.xm5WarmBassID
        }
        deviceProfiles[device.uid] = prof
        if device.uid == targetDevice?.uid, let id = prof.presetID { selectPreset(id) }
        scheduleSave()
    }

    func setPreset(_ presetID: UUID, for device: AudioOutputDevice) {
        var prof = deviceProfiles[device.uid] ?? DeviceProfile(deviceUID: device.uid, lastKnownName: device.name)
        prof.presetID = presetID
        deviceProfiles[device.uid] = prof
        if device.uid == targetDevice?.uid { selectPreset(presetID) }
        scheduleSave()
    }

    func kind(of device: AudioOutputDevice) -> DeviceKind { deviceProfiles[device.uid]?.kind ?? .unassigned }

    func makeSystemDefault(_ device: AudioOutputDevice) { deviceManager.setDefaultOutput(device.id) }

    private func applyProfile(for device: AudioOutputDevice) {
        if let id = deviceProfiles[device.uid]?.presetID, library.preset(id) != nil {
            if id != selectedPresetID || isModified { selectPreset(id) }
        } else {
            var prof = deviceProfiles[device.uid] ?? DeviceProfile(deviceUID: device.uid, lastKnownName: device.name)
            prof.presetID = selectedPresetID
            deviceProfiles[device.uid] = prof
        }
    }

    // MARK: Engine

    /// Manual restart (Retry button).
    func retryEngine() { restartEngine() }

    func restartEngine() {
        let mode: RouterMode? = settings.systemWideEnabled ? .systemWide : (generator.enabled ? .testSignalOnly : nil)
        startGeneration += 1
        let generation = startGeneration
        guard let mode else {
            routerQueue.async { [router] in router.stop() }
            engine = .stopped
            return
        }
        guard let target = targetDevice else {
            routerQueue.async { [router] in router.stop() }
            engine = .deviceDisconnected(lastDeviceName)
            return
        }
        engine = .starting
        let buffer = settings.bufferFrames
        let uid = target.uid
        // The test generator needs IO even when no app is playing.
        let waitForAudio = !generator.enabled
        awaitingFirstAudio = mode == .systemWide && waitForAudio
        routerQueue.async { [router] in
            let result = Result { try router.start(outputUID: uid, mode: mode, bufferFrames: buffer, waitForAudio: waitForAudio) }
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == self.startGeneration else { return }
                switch result {
                case .success(let s):
                    self.log.notice("engine running: mode=\(String(describing: s.mode), privacy: .public) out=\(s.outputName, privacy: .public) rate=\(s.sampleRate) buffer=\(s.bufferFrames) latencyFrames=\(s.estimatedLatencyFrames) tap=\(s.tapFormatDescription, privacy: .public)")
                    self.engine = .running(s)
                    self.lastCallbackAdvance = Date()
                    self.stalled = false
                    self.pushDSP()
                case .failure(let e):
                    self.log.error("engine failed: \(String(describing: e), privacy: .public)")
                    self.engine = .failed((e as? RouterError)?.description ?? e.localizedDescription)
                }
                self.scheduleSave()
            }
        }
    }

    func shutdown() {
        startGeneration += 1
        routerQueue.sync { router.stop() }
        saveNow()
    }

    private var lastDeviceName: String {
        if case .device(let uid) = settings.outputSelection { return deviceProfiles[uid]?.lastKnownName ?? "Selected device" }
        return "Output device"
    }

    private func pushDSP() {
        processor.setParameters(DSPCompiler.parameters(for: working, settings: settings, sampleRate: sampleRate, generator: generator))
    }

    private func settingsChanged(from old: AppSettings) {
        guard old != settings else { return }
        pushDSP()
        if old.systemWideEnabled != settings.systemWideEnabled || old.outputSelection != settings.outputSelection ||
            old.bufferFrames != settings.bufferFrames {
            if old.outputSelection != settings.outputSelection, let t = targetDevice { applyProfile(for: t) }
            restartEngine()
        }
        scheduleSave()
    }

    private func generatorChanged(from old: GeneratorSettings) {
        pushDSP()
        // The generator needs continuously running IO: an output-only session without capture, or a
        // capture session that doesn't wait for app audio.
        if old.enabled != generator.enabled { restartEngine() }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginItemMessage = nil
        } catch {
            loginItemMessage = "macOS refused: \(error.localizedDescription). Move XM5 Studio to /Applications and try again."
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if SMAppService.mainApp.status == .requiresApproval {
            loginItemMessage = "Approve XM5 Studio in System Settings › General › Login Items."
        }
    }

    // MARK: Timers

    private func startTimers() {
        meterTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readMeters() }
        }
        statusTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatus() }
        }
    }

    private func readMeters() {
        let t = processor.telemetry
        meters.peakL = t.outputPeakL; t.outputPeakL = 0
        meters.peakR = t.outputPeakR; t.outputPeakR = 0
        meters.inputPeak = t.inputPeak; t.inputPeak = 0
        meters.rmsL = t.outputRMSL; meters.rmsR = t.outputRMSR
        meters.limiterDB = t.limiterGainReductionDB
        if meters.inputPeak > 0.0003 { signalHoldUntil = Date().addingTimeInterval(0.6) }
    }

    private func updateStatus() {
        let t = processor.telemetry
        let now = Date()
        if case .running = engine {
            if t.callbackCount != lastCallbackCount {
                lastCallbackCount = t.callbackCount
                lastCallbackAdvance = now
                if stalled { stalled = false }
                if awaitingFirstAudio { awaitingFirstAudio = false }
            } else if now.timeIntervalSince(lastCallbackAdvance) > 1.5 {
                if session?.waitsForAudio == true {
                    // Expected: the HAL only runs IO while tapped apps produce audio.
                    if !awaitingFirstAudio { awaitingFirstAudio = true }
                } else if !stalled {
                    log.error("engine stalled: no IO callbacks for 1.5 s")
                    stalled = true
                }
            }
        } else if stalled { stalled = false }
        let signal = now < signalHoldUntil
        if signal != signalPresent {
            signalPresent = signal
            if signal {
                log.notice("signal detected: callbacks=\(t.callbackCount) frames=\(t.framesProcessed) eq=\(self.settings.eqEnabled) preset=\(self.working.name, privacy: .public)")
            }
        }
        let load = (t.dspLoad * 1000).rounded() / 1000
        if load != dspLoad { dspLoad = load }
        if t.dspLoadPeak != dspLoadPeak { dspLoadPeak = t.dspLoadPeak }
        if t.overloads != overloads { overloads = t.overloads }
        let p = CapturePermission.current()
        if p != permission { permission = p }
    }

    func resetDiagnostics() {
        processor.telemetry.dspLoadPeak = 0
        processor.telemetry.overloads = 0
    }

    // MARK: Persistence

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        var s = PersistedState()
        s.customPresets = library.customPresets
        s.deviceProfiles = Array(deviceProfiles.values).sorted { $0.deviceUID < $1.deviceUID }
        s.settings = settings
        s.lastPresetID = selectedPresetID
        s.lastDeviceUID = session?.outputUID ?? targetDevice?.uid
        try? store.save(s)
    }
}
