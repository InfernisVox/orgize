// Renders the Orgize app icon (assets/Logo.svg on a dark green → black grain background) into an .iconset folder.
// Usage: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// Logo palette (Figma "Postcontent"): green 0A2D14, lime D1E91F, cream ECECD4.
let greenDark: UInt32 = 0x082611   // slightly darker take on 0A2D14 for the gradient start
let black: UInt32 = 0x000000
let cream: UInt32 = 0xECECD4
let lime: UInt32 = 0xD1E91F

/// Deterministic monochrome noise, `px`×`px`, used as film grain.
func grain(_ px: Int) -> CGImage {
    var seed: UInt64 = 0x9E3779B97F4A7C15
    var bytes = [UInt8](repeating: 0, count: px * px)
    for i in bytes.indices {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        bytes[i] = UInt8(truncatingIfNeeded: seed >> 56)
    }
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    return CGImage(width: px, height: px, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: px,
                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                   provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let u = s / 1024

    // macOS icon grid: 824×824 rounded square centered in 1024.
    let body = CGRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
    let shape = CGPath(roundedRect: body, cornerWidth: 185 * u, cornerHeight: 185 * u, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * u), blur: 28 * u, color: color(0x000000, 0.28))
    ctx.addPath(shape); ctx.setFillColor(color(black)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()

    // Background: dark green top-left fading to black bottom-right.
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                       colors: [color(greenDark), color(0x041509), color(black)] as CFArray,
                       locations: [0, 0.35, 0.85])!
    ctx.drawLinearGradient(g, start: CGPoint(x: body.minX, y: body.maxY),
                           end: CGPoint(x: body.maxX, y: body.minY), options: [])

    // Grain: one noise pixel per output pixel, screen-blended so it reads as grain on the dark background.
    if px >= 64 {
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.setBlendMode(.screen)
        ctx.setAlpha(0.07)
        ctx.draw(grain(px), in: CGRect(x: 0, y: 0, width: s, height: s))
        ctx.restoreGState()
    }

    // Logo glyph from assets/Logo.svg (viewBox 0 0 130 130, y down) mapped onto the 824 body.
    let k = body.width / 130
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: body.minX + x * k, y: body.maxY - y * k) }
    let path = CGMutablePath()
    path.move(to: p(105.57, 32))
    path.addCurve(to: p(45.5, 32), control1: p(83.1187, 32), control2: p(60.3954, 32))
    path.addCurve(to: p(28.9239, 99.3838), control1: p(73, 66), control2: p(8.71889, 99.3838))
    path.addCurve(to: p(52.372, 99.3838), control1: p(36.7952, 99.3838), control2: p(47.4069, 99.3838))
    path.addCurve(to: p(70.8139, 82.3605), control1: p(67.2674, 99.3838), control2: p(70.8139, 95.1279))
    path.addCurve(to: p(70.8139, 70.3023), control1: p(70.8139, 75.9768), control2: p(70.8139, 75.0459))
    path.addCurve(to: p(96.3076, 70.4651), control1: p(70.8139, 53.2791), control2: p(96.3076, 53.4418))
    path.addLine(to: p(96.3076, 82.3605))
    ctx.addPath(path)
    ctx.setStrokeColor(color(cream)); ctx.setLineWidth(15.6 * k)
    ctx.setLineCap(.butt); ctx.setLineJoin(.miter)
    ctx.strokePath()

    let r = 7.8 * k, c = p(96.5209, 99.2651)
    ctx.setFillColor(color(lime))
    ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
print("ok")
