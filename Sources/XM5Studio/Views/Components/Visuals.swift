import SwiftUI
import XM5DSP

// MARK: - Frequency axis helpers

struct LogAxis {
    var minF = 20.0, maxF = 20000.0
    func x(_ f: Double, width: CGFloat) -> CGFloat {
        CGFloat((log10(f) - log10(minF)) / (log10(maxF) - log10(minF))) * width
    }
    func f(_ x: CGFloat, width: CGFloat) -> Double {
        pow(10, log10(minF) + Double(x / width) * (log10(maxF) - log10(minF)))
    }
    static let gridFrequencies: [Double] = [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]
}

// MARK: - Frequency response curve

struct CurveNode: Identifiable {
    var id: Int
    var frequency: Double
    var gainDB: Double
    var enabled: Bool
    var label: String
}

/// Analytic response of the current filter chain, with optional draggable nodes.
struct ResponseCurveView: View {
    var filters: [FilterSpec]
    var sampleRate: Double
    var dbRange: Double = 15
    var nodes: [CurveNode] = []
    var selectedNode: Int? = nil
    var showLabels = true
    var dimmed = false
    var onDragNode: ((Int, Double, Double) -> Void)? = nil
    var onSelectNode: ((Int) -> Void)? = nil

    @ViewState private var dragging: Int?

    var body: some View {
        GeometryReader { g in
            let size = g.size
            let axis = LogAxis()
            let freqs = FrequencyResponse.logFrequencies(count: 220)
            let response = FrequencyResponse.responseDB(filters: filters, sampleRate: sampleRate, frequencies: freqs)
            let yFor: (Double) -> CGFloat = { db in size.height / 2 - CGFloat(db / dbRange) * (size.height / 2 - 8) }

            ZStack {
                Canvas { ctx, sz in
                    // Grid.
                    for f in LogAxis.gridFrequencies {
                        let x = axis.x(f, width: sz.width)
                        var p = Path(); p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: sz.height))
                        ctx.stroke(p, with: .color(Theme.ice.opacity(f == 1000 ? 0.10 : 0.06)), lineWidth: 0.6)
                        if showLabels {
                            ctx.draw(Text(Fmt.hz(f)).font(Theme.lcd(8)).foregroundColor(Theme.textTertiary),
                                     at: CGPoint(x: min(max(x, 10), sz.width - 12), y: sz.height - 6))
                        }
                    }
                    var db = -dbRange
                    while db <= dbRange + 0.01 {
                        let y = yFor(db)
                        var p = Path(); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: sz.width, y: y))
                        ctx.stroke(p, with: .color(Theme.ice.opacity(db == 0 ? 0.18 : 0.05)), style: StrokeStyle(lineWidth: db == 0 ? 0.8 : 0.5, dash: db == 0 ? [] : [2, 4]))
                        if showLabels && db != -dbRange {
                            ctx.draw(Text(db > 0 ? "+\(Int(db))" : "\(Int(db))").font(Theme.lcd(8)).foregroundColor(Theme.textTertiary),
                                     at: CGPoint(x: 12, y: y - 6))
                        }
                        db += dbRange >= 12 ? 6 : 3
                    }
                    // Band divisions.
                    if showLabels {
                        for (f, name) in [(250.0, "BASS | MIDS"), (4000.0, "MIDS | TREBLE")] {
                            ctx.draw(Text(name).font(Theme.label(7)).foregroundColor(Theme.ice.opacity(0.22)),
                                     at: CGPoint(x: axis.x(f, width: sz.width), y: 10))
                        }
                    }

