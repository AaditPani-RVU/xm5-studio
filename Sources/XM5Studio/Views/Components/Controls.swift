import SwiftUI

// MARK: - Seven-segment LCD digits

/// Draws numbers as slanted seven-segment LCD digits, with unlit "ghost" segments behind —
/// the look of a 2000s MiniDisc deck display.
struct SevenSegment: View {
    var text: String
    var height: CGFloat = 28
    var color: Color = Theme.cyan
    var ghost = true

    private static let map: [Character: UInt8] = [
        // bits: a b c d e f g  (a = top, clockwise, g = middle)
        "0": 0b1111110, "1": 0b0110000, "2": 0b1101101, "3": 0b1111001, "4": 0b0110011,
        "5": 0b1011011, "6": 0b1011111, "7": 0b1110000, "8": 0b1111111, "9": 0b1111011,
        "-": 0b0000001, " ": 0, "A": 0b1110111, "b": 0b0011111, "C": 0b1001110, "d": 0b0111101,
        "E": 0b1001111, "F": 0b1000111, "H": 0b0110111, "L": 0b0001110, "P": 0b1100111,
        "r": 0b0000101, "o": 0b0011101, "n": 0b0010101, "U": 0b0111110, "t": 0b0001111,
    ]

    private var cells: [(Character, Bool)] {
        var out: [(Character, Bool)] = []
        for ch in text where ch != "+" {
            if ch == "." || ch == ":" {
                if !out.isEmpty { out[out.count - 1].1 = true } else { out.append((" ", true)) }
            } else {
                out.append((ch, false))
            }
        }
        return out
    }

    var body: some View {
        let w = height * 0.56
        let gap = height * 0.16
        let c = cells
        Canvas { ctx, _ in
            for (i, cell) in c.enumerated() {
                let x = CGFloat(i) * (w + gap)
                let bits = Self.map[cell.0] ?? 0
                draw(&ctx, bits: bits, origin: CGPoint(x: x, y: 0), w: w, h: height)
                if cell.1 {
                    let r = height * 0.09
                    ctx.fill(Path(ellipseIn: CGRect(x: x + w + gap * 0.5 - r * 0.2 - height * 0.06, y: height - r * 2, width: r * 2, height: r * 2)),
                             with: .color(color))
                }
            }
        }
        .frame(width: CGFloat(c.count) * (w + gap), height: height)
        .shadow(color: color.opacity(0.55), radius: height * 0.12)
        .accessibilityLabel(text)
    }

    private func draw(_ ctx: inout GraphicsContext, bits: UInt8, origin: CGPoint, w: CGFloat, h: CGFloat) {
        let t = max(2, h * 0.11)           // segment thickness
        let skew = h * 0.1                // italic slant
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x + skew * (1 - y / h), y: origin.y + y)
        }
        func hseg(_ y: CGFloat) -> Path {
            var p = Path()
            p.move(to: pt(t * 0.6, y)); p.addLine(to: pt(t * 1.1, y - t / 2)); p.addLine(to: pt(w - t * 1.1, y - t / 2))
            p.addLine(to: pt(w - t * 0.6, y)); p.addLine(to: pt(w - t * 1.1, y + t / 2)); p.addLine(to: pt(t * 1.1, y + t / 2)); p.closeSubpath()
            return p
        }
        func vseg(_ x: CGFloat, _ y0: CGFloat, _ y1: CGFloat) -> Path {
            var p = Path()
            p.move(to: pt(x, y0 + t * 0.6)); p.addLine(to: pt(x + t / 2, y0 + t * 1.1)); p.addLine(to: pt(x + t / 2, y1 - t * 1.1))
            p.addLine(to: pt(x, y1 - t * 0.6)); p.addLine(to: pt(x - t / 2, y1 - t * 1.1)); p.addLine(to: pt(x - t / 2, y0 + t * 1.1)); p.closeSubpath()
            return p
        }
        let mid = h / 2
        let segs: [Path] = [
            hseg(t / 2), vseg(w - t / 2, t / 2, mid), vseg(w - t / 2, mid, h - t / 2),
            hseg(h - t / 2), vseg(t / 2, mid, h - t / 2), vseg(t / 2, t / 2, mid), hseg(mid),
        ]
        for (i, s) in segs.enumerated() {
            let lit = bits & (1 << (6 - i)) != 0
            if lit { ctx.fill(s, with: .color(color)) } else if ghost { ctx.fill(s, with: .color(color.opacity(0.07))) }
        }
    }
}

