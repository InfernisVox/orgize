import AppKit
import SwiftUI
import OrgizeCore

/// The cooking process by what you need: one row per ingredient and per piece of equipment (oven, grill,
/// pan …); a bar shows when it is in use. Where things come together in a step, a square line joins
/// them, drawn in the gap before the bars so it never crosses a box.
struct RecipeTimelineView: View {
    let recipe: Recipe
    var onClose: (() -> Void)? = nil

    private let rowH: CGFloat = 40
    private let labelW: CGFloat = 220
    private let headH: CGFloat = 22

    var body: some View {
        let slots = RecipeStructure.timeline(recipe)
        let lanes = RecipeStructure.lanes(recipe)
        let total = max(slots.map { $0.start + $0.minutes }.max() ?? 1, 1)
        VStack(alignment: .leading, spacing: Theme.m) {
            HStack {
                Text("Ablauf").font(Typo.headline)
                Text("etwa \(RecipeFormat.duration(total))").font(.ui(13)).foregroundStyle(Theme.mutedText)
                Spacer()
                HStack(spacing: 10) {
                    legend(.tool, "Gerät")
                    legend(.active, "Zutat")
                    legend(.passive, "läuft nebenbei")
                }
                if let onClose {
                    Button(action: onClose) { Image(systemName: "xmark") }
                        .buttonStyle(GhostButtonStyle(padding: 5)).help("Zeitstrahl ausblenden")
                }
            }
            if lanes.isEmpty {
                Text("Noch keine Zutaten den Schritten zugeordnet.").font(.ui(13)).foregroundStyle(Theme.mutedText)
            } else {
                GeometryReader { g in
                    let gap: CGFloat = 10
                    let w = max(g.size.width - labelW - gap, 40)
                    let x = { (m: Int) in labelW + gap + w * CGFloat(m) / CGFloat(total) }
                    let rowY = { (i: Int) in headH + CGFloat(i) * rowH }
                    ZStack(alignment: .topLeading) {
                        // Step markers on top, faint grid
                        ForEach(slots, id: \.step) { s in
                            Rectangle().fill(Theme.border.opacity(0.5)).frame(width: 1, height: CGFloat(lanes.count) * rowH)
                                .offset(x: x(s.start), y: headH)
                            Text("\(s.step + 1)").font(.ui(10.5, .semibold)).monospacedDigit().foregroundStyle(Theme.mutedText)
                                .frame(width: 18, height: 16)
                                .background(Circle().fill(Theme.muted))
                                .help(recipe.steps[s.step].text)
                                .offset(x: x(s.start) - 9, y: 0)
                        }
                        // Row labels and separators
                        ForEach(Array(lanes.enumerated()), id: \.element.id) { i, lane in
                            HStack(spacing: 7) {
                                Image(systemName: lane.isTool ? icon(lane.name) : "circle.fill")
                                    .font(.system(size: lane.isTool ? 11 : 5))
                                    .foregroundStyle(lane.isTool ? Theme.foreground.opacity(0.7) : Theme.accent)
                                    .frame(width: 14)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(lane.name).font(.ui(12.5, lane.isTool ? .semibold : .medium)).lineLimit(1)
                                    if let d = lane.detail {
                                        Text(d).font(.ui(11)).foregroundStyle(Theme.mutedText).lineLimit(1)
                                    }
                                }
                            }
                            .frame(width: labelW, height: rowH, alignment: .leading)
                            .offset(y: rowY(i))
                            if i > 0 {
                                Rectangle().fill(Theme.border.opacity(0.45)).frame(width: g.size.width, height: 1).offset(y: rowY(i))
                            }
                        }
                        // Square joins: for every step, a vertical line just left of its bars through all rows it uses.
                        Canvas { ctx, _ in
                            for s in slots {
                                let rows = lanes.enumerated().filter { _, l in l.spans.contains { $0.steps.contains(s.step) } }.map(\.offset)
                                guard rows.count > 1, let lo = rows.min(), let hi = rows.max() else { continue }
                                let lx = x(s.start) - 0.5
                                var path = Path()
                                path.move(to: CGPoint(x: lx, y: rowY(lo) + rowH / 2))
                                path.addLine(to: CGPoint(x: lx, y: rowY(hi) + rowH / 2))
                                for r in rows {
                                    path.move(to: CGPoint(x: lx - 4, y: rowY(r) + rowH / 2))
                                    path.addLine(to: CGPoint(x: lx + 3, y: rowY(r) + rowH / 2))
                                }
                                ctx.stroke(path, with: .color(Theme.foreground.opacity(0.35)),
                                           style: StrokeStyle(lineWidth: 1.2, lineCap: .square, lineJoin: .miter))
                            }
                        }
                        .allowsHitTesting(false)
                        // Bars (drawn last: lines run behind them, never across)
                        ForEach(Array(lanes.enumerated()), id: \.element.id) { i, lane in
                            ForEach(Array(lane.spans.enumerated()), id: \.offset) { _, sp in
                                let bx = x(sp.start) + 3
                                let bw = max(x(sp.end) - x(sp.start) - 5, 8)
                                let kind: Kind = lane.isTool ? .tool : sp.passive ? .passive : .active
                                let done = sp.steps.allSatisfy { recipe.steps[$0].done }
                                Text(barLabel(lane.name, sp.steps, width: bw))
                                    .font(.ui(10.5, .medium)).monospacedDigit().lineLimit(1)
                                    .foregroundStyle(kind == .active ? Theme.onAccent : Theme.foreground.opacity(0.8))
                                    .padding(.horizontal, 6)
                                    .frame(width: bw, height: 18, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(fill(kind))
                                        // opaque base: lines behind never shine through
                                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.cardColor)))
                                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(stroke(kind), style: StrokeStyle(lineWidth: 1, dash: kind == .passive ? [4, 3] : [])))
                                    .opacity(done ? 0.45 : 1)
                                    .help(sp.steps.map { "\($0 + 1). \(recipe.steps[$0].text)" }.joined(separator: "\n"))
                                    .offset(x: bx, y: rowY(i) + (rowH - 18) / 2)
                            }
                        }
                        // Minute ticks
                        ForEach(ticks(total), id: \.self) { m in
                            Text(m == 0 ? "0" : "\(m)′").font(.ui(10)).foregroundStyle(Theme.mutedText.opacity(0.8))
                                .offset(x: x(m) - 4, y: headH + CGFloat(lanes.count) * rowH + 4)
                        }
                    }
                }
                .frame(height: headH + CGFloat(lanes.count) * rowH + 20)
            }
            Text("Wann du was brauchst. Zahl und Name im Balken: der Schritt und was du dort brauchst. Die Linie verbindet, was in einem Schritt zusammenkommt.")
                .font(.ui(11.5)).foregroundStyle(Theme.mutedText)
        }
    }

    enum Kind { case tool, active, passive }

    /// "1 Öl": the step number and what is used there; shortened to the number (or the name) when the bar is narrow.
    private func barLabel(_ name: String, _ steps: [Int], width: CGFloat) -> String {
        let nums = steps.map { "\($0 + 1)" }.joined(separator: "·")
        let full = "\(nums) \(name)"
        let fits = { (t: String) in CGFloat(t.count) * 6.4 + 12 <= width }
        if fits(full) { return full }
        let first = "\(steps.first.map { $0 + 1 } ?? 0) \(name)"
        if fits(first) { return first }
        if fits(nums) { return nums }
        return ""
    }

    private func fill(_ k: Kind) -> Color {
        switch k {
        case .tool: Theme.foreground.opacity(0.12)
        case .active: Theme.accent.opacity(0.9)
        case .passive: Theme.accent.opacity(0.16)
        }
    }

    private func stroke(_ k: Kind) -> Color {
        switch k {
        case .tool: Theme.foreground.opacity(0.25)
        case .active: .clear
        case .passive: Theme.accent.opacity(0.65)
        }
    }

    private func icon(_ tool: String) -> String {
        switch tool {
        case "Ofen", "Heißluftfritteuse", "Mikrowelle": "oven"
        case "Grill": "flame"
        case "Kühlschrank": "snowflake"
        case "Mixer": "tornado"
        case "Sieb": "line.3.horizontal.decrease"
        default: "frying.pan"
        }
    }

    private func legend(_ k: Kind, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(fill(k))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(stroke(k), style: StrokeStyle(lineWidth: 1, dash: k == .passive ? [3, 2] : [])))
                .frame(width: 14, height: 9)
            Text(text).font(.ui(11.5)).foregroundStyle(Theme.mutedText)
        }
    }

    private func ticks(_ total: Int) -> [Int] {
        let step = total <= 30 ? 5 : total <= 90 ? 15 : total <= 240 ? 30 : 60
        return Array(stride(from: 0, through: total, by: step))
    }
}

