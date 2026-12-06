import SwiftUI
import XM5Core
import XM5DSP

struct EqualizerView: View {
    @Environment(AppModel.self) private var model
    @ViewState private var selectedBand: UUID?

    var body: some View {
        @Bindable var model = model
        let p = model.working

        VStack(spacing: 14) {
            // Header controls.
            HStack(spacing: 12) {
                SegmentedSwitch(selection: Binding(get: { p.mode }, set: { m in model.edit { $0.mode = m } }),
                                options: EQMode.allCases.map { ($0, $0.displayName) })
                Spacer()
                PresetHeader()
            }

            // Response curve.
            Panel(title: "Frequency response", annotation: "\(Fmt.rate(model.sampleRate)) kHz · ANALYTIC · PREAMP \(Fmt.db(model.effectivePreamp)) dB") {
                ResponseCurveView(filters: model.filterSpecs, sampleRate: model.sampleRate, dbRange: 15,
                                  nodes: nodes(for: p), selectedNode: selectedNodeIndex(p),
                                  dimmed: !model.settings.eqEnabled,
                                  onDragNode: { id, f, g in dragNode(id, f, g) },
                                  onSelectNode: { id in
                                      if p.mode == .parametric, p.parametricBands.indices.contains(id) { selectedBand = p.parametricBands[id].id }
                                  })
                    .frame(minHeight: 110, maxHeight: 170)
            }

            HStack(alignment: .top, spacing: 14) {
                if p.mode == .graphic { GraphicBands() } else { ParametricBands(selected: $selectedBand) }
                MasterStrip()
            }
        }
    }

    private func nodes(for p: EQPreset) -> [CurveNode] {
        switch p.mode {
        case .graphic:
            return EQPreset.graphicFrequencies.enumerated().map {
                CurveNode(id: $0.offset, frequency: $0.element, gainDB: p.graphicGains[$0.offset], enabled: true, label: "")
            }
        case .parametric:
            return p.parametricBands.enumerated().map { i, b in
                let y = b.type.usesGain ? b.gainDB : 0
                return CurveNode(id: i, frequency: b.frequency, gainDB: y, enabled: b.enabled, label: "\(i + 1)")
            }
        }
    }

    private func selectedNodeIndex(_ p: EQPreset) -> Int? {
        guard p.mode == .parametric, let s = selectedBand else { return nil }
        return p.parametricBands.firstIndex { $0.id == s }
    }

    private func dragNode(_ id: Int, _ f: Double, _ g: Double) {
        switch model.working.mode {
        case .graphic:
            model.setGraphicGain(id, g)
        case .parametric:
            model.edit {
                guard $0.parametricBands.indices.contains(id) else { return }
                $0.parametricBands[id].frequency = (f).rounded()
                if $0.parametricBands[id].type.usesGain { $0.parametricBands[id].gainDB = (g * 10).rounded() / 10 }
            }
        }
    }
}

struct PresetHeader: View {
    @Environment(AppModel.self) private var model
    @ViewState private var showSave = false

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(model.presets) { p in
                    Button(p.name) { model.selectPreset(p.id) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.stack.3d.up").font(.system(size: 11))
                    Text(model.working.name + (model.isModified ? " (edited)" : "")).font(.system(size: 12, weight: .semibold))
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.3)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.chrome.opacity(0.2))))

            if model.isModified {
                Button("Revert") { model.revertWorking() }.buttonStyle(HardwareButtonStyle(compact: true))
            }
            Button("Save as…") { showSave = true }.buttonStyle(HardwareButtonStyle(lit: model.isModified, compact: true))
            Button("Reset") { model.resetEQ() }.buttonStyle(HardwareButtonStyle(compact: true))
                .help("Set all bands, preamp and Clear Bass to 0 dB (⇧⌘R)")
        }
        .sheet(isPresented: $showSave) {
            NameSheet(title: "Save preset as", initial: model.working.isBuiltIn ? "\(model.working.name) Custom" : "\(model.working.name) Copy", confirm: "Save") {
                model.saveWorkingAsNew(named: $0)
            }
        }
    }
}

// MARK: - Graphic

struct GraphicBands: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Panel(title: "10-band graphic equaliser", annotation: "Q 1.41 · ±12 dB · ⌥-DRAG FINE · DOUBLE-CLICK = 0") {
            HStack(alignment: .top, spacing: 0) {
                // Scale.
                VStack(alignment: .trailing) {
                    ForEach(["+12", "+6", "0", "-6", "-12"], id: \.self) { t in
                        Text(t).font(Theme.lcd(8)).foregroundStyle(Theme.textTertiary)
                        if t != "-12" { Spacer() }
                    }
                }
                .frame(width: 24, height: 170)
                .padding(.top, 34)

                ForEach(0..<10, id: \.self) { i in
                    let gain = model.working.graphicGains[i]
                    VStack(spacing: 8) {
                        LCDGlass(cornerRadius: 5, padding: EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)) {
                            Text(Fmt.db(gain)).font(Theme.lcd(10, weight: .bold)).monospacedDigit()
                                .foregroundStyle(gain == 0 ? Theme.textSecondary : Theme.cyan)
                                .frame(width: 38)
                        }
                        VerticalFader(value: Binding(get: { gain }, set: { model.setGraphicGain(i, $0) }),
                                      label: "\(Fmt.hzLong(EQPreset.graphicFrequencies[i])) gain", height: 176)
                            .frame(width: 52)
                        Text(Fmt.hz(EQPreset.graphicFrequencies[i])).font(Theme.lcd(11, weight: .semibold)).foregroundStyle(Theme.ice)
                        InstrumentLabel("Hz", size: 6.5, color: Theme.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

// MARK: - Parametric

struct ParametricBands: View {
    @Environment(AppModel.self) private var model
    @Binding var selected: UUID?

    var body: some View {
        let bands = model.working.parametricBands
        Panel(title: "Parametric bands", annotation: "\(bands.count)/\(EQPreset.maxParametricBands) · DRAG NODES ON THE CURVE") {
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(bands.enumerated()), id: \.element.id) { i, band in
                        BandStrip(index: i, band: band, selected: selected == band.id)
                            .onTapGesture { selected = band.id }
                    }
                    Button { model.addParametricBand() } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "plus").font(.system(size: 18, weight: .semibold))
                            Text("Add band").font(.system(size: 11, weight: .semibold))
                        }
                        .frame(width: 92, height: 236)
                    }
                    .buttonStyle(HardwareButtonStyle())
                    .disabled(bands.count >= EQPreset.maxParametricBands)
                }
                .padding(.bottom, 6)
            }
        }
    }
}