// MARK: - Vertical fader

/// Studio fader with a chrome cap, centre-detent fill and LED ladder. Drag is relative
/// (no jump on click); ⌥-drag for fine control; double-click returns to 0 dB.
struct VerticalFader: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = -12...12
    var label: String = ""
    var accent: Color = Theme.electric
    var height: CGFloat = 200

    @ViewState private var dragStart: Double?

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let capH: CGFloat = 26
            let travel = h - capH
            let norm = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            let capY = travel * (1 - norm)
            let zeroNorm = (0 - range.lowerBound) / (range.upperBound - range.lowerBound)
            let zeroY = travel * (1 - zeroNorm) + capH / 2
            let midX = g.size.width / 2

            ZStack(alignment: .topLeading) {
                // LED ladder.
                Canvas { ctx, size in
                    let count = 25
                    for i in 0..<count {
                        let y = capH / 2 + travel * CGFloat(i) / CGFloat(count - 1)
                        let v = range.upperBound - (range.upperBound - range.lowerBound) * Double(i) / Double(count - 1)
                        let lit = (value >= 0 && v <= value && v >= 0) || (value < 0 && v >= value && v <= 0)
                        let r = CGRect(x: midX - 16, y: y - 1, width: 4, height: 2)
                        ctx.fill(Path(roundedRect: r, cornerRadius: 1), with: .color(lit ? accent : Theme.graphite.opacity(0.9)))
                        let r2 = r.offsetBy(dx: 28, dy: 0)
                        ctx.fill(Path(roundedRect: r2, cornerRadius: 1), with: .color(lit ? accent : Theme.graphite.opacity(0.9)))
                    }
                }
                // Slot.
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.black.opacity(0.55))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.chrome.opacity(0.15), lineWidth: 0.7))
                    .frame(width: 6, height: travel)
                    .position(x: midX, y: capH / 2 + travel / 2)
                // Fill from 0 dB.
                let fillTop = min(zeroY, capY + capH / 2), fillBottom = max(zeroY, capY + capH / 2)
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(colors: [Theme.cyan, accent], startPoint: .top, endPoint: .bottom))
                    .frame(width: 4, height: max(0, fillBottom - fillTop))
                    .position(x: midX, y: (fillTop + fillBottom) / 2)
                    .glow(accent, radius: 5)
                // Cap.
                FaderCap(active: dragStart != nil, accent: accent)
                    .frame(width: 34, height: capH)
                    .position(x: midX, y: capY + capH / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { d in
                        if dragStart == nil { dragStart = value }
                        let fine = NSEvent.modifierFlags.contains(.option) ? 0.2 : 1.0
                        let delta = -Double(d.translation.height / travel) * (range.upperBound - range.lowerBound) * fine
                        value = min(max(dragStart! + delta, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = 0 })
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Fmt.db(value)) decibels")
        .accessibilityAdjustableAction { dir in
            value = min(max(value + (dir == .increment ? 0.5 : -0.5), range.lowerBound), range.upperBound)
        }
    }
}

struct FaderCap: View {
    var active: Bool
    var accent: Color
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.chromeFace)
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .black.opacity(0.45)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            VStack(spacing: 3) {
                ForEach(0..<3) { _ in Rectangle().fill(Color.black.opacity(0.18)).frame(height: 0.7) }
            }.padding(.horizontal, 6)
            Rectangle().fill(active ? Theme.cyan : accent).frame(height: 2).padding(.horizontal, 3)
                .glow(accent, radius: 3)
        }
        .shadow(color: .black.opacity(0.55), radius: 3, y: 2)
        .scaleEffect(active ? 1.05 : 1)
        .animation(.spring(duration: 0.2), value: active)
    }
}

// MARK: - Rotary knob

