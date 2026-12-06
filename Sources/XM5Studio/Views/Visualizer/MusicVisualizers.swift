import SwiftUI
import XM5DSP
import XM5Music

/// Visualisation modes. Every mode is driven by the engine's real post-EQ output samples;
/// nothing animates unless audio is actually flowing through XM5 Studio.
enum MusicVisualMode: String, CaseIterable, Identifiable {
    case classic, circular, waveform, artwork, lcd
    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: "Classic"
        case .circular: "Circular"
        case .waveform: "Waveform"
        case .artwork: "Album art"
        case .lcd: "LCD"
        }
    }
}

struct MusicVisualizer: View {
    var mode: MusicVisualMode
    var ring: SampleRing
    var sampleRate: Double
    var artwork: NSImage?
    var tint: Color
    var snapshot: PlayerSnapshot

    var body: some View {
        switch mode {
        case .classic: SpectrumView(ring: ring, sampleRate: sampleRate, bands: 40, segments: 24)
        case .circular: CircularSpectrum(ring: ring, sampleRate: sampleRate, artwork: artwork, tint: tint)
        case .waveform: WaveformView(ring: ring, color: tint)
        case .artwork: ArtworkReactive(ring: ring, sampleRate: sampleRate, artwork: artwork, tint: tint)
        case .lcd: LCDPlayback(ring: ring, sampleRate: sampleRate, snapshot: snapshot)
        }
    }
}

/// Radial spectrum around the album art — bars grow outward from a chrome ring.
struct CircularSpectrum: View {
    /// Animations stop entirely when the window is hidden or minimised.
    @Environment(\.scenePhase) private var scenePhase
    let ring: SampleRing
    var sampleRate: Double
    var artwork: NSImage?
    var tint: Color
    @ViewState private var holder = AnalyzerHolder(bands: 64)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: scenePhase == .background)) { tl in
            Canvas { ctx, size in
                let dt = holder.lastTime.map { tl.date.timeIntervalSince($0) } ?? 1.0 / 60
                holder.lastTime = tl.date
                let bands = holder.analyzer.update(from: ring, sampleRate: sampleRate, deltaTime: min(dt, 0.1))
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r0 = min(size.width, size.height) * 0.24
                let maxLen = min(size.width, size.height) * 0.22
                let n = bands.count
                for i in 0..<n {
                    let v = CGFloat(max(0, min(1, (bands[i] + 72) / 72)))
                    for mirror in [1.0, -1.0] {
                        let a = -Double.pi / 2 + mirror * (Double(i) + 0.5) / Double(n) * Double.pi
                        let p0 = CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0)
                        let p1 = CGPoint(x: c.x + cos(a) * (r0 + 3 + v * maxLen), y: c.y + sin(a) * (r0 + 3 + v * maxLen))
                        var p = Path(); p.move(to: p0); p.addLine(to: p1)
                        ctx.stroke(p, with: .linearGradient(Gradient(colors: [Theme.electric, tint, Theme.white]), startPoint: p0, endPoint: p1),
                                   style: StrokeStyle(lineWidth: max(2, r0 * 2 * .pi / CGFloat(n * 2) * 0.55), lineCap: .round))
                    }
                }
                let ringPath = Path(ellipseIn: CGRect(x: c.x - r0, y: c.y - r0, width: r0 * 2, height: r0 * 2))
                ctx.stroke(ringPath, with: .color(Theme.chrome.opacity(0.6)), lineWidth: 1.5)
                if let artwork {
                    let inner = CGRect(x: c.x - r0 + 6, y: c.y - r0 + 6, width: r0 * 2 - 12, height: r0 * 2 - 12)
                    ctx.drawLayer { l in
                        l.clip(to: Path(ellipseIn: inner))
                        l.draw(Image(nsImage: artwork), in: inner)
                    }
                }
            }
        }
        .accessibilityLabel("Circular spectrum visualiser")
    }
}

