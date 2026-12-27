import SwiftUI
import OrguysCore

/// Colours of the fields, taken from the brand scales. Neighbours always differ, also where the circle closes.
enum WheelColors {
    private static let fills = [Theme.Green.s300, Theme.Green.s800, Theme.Beige.s200, Theme.Green.s700]
    private static let texts = [Theme.Green.s900, Theme.Beige.s200, Theme.Green.s900, Theme.Beige.s100]
    static func index(_ i: Int, of n: Int) -> Int { i == n - 1 && i % 4 == 0 && n > 1 ? 2 : i % 4 }
    static func fill(_ i: Int, of n: Int) -> Color { fills[index(i, of: n)] }
    static func text(_ i: Int, of n: Int) -> Color { texts[index(i, of: n)] }
}

/// The turning part: fields with symbol and title. Drawn once; turning only rotates the finished picture.
struct WheelDisc: View, Equatable {
    struct Field: Equatable { var emoji: String; var title: String }
    let fields: [Field]
    var labels = true
    /// Radius kept free in the middle for the button.
    var hub: CGFloat = 52

    var body: some View {
        Canvas { ctx, size in
            let n = max(fields.count, 1), r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2), step = 360 / Double(n)
            if fields.isEmpty { ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(Theme.fill)) }
            for i in fields.indices {
                let a = Double(i) * step - 90
                ctx.fill(WheelSector(from: a, to: a + step).path(in: CGRect(origin: .zero, size: size)), with: .color(WheelColors.fill(i, of: n)))
            }
            // Light from the middle, darker towards the rim.
            let whole = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.fill(whole, with: .radialGradient(Gradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.22)]), center: c, startRadius: hub, endRadius: r))
            if labels {
                // Thin fields: smaller type, and a title ends where its field gets narrower than the letters.
                let font = min(max(10.5, min(15, r / 17)), max(6.5, r * 0.55 * step * .pi / 180 * 0.8)), inset: CGFloat = 16
                let inner = max(hub + 6, step < 24 ? font * 0.95 / (step * .pi / 180) : 0)
                for (i, f) in fields.enumerated() {
                    var g = ctx
                    g.translateBy(x: c.x, y: c.y)
                    g.rotate(by: .degrees((Double(i) + 0.5) * step - 90))
                    var right = r - inset
                    if !f.emoji.isEmpty {
                        g.draw(g.resolve(Text(f.emoji).font(.system(size: font * 1.25))), at: CGPoint(x: right, y: 0), anchor: .trailing)
                        right -= font * 1.25 + 8
                    }
                    // Up to two lines while the field is wide enough for them near the middle.
                    let lines = Self.lines(f.title, room: right - inner, max: step >= 24 ? 2 : 1) { g.resolve(label($0, font, .black)).measure(in: Self.free).width }
                    for (k, line) in lines.enumerated() {
                        let y = (CGFloat(k) - CGFloat(lines.count - 1) / 2) * font * 1.15
                        g.draw(g.resolve(label(line, font, WheelColors.text(i, of: n))), at: CGPoint(x: right, y: y), anchor: .trailing)
                    }
                }
            }
            for i in fields.indices where n > 1 && n <= 36 {
                let a = (Double(i) * step - 90) * .pi / 180, d = r - 6
                let p = CGRect(x: c.x + cos(a) * d - 3, y: c.y + sin(a) * d - 3, width: 6, height: 6)
                ctx.fill(Path(ellipseIn: p), with: .color(Theme.Beige.s50))
            }
        }
        .accessibilityHidden(true)
    }

    private static let free = CGSize(width: CGFloat.infinity, height: 100)
    private func label(_ s: String, _ size: CGFloat, _ color: Color) -> Text { Text(s).font(.ui(size, .semibold)).foregroundStyle(color) }

    /// Breaks a title between words into at most `max` lines; what still does not fit ends in "…".
    static func lines(_ title: String, room: CGFloat, max: Int, width: (String) -> CGFloat) -> [String] {
        func cut(_ s: String) -> String {
            guard width(s) > room else { return s }
            var n = s.count - 1
            while n > 1, width(s.prefix(n).trimmingCharacters(in: .whitespaces) + "…") > room { n -= 1 }
            return s.prefix(n).trimmingCharacters(in: .whitespaces) + "…"
        }
        guard max > 1, width(title) > room else { return [cut(title)] }
        // Hyphens stay at the end of the first line ("Secondhand-" / "Challenge").
        let words = title.replacingOccurrences(of: "-", with: "-\u{0}").split(whereSeparator: { $0 == " " || $0 == "\u{0}" }).map(String.init)
        func join(_ w: ArraySlice<String>) -> String { w.reduce("") { $0.isEmpty || $0.hasSuffix("-") ? $0 + $1 : $0 + " " + $1 } }
        guard words.count > 1 else { return [cut(title)] }
        var k = 1
        while k < words.count - 1, width(join(words[0...k])) <= room { k += 1 }
        return [cut(join(words[..<k])), cut(join(words[k...]))]
    }
}

