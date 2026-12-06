import SwiftUI
import XM5Core

/// Compact menu-bar panel for quick EQ switching.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                PowerButton(on: model.settings.eqEnabled, label: "EQ power", size: 38) { model.settings.eqEnabled.toggle() }
                VStack(alignment: .leading, spacing: 2) {
                    Text("XM5 STUDIO").font(Theme.label(10)).tracking(2).foregroundStyle(Theme.white)
                    HStack(spacing: 5) {
                        LED(on: model.indicator != .stopped, color: model.indicator.color, size: 6)
                        Text(model.indicator.title).font(Theme.lcd(9, weight: .bold)).foregroundStyle(model.indicator.color)
                    }
                    Text(model.targetDevice?.name ?? "No output").font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }
            ResponseCurveView(filters: model.filterSpecs, sampleRate: model.sampleRate, dbRange: 12, showLabels: false, dimmed: !model.settings.eqEnabled)
                .frame(height: 54)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.lcdGlass))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(model.presets) { p in
                    Button { model.selectPreset(p.id) } label: {
                        HStack(spacing: 5) {
                            LED(on: p.id == model.selectedPresetID, color: Theme.cyan, size: 5)
                            Text(p.name).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(HardwareButtonStyle(lit: p.id == model.selectedPresetID, compact: true))
                }
            }
            Toggle("System-wide processing", isOn: $model.settings.systemWideEnabled).toggleStyle(.switch).controlSize(.mini)
                .font(.system(size: 11))
            HStack {
                Button("Open XM5 Studio") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(HardwareButtonStyle(compact: true))
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(HardwareButtonStyle(compact: true))
            }
        }
        .padding(14)
        .frame(width: 320)
        .background(StudioBackground())
    }
}
