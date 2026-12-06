import SwiftUI
import XM5Core

struct PresetsView: View {
    @Environment(AppModel.self) private var model
    @ViewState private var renaming: EQPreset?
    @ViewState private var deleting: EQPreset?
    @ViewState private var showSave = false

    private let columns = [GridItem(.adaptive(minimum: 230, maximum: 320), spacing: 14)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    InstrumentLabel("Preset library", size: 10, color: Theme.ice)
                    Text("Factory presets are starting points chosen by ear, not measured corrections. Edits to a factory preset can be saved as your own.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button("Save current as…") { showSave = true }.buttonStyle(HardwareButtonStyle(lit: true, compact: true))
            }
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(model.presets) { p in
                        PresetCard(preset: p, selected: p.id == model.selectedPresetID,
                                   onSelect: { model.selectPreset(p.id) },
                                   onDuplicate: { model.duplicatePreset(p.id) },
                                   onRename: model.canModify(p.id) ? { renaming = p } : nil,
                                   onDelete: model.canModify(p.id) ? { deleting = p } : nil)
                    }
                }
                .padding(.bottom, 4)
            }
        }
        .sheet(item: $renaming) { p in
            NameSheet(title: "Rename preset", initial: p.name, confirm: "Rename") { model.renamePreset(p.id, to: $0) }
        }
        .sheet(isPresented: $showSave) {
            NameSheet(title: "Save preset as", initial: "\(model.working.name) Custom", confirm: "Save") { model.saveWorkingAsNew(named: $0) }
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { if let d = deleting { model.deletePreset(d.id) }; deleting = nil }
        } message: {
            Text("Devices using this preset will keep their current sound until you choose another.")
        }
    }
}

struct PresetCard: View {
    @Environment(AppModel.self) private var model
    var preset: EQPreset
    var selected: Bool
    var onSelect: () -> Void
    var onDuplicate: () -> Void
    var onRename: (() -> Void)?
    var onDelete: (() -> Void)?
    @ViewState private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                LED(on: selected, color: Theme.cyan, size: 7)
                Text(preset.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.white).lineLimit(1)
                Spacer()
                InstrumentLabel(preset.isBuiltIn ? "Factory" : (preset.id == BuiltInPresets.customID ? "Scratch" : "User"),
                                size: 7, color: preset.isBuiltIn ? Theme.textTertiary : Theme.lcdGreen)
            }
            ResponseCurveView(filters: DSPCompiler.filters(for: preset), sampleRate: model.sampleRate, dbRange: 12, showLabels: false)
                .frame(height: 70)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.lcdGlass.opacity(0.7)))
                .allowsHitTesting(false)
            Text(preset.notes.isEmpty ? (preset.mode == .graphic ? "10-band graphic" : "\(preset.parametricBands.count)-band parametric") : preset.notes)
                .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary).lineLimit(2, reservesSpace: true)
            HStack(spacing: 6) {
                if preset.clearBassDB != 0 {
                    Text("CLEAR BASS \(Fmt.db(preset.clearBassDB))").font(Theme.lcd(8.5, weight: .bold)).foregroundStyle(Theme.cyan)
                }
                Spacer()
                Button(action: onDuplicate) { Image(systemName: "plus.square.on.square") }.help("Duplicate")
                    .accessibilityLabel("Duplicate \(preset.name)")
                if let onRename { Button(action: onRename) { Image(systemName: "pencil") }.help("Rename").accessibilityLabel("Rename \(preset.name)") }
                if let onDelete { Button(action: onDelete) { Image(systemName: "trash") }.help("Delete").accessibilityLabel("Delete \(preset.name)") }
            }
            .buttonStyle(HardwareButtonStyle(compact: true))
            .font(.system(size: 10))
        }
        .padding(14)
        .background {
            ZStack {
                PanelSurface(cornerRadius: 14)
                if selected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.cyan.opacity(0.7), lineWidth: 1.4)
                        .glow(Theme.cyan, radius: 8)
                }
            }
        }
        .scaleEffect(hover ? 1.01 : 1)
        .animation(.easeOut(duration: 0.15), value: hover)
        .onHover { hover = $0 }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}
