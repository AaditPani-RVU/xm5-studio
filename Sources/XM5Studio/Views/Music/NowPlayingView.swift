import SwiftUI
import XM5Core
import XM5Music

struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @Environment(MusicController.self) private var music
    @Environment(\.openWindow) private var openWindow
    @ViewState private var visual: MusicVisualMode = .classic

    var body: some View {
        MusicGate {
            let s = music.snapshot
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) {
                    ArtworkPanel(artwork: music.monitor.artwork, tint: music.artworkTint)
                    TransportPanel()
                }
                .frame(width: 380)
                VStack(spacing: 14) {
                    TrackInfoPanel(snapshot: s)
                    Panel(title: "Visualiser", annotation: "DRIVEN BY THE ENGINE OUTPUT") {
                        VStack(spacing: 10) {
                            HStack {
                                SegmentedSwitch(selection: $visual, options: MusicVisualMode.allCases.map { ($0, $0.title) })
                                Spacer()
                                Button { openWindow(id: "mini") } label: { Label("Mini player", systemImage: "rectangle.inset.bottomright.filled") }
                                    .buttonStyle(HardwareButtonStyle(compact: true))
                            }
                            ZStack {
                                MusicVisualizer(mode: visual, ring: model.processor.outputRing, sampleRate: model.sampleRate,
                                                artwork: music.monitor.artwork, tint: music.artworkTint, snapshot: s)
                                if !model.signalPresent && visual != .lcd {
                                    Text(model.session == nil ? "START SYSTEM-WIDE EQ TO VISUALISE AUDIO" : "NO SIGNAL")
                                        .font(Theme.lcd(10, weight: .bold)).foregroundStyle(Theme.textTertiary)
                                }
                            }
                            .frame(maxHeight: .infinity)
                        }
                    }
                }
            }
        }
    }
}

/// Shows setup / permission guidance until Music integration is enabled, permitted and running.
struct MusicGate<Content: View>: View {
    @Environment(MusicController.self) private var music
    @ViewBuilder var content: Content

    var body: some View {
        if !music.settings.integrationEnabled {
            ConnectCard(title: "Connect XM5 Studio to the Music app",
                        text: "XM5 Studio can show what's playing in Music, control playback, browse your library and choose EQ presets by genre. It talks to Music through Apple's public scripting interface, and macOS will ask once for Automation permission. Nothing leaves your Mac.",
                        button: "Enable Music integration") { music.update { $0.integrationEnabled = true } }
        } else {
            switch music.monitor.automation {
            case .denied:
                ConnectCard(title: "Automation permission is off",
                            text: "Allow “XM5 Studio” to control “Music” in System Settings › Privacy & Security › Automation, then return here.",
                            button: "Open Automation settings") { MusicAppBridge.openAutomationSettings() }
            case .musicNotRunning where music.snapshot.state == .notRunning:
                ConnectCard(title: "Music isn't running",
                            text: "XM5 Studio never launches Music by itself. Open it to see what's playing.",
                            button: "Open Music") { MusicAppBridge.launchMusic() }
            case .notDetermined:
                ConnectCard(title: "Allow XM5 Studio to control Music",
                            text: "macOS will ask whether XM5 Studio may control Music. This is needed for now-playing information and playback controls.",
                            button: "Request permission") { music.monitor.requestPermission() }
            default:
                if music.snapshot.state == .notRunning {
                    ConnectCard(title: "Music isn't running", text: "Open Music to see what's playing.", button: "Open Music") { MusicAppBridge.launchMusic() }
                } else {
                    content
                }
            }
        }
    }
}

