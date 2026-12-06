// Renders the XM5 Studio app icon (an original design: a navy acrylic tile with a chrome ring,
// a blue LED arc and an EQ curve) into an .iconset. Usage: swift scripts/make_icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Tile (macOS icon grid: ~80% with rounded corners).
    let inset = s * 0.1
    let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: tile.width * 0.225, cornerHeight: tile.width * 0.225, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.addPath(tilePath); ctx.setFillColor(color(0x07182C).cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    let grad = CGGradient(colorsSpace: nil, colors: [color(0x1B4A78).cgColor, color(0x07182C).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(grad, startCenter: CGPoint(x: s * 0.62, y: s * 0.78), startRadius: 0,
                           endCenter: CGPoint(x: s * 0.5, y: s * 0.5), endRadius: s * 0.62, options: [.drawsAfterEndLocation])
    // Acrylic sheen.
    let sheen = CGGradient(colorsSpace: nil, colors: [NSColor.white.withAlphaComponent(0.16).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: s * 0.2, y: s * 0.9), end: CGPoint(x: s * 0.55, y: s * 0.5), options: [])
    ctx.restoreGState()
    // Chrome bezel.
    ctx.addPath(tilePath); ctx.setStrokeColor(color(0xDCE6ED, 0.55).cgColor); ctx.setLineWidth(s * 0.006); ctx.strokePath()

    let c = CGPoint(x: s / 2, y: s / 2)
    let r = s * 0.27
    // Chrome ring.
    ctx.setLineWidth(s * 0.035)
    ctx.setStrokeColor(color(0xBFCCD6).cgColor)
    ctx.addArc(center: c, radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: false); ctx.strokePath()
    ctx.setLineWidth(s * 0.006)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.7).cgColor)
    ctx.addArc(center: c, radius: r + s * 0.017, startAngle: .pi * 0.15, endAngle: .pi * 0.85, clockwise: false); ctx.strokePath()

    // LED arc dots.
    for i in 0..<27 {
        let n = CGFloat(i) / 26
        let a = (225 - 270 * n) * .pi / 180
        let p = CGPoint(x: c.x + cos(a) * (r + s * 0.075), y: c.y + sin(a) * (r + s * 0.075))
        let lit = n < 0.72
        ctx.saveGState()
        if lit { ctx.setShadow(offset: .zero, blur: s * 0.015, color: color(0x51E5FF).cgColor) }
        ctx.setFillColor((lit ? color(n > 0.55 ? 0x51E5FF : 0x369CFF) : color(0x253747)).cgColor)
        let d = s * 0.014
        ctx.fillEllipse(in: CGRect(x: p.x - d, y: p.y - d, width: d * 2, height: d * 2))
        ctx.restoreGState()
    }

    // EQ curve inside the ring.
    let curve = CGMutablePath()
    for i in 0...100 {
        let t = CGFloat(i) / 100
        let x = c.x - r * 0.78 + t * r * 1.56
        let y = c.y - r * 0.05 + r * 0.36 * exp(-pow((t - 0.18) / 0.14, 2)) - r * 0.12 * exp(-pow((t - 0.55) / 0.12, 2)) + r * 0.2 * exp(-pow((t - 0.86) / 0.1, 2))
        if i == 0 { curve.move(to: CGPoint(x: x, y: y)) } else { curve.addLine(to: CGPoint(x: x, y: y)) }
    }
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: s * 0.03, color: color(0x51E5FF).cgColor)
    ctx.addPath(curve); ctx.setStrokeColor(color(0xF5FAFF).cgColor); ctx.setLineWidth(s * 0.016); ctx.setLineCap(.round); ctx.strokePath()
    ctx.restoreGState()

    // "XM5" plate.
    let font = NSFont.systemFont(ofSize: s * 0.085, weight: .heavy)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color(0xDCE6ED), .kern: s * 0.01]
    let str = NSAttributedString(string: "XM5", attributes: attrs)
    let sz = str.size()
    str.draw(at: CGPoint(x: c.x - sz.width / 2, y: c.y - r * 0.72))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! render(px).write(to: out.appendingPathComponent("icon_\(name).png"))
}
print("wrote \(out.path)")