/// "Als PDF sichern": a clean printable page (title, ingredients, numbered steps with their ingredients).
enum RecipePDF {
    @MainActor
    static func save(_ r: Recipe, servings: Int) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = r.title.replacingOccurrences(of: "/", with: "-") + ".pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let page = RecipePrintPage(recipe: r, servings: servings).frame(width: 595).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: page)
        renderer.render { size, draw in
            // A4 pages: 595 × 842 pt; long recipes continue on further pages.
            var box = CGRect(x: 0, y: 0, width: 595, height: 842)
            guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            var y: CGFloat = 0
            repeat {
                ctx.beginPDFPage(nil)
                ctx.saveGState()
                ctx.translateBy(x: 0, y: 842 - size.height + y)
                draw(ctx)
                ctx.restoreGState()
                ctx.endPDFPage()
                y += 842
            } while y < size.height
            ctx.closePDF()
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

struct RecipePrintPage: View {
    let recipe: Recipe
    let servings: Int

    var body: some View {
        let factor = Double(servings) / Double(max(recipe.servings, 1))
        VStack(alignment: .leading, spacing: 16) {
            Text(recipe.title).font(.system(size: 24, weight: .bold))
            HStack(spacing: 14) {
                Text("\(servings) Portionen")
                if let m = recipe.minutes { Text(RecipeFormat.duration(m)) }
                if let k = recipe.displayMacros?.kcal { Text("\(Int(k)) kcal pro Portion") }
                if let h = recipe.sourceHost { Text(h) }
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
            Text("Zutaten").font(.system(size: 14, weight: .semibold))
            VStack(alignment: .leading, spacing: 4) {
                ForEach(recipe.ingredients) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(i.amount.map { RecipeFormat.amount($0 * factor, unit: i.unit) } ?? "").frame(width: 70, alignment: .trailing)
                            .font(.system(size: 11, weight: .semibold))
                        Text(i.name + (i.note.map { " – \($0)" } ?? "")).font(.system(size: 11))
                    }
                }
            }
            Text("Zubereitung").font(.system(size: 14, weight: .semibold)).padding(.top, 4)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(recipe.steps.enumerated()), id: \.element.id) { n, s in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(n + 1)").font(.system(size: 12, weight: .bold)).frame(width: 18, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach((s.ingredientIDs ?? []).compactMap { id in recipe.ingredients.first { $0.id == id } }) { i in
                                Text((i.amount.map { RecipeFormat.amount($0 * factor, unit: i.unit) + " " } ?? "") + i.name)
                                    .font(.system(size: 10, weight: .medium))
                                if let note = i.note { Text(note).font(.system(size: 9)).foregroundStyle(.secondary) }
                            }
                        }
                        .frame(width: 150, alignment: .leading)
                        Text(s.text).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
            Text("Aus Orgize").font(.system(size: 9)).foregroundStyle(.secondary).padding(.top, 8)
        }
        .padding(40)
        .frame(width: 595, alignment: .topLeading)
        .background(Theme.beige)
        .foregroundStyle(Color.black)
    }
}
