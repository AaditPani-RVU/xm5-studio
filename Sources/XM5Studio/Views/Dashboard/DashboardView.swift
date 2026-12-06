import SwiftUI
import XM5Audio
import XM5Core

struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @ViewState private var dialIndex = 0

    var body: some View {
        @Bindable var model = model
        let device = model.targetDevice
        let kind = model.currentProfile?.kind ?? .unassigned

        HStack(alignment: .top, spacing: 14) {
            // Device hero.
            Panel(title: "Output device", annotation: device.map { "\($0.transport.displayName.uppercased()) · \($0.outputChannels) CH" }, screws: true) {
                VStack(spacing: 10) {
                    HeadphoneIllustration(model: model, kind: kind,
                                          wired: kind == .xm5Wired || (device?.isHeadphoneJack ?? false),
                                          bluetooth: device?.transport.isBluetooth ?? false,
                                          active: model.indicator.isProcessing || model.indicator == .bypassed)
                        .frame(height: 250)
                    LCDGlass {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(kind.isXM5 ? "WH-1000XM5" : (device?.name ?? "No output"))
                                    .font(Theme.lcd(17, weight: .bold)).foregroundStyle(Theme.cyan).glow(Theme.cyan, radius: 3)
                                Text(device.map { kind.isXM5 ? "via \($0.name)" : $0.manufacturer } ?? "Connect headphones to begin")
                                    .font(Theme.lcd(10)).foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                InstrumentLabel(kind.displayName, size: 7.5, color: kind.isXM5 ? Theme.lcdGreen : Theme.textTertiary)
                                HStack(spacing: 5) {
                                    LED(on: device?.isAlive ?? false, color: Theme.lcdGreen, size: 6)
                                    Text(device == nil ? "DISCONNECTED" : "CONNECTED").font(Theme.lcd(9, weight: .bold)).foregroundStyle(Theme.ice)
                                }
                            }
                        }
                    }
                    if let device, kind == .unassigned, device.isHeadphoneJack || device.nameSuggestsXM5 {
                        AssignPrompt(device: device)
                    } else if kind == .xm5Bluetooth {
                        Advisory(icon: "exclamationmark.triangle", text: "Turn off the equalizer in Sony's Headphones Connect app so two EQ curves aren't stacked. XM5 Studio can't read or change the headphones' internal EQ.")
                    } else if kind == .xm5Wired {
                        Advisory(icon: "cable.connector", text: "Over the cable, the Sony app's EQ doesn't apply, so XM5 Studio is the only EQ in the path. Tune with the headphones in the power/noise-cancelling state you actually listen in; on vs. off sounds different.")
                    }
                }
            }
            .frame(width: 400)

            VStack(spacing: 14) {
                // Readouts.
                Panel(title: "Status", annotation: model.session?.tapFormatDescription) {
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        GridRow {
                            Readout(label: "Sample rate", digits: Fmt.rate(model.sampleRate), unit: "kHz")
                            Readout(label: "Preamp (applied)", digits: Fmt.db(model.effectivePreamp), unit: "dB")
                            Readout(label: "Clear Bass", digits: Fmt.db(model.working.clearBassDB), unit: "dB")
                            Readout(label: "Latency", digits: model.latencyMs.map { String(format: "%.1f", $0) } ?? "--", unit: "ms")
                        }
                    }
                    HStack(spacing: 16) {
                        StatusLamp(label: "EQ", on: model.settings.eqEnabled, onText: "ENABLED", offText: "BYPASSED")
                        StatusLamp(label: "Routing", on: model.indicator.isProcessing || model.indicator == .bypassed || model.indicator == .armed,
                                   onText: model.indicator == .armed ? "ARMED" : "SYSTEM-WIDE",
                                   offText: model.indicator == .testSignalOnly ? "TEST ONLY" : "OFF")
                        SignalLamp()
                        Spacer()
                        Button(model.settings.systemWideEnabled ? "Stop processing" : "Start system-wide EQ") {
                            model.settings.systemWideEnabled.toggle()
                        }
                        .buttonStyle(HardwareButtonStyle(lit: !model.settings.systemWideEnabled, compact: true))
                    }
                    if case .failed = model.engine { EngineProblem() }
                    else if model.indicator == .permissionRequired || model.indicator == .stalled { EngineProblem() }
                }

                HStack(alignment: .top, spacing: 14) {
                    Panel(title: "Response", annotation: model.working.mode == .graphic ? "10-BAND GRAPHIC" : "PARAMETRIC") {
                        ResponseCurveView(filters: model.filterSpecs, sampleRate: model.sampleRate, dbRange: 12,
                                          dimmed: !model.settings.eqEnabled)
                            .frame(height: 196)
                            .onTapGesture { model.section = .equalizer }
                    }
                    Panel(title: "Preset select", annotation: "JOG") {
                        VStack(spacing: 10) {
                            LCDGlass(padding: EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)) {
                                VStack(spacing: 2) {
                                    Text(String(format: "%02d / %02d", dialIndex + 1, model.presets.count))
                                        .font(Theme.lcd(9)).foregroundStyle(Theme.textTertiary)
                                    Text(model.presets.indices.contains(dialIndex) ? model.presets[dialIndex].name : "—")
                                        .font(Theme.lcd(12, weight: .bold)).foregroundStyle(Theme.cyan).lineLimit(1)
                                        .glow(Theme.cyan, radius: 3)
                                }
                                .frame(width: 150)
                            }
                            JogDial(count: model.presets.count, index: $dialIndex, size: 112) {
                                if model.presets.indices.contains(dialIndex) { model.selectPreset(model.presets[dialIndex].id) }
                            }
                            Text("Drag to scroll · click to load").font(.system(size: 9)).foregroundStyle(Theme.textTertiary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .frame(width: 210)
                }

                Panel(title: "Quick presets") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.presets) { p in
                                Button { model.selectPreset(p.id) } label: {
                                    HStack(spacing: 6) {
                                        LED(on: p.id == model.selectedPresetID, color: Theme.cyan, size: 5)
                                        Text(p.name)
                                    }
                                }
                                .buttonStyle(HardwareButtonStyle(lit: p.id == model.selectedPresetID, compact: true))
                            }
                        }
                    }
                }
            }
        }
        .onAppear { dialIndex = model.presets.firstIndex { $0.id == model.selectedPresetID } ?? 0 }
        .onChange(of: model.selectedPresetID) { _, id in dialIndex = model.presets.firstIndex { $0.id == id } ?? dialIndex }
    }
}

