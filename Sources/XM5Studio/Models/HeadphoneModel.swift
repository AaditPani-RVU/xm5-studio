import Foundation
import IOBluetooth
import Observation
import XM5Control

/// App-level owner of the headphone control link (ANC / ambient sound / battery over Bluetooth).
/// Deliberately separate from `AppModel` and the audio engine: it never touches audio routing,
/// so it works whether sound reaches the headphones over the cable or over Bluetooth.
@MainActor @Observable
final class HeadphoneModel {
    static let shared = HeadphoneModel()

    private(set) var devices: [PairedHeadphone] = []
    private(set) var session: HeadphoneSession?

    var selectedAddress: String? {
        didSet {
            guard selectedAddress != oldValue else { return }
            UserDefaults.standard.set(selectedAddress, forKey: Keys.address)
            if oldValue != nil { teardownSession() }
        }
    }
    var autoConnect: Bool {
        didSet {
            UserDefaults.standard.set(autoConnect, forKey: Keys.autoConnect)
            autoConnect ? startWatching() : stopWatching()
        }
    }

    private enum Keys {
        static let address = "headphones.address"
        static let autoConnect = "headphones.autoConnect"
    }

    private var watchTask: Task<Void, Never>?

    private init() {
        selectedAddress = UserDefaults.standard.string(forKey: Keys.address)
        autoConnect = UserDefaults.standard.bool(forKey: Keys.autoConnect)
    }

    // MARK: Derived

    var selectedDevice: PairedHeadphone? { devices.first { $0.address == selectedAddress } }
    var state: HeadphoneSession.State { session?.state ?? .idle }
    var isLive: Bool { state == .ready }
    var bluetoothAccess: BluetoothAccess.Status { BluetoothAccess.status }

    // MARK: Snapshot / demo

    /// `--snapshot` mode only: never touch real Bluetooth, drive the UI from a simulated pair of headphones.
    static var suppressHardware = false

    func installSimulatedSession(mode: NoiseMode = .ambient) {
        let sim = SimulatedHeadphones()
        sim.state = NoiseControlSettings(mode: mode, ambientLevel: 14, voiceFocus: true)
        devices = [PairedHeadphone(address: "00-00-00-00-00-00", name: "WH-1000XM5", isConnected: true, looksLikeSony: true)]
        selectedAddress = devices[0].address
        session = HeadphoneSession(transport: sim)
        session?.connect()
    }

    // MARK: Actions

    /// Called at launch. Never prompts for Bluetooth access unless the user already opted in to auto-connect.
    func startIfNeeded() {
        guard autoConnect, selectedAddress != nil else { return }
        startWatching()
    }

    func refreshDevices() {
        guard !Self.suppressHardware else { return }
        devices = PairedHeadphones.list()
        if selectedAddress == nil || selectedDevice == nil {
            // Pre-select the obvious candidate, but don't connect until the user asks.
            if let xm5 = devices.first(where: { $0.name.localizedCaseInsensitiveContains("1000XM5") }) ?? devices.first(where: \.looksLikeSony) {
                selectedAddress = xm5.address
            }
        }
    }

    func connect() {
        guard let address = selectedAddress else { return }
        if session == nil {
            session = HeadphoneSession(transport: BluetoothRFCOMMTransport(address: address))
        }
        session?.connect()
    }

    func disconnect() {
        session?.disconnect()
    }

    func shutdown() {
        stopWatching()
        session?.disconnect()
    }

    private func teardownSession() {
        session?.disconnect()
        session = nil
    }

    // MARK: Auto-connect

    /// While enabled, reconnect shortly after the headphones show up as connected to this Mac.
    private func startWatching() {
        guard watchTask == nil else { return }
        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.watchTick()
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    private func stopWatching() {
        watchTask?.cancel()
        watchTask = nil
    }

    private func watchTick() {
        guard autoConnect, let address = selectedAddress else { return }
        switch state {
        case .idle, .failed:
            // Only try when macOS already has a Bluetooth link to them: don't page a powered-off device.
            if IOBluetoothDevice(addressString: address)?.isConnected() == true { connect() }
        default: break
        }
    }
}
