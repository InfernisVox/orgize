import AppKit
import SwiftUI
import OrguysCore

/// A recipe to hand on: as PDF laid out like the shared web page (with the photo), or as plain text.
@MainActor
enum RecipeExport {
    static func shared(_ r: Recipe) -> SharedRecipe {
        SharedRecipe(r, bullets: !UserDefaults.standard.bool(forKey: "recipe.fullText"))
    }

    static func text(_ r: Recipe, servings: Int) -> String {
        RecipeText.plain(shared(r), servings: servings, kcal: r.displayMacros?.kcal, source: r.sourceURL)
    }

    static func copyText(_ r: Recipe, servings: Int) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text(r, servings: servings), forType: .string)
    }

    static func savePDF(_ r: Recipe, servings: Int) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = fileName(r)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if writePDF(r, servings: servings, to: url) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSAlert(error: CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])).runModal()
        }
    }

    /// A PDF in the temporary folder for the share menu (macOS clears that folder by itself).
    static func temporaryPDF(_ r: Recipe, servings: Int) -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orguys-teilen", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(fileName(r))
        return writePDF(r, servings: servings, to: url) ? url : nil
    }

    static func fileName(_ r: Recipe) -> String {
        let name = r.title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines)).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return (name.isEmpty ? "Rezept" : String(name.prefix(120))) + ".pdf"
    }

    // MARK: Pages

    static let page = CGSize(width: 595, height: 842) // A4 in points
    static let margin: CGFloat = 36
    private static let gap: CGFloat = 7

    /// The recipe is cut into blocks (header, ingredients, one per step); a block never breaks across two pages.
    @discardableResult
    static func writePDF(_ r: Recipe, servings: Int, to url: URL) -> Bool {
        let s = shared(r)
        let factor = Double(servings) / Double(max(s.servings, 1))
        var blocks: [AnyView] = [
            AnyView(PrintHeader(recipe: r, shared: s, servings: servings)),
            AnyView(PrintIngredients(items: s.ingredients, factor: factor)),
        ]
        for i in s.steps.indices {
            let row = PrintStep(recipe: s, index: i, factor: factor)
            blocks.append(i == 0 ? AnyView(VStack(alignment: .leading, spacing: gap) { PrintHeading("Zubereitung").padding(.top, 8); row }) : AnyView(row))
        }
        let width = page.width - margin * 2
        let room = page.height - margin * 2 - 22 // 22: footer
        var pages: [[AnyView]] = [[]]
        var used: CGFloat = 0
        for b in blocks {
            var height: CGFloat = 0
            let sized = b.frame(width: width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            ImageRenderer(content: sized.environment(\.colorScheme, .light)).render { size, _ in height = size.height }
            if used > 0, used + height > room { pages.append([]); used = 0 }
            // Only a block taller than a whole page (a wall of text) is shrunk to fit.
            let scale = min(1, room / max(height, 1))
            pages[pages.count - 1].append(scale < 1
                ? AnyView(sized.scaleEffect(scale, anchor: .topLeading).frame(width: width, height: height * scale, alignment: .topLeading))
                : AnyView(sized))
            used += height * scale + gap
        }
        var box = CGRect(origin: .zero, size: page)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, [kCGPDFContextTitle: r.title, kCGPDFContextCreator: "orguys."] as CFDictionary) else { return false }
        for (n, content) in pages.enumerated() {
            let view = VStack(alignment: .leading, spacing: gap) {
                ForEach(content.indices, id: \.self) { content[$0] }
                Spacer(minLength: 0)
                HStack {
                    Text("orguys.").font(.ui(9, .semibold)).foregroundStyle(Print.green)
                    if let h = r.sourceHost { Text("Quelle: \(h)") }
                    Spacer()
                    if pages.count > 1 { Text("\(n + 1) / \(pages.count)").monospacedDigit() }
                }
                .font(.ui(9)).foregroundStyle(Print.muted)
            }
            .padding(margin)
            .frame(width: page.width, height: page.height, alignment: .topLeading)
            .background(Color.white)
            .foregroundStyle(Print.ink)
            .environment(\.colorScheme, .light)
            ctx.beginPDFPage(nil)
            ImageRenderer(content: view).render { _, draw in draw(ctx) }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return true
    }
}

/// Colours of the shared page in its light version, on white paper.
private enum Print {
    static let ink = Color(hex: "#0A1F10")
    static let green = Theme.brandGreen
    static let muted = Color(hex: "#6B7064")
    static let border = Color(hex: "#DCDCC6")
    static let fill = Color(hex: "#F4F4E6")
}

private struct PrintHeading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.ui(14, .semibold)).foregroundStyle(Print.green) }
}

private struct PrintHeader: View {
    let recipe: Recipe
    let shared: SharedRecipe
    let servings: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let img = RecipeImages.image(recipe.imageFile) {
                Color.clear.frame(height: 210).frame(maxWidth: .infinity)
                    .overlay { Image(nsImage: img).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            Text(shared.title).font(.ui(25, .bold)).tracking(-0.4).foregroundStyle(Print.green)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach(RecipeText.meta(shared, servings: servings, kcal: recipe.displayMacros?.kcal), id: \.self) { PrintBadge($0) }
            }
        }
        .padding(.bottom, 5)
    }
}

