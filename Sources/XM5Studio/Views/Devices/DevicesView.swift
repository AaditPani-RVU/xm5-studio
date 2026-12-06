import SwiftUI
import XM5Audio
import XM5Core

struct DevicesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 14) {
            Panel(title: "Processing output", annotation: "WHERE XM5 STUDIO PLAYS THE PROCESSED AUDIO") {
                HStack(spacing: 12) {
                    Picker("Output", selection: $model.settings.outputSelection) {
                        Text("Follow macOS default output").tag(OutputSelection.followSystemDefault)
                        Divider()
                        ForEach(model.devices) { d in Text(d.displayName).tag(OutputSelection.device(uid: d.uid)) }
                    }
                    .frame(maxWidth: 360)
                    Spacer()
                    Text("Each device remembers its own profile and preset. Switching devices loads it instantly.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }
            }
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(model.devices) { d in DeviceRow(device: d) }
                    if model.devices.isEmpty {
                        Text("No output devices found.").foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
    }
}

struct DeviceRow: View {
    @Environment(AppModel.self) private var model
    var device: AudioOutputDevice

    var body: some View {
        let kind = model.kind(of: device)
        let isTarget = model.targetDevice?.uid == device.uid
        let processing = model.session?.outputUID == device.uid
        Panel {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: icon(kind))
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(isTarget ? Theme.cyan : Theme.ice.opacity(0.6))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.black.opacity(0.3)))
                    .glow(Theme.cyan, radius: 6, active: isTarget)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(device.displayName).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.white)
                        if device.isDefaultOutput { Tag(text: "macOS default", color: Theme.electric) }
                        if processing { Tag(text: "Processing", color: Theme.lcdGreen) }
                    }
                    HStack(spacing: 14) {
                        Spec(k: "Type", v: device.transport.displayName)
                        Spec(k: "Rate", v: "\(Fmt.rate(device.sampleRate)) kHz")
                        Spec(k: "Ch", v: "\(device.outputChannels)")
                        Spec(k: "Status", v: device.isAlive ? "Connected" : "Unavailable")
                        Spec(k: "UID", v: device.uid)
                    }
                    if device.isHeadphoneJack && kind == .unassigned {
                        Text("This is the Mac's 3.5 mm headphone jack. macOS can't tell which headphones are plugged in, so mark it as your XM5 if it is.")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.cyan)
                    } else if device.nameSuggestsXM5 && kind == .unassigned {
                        Text("The device name matches “WH-1000XM5”. Confirm it below before XM5 profiles are applied.")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.cyan)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    Picker("Profile", selection: Binding(get: { kind }, set: { model.assign($0, to: device) })) {
                        ForEach(DeviceKind.allCases) { Text($0.displayName).tag($0) }
                    }
                    .frame(width: 250)
                    Picker("Preset", selection: Binding(get: { model.deviceProfiles[device.uid]?.presetID ?? BuiltInPresets.sonyReferenceID },
                                                        set: { model.setPreset($0, for: device) })) {
                        ForEach(model.presets) { Text($0.name).tag($0.id) }
                    }
                    .frame(width: 250)
                    HStack(spacing: 6) {
                        if !device.isDefaultOutput {
                            Button("Make macOS default") { model.makeSystemDefault(device) }
                                .buttonStyle(HardwareButtonStyle(compact: true))
                        }
                        if model.settings.outputSelection != .device(uid: device.uid) {
                            Button("Process to this device") { model.settings.outputSelection = .device(uid: device.uid) }
                                .buttonStyle(HardwareButtonStyle(compact: true))
                        }
                    }
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isTarget ? Theme.cyan.opacity(0.45) : .clear, lineWidth: 1))
    }

    private func icon(_ kind: DeviceKind) -> String {
        switch kind {
        case .xm5Wired, .xm5Bluetooth, .otherHeadphones: return "headphones"
        case .speakers: return "hifispeaker"
        case .unassigned:
            if device.isHeadphoneJack { return "headphones" }
            if device.transport.isBluetooth { return "dot.radiowaves.left.and.right" }
            return "speaker.wave.2"
        }
    }
}

private struct Tag: View {
    var text: String
    var color: Color
    var body: some View {
        Text(text.uppercased()).font(Theme.label(7)).tracking(1)
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().strokeBorder(color.opacity(0.6), lineWidth: 0.8))
    }
}

private struct Spec: View {
    var k: String
    var v: String
    var body: some View {
        HStack(spacing: 4) {
            InstrumentLabel(k, size: 7, color: Theme.textTertiary)
            Text(v).font(Theme.lcd(10)).foregroundStyle(Theme.ice).lineLimit(1)
        }
    }
}