struct WheelSector: Shape {
    let from: Double, to: Double
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), radius = min(r.width, r.height) / 2
        if to - from >= 360 { return Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius)) }
        p.move(to: c)
        p.addArc(center: c, radius: radius, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Fixed rim with bulbs: every other one is lit at rest, they chase during a spin and blink on a win.
struct WheelRim: View, Equatable {
    enum Mode: Equatable { case rest, spinning, won }
    let mode: Mode
    let phase: Int
    private let count = 24

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2, c = CGPoint(x: size.width / 2, y: size.height / 2), w: CGFloat = 20
            let ring = Path(ellipseIn: CGRect(x: c.x - r + w / 2, y: c.y - r + w / 2, width: 2 * r - w, height: 2 * r - w))
            ctx.stroke(ring, with: .linearGradient(Gradient(colors: [Theme.Beige.s800, Theme.Beige.s900]), startPoint: .zero,
                                                   endPoint: CGPoint(x: size.width, y: size.height)), lineWidth: w)
            for i in 0..<count {
                let a = Double(i) / Double(count) * 2 * .pi - .pi / 2, d = r - w / 2
                let p = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
                let lit = switch mode {
                case .rest: i % 2 == 0
                case .spinning: (i - phase) % 4 == 0
                case .won: phase % 2 == 0
                }
                func dot(_ s: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - s, y: p.y - s, width: 2 * s, height: 2 * s)) }
                if lit { ctx.fill(dot(6.5), with: .color(Theme.lime.opacity(0.25))) }
                ctx.fill(dot(3), with: .color(lit ? Theme.Green.s100 : Theme.Beige.s700))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Drop shape pointing down into the wheel; it hangs at its top end.
struct WheelPointer: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, top = r.minY + w / 2
        p.move(to: CGPoint(x: r.midX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: top), control: CGPoint(x: r.minX + w * 0.12, y: r.minY + r.height * 0.62))
        p.addArc(center: CGPoint(x: r.midX, y: top), radius: w / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY), control: CGPoint(x: r.maxX - w * 0.12, y: r.minY + r.height * 0.62))
        p.closeSubpath()
        return p
    }
}

/// One burst of paper from the wheel; runs for `WheelConfetti.length` seconds and then draws nothing.
struct WheelConfetti: View {
    static let length = 2.6
    let start: Date
    let origin: UnitPoint

    private struct Bit { var vx, vy, spin, size, hue: Double; var round: Bool }
    private static let bits: [Bit] = {
        var s: UInt64 = 0x2545F4914F6CDD1D
        func rnd() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double(s >> 11) / Double(1 << 53) }
        return (0..<120).map { _ in
            let a = rnd() * 2 * .pi, v = 180 + rnd() * 620
            return Bit(vx: cos(a) * v, vy: sin(a) * v - 260, spin: rnd() * 14 - 7, size: 5 + rnd() * 6, hue: rnd(), round: rnd() < 0.3)
        }
    }()
    private static let colors = [Theme.lime, Theme.Beige.s200, Theme.Green.s500, Theme.Green.s100, Color(hex: "#FF7A6B")]

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard t >= 0, t < Self.length else { return }
                let o = CGPoint(x: size.width * origin.x, y: size.height * origin.y)
                let drag = (1 - exp(-2.2 * t)) / 2.2 // air resistance
                for b in Self.bits {
                    var g = ctx
                    g.opacity = min(1, (Self.length - t) / 0.8)
                    g.translateBy(x: o.x + b.vx * drag, y: o.y + b.vy * drag + 190 * t * t)
                    g.rotate(by: .radians(b.spin * t))
                    g.scaleBy(x: 1, y: abs(cos(b.spin * t * 1.6)) * 0.85 + 0.15) // tumbling
                    let r = CGRect(x: -b.size / 2, y: -b.size / 2, width: b.size, height: b.round ? b.size : b.size * 0.6)
                    g.fill(b.round ? Path(ellipseIn: r) : Path(roundedRect: r, cornerRadius: 1),
                           with: .color(Self.colors[Int(b.hue * Double(Self.colors.count)) % Self.colors.count]))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
