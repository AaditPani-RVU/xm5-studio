import SwiftUI
import XM5Core

/// Original vector illustration of over-ear headphones in the WH-1000XM5's silhouette
/// (slim band, stem-less sliders, tall oval cups), rendered as translucent acrylic.
/// The glow follows the real output level.
struct HeadphoneIllustration: View {
    /// Animations stop entirely when the window is hidden or minimised.
    @Environment(\.scenePhase) private var scenePhase
    var model: AppModel
    var kind: DeviceKind
    var wired: Bool
    var bluetooth: Bool
    var active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !active || scenePhase == .background)) { tl in
            Canvas { ctx, size in
                let level = active ? Double(max(model.meters.rmsL, model.meters.rmsR)) : 0
                let pulse = min(1, sqrt(level) * 1.6)
                draw(&ctx, size: size, pulse: pulse, time: tl.date.timeIntervalSinceReferenceDate)
            } symbols: {
                ForEach(["L", "R"], id: \.self) { Text($0).font(Theme.lcd(10, weight: .bold)).foregroundStyle(Theme.ice.opacity(0.75)).tag($0) }
            }
        }
        .accessibilityLabel(kind.isXM5 ? "WH-1000XM5 headphones" : "Headphones")
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, pulse: Double, time: Double) {
        // Design space 320 × 280, scaled to fit.
        let s = min(size.width / 320, size.height / 280)
        let ox = (size.width - 320 * s) / 2, oy = (size.height - 280 * s) / 2
        ctx.translateBy(x: ox, y: oy)
        ctx.scaleBy(x: s, y: s)
        let cx: CGFloat = 160

        // Halo.
        let halo = Path(ellipseIn: CGRect(x: cx - 140, y: 30, width: 280, height: 240))
        ctx.fill(halo, with: .radialGradient(Gradient(colors: [Theme.electric.opacity(0.10 + 0.25 * pulse), .clear]),
                                             center: CGPoint(x: cx, y: 160), startRadius: 0, endRadius: 150))

        // Floor reflection line.
        var floor = Path(); floor.move(to: CGPoint(x: cx - 120, y: 262)); floor.addLine(to: CGPoint(x: cx + 120, y: 262))
        ctx.stroke(floor, with: .linearGradient(Gradient(colors: [.clear, Theme.ice.opacity(0.25), .clear]),
                                                startPoint: CGPoint(x: cx - 120, y: 0), endPoint: CGPoint(x: cx + 120, y: 0)), lineWidth: 1)

        // Headband (outer shell + inner cushion).
        var band = Path()
        band.move(to: CGPoint(x: cx - 100, y: 116))
        band.addCurve(to: CGPoint(x: cx + 100, y: 116), control1: CGPoint(x: cx - 112, y: 6), control2: CGPoint(x: cx + 112, y: 6))
        ctx.stroke(band, with: .linearGradient(Gradient(colors: [Theme.chrome.opacity(0.85), Color(hex: 0x5E7385), Theme.graphite]),
                                               startPoint: CGPoint(x: cx, y: 20), endPoint: CGPoint(x: cx, y: 120)),
                   style: StrokeStyle(lineWidth: 13, lineCap: .round))
        var cushion = Path()
        cushion.move(to: CGPoint(x: cx - 84, y: 92))
        cushion.addCurve(to: CGPoint(x: cx + 84, y: 92), control1: CGPoint(x: cx - 92, y: 30), control2: CGPoint(x: cx + 92, y: 30))
        ctx.stroke(cushion, with: .color(Color(hex: 0x0E1E2E)), style: StrokeStyle(lineWidth: 9, lineCap: .round))
        ctx.stroke(band, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1, lineCap: .round))

        for side in [-1.0, 1.0] {
            let sx = CGFloat(side)
            // Slider rod.
            var rod = Path()
            rod.move(to: CGPoint(x: cx + sx * 101, y: 112)); rod.addLine(to: CGPoint(x: cx + sx * 104, y: 132))
            ctx.stroke(rod, with: .color(Theme.chrome.opacity(0.8)), style: StrokeStyle(lineWidth: 3, lineCap: .round))

            // Cup shell (edge-on oval) and ear pad.
            let shellRect = CGRect(x: cx + sx * 106 - 24, y: 128, width: 48, height: 124)
            let shell = Path(roundedRect: shellRect, cornerRadius: 24, style: .continuous)
            ctx.fill(shell, with: .linearGradient(Gradient(colors: [Color(hex: 0x2B4660, opacity: 0.95), Color(hex: 0x10233A, opacity: 0.95)]),
                                                  startPoint: CGPoint(x: shellRect.minX, y: shellRect.minY),
                                                  endPoint: CGPoint(x: shellRect.maxX, y: shellRect.maxY)))
            // Acrylic sheen.
            let sheen = Path(roundedRect: shellRect.insetBy(dx: 6, dy: 8).offsetBy(dx: -sx * 4, dy: 0), cornerRadius: 18)
            ctx.fill(sheen, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.16), .clear]),
                                                  startPoint: CGPoint(x: shellRect.midX, y: shellRect.minY), endPoint: CGPoint(x: shellRect.midX, y: shellRect.midY)))
            ctx.stroke(shell, with: .linearGradient(Gradient(colors: [Theme.chrome.opacity(0.9), Theme.chrome.opacity(0.15)]),
                                                    startPoint: CGPoint(x: 0, y: shellRect.minY), endPoint: CGPoint(x: 0, y: shellRect.maxY)), lineWidth: 1.2)
            let padRect = CGRect(x: cx + sx * 80 - 11, y: 138, width: 22, height: 104)
            let pad = Path(roundedRect: padRect, cornerRadius: 11, style: .continuous)
            ctx.fill(pad, with: .color(Color(hex: 0x09131E)))
            ctx.stroke(pad, with: .color(Theme.ice.opacity(0.12)), lineWidth: 0.8)

            // Driver ring glows with the signal.
            let driver = Path(ellipseIn: CGRect(x: shellRect.midX - 14, y: shellRect.midY - 22, width: 28, height: 44))
            ctx.stroke(driver, with: .color(Theme.cyan.opacity(0.18 + 0.6 * pulse)), lineWidth: 1.2)
            if pulse > 0.02 {
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: 6))
                    l.stroke(driver, with: .color(Theme.cyan.opacity(0.6 * pulse)), lineWidth: 3)
                }
            }
            // Channel label.
            if let sym = ctx.resolveSymbol(id: side < 0 ? "L" : "R") { ctx.draw(sym, at: CGPoint(x: shellRect.midX, y: shellRect.minY + 16)) }
        }

        // Status LED on the left cup.
        let ledOn = active && (Int(time * 2) % 4 != 0 || pulse > 0.02)
        let led = Path(ellipseIn: CGRect(x: cx - 112, y: 232, width: 5, height: 5))
        ctx.fill(led, with: .color(ledOn ? Theme.electric : Theme.graphite))
        if ledOn { ctx.drawLayer { l in l.addFilter(.blur(radius: 3)); l.fill(led, with: .color(Theme.electric)) } }

        // 3.5 mm cable from the left cup.
        if wired {
            var cable = Path()
            cable.move(to: CGPoint(x: cx - 98, y: 250))
            cable.addCurve(to: CGPoint(x: cx - 40, y: 276), control1: CGPoint(x: cx - 98, y: 274), control2: CGPoint(x: cx - 70, y: 276))
            cable.addLine(to: CGPoint(x: cx + 30, y: 276))
            ctx.stroke(cable, with: .color(Theme.chrome.opacity(0.75)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            let plug = Path(roundedRect: CGRect(x: cx + 30, y: 272, width: 22, height: 8), cornerRadius: 2)
            ctx.fill(plug, with: .linearGradient(Gradient(colors: [Theme.chrome, Color(hex: 0x7D8C99)]), startPoint: CGPoint(x: 0, y: 272), endPoint: CGPoint(x: 0, y: 280)))
            var tip = Path(); tip.move(to: CGPoint(x: cx + 52, y: 276)); tip.addLine(to: CGPoint(x: cx + 64, y: 276))
            ctx.stroke(tip, with: .color(Theme.chrome), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
        }

        // Bluetooth link arcs near the right cup.
        if bluetooth {
            for i in 0..<3 {
                let r = CGFloat(10 + i * 7)
                var arc = Path()
                arc.addArc(center: CGPoint(x: cx + 136, y: 150), radius: r, startAngle: .degrees(-40), endAngle: .degrees(40), clockwise: false)
                let phase = (time * 1.5 - Double(i) * 0.3).truncatingRemainder(dividingBy: 1)
                ctx.stroke(arc, with: .color(Theme.cyan.opacity(active ? 0.25 + 0.6 * max(0, sin(phase * .pi)) : 0.2)), lineWidth: 1.4)
            }
        }
    }
}