/// Chrome rotary control with an LED ring. Vertical drag; ⌥ for fine; double-click resets.
struct RotaryKnob: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var defaultValue: Double = 0
    var label: String
    var size: CGFloat = 86
    var accent: Color = Theme.electric
    var format: (Double) -> String = { Fmt.db($0) }
    var unit = "dB"

    @ViewState private var dragStart: Double?

    private var norm: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                // LED ring (270°).
                Canvas { ctx, sz in
                    let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                    let r = sz.width / 2 - 4
                    let count = 31
                    let zeroN = (defaultValue - range.lowerBound) / (range.upperBound - range.lowerBound)
                    for i in 0..<count {
                        let n = Double(i) / Double(count - 1)
                        let ang = Angle.degrees(135 + 270 * n).radians
                        let p = CGPoint(x: c.x + cos(ang) * r, y: c.y + sin(ang) * r)
                        let lit = (n >= min(zeroN, norm) - 0.001 && n <= max(zeroN, norm) + 0.001)
                        let dot = Path(ellipseIn: CGRect(x: p.x - 1.8, y: p.y - 1.8, width: 3.6, height: 3.6))
                        if lit {
                            ctx.drawLayer { l in
                                l.addFilter(.shadow(color: accent, radius: 3))
                                l.fill(dot, with: .color(accent))
                            }
                        } else {
                            ctx.fill(dot, with: .color(Theme.graphite))
                        }
                    }
                }
                // Knob body.
                Circle()
                    .fill(AngularGradient(colors: [Color(hex: 0xE9F0F5), Color(hex: 0x8C9BA8), Color(hex: 0xF5F9FB), Color(hex: 0x7D8C99), Color(hex: 0xE9F0F5)], center: .center))
                    .overlay(Circle().fill(RadialGradient(colors: [.white.opacity(0.35), .clear], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.4)))
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: 1))
                    .padding(size * 0.17)
                    .shadow(color: .black.opacity(0.6), radius: 6, y: 4)
                // Indicator.
                Capsule()
                    .fill(accent)
                    .frame(width: 3, height: size * 0.14)
                    .glow(accent, radius: 3)
                    .offset(y: -size * 0.22)
                    .rotationEffect(.degrees(-135 + 270 * norm))
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { d in
                        if dragStart == nil { dragStart = value }
                        let fine = NSEvent.modifierFlags.contains(.option) ? 0.2 : 1.0
                        let delta = Double(-d.translation.height + d.translation.width * 0.5) / 160 * (range.upperBound - range.lowerBound) * fine
                        value = ((min(max(dragStart! + delta, range.lowerBound), range.upperBound)) * 10).rounded() / 10
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = defaultValue })

            VStack(spacing: 2) {
                Text("\(format(value)) \(unit)").font(Theme.lcd(12, weight: .semibold)).foregroundStyle(Theme.cyan)
                    .monospacedDigit()
                InstrumentLabel(label, size: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(format(value)) \(unit)")
        .accessibilityAdjustableAction { dir in
            value = min(max(value + (dir == .increment ? 0.5 : -0.5), range.lowerBound), range.upperBound)
        }
    }
}

// MARK: - Buttons

