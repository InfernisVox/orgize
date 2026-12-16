import SwiftUI
import OrgizeCore

/// Draws dependency arrows (solid, left → right) and subtask links (dashed, top → bottom)
/// in screen space, so lines stay crisp at every zoom level.
struct EdgeLayer: View {
    let planner: Planner
    let frameOf: (UUID) -> CGRect?
    let link: BoardView.LinkDrag?

    var body: some View {
        Canvas { ctx, _ in
            // Subtask links
            for t in planner.data.tasks {
                guard let pid = t.parentID, let a = frameOf(pid), let b = frameOf(t.id) else { continue }
                let p1 = CGPoint(x: a.midX, y: a.maxY), p2 = CGPoint(x: b.midX, y: b.minY)
                let clash = planner.conflicts(of: t.id).contains { $0.otherID == pid }
                let color = clash ? Color.orange : t.accent(in: planner)
                ctx.stroke(Self.curve(p1, p2, vertical: true), with: .color(color.opacity(0.75)),
                           style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [5, 4]))
                ctx.fill(Path(ellipseIn: CGRect(x: p2.x - 3, y: p2.y - 3, width: 6, height: 6)), with: .color(color))
            }
            // Dependencies
            for d in planner.data.dependencies {
                guard let a = frameOf(d.from), let b = frameOf(d.to),
                      let from = planner.byID[d.from] else { continue }
                let p1 = CGPoint(x: a.maxX, y: a.midY), p2 = CGPoint(x: b.minX, y: b.midY)
                let clash = planner.conflicts(of: d.to).contains { $0.kind == .startsBeforeDependency && $0.otherID == d.from }
                let color: Color = clash ? .orange : (from.isDone ? Color(hex: "#22C55E") : .primary.opacity(0.45))
                ctx.stroke(Self.curve(p1, p2, vertical: false), with: .color(color),
                           style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                ctx.fill(Self.arrowHead(at: p2, from: CGPoint(x: p2.x - 20, y: p2.y)), with: .color(color))
            }
            // Live link while dragging from a port
            if let link, let a = frameOf(link.source) {
                let vertical = link.kind == .subtask
                let p1 = vertical ? CGPoint(x: a.midX, y: a.maxY) : CGPoint(x: a.maxX, y: a.midY)
                var p2 = link.point
                if let t = link.target, let b = frameOf(t) {
                    p2 = vertical ? CGPoint(x: b.midX, y: b.minY) : CGPoint(x: b.minX, y: b.midY)
                }
                ctx.stroke(Self.curve(p1, p2, vertical: vertical), with: .color(.accentColor),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: vertical ? [5, 4] : []))
                ctx.fill(Path(ellipseIn: CGRect(x: p2.x - 4, y: p2.y - 4, width: 8, height: 8)), with: .color(.accentColor))
            }
        }
    }

    static func curve(_ p1: CGPoint, _ p2: CGPoint, vertical: Bool) -> Path {
        var p = Path()
        p.move(to: p1)
        if vertical {
            let d = max(30, abs(p2.y - p1.y) * 0.5)
            p.addCurve(to: p2, control1: CGPoint(x: p1.x, y: p1.y + d), control2: CGPoint(x: p2.x, y: p2.y - d))
        } else {
            let d = max(40, abs(p2.x - p1.x) * 0.5)
            p.addCurve(to: p2, control1: CGPoint(x: p1.x + d, y: p1.y), control2: CGPoint(x: p2.x - d, y: p2.y))
        }
        return p
    }

    /// Midpoint of the bezier used by `curve` (t = 0.5 of a symmetric cubic).
    static func mid(_ p1: CGPoint, _ p2: CGPoint, vertical: Bool) -> CGPoint {
        CGPoint(x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2)
    }

    static func arrowHead(at tip: CGPoint, from: CGPoint) -> Path {
        let angle = atan2(tip.y - from.y, tip.x - from.x)
        let len: CGFloat = 8, spread: CGFloat = .pi / 7
        var p = Path()
        p.move(to: tip)
        p.addLine(to: CGPoint(x: tip.x - len * cos(angle - spread), y: tip.y - len * sin(angle - spread)))
        p.addLine(to: CGPoint(x: tip.x - len * cos(angle + spread), y: tip.y - len * sin(angle + spread)))
        p.closeSubpath()
        return p
    }
}