struct BandStrip: View {
    @Environment(AppModel.self) private var model
    var index: Int
    var band: ParametricBand
    var selected: Bool

    private func update(_ f: @escaping (inout ParametricBand) -> Void) {
        model.edit { p in
            guard let i = p.parametricBands.firstIndex(where: { $0.id == band.id }) else { return }
            f(&p.parametricBands[i])
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("\(index + 1)").font(Theme.lcd(12, weight: .bold)).foregroundStyle(Theme.cyan)
                Spacer()
                Button { update { $0.enabled.toggle() } } label: { LED(on: band.enabled, color: Theme.lcdGreen, size: 8) }
                    .buttonStyle(.plain).help(band.enabled ? "Disable band" : "Enable band")
                    .accessibilityLabel("Band \(index + 1) enabled").accessibilityValue(band.enabled ? "On" : "Off")
                Button { model.removeParametricBand(band.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain).help("Remove band").accessibilityLabel("Remove band \(index + 1)")
            }
            Picker("Type", selection: Binding(get: { band.type }, set: { t in update { $0.type = t } })) {
                ForEach(FilterType.allCases) { Text($0.displayName).tag($0) }
            }
            .labelsHidden()
            .controlSize(.small)

            RotaryKnob(value: Binding(get: { log10(band.frequency) }, set: { v in update { $0.frequency = pow(10, v).rounded() } }),
                       range: log10(20)...log10(20000), defaultValue: 3, label: "Freq", size: 50,
                       format: { Fmt.hz(pow(10, $0)) }, unit: "Hz")
            RotaryKnob(value: Binding(get: { band.gainDB }, set: { v in update { $0.gainDB = v } }),
                       range: -12...12, label: band.type.usesGain ? "Gain" : "Gain n/a", size: 50,
                       accent: band.type.usesGain ? Theme.electric : Theme.graphiteLight)
                .disabled(!band.type.usesGain)
                .opacity(band.type.usesGain ? 1 : 0.45)
            RotaryKnob(value: Binding(get: { band.q }, set: { v in update { $0.q = max(0.1, v) } }),
                       range: 0.1...10, defaultValue: 0.707, label: "Q", size: 50,
                       format: { String(format: "%.2f", $0) }, unit: "")
        }
        .padding(10)
        .frame(width: 112)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Theme.electric.opacity(0.14) : Color.black.opacity(0.18))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Theme.electric.opacity(0.6) : Theme.chrome.opacity(0.12), lineWidth: 1))
        }
        .opacity(band.enabled ? 1 : 0.6)
    }
}

// MARK: - Master strip

struct MasterStrip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Panel(title: "Master", screws: true) {
            VStack(spacing: 11) {
                RotaryKnob(value: Binding(get: { model.working.clearBassDB }, set: { v in model.edit { $0.clearBassDB = v } }),
                           range: EQPreset.clearBassRange, label: "Clear Bass", size: 80, accent: Theme.cyan)
                    .help("Low shelf at 105 Hz with a subsonic guard below 18 Hz while boosting. Not a volume increase.")
                RotaryKnob(value: Binding(get: { model.working.preampDB }, set: { v in model.edit { $0.preampDB = v } }),
                           range: EQPreset.preampRange, label: "Preamp", size: 68)
                VStack(alignment: .leading, spacing: 8) {
                    LEDToggle(isOn: $model.settings.autoHeadroom, title: "Auto headroom")
                        .help("Lowers the preamp by the curve's highest boost so the EQ can't push the signal into the limiter.")
                    LEDToggle(isOn: $model.settings.limiterEnabled, title: "Limiter −0.3 dB")
                        .help("Peak limiter that prevents digital clipping. When off, the output is hard-clamped at 0 dBFS.")
                }
                LCDGlass(padding: EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)) {
                    VStack(alignment: .leading, spacing: 3) {
                        InstrumentLabel("Applied preamp", size: 7, color: Theme.textTertiary)
                        Text("\(Fmt.db(model.effectivePreamp)) dB").font(Theme.lcd(13, weight: .bold)).foregroundStyle(Theme.cyan)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(width: 176)
    }
}
