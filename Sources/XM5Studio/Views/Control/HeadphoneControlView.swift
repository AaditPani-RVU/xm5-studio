import AppKit
import SwiftUI
import XM5Control

/// Noise cancelling / ambient sound / battery for Sony headphones, over their Bluetooth control channel.
/// Independent of where the audio goes: the sound can keep flowing over the 3.5 mm cable.
struct HeadphoneControlView: View {
    var body: some View {
        ScrollView { HeadphoneControlContent() }
            .onAppear { HeadphoneModel.shared.refreshDevices() }
    }
}

/// The section's layout without the scroll container (which `ImageRenderer` can't draw for snapshots).
struct HeadphoneControlContent: View {
    private let hp = HeadphoneModel.shared

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 14) {
                ConnectionPanel(hp: hp)
                AboutPanel()
            }
            .frame(width: 400)
            NoiseControlPanel(hp: hp)
        }
    }
}

// MARK: - Connection

private struct ConnectionPanel: View {
    let hp: HeadphoneModel

    var body: some View {
        @Bindable var hp = hp
        let state = hp.state
        Panel(title: "Headphones", annotation: "BLUETOOTH CONTROL LINK", screws: true) {
            VStack(alignment: .leading, spacing: 12) {
                LCDGlass {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(hp.selectedDevice?.name ?? "No headphones selected")
                                .font(Theme.lcd(16, weight: .bold)).foregroundStyle(Theme.cyan).glow(Theme.cyan, radius: 3)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                LED(on: state == .ready, color: statusColor(state), size: 6)
                                Text(statusText(state)).font(Theme.lcd(10, weight: .bold)).foregroundStyle(statusColor(state))
                            }
                        }
                        Spacer()
                        BatteryReadout(battery: hp.session?.battery)
                    }
                }

                if !hp.devices.isEmpty {
                    Picker("Headphones", selection: Binding(get: { hp.selectedAddress ?? "" },
                                                            set: { hp.selectedAddress = $0.isEmpty ? nil : $0 })) {
                        ForEach(hp.devices) { d in
                            Text(d.name + (d.isConnected ? "  ·  connected" : "")).tag(d.address)
                        }
                    }
                }

                HStack(spacing: 8) {
                    switch state {
                    case .idle, .failed:
                        Button { hp.connect() } label: { Label("Connect", systemImage: "link") }
                            .buttonStyle(HardwareButtonStyle(lit: true, compact: true))
                            .disabled(hp.selectedAddress == nil)
                    case .connecting, .handshaking:
                        ProgressView().controlSize(.small)
                        Text("Connecting…").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        Button("Cancel") { hp.disconnect() }.buttonStyle(HardwareButtonStyle(compact: true))
                    case .ready:
                        Button { hp.disconnect() } label: { Label("Disconnect", systemImage: "link.badge.plus") }
                            .buttonStyle(HardwareButtonStyle(compact: true))
                    }
                    Button { hp.refreshDevices() } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                        .buttonStyle(HardwareButtonStyle(compact: true))
                    Spacer()
                }

                Toggle("Connect automatically when the headphones are available", isOn: $hp.autoConnect)
                    .toggleStyle(.switch).controlSize(.small)

                if case .failed(let message) = state {
                    ControlNote(icon: "exclamationmark.triangle", text: message)
                }
                if hp.bluetoothAccess == .denied {
                    ControlNote(icon: "lock", text: "Bluetooth access is turned off for XM5 Studio.")
                    Button("Open Bluetooth Privacy Settings") { NSWorkspace.shared.open(BluetoothAccess.settingsURL) }
                        .buttonStyle(HardwareButtonStyle(compact: true))
                } else if hp.devices.isEmpty {
                    ControlNote(icon: "headphones", text: "No paired Bluetooth devices found. Pair the headphones in System Settings › Bluetooth first, then press Rescan.")
                }
            }
        }
    }

    private func statusText(_ s: HeadphoneSession.State) -> String {
        switch s {
        case .idle: "NOT CONNECTED"
        case .connecting: "OPENING CHANNEL"
        case .handshaking: "HANDSHAKING"
        case .ready: "CONNECTED"
        case .failed: "CONNECTION FAILED"
        }
    }

    private func statusColor(_ s: HeadphoneSession.State) -> Color {
        switch s {
        case .ready: Theme.lcdGreen
        case .failed: Theme.violet
        case .connecting, .handshaking: Theme.cyan
        case .idle: Theme.graphiteLight
        }
    }
}

private struct BatteryReadout: View {
    var battery: BatteryStatus?

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            InstrumentLabel("Battery", size: 7, color: Theme.textTertiary)
            HStack(spacing: 5) {
                if battery?.charging == .charging { Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(Theme.lcdGreen) }
                Text(battery.map { "\($0.percent)%" } ?? "--")
                    .font(Theme.lcd(20, weight: .bold)).foregroundStyle(color).monospacedDigit()
            }
            .glow(color, radius: 3, active: battery != nil)
        }
    }

    private var color: Color {
        guard let b = battery else { return Theme.graphiteLight }
        return b.percent <= 15 && b.charging != .charging ? Theme.violet : Theme.cyan
    }
}