                    // Curve.
                    var curve = Path()
                    for (i, f) in freqs.enumerated() {
                        let p = CGPoint(x: axis.x(f, width: sz.width), y: yFor(max(-dbRange, min(dbRange, response[i]))))
                        if i == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
                    }
                    var fill = curve
                    fill.addLine(to: CGPoint(x: sz.width, y: yFor(0)))
                    fill.addLine(to: CGPoint(x: 0, y: yFor(0)))
                    fill.closeSubpath()
                    let tint = dimmed ? Theme.graphiteLight : Theme.cyan
                    ctx.fill(fill, with: .linearGradient(Gradient(colors: [tint.opacity(0.22), tint.opacity(0.02)]),
                                                         startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: sz.height)))
                    ctx.drawLayer { l in
                        l.addFilter(.blur(radius: 5))
                        l.stroke(curve, with: .color(tint.opacity(0.7)), lineWidth: 4)
                    }
                    ctx.stroke(curve, with: .color(dimmed ? Theme.graphiteLight : Theme.white), lineWidth: 1.6)
                }

                ForEach(nodes) { n in
                    let p = CGPoint(x: axis.x(n.frequency, width: size.width), y: yFor(max(-dbRange, min(dbRange, n.gainDB))))
                    let sel = n.id == selectedNode || n.id == dragging
                    ZStack {
                        Circle().fill(n.enabled ? Theme.electric.opacity(sel ? 0.9 : 0.55) : Theme.graphite)
                        Circle().strokeBorder(n.enabled ? Theme.white : Theme.graphiteLight, lineWidth: sel ? 2 : 1)
                        Text(n.label).font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.white)
                    }
                    .frame(width: sel ? 20 : 16, height: sel ? 20 : 16)
                    .glow(Theme.electric, radius: 6, active: sel && n.enabled)
                    .position(p)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(onDragNode == nil ? nil :
                DragGesture(minimumDistance: 0)
                    .onChanged { d in
                        if dragging == nil {
                            dragging = nearestNode(to: d.startLocation, size: size, axis: axis, yFor: yFor)
                            if let id = dragging { onSelectNode?(id) }
                        }
                        guard let id = dragging else { return }
                        let f = min(max(axis.f(d.location.x, width: size.width), 20), 20000)
                        let db = -Double((d.location.y - size.height / 2) / (size.height / 2 - 8)) * dbRange
                        onDragNode?(id, f, min(max(db, -12), 12))
                    }
                    .onEnded { _ in dragging = nil }
            )
        }
    }

    private func nearestNode(to p: CGPoint, size: CGSize, axis: LogAxis, yFor: (Double) -> CGFloat) -> Int? {
        var best: (Int, CGFloat)?
        for n in nodes {
            let q = CGPoint(x: axis.x(n.frequency, width: size.width), y: yFor(n.gainDB))
            let d = hypot(q.x - p.x, q.y - p.y)
            if d < 28, d < (best?.1 ?? .infinity) { best = (n.id, d) }
        }
        return best?.0
    }
}

// MARK: - Spectrum analyser

/// Created cheaply on every view init; the FFT setup is only allocated on first draw.
final class AnalyzerHolder {
    let bands: Int
    var lastTime: Date?
    /// Cached segment grid (rebuilt only when the size or layout changes).
    var maskKey: String = ""
    var mask = Path()
    private var _analyzer: SpectrumAnalyzer?
    var analyzer: SpectrumAnalyzer {
        if let a = _analyzer { return a }
        let a = SpectrumAnalyzer(fftSize: 4096, bandCount: bands)
        _analyzer = a
        return a
    }
    init(bands: Int) { self.bands = bands }
}

/// Segmented spectrum display driven by the engine's real output (or input) samples.
struct SpectrumView: View {
    /// Animations stop entirely when the window is hidden or minimised.
    @Environment(\.scenePhase) private var scenePhase
    let ring: SampleRing
    var sampleRate: Double
    var bands = 40
    var segments = 22
    var showLabels = true
    var reflection = true
    var minDB: Float = -72
    var maxDB: Float = 0
    var fps: Double = 60
    static let labelFrequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    @ViewState private var holder: AnalyzerHolder

