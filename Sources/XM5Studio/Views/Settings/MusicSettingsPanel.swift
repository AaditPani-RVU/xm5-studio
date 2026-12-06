import SwiftUI
import XM5Core
import XM5Music

struct MusicSettingsPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(MusicController.self) private var music

    var body: some View {
        Panel(title: "Music integration", annotation: "OPTIONAL MODULE") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Connect to the Music app", isOn: Binding(get: { music.settings.integrationEnabled }, set: { v in music.update { $0.integrationEnabled = v } }))
                HStack {
                    Text("Automation permission").font(.system(size: 12))
                    Spacer()
                    Text(automationText).font(Theme.lcd(10.5, weight: .bold)).foregroundStyle(music.monitor.automation == .denied ? Theme.violet : Theme.cyan)
                    Button("Settings") { MusicAppBridge.openAutomationSettings() }.buttonStyle(HardwareButtonStyle(compact: true))
                }
                Divider().overlay(Theme.chrome.opacity(0.12))
                Toggle("Choose EQ preset by genre", isOn: Binding(get: { music.settings.autoEQEnabled }, set: { v in music.update { $0.autoEQEnabled = v } }))
                    .disabled(!music.settings.integrationEnabled)
                Text("Uses the genre tag Music reports for the track. No audio analysis. Picking a preset by hand while a track plays remembers it for that track. Automatic choices never overwrite a device's saved preset.")
                    .font(.system(size: 10.5)).foregroundStyle(Theme.textTertiary).fixedSize(horizontal: false, vertical: true)
                ForEach(Self.groups, id: \.self) { group in
                    InstrumentLabel(group, size: 9.5, color: Theme.ice).padding(.top, 4)
                    ForEach(GenreCategory.allCases.filter { $0.group == group }) { c in
                        HStack {
                            Text(c.displayName).font(.system(size: 11.5)).frame(width: 170, alignment: .leading)
                            Picker("", selection: Binding(get: { music.settings.genreMapping[c.rawValue] }, set: { music.setMapping(c, preset: $0) })) {
                                Text("Device preset (no change)").tag(UUID?.none)
                                ForEach(model.presets) { Text($0.name).tag(UUID?.some($0.id)) }
                            }
                            .labelsHidden()
                        }
                        .disabled(!music.settings.autoEQEnabled)
                    }
                }
                HStack {
                    Text("\(music.settings.trackOverrides.count) per-track choices remembered").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("Forget all") { music.clearOverrides() }.buttonStyle(HardwareButtonStyle(compact: true))
                        .disabled(music.settings.trackOverrides.isEmpty)
                }
            }
        }
    }

    private static let groups: [String] = {
        var seen = Set<String>()
        return GenreCategory.allCases.map(\.group).filter { seen.insert($0).inserted }
    }()

    private var automationText: String {
        switch music.monitor.automation {
        case .granted: "GRANTED"
        case .denied: "DENIED"
        case .notDetermined: "NOT ASKED"
        case .musicNotRunning: "MUSIC NOT RUNNING"
        case .unknown(let s): "UNKNOWN (\(s))"
        }
    }
}