// MARK: - Noise control

private struct NoiseControlPanel: View {
    let hp: HeadphoneModel

    var body: some View {
        let session = hp.session
        let noise = session?.noise
        let enabled = session?.canControlNoise ?? false

        Panel(title: "Noise control", annotation: enabled ? "LIVE · CHANGES APPLY TO THE HEADPHONES" : nil, screws: true) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    ForEach(modes, id: \.0) { mode, title, symbol in
                        ModeTile(title: title, symbol: symbol, selected: noise?.mode == mode, enabled: enabled && !(mode == .noiseCancelling && session?.noiseVariant == .ambientOnly)) {
                            session?.setMode(mode)
                        }
                    }
                }

                AmbientControls(session: session, active: enabled && noise?.mode == .ambient)

                if let hint = hint(session) {
                    ControlNote(icon: "info.circle", text: hint)
                }
            }
        }
    }

    private let modes: [(NoiseMode, String, String)] = [
        (.noiseCancelling, "Noise cancelling", "waveform.slash"),
        (.ambient, "Ambient sound", "ear"),
        (.off, "Off", "circle.slash"),
    ]

    private func hint(_ session: HeadphoneSession?) -> String? {
        guard let session else { return "Connect to your headphones to switch noise cancelling and ambient sound from here." }
        switch session.state {
        case .ready:
            if session.noiseControlUnsupported { return "These headphones are connected but didn't report noise-control settings. Battery is still shown." }
            return nil
        case .failed: return "Not connected."
        case .idle: return "Connect to your headphones to switch noise cancelling and ambient sound from here."
        case .connecting, .handshaking: return "Talking to the headphones…"
        }
    }
}

private struct ModeTile: View {
    var title: String
    var symbol: String
    var selected: Bool
    var enabled: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(selected ? Theme.white : Theme.ice.opacity(0.7))
                    .glow(Theme.cyan, radius: 6, active: selected)
                HStack(spacing: 6) {
                    LED(on: selected, color: Theme.cyan, size: 5)
                    Text(title).font(.system(size: 12, weight: .semibold))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 92)
        }
        .buttonStyle(HardwareButtonStyle(lit: selected))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct AmbientControls: View {
    let session: HeadphoneSession?
    var active: Bool
    @ViewState private var dragging = false
    @ViewState private var draft = 10.0

    var body: some View {
        let level = session?.noise?.ambientLevel ?? 10
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                InstrumentLabel("Ambient level", size: 8)
                Spacer()
                Text("\(dragging ? Int(draft) : level) / 20").font(Theme.lcd(13, weight: .bold)).foregroundStyle(active ? Theme.cyan : Theme.graphiteLight)
            }
            Slider(value: Binding(get: { dragging ? draft : Double(level) },
                                  set: { v in
                                      draft = v
                                      send(level: Int(v.rounded()), changing: dragging)
                                  }),
                   in: Double(NoiseControlSettings.ambientLevelRange.lowerBound)...Double(NoiseControlSettings.ambientLevelRange.upperBound),
                   step: 1,
                   onEditingChanged: { editing in
                       if editing { draft = Double(level) }
                       dragging = editing
                       session?.suppressNoiseNotifications = editing
                       if !editing { send(level: Int(draft.rounded()), changing: false) }   // commit
                   })
                .controlSize(.small)
            HStack {
                InstrumentLabel("Quiet", size: 7, color: Theme.textTertiary)
                Spacer()
                InstrumentLabel("Full awareness", size: 7, color: Theme.textTertiary)
            }
            Toggle("Focus on voice", isOn: Binding(get: { session?.noise?.voiceFocus ?? false },
                                                   set: { v in
                                                       guard var s = session?.noise else { return }
                                                       s.voiceFocus = v
                                                       session?.apply(s)
                                                   }))
                .toggleStyle(.switch).controlSize(.small)
            Text("Lets in more of the world around you, tuned for speech like announcements and conversation.")
                .font(.system(size: 10.5)).foregroundStyle(Theme.textTertiary)
        }
        .disabled(!active)
        .opacity(active ? 1 : 0.45)
    }

    private func send(level: Int, changing: Bool) {
        guard var s = session?.noise else { return }
        s.ambientLevel = level
        session?.apply(s, changing: changing)
    }
}

// MARK: - About

private struct AboutPanel: View {
    var body: some View {
        Panel(title: "How this works") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Sony's Headphones Connect app isn't available for macOS, so XM5 Studio speaks the headphones' own Bluetooth control protocol directly.")
                Text("This is only a control channel. Your audio can keep playing over the 3.5 mm cable while noise cancelling is adjusted here.")
                Text("The headphones allow one controller at a time. If connecting fails, quit Headphones Connect on your phone.")
            }
            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ControlNote: View {
    var icon: String
    var text: String
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(Theme.cyan).padding(.top, 1)
            Text(text).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