    init(ring: SampleRing, sampleRate: Double, bands: Int = 40, segments: Int = 22, showLabels: Bool = true, reflection: Bool = true, fps: Double = 60) {
        self.ring = ring; self.sampleRate = sampleRate; self.bands = bands; self.segments = segments
        self.showLabels = showLabels; self.reflection = reflection; self.fps = fps
        _holder = State(initialValue: AnalyzerHolder(bands: bands))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / fps, paused: scenePhase == .background)) { tl in
            Canvas { ctx, size in
                let dt = holder.lastTime.map { tl.date.timeIntervalSince($0) } ?? 1.0 / fps
                holder.lastTime = tl.date
                let values = holder.analyzer.update(from: ring, sampleRate: sampleRate, deltaTime: min(dt, 0.1))
                let peaks = holder.analyzer.peaksDB
                let labelH: CGFloat = showLabels ? 14 : 0
                let reflH: CGFloat = reflection ? size.height * 0.18 : 0
                let h = size.height - labelH - reflH
                let colW = size.width / CGFloat(bands)
                let barW = max(2, colW * 0.72)
                let segH = h / CGFloat(segments)
                // The segment grid is built once and cached; per frame we only fill up to three
                // rectangles per band (one per colour zone) clipped to that grid.
                let key = "\(Int(size.width))x\(Int(h))x\(bands)x\(segments)"
                if holder.maskKey != key {
                    var m = Path()
                    for b in 0..<bands {
                        let x = CGFloat(b) * colW + (colW - barW) / 2
                        for s in 0..<segments {
                            m.addRect(CGRect(x: x, y: h - CGFloat(s + 1) * segH + 1, width: barW, height: segH - 2))
                        }
                    }
                    holder.mask = m
                    holder.maskKey = key
                }
                ctx.fill(holder.mask, with: .color(Theme.graphite.opacity(0.35)))
                let cyanFrom = CGFloat(Int(Double(segments) * 0.6)), whiteFrom = CGFloat(Int(Double(segments) * 0.86) + 1)
                var blue = Path(), cyan = Path(), white = Path(), peaksPath = Path(), refl = Path()
                for b in 0..<bands {
                    let v = (values[b] - minDB) / (maxDB - minDB)
                    let lit = CGFloat(Int((max(0, min(1, v)) * Float(segments)).rounded()))
                    let x = CGFloat(b) * colW + (colW - barW) / 2
                    func zone(_ from: CGFloat, _ to: CGFloat) -> CGRect? {
                        let a = min(lit, from), z = min(lit, to)
                        guard z > a else { return nil }
                        return CGRect(x: x, y: h - z * segH, width: barW, height: (z - a) * segH)
                    }
                    if let r = zone(0, cyanFrom) { blue.addRect(r) }
                    if let r = zone(cyanFrom, whiteFrom) { cyan.addRect(r) }
                    if let r = zone(whiteFrom, CGFloat(segments)) { white.addRect(r) }
                    if reflection && lit > 0 {
                        refl.addRect(CGRect(x: x, y: h + 2, width: barW, height: min(lit, cyanFrom) * segH * 0.18))
                    }
                    let pv = (peaks[b] - minDB) / (maxDB - minDB)
                    if pv > 0.02 {
                        let ps = min(segments - 1, Int(max(0, min(1, pv)) * Float(segments)))
                        peaksPath.addRect(CGRect(x: x, y: h - CGFloat(ps + 1) * segH + 1, width: barW, height: max(1.5, segH * 0.35)))
                    }
                }
                ctx.drawLayer { l in
                    l.clip(to: holder.mask)
                    l.fill(blue, with: .color(Theme.electric))
                    l.fill(cyan, with: .color(Theme.cyan))
                    l.fill(white, with: .color(Theme.white))
                }
                if reflection {
                    ctx.fill(refl, with: .linearGradient(Gradient(colors: [Theme.electric.opacity(0.16), .clear]),
                                                         startPoint: CGPoint(x: 0, y: h), endPoint: CGPoint(x: 0, y: h + reflH)))
                }
                ctx.fill(peaksPath, with: .color(Theme.violet))
                if showLabels {
                    let freqs = holder.analyzer.bandFrequencies
                    for f in Self.labelFrequencies {
                        guard let i = freqs.firstIndex(where: { $0 >= f }), let sym = ctx.resolveSymbol(id: f) else { continue }
                        ctx.draw(sym, at: CGPoint(x: CGFloat(i) * colW + colW / 2, y: size.height - 6))
                    }
                }
                // Bass / mids / treble divisions.
                let freqs = holder.analyzer.bandFrequencies
                for f in [250.0, 4000.0] {
                    if let i = freqs.firstIndex(where: { $0 >= f }) {
                        let x = CGFloat(i) * colW
                        var p = Path(); p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: h))
                        ctx.stroke(p, with: .color(Theme.ice.opacity(0.12)), style: StrokeStyle(lineWidth: 0.6, dash: [2, 3]))
                    }
                }
            } symbols: {
                ForEach(Self.labelFrequencies, id: \.self) { f in
                    Text(Fmt.hz(f)).font(Theme.lcd(8)).foregroundStyle(Theme.textTertiary).tag(f)
                }
            }
        }
        .accessibilityLabel("Real-time spectrum analyser")
    }
}

// MARK: - Oscilloscope

final class WaveBuffer {
    lazy var samples = [Float](repeating: 0, count: 4096)
}

struct WaveformView: View {
    /// Animations stop entirely when the window is hidden or minimised.
    @Environment(\.scenePhase) private var scenePhase
    let ring: SampleRing
    var color: Color = Theme.cyan
    @ViewState private var buf = WaveBuffer()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: scenePhase == .background)) { _ in
            Canvas { ctx, size in
                buf.samples.withUnsafeMutableBufferPointer { ring.copyLatest(4096, into: $0.baseAddress!) }
                let s = buf.samples
                // Rising zero-crossing trigger for a stable trace.
                var start = 0
                for i in stride(from: 2047, to: 1, by: -1) where s[i - 1] <= 0 && s[i] > 0 { start = i; break }
                let window = 2048
                let mid = size.height / 2
                // Graticule.
                for i in 1..<8 {
                    let x = size.width * CGFloat(i) / 8
                    var p = Path(); p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(p, with: .color(Theme.ice.opacity(0.05)), lineWidth: 0.5)
                }
                for i in 1..<4 {
                    let y = size.height * CGFloat(i) / 4
                    var p = Path(); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(p, with: .color(Theme.ice.opacity(i == 2 ? 0.14 : 0.05)), lineWidth: 0.5)
                }
                var path = Path()
                let step = max(1, window / Int(max(size.width, 1)))
                var i = 0
                while i < window {
                    let v = s[min(start + i, s.count - 1)]
                    let p = CGPoint(x: CGFloat(i) / CGFloat(window) * size.width, y: mid - CGFloat(max(-1, min(1, v))) * mid * 0.9)
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    i += step
                }
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: 4))
                    l.stroke(path, with: .color(color.opacity(0.8)), lineWidth: 3)
                }
                ctx.stroke(path, with: .color(Theme.white.opacity(0.9)), lineWidth: 1.2)
            }
        }
        .accessibilityLabel("Oscilloscope waveform")
    }
}

