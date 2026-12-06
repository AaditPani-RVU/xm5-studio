import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

enum Theme {
    // Primary
    static let ice = Color(hex: 0xB9E7FF)
    static let electric = Color(hex: 0x369CFF)
    static let navy = Color(hex: 0x07182C)
    static let chrome = Color(hex: 0xDCE6ED)
    static let white = Color(hex: 0xF5FAFF)
    static let cyan = Color(hex: 0x51E5FF)
    // Secondary
    static let violet = Color(hex: 0xA68AFF)
    static let lcdGreen = Color(hex: 0x8CFFB4)
    static let graphite = Color(hex: 0x253747)
    static let graphiteLight = Color(hex: 0x4A6175)
    // Surfaces
    static let navyDeep = Color(hex: 0x041020)
    static let lcdGlass = Color(hex: 0x03111F)
    static let panelTop = Color(hex: 0x173350, opacity: 0.62)
    static let panelBottom = Color(hex: 0x0A1D33, opacity: 0.70)

    static let textPrimary = white
    static let textSecondary = ice.opacity(0.66)
    static let textTertiary = chrome.opacity(0.38)

    static let chromeStroke = LinearGradient(
        colors: [chrome.opacity(0.55), chrome.opacity(0.10), graphite.opacity(0.6), chrome.opacity(0.25)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let chromeFace = LinearGradient(
        colors: [Color(hex: 0xF2F7FA), Color(hex: 0xBFCCD6), Color(hex: 0xE4ECF1), Color(hex: 0x8D9DAA)],
        startPoint: .top, endPoint: .bottom)

    /// Small, tracked instrument labels ("DIGITAL SOUND PROCESSOR").
    static func label(_ size: CGFloat = 9) -> Font { .system(size: size, weight: .semibold).width(.expanded) }
    /// LCD readouts.
    static func lcd(_ size: CGFloat, weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

// MARK: - Text styles

struct InstrumentLabel: View {
    let text: String
    var size: CGFloat = 9
    var color: Color = Theme.textSecondary
    init(_ text: String, size: CGFloat = 9, color: Color = Theme.textSecondary) {
        self.text = text; self.size = size; self.color = color
    }
    var body: some View {
        Text(text.uppercased())
            .font(Theme.label(size))
            .tracking(size * 0.16)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

// MARK: - Panels

/// Translucent acrylic panel with a chrome bezel, a top reflection, and optional corner screws.
struct Panel<Content: View>: View {
    var title: String?
    var annotation: String?
    var padding: CGFloat = 16
    var screws = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if title != nil || annotation != nil {
                HStack(spacing: 8) {
                    if let title {
                        Capsule().fill(Theme.electric).frame(width: 3, height: 10)
                            .shadow(color: Theme.electric.opacity(0.8), radius: 3)
                        InstrumentLabel(title, color: Theme.ice.opacity(0.85))
                    }
                    Spacer(minLength: 8)
                    if let annotation {
                        Text(annotation).font(Theme.lcd(9)).foregroundStyle(Theme.textTertiary).lineLimit(1)
                    }
                }
            }
            content
        }
        .padding(padding)
        .background(PanelSurface(screws: screws))
    }
}

struct PanelSurface: View {
    var cornerRadius: CGFloat = 16
    var screws = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [Theme.panelTop, Theme.panelBottom], startPoint: .top, endPoint: .bottom))
            // Acrylic reflection: a soft diagonal sheen across the upper third.
            shape.fill(LinearGradient(colors: [Color.white.opacity(0.06), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.55, y: 0.45)))
            shape.strokeBorder(Theme.chromeStroke, lineWidth: 1)
            // Inner top highlight line.
            shape.inset(by: 1.5).trim(from: 0.0, to: 1.0)
                .stroke(LinearGradient(colors: [Color.white.opacity(0.10), .clear], startPoint: .top, endPoint: .center), lineWidth: 0.6)
            if screws {
                GeometryReader { g in
                    ForEach(0..<4) { i in
                        Screw().position(x: i % 2 == 0 ? 10 : g.size.width - 10, y: i < 2 ? 10 : g.size.height - 10)
                    }
                }
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
    }
}

struct Screw: View {
    var body: some View {
        ZStack {
            Circle().fill(Theme.chromeFace).frame(width: 6, height: 6)
            Rectangle().fill(Theme.graphite.opacity(0.8)).frame(width: 4, height: 0.8).rotationEffect(.degrees(35))
        }
        .opacity(0.55)
    }
}

/// Recessed blue-backlit LCD glass.
struct LCDGlass<Content: View>: View {
    var cornerRadius: CGFloat = 8
    var padding: EdgeInsets = EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .background {
                let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                ZStack {
                    shape.fill(Theme.lcdGlass)
                    shape.fill(RadialGradient(colors: [Theme.electric.opacity(0.16), .clear], center: .center, startRadius: 0, endRadius: 220))
                    ScanLines().clipShape(shape).opacity(0.5)
                    shape.strokeBorder(LinearGradient(colors: [.black.opacity(0.8), Theme.chrome.opacity(0.22)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
            }
    }
}

struct ScanLines: View {
    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 0
            while y < size.height {
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(0.18)))
                y += 3
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - LED

struct LED: View {
    var on: Bool
    var color: Color = Theme.electric
    var size: CGFloat = 7
    var body: some View {
        Circle()
            .fill(on ? AnyShapeStyle(RadialGradient(colors: [Theme.white, color, color.opacity(0.7)], center: UnitPoint(x: 0.35, y: 0.35), startRadius: 0, endRadius: size))
                     : AnyShapeStyle(Theme.graphite))
            .overlay(Circle().strokeBorder(Color.black.opacity(0.5), lineWidth: 0.6))
            .frame(width: size, height: size)
            .shadow(color: on ? color.opacity(0.9) : .clear, radius: size * 0.7)
            .animation(.easeOut(duration: 0.15), value: on)
    }
}

// MARK: - Backgrounds

struct StudioBackground: View {
    var body: some View {
        ZStack {
            Theme.navy
            RadialGradient(colors: [Color(hex: 0x123A63, opacity: 0.55), .clear], center: UnitPoint(x: 0.7, y: 0.0), startRadius: 0, endRadius: 900)
            RadialGradient(colors: [Color(hex: 0x0B4E7A, opacity: 0.25), .clear], center: UnitPoint(x: 0.1, y: 1.0), startRadius: 0, endRadius: 700)
            Canvas { ctx, size in
                // Faint instrument grid.
                let step: CGFloat = 28
                var p = Path()
                var x: CGFloat = 0
                while x < size.width { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height)); x += step }
                var y: CGFloat = 0
                while y < size.height { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)); y += step }
                ctx.stroke(p, with: .color(Theme.ice.opacity(0.025)), lineWidth: 0.5)
            }
        }
        .ignoresSafeArea()
    }
}

/// Horizontal brushed-aluminium texture.
struct BrushedMetal: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1B2D3E), Color(hex: 0x111F2D), Color(hex: 0x0C1825)], startPoint: .top, endPoint: .bottom)
            Canvas { ctx, size in
                var seed: UInt64 = 0x5EED
                var y: CGFloat = 0
                while y < size.height {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    let a = Double((seed >> 33) % 100) / 100
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                             with: .color(Color.white.opacity(0.012 + a * 0.025)))
                    y += 2
                }
            }
        }
    }
}