/// The album artwork breathes with the low-frequency energy of the actual output.
struct ArtworkReactive: View {
    /// Animations stop entirely when the window is hidden or minimised.
    @Environment(\.scenePhase) private var scenePhase
    let ring: SampleRing
    var sampleRate: Double
    var artwork: NSImage?
    var tint: Color
    @ViewState private var holder = AnalyzerHolder(bands: 32)
    @ViewState private var energy = EnergyFollower()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: scenePhase == .background)) { tl in
            Canvas { ctx, size in
                let dt = holder.lastTime.map { tl.date.timeIntervalSince($0) } ?? 1.0 / 60
                holder.lastTime = tl.date
                let bands = holder.analyzer.update(from: ring, sampleRate: sampleRate, deltaTime: min(dt, 0.1))
                let bass = bands.prefix(6).map { max(0, min(1, ($0 + 60) / 60)) }.max() ?? 0
                let treble = bands.suffix(10).map { max(0, min(1, ($0 + 72) / 72)) }.reduce(0, +) / 10
                let e = energy.follow(Double(bass), dt: dt)
                let side = min(size.width, size.height) * 0.62
                let scale = 1 + 0.06 * e
                let rect = CGRect(x: (size.width - side * scale) / 2, y: (size.height - side * scale) / 2, width: side * scale, height: side * scale)
                // Halo in the artwork's own colour.
                ctx.fill(Path(ellipseIn: rect.insetBy(dx: -side * 0.35, dy: -side * 0.35)),
                         with: .radialGradient(Gradient(colors: [tint.opacity(0.15 + 0.45 * e), .clear]),
                                               center: CGPoint(x: size.width / 2, y: size.height / 2), startRadius: side * 0.3, endRadius: side))
                // Treble shimmer rings.
                for k in 0..<3 {
                    let rr = rect.insetBy(dx: -CGFloat(10 + k * 14) * CGFloat(1 + treble), dy: -CGFloat(10 + k * 14) * CGFloat(1 + treble))
                    ctx.stroke(Path(roundedRect: rr, cornerRadius: 22 + CGFloat(k) * 8), with: .color(Theme.cyan.opacity(0.10 + 0.25 * Double(treble) / Double(k + 1))), lineWidth: 1)
                }
                let shape = Path(roundedRect: rect, cornerRadius: 18)
                if let artwork {
                    ctx.drawLayer { l in
                        l.addFilter(.shadow(color: tint.opacity(0.7), radius: 30 * e + 8))
                        l.clip(to: shape)
                        l.draw(Image(nsImage: artwork), in: rect)
                    }
                } else {
                    ctx.fill(shape, with: .color(Theme.graphite))
                    ctx.draw(Text(Image(systemName: "music.note")).font(.system(size: side * 0.3)).foregroundColor(Theme.ice.opacity(0.4)),
                             at: CGPoint(x: rect.midX, y: rect.midY))
                }
                ctx.stroke(shape, with: .color(Theme.chrome.opacity(0.5)), lineWidth: 1)
            }
        }
        .accessibilityLabel("Album art visualiser")
    }
}

final class EnergyFollower {
    var value = 0.0
    func follow(_ x: Double, dt: Double) -> Double {
        let k = x > value ? 0.5 : min(1, dt * 3)
        value += (x - value) * k
        return value
    }
}

/// Minimal MiniDisc-style LCD: giant elapsed time, scrolling title, a 2-row level bar.
struct LCDPlayback: View {
    /// Animations stop entirely when the window is hidden or minimised.
    @Environment(\.scenePhase) private var scenePhase
    let ring: SampleRing
    var sampleRate: Double
    var snapshot: PlayerSnapshot
    @ViewState private var holder = AnalyzerHolder(bands: 16)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: scenePhase == .background)) { tl in
            let pos = snapshot.position(at: tl.date)
            let bands = holder.analyzer.update(from: ring, sampleRate: sampleRate, deltaTime: 1.0 / 30)
            LCDGlass(cornerRadius: 14, padding: EdgeInsets(top: 24, leading: 30, bottom: 24, trailing: 30)) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(stateLabel).font(Theme.lcd(13, weight: .bold)).foregroundStyle(Theme.cyan)
                        Spacer()
                        if let t = snapshot.track, let n = t.trackNumber {
                            Text("TRACK").font(Theme.label(9)).foregroundStyle(Theme.textTertiary)
                            SevenSegment(text: String(format: "%02d", n), height: 22)
                        }
                    }
                    HStack(alignment: .bottom, spacing: 18) {
                        SevenSegment(text: timeString(pos), height: 84)
                        if let d = snapshot.track?.duration {
                            Text("/ \(timeString(d))").font(Theme.lcd(16, weight: .semibold)).foregroundStyle(Theme.textSecondary).padding(.bottom, 6)
                        }
                    }
                    Text(marquee(at: tl.date)).font(Theme.lcd(18, weight: .bold)).foregroundStyle(Theme.ice).lineLimit(1)
                        .glow(Theme.cyan, radius: 3)
                    HStack(spacing: 3) {
                        ForEach(0..<bands.count, id: \.self) { i in
                            let v = max(0, min(1, (bands[i] + 66) / 66))
                            VStack(spacing: 2) {
                                ForEach(0..<8, id: \.self) { s in
                                    Rectangle().fill(Float(7 - s) / 8 < v ? Theme.cyan : Theme.graphite.opacity(0.5)).frame(height: 5)
                                }
                            }
                        }
                    }
                    .frame(height: 54)
                }
            }
        }
        .padding(30)
    }

    private var stateLabel: String {
        switch snapshot.state {
        case .playing: "▶ PLAY"
        case .paused: "❚❚ PAUSE"
        case .stopped: "■ STOP"
        case .notRunning: "NO DISC"
        }
    }

    private func marquee(at date: Date) -> String {
        guard let t = snapshot.track else { return "MUSIC NOT PLAYING" }
        let full = "\(t.title)  ·  \(t.artist)  ·  \(t.album)      ".uppercased()
        guard full.count > 34 else { return full }
        let offset = Int(date.timeIntervalSinceReferenceDate * 4) % full.count
        let s = Array(full + full)
        return String(s[offset..<min(offset + 34, s.count)])
    }
}

func timeString(_ seconds: Double) -> String {
    let s = max(0, Int(seconds.rounded(.down)))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
