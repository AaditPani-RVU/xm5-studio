import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            SnapshotRenderer.runIfRequested()
            HeadphoneModel.shared.startIfNeeded()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep processing (and the menu-bar extra) alive when the window closes.
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Tear down the tap and aggregate so app audio returns to its normal path immediately.
        MainActor.assumeIsolated {
            model?.shutdown()
            HeadphoneModel.shared.shutdown()
        }
    }
}

@main
struct XM5StudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    /// One model for the process lifetime. (App structs are re-created by SwiftUI, so the model
    /// must not be constructed in a stored-property initialiser.)
    private let model = AppModel.shared
    private let music = MusicController.shared

    var body: some Scene {
        Window("XM5 Studio", id: "main") {
            RootView()
                .environment(model)
                .environment(music)
                .onAppear { delegate.model = model }
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 840)
        .windowResizability(.contentMinSize)
        .commands { StudioCommands(model: model) }

        Window("Mini Player", id: "mini") {
            MiniPlayerView()
                .environment(model)
                .environment(music)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.bottomTrailing)

        // SwiftUI may call this setter during scene updates with an unchanged value. Writing an
        // @Observable property always notifies observers, which re-evaluates this App body and calls
        // the setter again — a re-entrant loop. Only write real changes.
        MenuBarExtra(isInserted: Binding(get: { model.settings.showMenuBarExtra },
                                         set: { v in if model.settings.showMenuBarExtra != v { model.settings.showMenuBarExtra = v } })) {
            MenuBarPanel()
                .environment(model)
                .environment(music)
                .preferredColorScheme(.dark)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Observes the model in its own view so engine updates re-render only the icon,
/// not the whole scene graph.
struct MenuBarLabel: View {
    var model: AppModel
    var body: some View {
        Image(systemName: model.indicator.isProcessing ? "headphones.circle.fill" : "headphones.circle")
    }
}

/// Menu commands deliberately read no observable state in `body` (static titles): commands are
/// rebuilt with the scene graph, and observing the engine here caused re-entrant scene updates.
struct StudioCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            ForEach(Section.allCases) { s in
                Button(s.title) { model.section = s }.keyboardShortcut(s.shortcut, modifiers: .command)
            }
        }
        CommandMenu("Equalizer") {
            Button("Toggle EQ / Bypass") { model.settings.eqEnabled.toggle() }
                .keyboardShortcut("e", modifiers: .command)
            Button("Toggle System-Wide Processing") {
                model.settings.systemWideEnabled.toggle()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            Divider()
            Button("Next Preset") { model.stepPreset(1) }.keyboardShortcut("]", modifiers: .command)
            Button("Previous Preset") { model.stepPreset(-1) }.keyboardShortcut("[", modifiers: .command)
            Button("Save Preset As…") { NotificationCenter.default.post(name: .savePresetAs, object: nil) }
                .keyboardShortcut("s", modifiers: .command)
            Divider()
            Button("Reset EQ to Flat") { model.resetEQ() }.keyboardShortcut("r", modifiers: [.command, .shift])
        }
        CommandGroup(after: .windowArrangement) {
            MiniPlayerCommand()
        }
    }
}

extension Notification.Name {
    static let savePresetAs = Notification.Name("XM5StudioSavePresetAs")
}

struct MiniPlayerCommand: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Mini Player") { openWindow(id: "mini") }.keyboardShortcut("m", modifiers: [.command, .option])
    }
}
