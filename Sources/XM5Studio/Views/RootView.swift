import SwiftUI
import XM5Core

struct RootView: View {
    @Environment(AppModel.self) private var model
    @ViewState private var showSaveAs = false

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 214)
                .drawingGroup()   // mostly static chrome: flatten to one layer so animation frames don't re-diff it
            VStack(spacing: 14) {
                StatusHeader().drawingGroup()
                ZStack {
                    switch model.section {
                    case .dashboard: DashboardView()
                    case .equalizer: EqualizerView()
                    case .presets: PresetsView()
                    case .music: NowPlayingView()
                    case .library: LibraryView()
                    case .playlists: PlaylistsView()
                    case .statistics: StatisticsView()
                    case .analyzer: AnalyzerView()
                    case .devices: DevicesView()
                    case .settings: SettingsView()
                    case .headphones: HeadphoneControlView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .transition(.opacity)
                MonitorDock()
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 16)
        }
        .frame(minWidth: 1160, minHeight: 800)
        .background(StudioBackground())
        .onReceive(NotificationCenter.default.publisher(for: .savePresetAs)) { _ in showSaveAs = true }
        .sheet(isPresented: $showSaveAs) {
            NameSheet(title: "Save preset as", initial: model.working.isBuiltIn ? "\(model.working.name) Custom" : "\(model.working.name) Copy",
                      confirm: "Save") { model.saveWorkingAsNew(named: $0) }
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            // Logo plate.
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("XM5")
                        .font(.system(size: 30, weight: .heavy).width(.expanded))
                        .foregroundStyle(LinearGradient(colors: [Theme.white, Theme.chrome, Color(hex: 0x8FA3B3)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: Theme.electric.opacity(0.4), radius: 8)
                    Text("STUDIO").font(Theme.label(10)).tracking(3).foregroundStyle(Theme.cyan)
                }
                InstrumentLabel("Digital Sound Processor", size: 7, color: Theme.textTertiary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 40)
            .padding(.bottom, 18)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(["Sound", "Music", "System"], id: \.self) { group in
                    InstrumentLabel(group, size: 7, color: Theme.textTertiary)
                        .padding(.leading, 12).padding(.top, group == "Sound" ? 0 : 10).padding(.bottom, 2)
                    ForEach(Section.allCases.filter { $0.group == group }) { s in
                        SidebarItem(section: s, selected: model.section == s) {
                            withAnimation(.easeOut(duration: 0.18)) { model.section = s }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)

            Spacer()

            // Master section.
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    PowerButton(on: model.settings.eqEnabled, label: "EQ power") { model.settings.eqEnabled.toggle() }
                    VStack(alignment: .leading, spacing: 4) {
                        InstrumentLabel("Equalizer", size: 8)
                        Text(model.settings.eqEnabled ? "ON" : "BYPASS")
                            .font(Theme.lcd(15, weight: .bold))
                            .foregroundStyle(model.settings.eqEnabled ? Theme.cyan : Theme.graphiteLight)
                            .glow(Theme.cyan, radius: 4, active: model.settings.eqEnabled)
                        Text("⌘E").font(Theme.lcd(9)).foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                }
                Divider().overlay(Theme.chrome.opacity(0.12))
                HStack(spacing: 8) {
                    LED(on: model.indicator.isProcessing, color: model.indicator.color, size: 7)
                    Text(model.indicator.title)
                        .font(Theme.label(7.5)).tracking(0.8)
                        .foregroundStyle(model.indicator.color)
                        .lineLimit(2)
                    Spacer()
                }
            }
            .padding(14)
            .background(PanelSurface(cornerRadius: 14))
            .padding(12)
        }
        .frame(maxHeight: .infinity)
        .background {
            ZStack(alignment: .trailing) {
                BrushedMetal()
                Rectangle().fill(LinearGradient(colors: [Theme.chrome.opacity(0.3), Theme.chrome.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 1)
            }
            .ignoresSafeArea()
        }
    }
}

struct SidebarItem: View {
    var section: Section
    var selected: Bool
    var action: () -> Void
    @ViewState private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                LED(on: selected, color: Theme.electric, size: 5)
                Image(systemName: section.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(selected ? Theme.cyan : Theme.ice.opacity(0.6))
                Text(section.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.white : Theme.ice.opacity(0.75))
                Spacer()
                Text(section == .settings ? "⌘," : "⌘\(String(section.shortcut.character))").font(Theme.lcd(9)).foregroundStyle(Theme.textTertiary)
                    .opacity(hover || selected ? 1 : 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.electric.opacity(0.28), Theme.electric.opacity(0.08)], startPoint: .leading, endPoint: .trailing))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.electric.opacity(0.35), lineWidth: 0.8))
                } else if hover {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.04))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Status header (LCD strip)

