import AppKit
import SwiftUI
import OrgizeCore

/// The cooking process as a time line: one row per step with what you need and what you do on the left,
/// the bar on the right at its time. Solid bars need you, dashed bars run by themselves (oven, fridge);
/// curves show which step waits for which.
struct RecipeTimelineView: View {
    let recipe: Recipe
    var onClose: (() -> Void)? = nil

    private let rowH: CGFloat = 60
    private let labelW: CGFloat = 300

    var body: some View {
        let slots = RecipeStructure.timeline(recipe)
        let total = max(slots.map { $0.start + $0.minutes }.max() ?? 1, 1)
        VStack(alignment: .leading, spacing: Theme.m) {
            HStack {
                Text("Ablauf").font(Typo.headline)
                Text("etwa \(RecipeFormat.duration(total))").font(.ui(13)).foregroundStyle(Theme.mutedText)
                Spacer()
                HStack(spacing: 10) {
                    legend(passive: false, "du")
                    legend(passive: true, "läuft nebenbei")
                }
                if let onClose {
                    Button(action: onClose) { Image(systemName: "xmark") }
                        .buttonStyle(GhostButtonStyle(padding: 5)).help("Zeitstrahl ausblenden")
                }
            }
            GeometryReader { g in
                let w = max(g.size.width - labelW - 12, 40)
                let x = { (m: Int) in labelW + 12 + w * CGFloat(m) / CGFloat(total) }
                let y = { (i: Int) in CGFloat(i) * rowH }
                ZStack(alignment: .topLeading) {
                    // Minute grid
                    ForEach(ticks(total), id: \.self) { m in
                        Rectangle().fill(Theme.border.opacity(0.6)).frame(width: 1, height: CGFloat(slots.count) * rowH)
                            .offset(x: x(m))
                        Text(m == 0 ? "0" : "\(m)′").font(.ui(10)).foregroundStyle(Theme.mutedText.opacity(0.8))
                            .offset(x: x(m) - 4, y: CGFloat(slots.count) * rowH + 4)
                    }
                    // Rows: number, ingredients, keywords
                    ForEach(slots, id: \.step) { s in
                        let step = recipe.steps[s.step]
                        let ings = (step.ingredientIDs ?? []).compactMap { id in recipe.ingredients.first { $0.id == id } }
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(s.step + 1)").font(.ui(12, .semibold)).monospacedDigit()
                                .foregroundStyle(Theme.mutedText).frame(width: 18, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(RecipeStructure.keywords(step.text).first ?? step.text)
                                    .font(.ui(12.5, .medium)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                if !ings.isEmpty {
                                    Text(ings.map { $0.name }.joined(separator: ", "))
                                        .font(.ui(11.5)).foregroundStyle(Theme.mutedText).lineLimit(1)
                                }
                            }
                        }
                        .frame(width: labelW, height: rowH, alignment: .leading)
                        .opacity(step.done ? 0.5 : 1)
                        .help(step.text)
                        .offset(y: y(s.step))
                        if s.step > 0 { Rectangle().fill(Theme.border.opacity(0.5)).frame(width: g.size.width, height: 1).offset(y: y(s.step)) }
                    }
                    // Dependencies
                    Canvas { ctx, _ in
                        for s in slots {
                            for a in s.after {
                                let p = slots[a]
                                let from = CGPoint(x: x(p.start + p.minutes), y: y(p.step) + rowH / 2)
                                let to = CGPoint(x: x(s.start), y: y(s.step) + rowH / 2)
                                if to.x < from.x - 1 { continue }   // runs in parallel, no waiting
                                var path = Path()
                                path.move(to: from)
                                path.addCurve(to: to, control1: CGPoint(x: from.x + 14, y: from.y), control2: CGPoint(x: to.x - 14, y: to.y))
                                ctx.stroke(path, with: .color(Theme.mutedText.opacity(0.45)), style: StrokeStyle(lineWidth: 1.1, dash: [3, 3]))
                            }
                        }
                    }
                    .allowsHitTesting(false)
                    // Bars
                    ForEach(slots, id: \.step) { s in
                        let done = recipe.steps[s.step].done
                        let bw = max(x(s.start + s.minutes) - x(s.start) - 2, 18)
                        Text(bw > 52 ? RecipeFormat.duration(s.minutes) : "")
                            .font(.ui(11, .medium)).lineLimit(1)
                            .foregroundStyle(s.passive ? Theme.foreground : .white)
                            .padding(.horizontal, 6)
                            .frame(width: bw, height: 24, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(s.passive ? Theme.accent.opacity(0.16) : Theme.accent.opacity(done ? 0.4 : 0.9)))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Theme.accent.opacity(s.passive ? 0.65 : 0), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            .help("\(s.step + 1). \(recipe.steps[s.step].text)")
                            .offset(x: x(s.start), y: y(s.step) + (rowH - 24) / 2)
                    }
                }
            }
            .frame(height: CGFloat(slots.count) * rowH + 20)
            Text("Dauer aus den Schritten gelesen, sonst geschätzt. Gestrichelte Linien: wartet auf den Schritt davor.")
                .font(.ui(11.5)).foregroundStyle(Theme.mutedText)
        }
    }

    private func legend(passive: Bool, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(passive ? Theme.accent.opacity(0.16) : Theme.accent.opacity(0.9))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.accent.opacity(passive ? 0.65 : 0), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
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
        .background(Color.white)
        .foregroundStyle(Color.black)
    }
}