extension View {
    func glow(_ color: Color, radius: CGFloat = 6, active: Bool = true) -> some View {
        shadow(color: active ? color.opacity(0.75) : .clear, radius: radius)
    }
}

// MARK: - Formatting

enum Fmt {
    static func hz(_ f: Double) -> String {
        if f >= 1000 {
            let k = f / 1000
            return k == k.rounded() ? "\(Int(k))k" : String(format: "%.1fk", k)
        }
        return "\(Int(f.rounded()))"
    }
    static func hzLong(_ f: Double) -> String { f >= 1000 ? "\(hz(f))Hz" : "\(Int(f.rounded())) Hz" }
    static func db(_ v: Double, plus: Bool = true) -> String {
        let r = (v * 10).rounded() / 10
        let s = String(format: "%.1f", abs(r))
        if r > 0 { return (plus ? "+" : "") + s }
        if r < 0 { return "-" + s }
        return "0.0"
    }
    static func rate(_ r: Double) -> String {
        r.truncatingRemainder(dividingBy: 1000) == 0 ? "\(Int(r / 1000))" : String(format: "%.1f", r / 1000)
    }
}

/// The macOS 27 SDK declares `@State` as a macro whose implementation ships only with Xcode.
/// This alias names SwiftUI's `State` property-wrapper type directly, so the app also builds
/// with the Command Line Tools. Semantics are identical to `@State`.
typealias ViewState<Value> = SwiftUI.State<Value>