/// Rounded industrial push button with an optional LED.
struct HardwareButtonStyle: ButtonStyle {
    var lit = false
    var accent: Color = Theme.electric
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11 : 12, weight: .semibold))
            .foregroundStyle(lit ? Theme.white : Theme.ice.opacity(0.85))
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 5 : 8)
            .background {
                let shape = RoundedRectangle(cornerRadius: compact ? 7 : 9, style: .continuous)
                ZStack {
                    shape.fill(LinearGradient(colors: lit ? [accent.opacity(0.55), accent.opacity(0.28)]
                                                          : [Color(hex: 0x23405E, opacity: 0.85), Color(hex: 0x10243A, opacity: 0.9)],
                                              startPoint: .top, endPoint: .bottom))
                    shape.strokeBorder(LinearGradient(colors: [Theme.chrome.opacity(lit ? 0.7 : 0.38), Color.black.opacity(0.5)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    if configuration.isPressed { shape.fill(Color.black.opacity(0.25)) }
                }
                .shadow(color: lit ? accent.opacity(0.5) : .black.opacity(0.4), radius: lit ? 8 : 3, y: configuration.isPressed ? 0 : 2)
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Large round power button with LED ring — the master EQ switch.
struct PowerButton: View {
    var on: Bool
    var label: String
    var size: CGFloat = 54
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(on ? Theme.cyan : Theme.graphite, lineWidth: 2.5)
                    .glow(Theme.cyan, radius: 8, active: on)
                Circle()
                    .fill(Theme.chromeFace)
                    .overlay(Circle().fill(RadialGradient(colors: [.white.opacity(0.5), .clear], center: UnitPoint(x: 0.4, y: 0.3), startRadius: 0, endRadius: size * 0.4)))
                    .padding(6)
                    .shadow(color: .black.opacity(0.5), radius: 4, y: 3)
                Image(systemName: "power")
                    .font(.system(size: size * 0.3, weight: .bold))
                    .foregroundStyle(on ? Theme.electric : Theme.graphiteLight)
                    .glow(Theme.electric, radius: 4, active: on)
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(on ? "On" : "Off")
    }
}

/// Segmented hardware selector (looks like a row of latching buttons).
struct SegmentedSwitch<T: Hashable>: View {
    @Binding var selection: T
    var options: [(T, String)]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let (v, title) = options[i]
                Button { withAnimation(.easeOut(duration: 0.15)) { selection = v } } label: {
                    HStack(spacing: 6) {
                        LED(on: selection == v, color: Theme.cyan, size: 5)
                        Text(title)
                    }
                }
                .buttonStyle(HardwareButtonStyle(lit: selection == v, compact: true))
            }
        }
    }
}

/// Small toggle rendered as a latching LED button.
struct LEDToggle: View {
    @Binding var isOn: Bool
    var title: String
    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 7) {
                LED(on: isOn, color: Theme.cyan, size: 6)
                Text(title)
            }
        }
        .buttonStyle(HardwareButtonStyle(lit: isOn, compact: true))
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

// MARK: - Jog dial

/// A nod to the jog dial on 2000s Sony handhelds and laptops: drag or scroll to step through
/// a list with detents. Click the centre to confirm.
struct JogDial: View {
    var count: Int
    @Binding var index: Int
    var size: CGFloat = 120
    var onCommit: () -> Void = {}

    @ViewState private var accum: CGFloat = 0
    @ViewState private var rotation: Double = 0

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.5)).overlay(Circle().strokeBorder(Theme.chromeStroke, lineWidth: 1))
            // Knurled rim.
            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                let r0 = sz.width / 2 - 4, r1 = sz.width / 2 - 13
                for i in 0..<60 {
                    let a = Double(i) / 60 * 2 * .pi + rotation * .pi / 180
                    var p = Path()
                    p.move(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
                    p.addLine(to: CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0))
                    ctx.stroke(p, with: .color(Theme.chrome.opacity(i % 5 == 0 ? 0.55 : 0.22)), lineWidth: 1)
                }
            }
            Circle()
                .fill(AngularGradient(colors: [Color(hex: 0xC9D5DE), Color(hex: 0x6F7F8D), Color(hex: 0xE8EFF4), Color(hex: 0x6F7F8D), Color(hex: 0xC9D5DE)], center: .center, angle: .degrees(rotation)))
                .padding(16)
                .shadow(color: .black.opacity(0.5), radius: 5, y: 3)
            Circle().fill(Theme.navyDeep).padding(size * 0.33)
                .overlay(Circle().strokeBorder(Theme.cyan.opacity(0.6), lineWidth: 1).padding(size * 0.33))
                .glow(Theme.cyan, radius: 4)
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.cyan)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { d in
                    let delta = d.translation.width - d.translation.height
                    let steps = Int((delta - accum) / 28)
                    if steps != 0 {
                        accum += CGFloat(steps) * 28
                        step(steps)
                    }
                }
                .onEnded { _ in accum = 0 }
        )
        .onTapGesture { onCommit() }
        .accessibilityElement()
        .accessibilityLabel("Preset jog dial")
        .accessibilityAdjustableAction { dir in step(dir == .increment ? 1 : -1) }
        .accessibilityAction { onCommit() }
    }

    private func step(_ n: Int) {
        guard count > 0 else { return }
        index = ((index + n) % count + count) % count
        withAnimation(.spring(duration: 0.25)) { rotation += Double(n) * 18 }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}