// MARK: - Level meter

final class MeterBallistics {
    var l: Float = -90, r: Float = -90, holdL: Float = -90, holdR: Float = -90
    var holdTimeL = Date.distantPast, holdTimeR = Date.distantPast
}

/// Horizontal segmented L/R peak meters fed by the engine telemetry snapshot.
struct LevelMeters: View {
    /// Animations stop entirely when the window is hidden or minimised.
    @Environment(\.scenePhase) private var scenePhase
    var model: AppModel
    var segments = 30
    static let scale = ["-48", "-36", "-24", "-12", "-6", "0"]
    static let scaleValues: [Double] = [-48, -36, -24, -12, -6, 0]
    @ViewState private var b = MeterBallistics()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: scenePhase == .background)) { tl in
            Canvas { ctx, size in
                let m = model.meters
                func db(_ v: Float) -> Float { 20 * log10(max(v, 1e-5)) }
                let now = tl.date
                b.l = max(db(m.peakL), b.l - 1.6)
                b.r = max(db(m.peakR), b.r - 1.6)
                if b.l >= b.holdL || now.timeIntervalSince(b.holdTimeL) > 1.2 { b.holdL = b.l; b.holdTimeL = now }
                if b.r >= b.holdR || now.timeIntervalSince(b.holdTimeR) > 1.2 { b.holdR = b.r; b.holdTimeR = now }
                let rowH = (size.height - 14) / 2
                for (row, (v, hold, name)) in [(b.l, b.holdL, "L"), (b.r, b.holdR, "R")].enumerated() {
                    let y = CGFloat(row) * (rowH + 4)
                    if let sym = ctx.resolveSymbol(id: name) { ctx.draw(sym, at: CGPoint(x: 5, y: y + rowH / 2)) }
                    let x0: CGFloat = 14
                    let w = (size.width - x0) / CGFloat(segments)
                    let litCount = Int(((v + 48) / 48) * Float(segments))
                    let holdSeg = Int(((hold + 48) / 48) * Float(segments))
                    var off = Path(), c1 = Path(), c2 = Path(), c3 = Path(), c4 = Path()
                    for s in 0..<segments {
                        let r = CGRect(x: x0 + CGFloat(s) * w, y: y, width: w - 2, height: rowH)
                        guard s < litCount || s == holdSeg - 1 else { off.addRect(r); continue }
                        let t = Double(s) / Double(segments)
                        if t > 0.94 { c4.addRect(r) } else if t > 0.8 { c3.addRect(r) } else if t > 0.55 { c2.addRect(r) } else { c1.addRect(r) }
                    }
                    ctx.fill(off, with: .color(Theme.graphite.opacity(0.45)))
                    ctx.fill(c1, with: .color(Theme.electric))
                    ctx.fill(c2, with: .color(Theme.cyan))
                    ctx.fill(c3, with: .color(Theme.white))
                    ctx.fill(c4, with: .color(Theme.violet))
                }
                for (i, label) in Self.scale.enumerated() {
                    let dbv = Self.scaleValues[i]
                    let x = 14 + (size.width - 14) * CGFloat((dbv + 48) / 48)
                    if let sym = ctx.resolveSymbol(id: label) { ctx.draw(sym, at: CGPoint(x: min(max(x, 22), size.width - 8), y: size.height - 4)) }
                }
            } symbols: {
                // Rendered once by SwiftUI and reused every frame (text layout per frame is expensive).
                ForEach(["L", "R"], id: \.self) { Text($0).font(Theme.lcd(9, weight: .bold)).foregroundStyle(Theme.textSecondary).tag($0) }
                ForEach(Self.scale, id: \.self) { Text($0).font(Theme.lcd(7)).foregroundStyle(Theme.textTertiary).tag($0) }
            }
        }
        .accessibilityLabel("Output level meters")
    }
}
