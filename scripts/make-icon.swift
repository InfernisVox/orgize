// Renders the Orgize app icon (connected nodes + timeline bars) into an .iconset folder.
// Usage: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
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
    ctx.addPath(shape); ctx.setFillColor(color(0x18181B)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                       colors: [color(0x27272A), color(0x09090B)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
    // Glass highlight
    let hl = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                        colors: [color(0xFFFFFF, 0.16), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(hl, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.midY), options: [])

    // Timeline bars (Figma palette)
    func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: UInt32) {
        ctx.addPath(CGPath(roundedRect: CGRect(x: x * u, y: y * u, width: w * u, height: h * u),
                           cornerWidth: h * u / 2.4, cornerHeight: h * u / 2.4, transform: nil))
        ctx.setFillColor(color(c)); ctx.fillPath()
    }
    bar(220, 300, 420, 46, 0x7F14F0)
    bar(300, 230, 300, 52, 0xFFCD29)

    // Nodes + links
    let nodes: [CGPoint] = [CGPoint(x: 300, y: 650), CGPoint(x: 560, y: 520), CGPoint(x: 720, y: 720)]
    ctx.setStrokeColor(color(0xFFFFFF, 0.85)); ctx.setLineWidth(22 * u); ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: nodes[0].x * u, y: nodes[0].y * u))
    ctx.addCurve(to: CGPoint(x: nodes[1].x * u, y: nodes[1].y * u),
                 control1: CGPoint(x: 430 * u, y: 650 * u), control2: CGPoint(x: 430 * u, y: 520 * u))
    ctx.move(to: CGPoint(x: nodes[1].x * u, y: nodes[1].y * u))
    ctx.addCurve(to: CGPoint(x: nodes[2].x * u, y: nodes[2].y * u),
                 control1: CGPoint(x: 660 * u, y: 520 * u), control2: CGPoint(x: 620 * u, y: 720 * u))
    ctx.strokePath()
    for (i, n) in nodes.enumerated() {
        let r: CGFloat = i == 1 ? 74 : 60
        let rect = CGRect(x: (n.x - r) * u, y: (n.y - r) * u, width: 2 * r * u, height: 2 * r * u)
        ctx.setFillColor(color(0xFFFFFF)); ctx.fillEllipse(in: rect)
        let inner = rect.insetBy(dx: 22 * u, dy: 22 * u)
        ctx.setFillColor(color([0x66D575, 0xF24822, 0x0D99FF][i])); ctx.fillEllipse(in: inner)
    }
    // Milestone diamond
    let c = CGPoint(x: 760 * u, y: 323 * u), d: CGFloat = 70 * u
    ctx.move(to: CGPoint(x: c.x, y: c.y + d)); ctx.addLine(to: CGPoint(x: c.x + d, y: c.y))
    ctx.addLine(to: CGPoint(x: c.x, y: c.y - d)); ctx.addLine(to: CGPoint(x: c.x - d, y: c.y)); ctx.closePath()
    ctx.setFillColor(color(0xF24822)); ctx.fillPath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
print("ok")