struct StatusHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        LCDGlass(cornerRadius: 12, padding: EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)) {
            HStack(spacing: 22) {
                HStack(spacing: 9) {
                    LED(on: model.indicator != .stopped, color: model.indicator.color, size: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.indicator.title).font(Theme.lcd(12, weight: .bold)).foregroundStyle(model.indicator.color)
                            .glow(model.indicator.color, radius: 3)
                        Text(model.indicator.detail).font(.system(size: 10)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                }
                .frame(minWidth: 280, alignment: .leading)
                Spacer(minLength: 0)
                HeaderField(label: "Output", value: model.targetDevice?.name ?? "—")
                HeaderField(label: "Profile", value: model.currentProfile?.kind.displayName ?? "Unassigned")
                HeaderField(label: "Preset", value: model.working.name + (model.isModified ? " *" : ""))
                VStack(alignment: .trailing, spacing: 3) {
                    InstrumentLabel("kHz", size: 7, color: Theme.textTertiary)
                    SevenSegment(text: Fmt.rate(model.sampleRate), height: 20)
                }
            }
        }
    }
}

private struct HeaderField: View {
    var label: String
    var value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            InstrumentLabel(label, size: 7, color: Theme.textTertiary)
            Text(value).font(Theme.lcd(12, weight: .semibold)).foregroundStyle(Theme.ice).lineLimit(1)
        }
        .frame(maxWidth: 190, alignment: .leading)
    }
}

// MARK: - Monitor dock

struct MonitorDock: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            Panel(title: "Monitor", annotation: model.settings.analyzerShowsInput ? "PRE-EQ" : "POST-EQ · OUTPUT", padding: 12) {
                SpectrumView(ring: model.settings.analyzerShowsInput ? model.processor.inputRing : model.processor.outputRing,
                             sampleRate: model.sampleRate, bands: 64, segments: 12, showLabels: false, reflection: false, fps: 20)
                    .frame(height: 56)
            }
            Panel(title: "Output level", padding: 12) {
                LevelMeters(model: model).frame(height: 56)
            }
            .frame(width: 290)
            Panel(title: "Engine", padding: 12) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow {
                        DockStat(label: "Signal", led: model.signalPresent, color: Theme.lcdGreen)
                        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                            DockStat(label: "Limit", led: model.meters.limiterDB < -0.5, color: Theme.violet)
                        }
                    }
                    GridRow {
                        DockValue(label: "DSP", value: String(format: "%.1f%%", model.dspLoad * 100))
                        DockValue(label: "Latency", value: model.latencyMs.map { String(format: "%.1f ms", $0) } ?? "—")
                    }
                    GridRow {
                        DockValue(label: "Buffer", value: model.session.map { "\($0.bufferFrames)" } ?? "—")
                        DockValue(label: "Xruns", value: "\(model.overloads)")
                    }
                }
            }
            .frame(width: 236)
        }
        .frame(height: 104)
    }
}

private struct DockStat: View {
    var label: String
    var led: Bool
    var color: Color
    var body: some View {
        HStack(spacing: 6) {
            LED(on: led, color: color, size: 6)
            InstrumentLabel(label, size: 7.5)
        }
    }
}

private struct DockValue: View {
    var label: String
    var value: String
    var body: some View {
        HStack(spacing: 6) {
            InstrumentLabel(label, size: 7, color: Theme.textTertiary)
            Text(value).font(Theme.lcd(10, weight: .semibold)).foregroundStyle(Theme.cyan).monospacedDigit()
        }
    }
}

// MARK: - Name sheet

struct NameSheet: View {
    var title: String
    var initial: String
    var confirm: String
    var onConfirm: (String) -> Void
    @ViewState private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            InstrumentLabel(title, size: 10, color: Theme.ice)
            TextField("Name", text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 14))
                .onSubmit(commit)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    .buttonStyle(HardwareButtonStyle(compact: true))
                Button(confirm, action: commit).keyboardShortcut(.defaultAction)
                    .buttonStyle(HardwareButtonStyle(lit: true, compact: true))
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 380)
        .background(StudioBackground())
        .onAppear { text = initial }
    }

    private func commit() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        onConfirm(t)
        dismiss()
    }
}