struct ConnectCard: View {
    var title: String
    var text: String
    var button: String
    var action: () -> Void
    var body: some View {
        VStack {
            Spacer()
            Panel(screws: true) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Image(systemName: "music.note.house").font(.system(size: 26)).foregroundStyle(Theme.cyan).glow(Theme.cyan, radius: 6)
                        Text(title).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.white)
                    }
                    Text(text).font(.system(size: 12)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    Button(button, action: action).buttonStyle(HardwareButtonStyle(lit: true))
                }
                .frame(width: 480, alignment: .leading)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

struct ArtworkPanel: View {
    var artwork: NSImage?
    var tint: Color
    var body: some View {
        Panel(title: "Now playing", screws: true) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(RadialGradient(colors: [tint.opacity(0.35), .clear], center: .center, startRadius: 20, endRadius: 220))
                Group {
                    if let artwork {
                        Image(nsImage: artwork).resizable().interpolation(.high).aspectRatio(1, contentMode: .fit)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [Theme.graphite, Theme.navyDeep], startPoint: .top, endPoint: .bottom))
                            Image(systemName: "music.note").font(.system(size: 64, weight: .ultraLight)).foregroundStyle(Theme.ice.opacity(0.4))
                        }
                        .aspectRatio(1, contentMode: .fit)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(LinearGradient(colors: [Theme.chrome.opacity(0.7), .clear, Theme.chrome.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                .overlay(LinearGradient(colors: [.white.opacity(0.14), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.5, y: 0.45)).clipShape(RoundedRectangle(cornerRadius: 12)).allowsHitTesting(false))
                .shadow(color: tint.opacity(0.45), radius: 24)
                .padding(12)
            }
            .frame(height: 330)
        }
    }
}

struct TrackInfoPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(MusicController.self) private var music
    var snapshot: PlayerSnapshot

    var body: some View {
        Panel(title: "Track", annotation: snapshot.track?.kind.uppercased()) {
            VStack(alignment: .leading, spacing: 10) {
                if let t = snapshot.track {
                    Text(t.title).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.white).lineLimit(1)
                    Text(t.artist).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.cyan).lineLimit(1)
                    Text(t.album).font(.system(size: 13)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    HStack(spacing: 8) {
                        if let y = t.year { Chip("Year", "\(y)") }
                        if !t.genre.isEmpty { Chip("Genre", t.genre) }
                        if let n = t.trackNumber { Chip("Track", t.trackCount.map { "\(n) / \($0)" } ?? "\(n)") }
                        if let sr = t.sampleRate { Chip("Rate", "\(Fmt.rate(Double(sr))) kHz") }
                        if let br = t.bitRate { Chip("Bitrate", "\(br) kbps") }
                    }
                } else {
                    Text(snapshot.state == .stopped ? "Stopped" : "Nothing playing").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                }
                Divider().overlay(Theme.chrome.opacity(0.12))
                HStack(spacing: 10) {
                    LED(on: model.indicator.isProcessing, color: model.indicator.color, size: 7)
                    InstrumentLabel("EQ", size: 8)
                    Text(model.working.name).font(Theme.lcd(12, weight: .bold)).foregroundStyle(Theme.cyan)
                    if let r = music.autoStatus, music.settings.autoEQEnabled {
                        Text("AUTO · \(r)").font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                    Spacer()
                    LEDToggle(isOn: Binding(get: { music.settings.autoEQEnabled }, set: { v in music.update { $0.autoEQEnabled = v } }), title: "Auto EQ by genre")
                    if let pid = snapshot.track?.persistentID, music.settings.trackOverrides[pid] != nil {
                        Button("Forget track choice") { music.forgetOverride(for: pid) }.buttonStyle(HardwareButtonStyle(compact: true))
                    }
                }
                if snapshot.musicEQEnabled {
                    Advisory(icon: "exclamationmark.triangle",
                             text: "Music's own equaliser is on (\(snapshot.musicEQPreset.isEmpty ? "custom" : snapshot.musicEQPreset)). It applies before XM5 Studio, so the two curves stack. Turn it off in Music › Window › Equalizer for XM5 Studio to be the only EQ.")
                } else if let teq = snapshot.track?.trackEQ, !teq.isEmpty {
                    Advisory(icon: "info.circle", text: "This track has a per-track Music EQ setting (\(teq)). It only applies if Music's equaliser is enabled.")
                }
            }
        }
    }
}

private struct Chip: View {
    var k: String, v: String
    init(_ k: String, _ v: String) { self.k = k; self.v = v }
    var body: some View {
        HStack(spacing: 5) {
            InstrumentLabel(k, size: 7, color: Theme.textTertiary)
            Text(v).font(Theme.lcd(10.5, weight: .semibold)).foregroundStyle(Theme.ice).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(Color.black.opacity(0.3)).overlay(Capsule().strokeBorder(Theme.chrome.opacity(0.15))))
    }
}

struct TransportPanel: View {
    @Environment(MusicController.self) private var music