private struct Readout: View {
    var label: String
    var digits: String
    var unit: String
    var body: some View {
        LCDGlass(padding: EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10)) {
            VStack(alignment: .leading, spacing: 6) {
                InstrumentLabel(label, size: 7, color: Theme.textTertiary)
                HStack(alignment: .lastTextBaseline, spacing: 5) {
                    SevenSegment(text: digits, height: 22)
                    Text(unit).font(Theme.lcd(9)).foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct StatusLamp: View {
    var label: String
    var on: Bool
    var onText: String
    var offText: String
    var body: some View {
        HStack(spacing: 7) {
            LED(on: on, color: Theme.lcdGreen, size: 8)
            VStack(alignment: .leading, spacing: 1) {
                InstrumentLabel(label, size: 7, color: Theme.textTertiary)
                Text(on ? onText : offText).font(Theme.lcd(10, weight: .bold)).foregroundStyle(on ? Theme.ice : Theme.graphiteLight)
            }
        }
    }
}

private struct SignalLamp: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        StatusLamp(label: "Signal", on: model.signalPresent, onText: "AUDIO PRESENT", offText: "SILENT")
    }
}

struct AssignPrompt: View {
    @Environment(AppModel.self) private var model
    var device: AudioOutputDevice
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(device.isHeadphoneJack
                 ? "Is this your WH-1000XM5 on the 3.5 mm cable? macOS only sees “\(device.name)”, so it can't identify the headphones itself."
                 : "This Bluetooth device reports the name “\(device.name)”. Confirm it is your WH-1000XM5?")
                .font(.system(size: 11)).foregroundStyle(Theme.ice).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(device.isHeadphoneJack ? "Yes, XM5 wired" : "Yes, XM5 Bluetooth") {
                    model.assign(device.isHeadphoneJack ? .xm5Wired : .xm5Bluetooth, to: device)
                }
                .buttonStyle(HardwareButtonStyle(lit: true, compact: true))
                Button("Other headphones") { model.assign(.otherHeadphones, to: device) }
                    .buttonStyle(HardwareButtonStyle(compact: true))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.electric.opacity(0.12)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.electric.opacity(0.35))))
    }
}

struct Advisory: View {
    var icon: String
    var text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Theme.cyan).font(.system(size: 12))
            Text(text).font(.system(size: 11)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.03)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.chrome.opacity(0.12))))
    }
}

struct EngineProblem: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.octagon").foregroundStyle(Theme.violet)
            VStack(alignment: .leading, spacing: 6) {
                Text(model.indicator.detail).font(.system(size: 11)).foregroundStyle(Theme.ice).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if model.indicator == .permissionRequired || model.permission != .authorized {
                        Button("Open Privacy Settings") { CapturePermission.openSystemSettings() }
                            .buttonStyle(HardwareButtonStyle(compact: true))
                    }
                    Button("Retry") { model.retryEngine() }.buttonStyle(HardwareButtonStyle(lit: true, compact: true))
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.violet.opacity(0.1)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.violet.opacity(0.35))))
    }
}
