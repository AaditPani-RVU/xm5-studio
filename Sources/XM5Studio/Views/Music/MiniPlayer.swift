import AppKit
import SwiftUI
import XM5Music

/// Compact always-on-top player (optional) with artwork, transport and a live spectrum strip.
struct MiniPlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(MusicController.self) private var music

    var body: some View {
        let s = music.snapshot
        HStack(spacing: 12) {
            Group {
                if let art = music.monitor.artwork {
                    Image(nsImage: art).resizable().aspectRatio(1, contentMode: .fill)
                } else {
                    ZStack { Theme.graphite; Image(systemName: "music.note").foregroundStyle(Theme.ice.opacity(0.5)) }
                }
            }
            .frame(width: 84, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.chrome.opacity(0.35)))
            .shadow(color: music.artworkTint.opacity(0.5), radius: 10)

            VStack(alignment: .leading, spacing: 5) {
                Text(s.track?.title ?? (s.state == .notRunning ? "Music not running" : "Not playing"))
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.white).lineLimit(1)
                Text(s.track.map { "\($0.artist) — \($0.album)" } ?? "")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                ProgressScrubber(snapshot: s, compact: true) { v in music.monitor.perform { try $0.seek(to: v) } }
                HStack(spacing: 10) {
                    miniButton("backward.fill", "Previous") { music.monitor.perform { try $0.previousTrack() } }
                    miniButton(s.state == .playing ? "pause.fill" : "play.fill", "Play/Pause") { music.monitor.perform { try $0.playPause() } }
                    miniButton("forward.fill", "Next") { music.monitor.perform { try $0.nextTrack() } }
                    Spacer()
                    LED(on: model.indicator.isProcessing, color: model.indicator.color, size: 6)
                    Text(model.working.name).font(Theme.lcd(9.5, weight: .bold)).foregroundStyle(Theme.cyan).lineLimit(1)
                }
                SpectrumView(ring: model.processor.outputRing, sampleRate: model.sampleRate, bands: 32, segments: 6, showLabels: false, reflection: false, fps: 30)
                    .frame(height: 18)
            }
        }
        .padding(12)
        .frame(width: 400, height: 132)
        .background(ZStack { StudioBackground(); PanelSurface(cornerRadius: 0) })
        .background(WindowAccessor { w in
            w.level = music.settings.miniPlayerFloats ? .floating : .normal
            w.isMovableByWindowBackground = true
            w.collectionBehavior.insert(.canJoinAllSpaces)
        })
        .contextMenu {
            Toggle("Keep on top", isOn: Binding(get: { music.settings.miniPlayerFloats }, set: { v in music.update { $0.miniPlayerFloats = v } }))
        }
    }

    private func miniButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 12, weight: .bold)) }
            .buttonStyle(HardwareButtonStyle(compact: true))
            .accessibilityLabel(label)
    }
}

/// Gives SwiftUI content access to its hosting NSWindow (for level / behaviour tweaks).
struct WindowAccessor: NSViewRepresentable {
    var configure: (NSWindow) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { if let w = v.window { configure(w) } }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        DispatchQueue.main.async { if let w = v.window { configure(w) } }
    }
}
