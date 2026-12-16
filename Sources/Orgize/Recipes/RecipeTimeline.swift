import AppKit
import SwiftUI
import OrgizeCore

/// The cooking process drawn as a time line: one lane for what you do, one for what runs by itself
/// (oven, fridge, resting); arrows show which step waits for which.
struct RecipeTimelineView: View {
    let recipe: Recipe

    var body: some View {
        let slots = RecipeStructure.timeline(recipe)
        let total = max(slots.map { $0.start + $0.minutes }.max() ?? 1, 1)
        VStack(alignment: .leading, spacing: Theme.m) {
            HStack {
                Text("Ablauf").font(Typo.headline)
                Spacer()
                Text("etwa \(RecipeFormat.duration(total))").font(.ui(13)).foregroundStyle(Theme.mutedText)
            }
            GeometryReader { g in
                let labelW: CGFloat = 92
                let w = g.size.width - labelW
                let x = { (m: Int) in labelW + w * CGFloat(m) / CGFloat(total) }
                let laneY: (Bool) -> CGFloat = { $0 ? 74 : 22 }
                ZStack(alignment: .topLeading) {
                    // Lanes
                    ForEach([false, true], id: \.self) { passive in
                        Text(passive ? "läuft nebenbei" : "du").font(.ui(11.5)).foregroundStyle(Theme.mutedText)
                            .frame(width: labelW - 8, alignment: .leading)
                            .offset(y: laneY(passive) + 5)
                        Rectangle().fill(Theme.border).frame(width: w, height: 1).offset(x: labelW, y: laneY(passive) + 30)
                    }
                    // Dependencies
                    Canvas { ctx, _ in
                        for s in slots {
                            for a in s.after {
                                let p = slots[a]
                                let from = CGPoint(x: x(p.start + p.minutes), y: laneY(p.passive) + 13)
                                let to = CGPoint(x: x(s.start), y: laneY(s.passive) + 13)
                                guard p.passive != s.passive || from.x < to.x - 1 else { continue }
                                var path = Path()
                                path.move(to: from)
                                path.addCurve(to: to, control1: CGPoint(x: from.x + 18, y: from.y), control2: CGPoint(x: to.x - 18, y: to.y))
                                ctx.stroke(path, with: .color(Theme.mutedText.opacity(0.5)), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                            }
                        }
                    }
                    // Steps
                    ForEach(slots, id: \.step) { s in
                        let done = recipe.steps[s.step].done
                        let bw = max(x(s.start + s.minutes) - x(s.start) - 2, 22)
                        HStack(spacing: 4) {
                            Text("\(s.step + 1)").font(.ui(11.5, .semibold)).monospacedDigit()
                            if bw > 60 { Text(RecipeFormat.duration(s.minutes)).font(.ui(11)).opacity(0.85).lineLimit(1) }
                        }
                        .foregroundStyle(s.passive ? Theme.foreground : .white)
                        .padding(.horizontal, 6)
                        .frame(width: bw, height: 26, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(s.passive ? Theme.accent.opacity(0.18) : Theme.accent.opacity(done ? 0.4 : 0.9)))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Theme.accent.opacity(s.passive ? 0.6 : 0), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .help("\(s.step + 1). \(recipe.steps[s.step].text)")
                        .offset(x: x(s.start), y: laneY(s.passive))
                    }
                    // Minute ticks
                    ForEach(ticks(total), id: \.self) { m in
                        Text(m == 0 ? "0" : "\(m)′").font(.ui(10)).foregroundStyle(Theme.mutedText.opacity(0.8))
                            .offset(x: x(m) - 4, y: 112)
                    }
                }
            }
            .frame(height: 128)
            Text("Dauer aus den Schritten gelesen, sonst geschätzt. Gestrichelt: wartet auf den vorigen Schritt.")
                .font(.ui(11.5)).foregroundStyle(Theme.mutedText)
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