    var body: some View {
        let s = music.snapshot
        Panel {
            VStack(spacing: 12) {
                ProgressScrubber(snapshot: s) { v in music.monitor.perform { try $0.seek(to: v) } }
                HStack(spacing: 14) {
                    TransportButton(symbol: "backward.fill", label: "Previous") { music.monitor.perform { try $0.previousTrack() } }
                    TransportButton(symbol: s.state == .playing ? "pause.fill" : "play.fill", label: s.state == .playing ? "Pause" : "Play", big: true) {
                        music.monitor.perform { try $0.playPause() }
                    }
                    TransportButton(symbol: "forward.fill", label: "Next") { music.monitor.perform { try $0.nextTrack() } }
                }
                HStack(spacing: 8) {
                    LEDToggle(isOn: Binding(get: { s.shuffle }, set: { v in music.monitor.perform { try $0.setShuffle(v) } }), title: "Shuffle")
                    Button { music.monitor.perform { try $0.setRepeat(s.repeatMode.next) } } label: {
                        HStack(spacing: 6) {
                            LED(on: s.repeatMode != .off, color: Theme.cyan, size: 6)
                            Text(s.repeatMode == .one ? "Repeat one" : "Repeat")
                        }
                    }
                    .buttonStyle(HardwareButtonStyle(lit: s.repeatMode != .off, compact: true))
                    if let fav = s.track?.favorited {
                        Button { music.monitor.perform { try $0.setFavorited(!fav) } } label: {
                            Image(systemName: fav ? "star.fill" : "star")
                        }
                        .buttonStyle(HardwareButtonStyle(lit: fav, compact: true))
                        .help(fav ? "Remove from Favourites" : "Add to Favourites")
                        .accessibilityLabel(fav ? "Unfavourite" : "Favourite")
                    }
                    Spacer()
                    Image(systemName: "speaker.wave.2").foregroundStyle(Theme.textSecondary).font(.system(size: 11))
                    Slider(value: Binding(get: { Double(s.volume) }, set: { v in music.monitor.perform { try $0.setVolume(Int(v)) } }), in: 0...100)
                        .frame(width: 90)
                        .help("Music's own volume (not the system volume)")
                }
                if let e = music.monitor.lastError {
                    Text(e.description).font(.system(size: 10.5)).foregroundStyle(Theme.violet).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct TransportButton: View {
    var symbol: String
    var label: String
    var big = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Theme.chromeFace).shadow(color: .black.opacity(0.5), radius: 4, y: 3)
                Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1)
                Image(systemName: symbol).font(.system(size: big ? 22 : 15, weight: .bold)).foregroundStyle(Theme.navy)
            }
            .frame(width: big ? 64 : 46, height: big ? 64 : 46)
            .overlay(Circle().strokeBorder(Theme.cyan.opacity(big ? 0.7 : 0), lineWidth: 2).padding(-4).glow(Theme.cyan, radius: 6, active: big))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Seek bar with elapsed / remaining LCD readouts. Position ticks locally between syncs.
struct ProgressScrubber: View {
    var snapshot: PlayerSnapshot
    var compact = false
    var onSeek: (Double) -> Void
    @ViewState private var dragValue: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { tl in
            let d = snapshot.track?.duration ?? 0
            let pos = dragValue ?? snapshot.position(at: tl.date)
            VStack(spacing: 6) {
                GeometryReader { g in
                    let f = d > 0 ? CGFloat(pos / d) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.black.opacity(0.5)).frame(height: 6)
                        Capsule().fill(LinearGradient(colors: [Theme.electric, Theme.cyan], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, g.size.width * f), height: 6).glow(Theme.cyan, radius: 4)
                        Circle().fill(Theme.chromeFace).frame(width: 14, height: 14).shadow(radius: 2)
                            .offset(x: max(0, g.size.width * f - 7))
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in guard d > 0 else { return }; dragValue = min(max(Double(v.location.x / g.size.width) * d, 0), d) }
                        .onEnded { _ in if let v = dragValue { onSeek(v) }; dragValue = nil })
                }
                .frame(height: 16)
                if !compact {
                    HStack {
                        SevenSegment(text: timeString(pos), height: 18)
                        Spacer()
                        SevenSegment(text: d > 0 ? "-" + timeString(max(0, d - pos)) : "--:--", height: 18, color: Theme.ice)
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue(timeString(snapshot.position(at: Date())))
    }
}