private struct PrintBadge: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.ui(9.5, .medium)).foregroundStyle(Print.muted)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(Print.fill))
    }
}

private struct PrintIngredients: View {
    let items: [SharedIngredient]
    let factor: Double
    var body: some View {
        let half = (items.count + 1) / 2
        VStack(alignment: .leading, spacing: 8) {
            PrintHeading("Zutaten")
            HStack(alignment: .top, spacing: 24) {
                column(Array(items.prefix(half)))
                column(Array(items.dropFirst(half)))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Print.border))
    }

    private func column(_ xs: [SharedIngredient]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(xs.enumerated()), id: \.offset) { i, ing in
                if i > 0 { Rectangle().fill(Print.border).frame(height: 0.5) }
                VStack(alignment: .leading, spacing: 1) {
                    PrintIngredientLine(ing: ing, factor: factor, size: 11)
                }
                .padding(.vertical, 4.5)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct PrintIngredientLine: View {
    let ing: SharedIngredient
    let factor: Double
    let size: CGFloat
    var body: some View {
        let amount = RecipeText.amount(ing, factor: factor).map { $0 + " " } ?? ""
        Text("\(Text(amount).fontWeight(.semibold))\(ing.name.isEmpty ? ing.text : ing.name)")
            .font(.ui(size)).fixedSize(horizontal: false, vertical: true)
        if let note = ing.note { Text(note).font(.ui(size - 1.5)).foregroundStyle(Print.muted) }
    }
}

/// Like on the page: number · the ingredients it needs · line · what to do.
private struct PrintStep: View {
    let recipe: SharedRecipe
    let index: Int
    let factor: Double

    var body: some View {
        let d = recipe.stepDetails.flatMap { $0.indices.contains(index) ? $0[index] : nil }
        let ings = (d?.ings ?? []).compactMap { recipe.ingredients.indices.contains($0) ? recipe.ingredients[$0] : nil }
        let lines = d?.lines ?? [recipe.steps[index]]
        HStack(alignment: .top, spacing: 12) {
            Text("\(index + 1)").font(.ui(12, .semibold)).monospacedDigit().foregroundStyle(Theme.lime)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Print.green))
            VStack(alignment: .leading, spacing: 5) {
                if ings.isEmpty { Text("–").font(.ui(10.5)).foregroundStyle(Print.muted) }
                ForEach(Array(ings.enumerated()), id: \.offset) { _, i in
                    VStack(alignment: .leading, spacing: 1) { PrintIngredientLine(ing: i, factor: factor, size: 10.5) }
                }
            }
            .frame(width: 140, alignment: .leading).padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if lines.count > 1 { Text("•").font(.ui(11)).foregroundStyle(Print.muted) }
                        Text(l).font(.ui(11.5)).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if d?.minutes != nil || d?.passive == true {
                    HStack(spacing: 5) {
                        if let m = d?.minutes { PrintBadge(RecipeFormat.duration(m)) }
                        if d?.passive == true { PrintBadge("läuft nebenbei") }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.top, 5).padding(.leading, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // 24 number + 12 + 140 ingredients + 6: the line runs the full height, whichever column is taller.
        .overlay(alignment: .leading) { Rectangle().fill(Print.border).frame(width: 1).offset(x: 182) }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Print.fill.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Print.border, lineWidth: 0.75))
    }
}

/// Share menu in the recipe: PDF or text, to other apps, a file or the clipboard.
struct RecipeShareMenu: View {
    let recipe: Recipe
    let servings: Int
    @ViewState private var anchor = ShareAnchor()
    @ViewState private var copied = false

    var body: some View {
        Menu {
            Button { if let u = RecipeExport.temporaryPDF(recipe, servings: servings) { anchor.share([u]) } } label: {
                Label("PDF teilen …", systemImage: "doc.richtext")
            }
            Button { RecipeExport.savePDF(recipe, servings: servings) } label: { Label("Als PDF sichern …", systemImage: "square.and.arrow.down") }
            Divider()
            Button {
                RecipeExport.copyText(recipe, servings: servings)
                withAnimation(Theme.snappy) { copied = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation(Theme.snappy) { copied = false } }
            } label: { Label("Als Text kopieren", systemImage: "doc.on.doc") }
            Button { anchor.share([RecipeExport.text(recipe, servings: servings)]) } label: { Label("Text teilen …", systemImage: "text.alignleft") }
        } label: {
            Label(copied ? "Kopiert" : "Teilen", systemImage: copied ? "checkmark" : "square.and.arrow.up")
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(OutlineButtonStyle()).fixedSize()
        .background(AnchorView(anchor: anchor))
        .help("Rezept als PDF oder Text weitergeben")
    }
}
