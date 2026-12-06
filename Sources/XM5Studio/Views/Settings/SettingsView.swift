import SwiftUI
import XM5Audio
import XM5Core

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ScrollView {
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) {
                    Panel(title: "System-wide processing") {
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle("Process all Mac audio through XM5 Studio", isOn: $model.settings.systemWideEnabled)
                            Text("Uses a Core Audio process tap (macOS 14.2+). App audio is captured, silenced at its source while XM5 Studio is running, processed, and played on the selected output. No virtual driver needed. If XM5 Studio quits, audio returns to normal automatically.")
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Text("Capture permission").font(.system(size: 12))
                                Spacer()
                                Text(permissionText).font(Theme.lcd(11, weight: .bold)).foregroundStyle(model.permission == .denied ? Theme.violet : Theme.cyan)
                                Button("Open Privacy Settings") { CapturePermission.openSystemSettings() }
                                    .buttonStyle(HardwareButtonStyle(compact: true))
                            }
                            Picker("Buffer size", selection: $model.settings.bufferFrames) {
                                ForEach([128, 256, 512, 1024], id: \.self) { n in
                                    Text("\(n) frames · \(String(format: "%.1f", Double(n) / model.sampleRate * 1000)) ms").tag(n)
                                }
                            }
                            Text("Smaller buffers lower latency; larger buffers are safer against dropouts. 512 is a good default; Bluetooth adds its own codec delay on top.")
                                .font(.system(size: 10.5)).foregroundStyle(Theme.textTertiary)
                            HStack {
                                Button("Restart engine") { model.retryEngine() }.buttonStyle(HardwareButtonStyle(compact: true))
                                Spacer()
                            }
                        }
                    }
                    Panel(title: "Safety") {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("Peak limiter at −0.3 dBFS", isOn: $model.settings.limiterEnabled)
                            Toggle("Automatic headroom (lower preamp by the curve's peak boost)", isOn: $model.settings.autoHeadroom)
                        }
                    }
                }
                VStack(spacing: 14) {
                    Panel(title: "General") {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("Launch XM5 Studio at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                            if let msg = model.loginItemMessage {
                                Text(msg).font(.system(size: 10.5)).foregroundStyle(Theme.violet)
                            }
                            Toggle("Show in menu bar", isOn: $model.settings.showMenuBarExtra)
                            Text("Closing the window keeps processing running; quit from the menu bar or with ⌘Q to stop.")
                                .font(.system(size: 10.5)).foregroundStyle(Theme.textTertiary)
                        }
                    }
                    MusicSettingsPanel()
                    Panel(title: "Diagnostics") { EngineStatsBlock() }
                    Panel(title: "Privacy") {
                        Text("Everything stays on this Mac: presets, device profiles and settings are saved in ~/Library/Application Support/XM5 Studio. No accounts, analytics or network access.")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Panel(title: "Keyboard") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach([("⌘E", "Toggle EQ / bypass"), ("⇧⌘P", "Start/stop system-wide processing"), ("⌘[ / ⌘]", "Previous / next preset"),
                                     ("⌘S", "Save preset as…"), ("⇧⌘R", "Reset EQ to flat"), ("⌘1–⌘9", "Switch sections"), ("⌘0", "Headphone control"), ("⌘,", "Settings"),
                                     ("⌥⌘M", "Mini player")], id: \.0) { k, v in
                                HStack {
                                    Text(k).font(Theme.lcd(10.5, weight: .bold)).foregroundStyle(Theme.cyan).frame(width: 70, alignment: .leading)
                                    Text(v).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                                }
                            }
                        }
                    }
                }
                .frame(width: 380)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    private var permissionText: String {
        switch model.permission {
        case .authorized: "GRANTED"
        case .denied: "DENIED"
        case .unknown: "NOT DETERMINED"
        }
    }
}
