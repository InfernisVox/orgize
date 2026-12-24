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
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Earlier ones have long been sent (an hour, because AirDrop reads the file while it sends).
        for old in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if let d = (try? old.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, d < Date().addingTimeInterval(-3600) {
                try? FileManager.default.removeItem(at: old)
            }
        }
        let url = dir.appendingPathComponent(fileName(r))
        return writePDF(r, servings: servings, to: url) ? url : nil
    }

    static func fileName(_ r: Recipe) -> String {
        let name = r.title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines)).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return (name.isEmpty ? "Rezept" : String(name.prefix(120))) + ".pdf"
    }

    // MARK: Pages

    // Two parts on a book-page grid: page one is the dish (photos, facts, ingredients in three columns),
    // from page two the method (narrow column: step number and what it needs; wide column: what to do).
    // Running line on top (page · section · source), serif titles, monospaced captions [b1] ….
    static let page = CGSize(width: 595, height: 842) // A4 in points
    static let margin: CGFloat = 36
    static let narrow: CGFloat = 156
    static let gutter: CGFloat = 24
    static var content: CGFloat { page.width - margin * 2 }
    static var wide: CGFloat { content - narrow - gutter }
    /// Where the body starts below the running line, and the gap under the page-one header.
    static let bodyTop: CGFloat = 78
    static let headerGap: CGFloat = 30

    fileprivate struct Block {
        var view: AnyView
        var before: CGFloat
    }

    /// A block (a paragraph of a step, a row of photos) never breaks across two pages.
    /// What does not fit is shrunk: the ingredients on page one, or a single block taller than a page.
    @discardableResult
    static func writePDF(_ r: Recipe, servings: Int, to url: URL) -> Bool {
        let s = shared(r)
        let factor = Double(servings) / Double(max(s.servings, 1))
        let host = r.sourceHost
        let hero = RecipeImages.image(r.imageFile)
        let photos = (r.galleryFiles ?? []).compactMap { RecipeImages.image($0) }
        let room = page.height - bodyTop - margin

        // Page one: header with the photo strip, then the ingredients. Too long a list first drops the strip
        // (its photos move behind the method), then is shrunk.
        let ingredients = AnyView(PrintIngredientGrid(items: IngredientTotals.of(s), factor: factor, servings: servings))
        let ingHeight = measure(ingredients, width: content)
        var strip = Array(photos.prefix(3))
        var header = PrintHeader(recipe: r, shared: s, servings: servings, hero: hero, strip: strip, host: host)
        var headerHeight = measure(AnyView(header), width: content)
        if !strip.isEmpty, headerHeight + headerGap + ingHeight > room {
            strip = []
            header = PrintHeader(recipe: r, shared: s, servings: servings, hero: hero, strip: [], host: host)
            headerHeight = measure(AnyView(header), width: content)
        }
        let ingRoom = room - headerHeight - headerGap
        let ingScale = min(1, ingRoom / max(ingHeight, 1))
        let more = Array(photos.dropFirst(strip.count))
        var figure = (hero == nil ? 1 : 2) + strip.count

        // From page two: the method, then the photos that are not on page one, three to a row.
        var method: [Block] = []
        let stepCount = s.steps.count
        let sub = [stepCount == 1 ? "1 Schritt" : "\(stepCount) Schritte", s.minutes.map(RecipeFormat.duration)].compactMap { $0 }.joined(separator: " · ")
        for i in s.steps.indices {
            let part = s.section(at: i).flatMap { $0.start == i ? $0.title : nil }
            let row = PrintStep.row(recipe: s, index: i, factor: factor)
            // The divider belongs to its first step, so it never stands alone at the end of a page.
            let v = i > 0 && part == nil ? row : AnyView(VStack(alignment: .leading, spacing: 0) {
                if i == 0 { PrintSectionHead(title: "Zubereitung", sub: sub) }
                if let part { PrintPartHead(title: part) }
                row
            })
            method.append(Block(view: v, before: i == 0 ? 0 : part == nil ? 20 : 28))
        }
        for start in stride(from: 0, to: more.count, by: 3) {
            let row = Array(more[start..<min(start + 3, more.count)])
            let first = figure
            method.append(Block(view: AnyView(PrintPhotoRow(images: row, first: first, host: host)), before: 26))
            figure += row.count
        }
        let methodPages = s.steps.isEmpty && more.isEmpty ? [] : paginate(method, width: content, first: room, rest: room)

        var box = CGRect(origin: .zero, size: page)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, [kCGPDFContextTitle: r.title, kCGPDFContextCreator: "orguys."] as CFDictionary) else { return false }
        let pages = 1 + methodPages.count
        for n in 0..<pages {
            let view = ZStack(alignment: .topLeading) {
                PrintRunningHead(number: n + 1, section: n == 0 ? (r.category?.label ?? "Rezept") : "Zubereitung", host: host)
                    .frame(width: content).offset(y: 30)
                Group {
                    if n == 0 {
                        VStack(alignment: .leading, spacing: 0) {
                            header.frame(width: content, alignment: .leading).padding(.bottom, headerGap)
                            ingredients.frame(width: content, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                                .scaleEffect(ingScale, anchor: .topLeading)
                                .frame(width: content, height: ingHeight * ingScale, alignment: .topLeading)
                        }
                    } else {
                        column(methodPages[n - 1])
                    }
                }
                .frame(width: content, alignment: .topLeading)
                .offset(y: bodyTop)
            }
            .padding(.horizontal, margin)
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

    static func caption(_ n: Int, _ host: String?) -> String {
        "[b\(n)]" + (host.map { " \($0)" } ?? "")
    }

    private static func measure(_ v: AnyView, width: CGFloat) -> CGFloat {
        var height: CGFloat = 0
        let sized = v.frame(width: width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        ImageRenderer(content: sized.environment(\.colorScheme, .light)).render { size, _ in height = size.height }
        return height
    }

    private static func paginate(_ blocks: [Block], width: CGFloat, first: CGFloat, rest: CGFloat) -> [[Block]] {
        var pages: [[Block]] = [[]]
        var used: CGFloat = 0
        for b in blocks {
            let room = pages.count == 1 ? first : rest
            let height = measure(b.view, width: width)
            var before = used > 0 ? b.before : 0
            if used > 0, used + before + height > room { pages.append([]); used = 0; before = 0 }
            let full = pages.count == 1 ? first : rest
            let scale = min(1, full / max(height, 1))
            let sized = b.view.frame(width: width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            let view = scale < 1
                ? AnyView(sized.scaleEffect(scale, anchor: .topLeading).frame(width: width, height: height * scale, alignment: .topLeading))
                : AnyView(sized)
            pages[pages.count - 1].append(Block(view: view, before: before))
            used += before + height * scale
        }
        return pages
    }

    private static func column(_ blocks: [Block]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(blocks.indices, id: \.self) { i in blocks[i].view.padding(.top, blocks[i].before) }
        }
    }
}

/// Colours on white paper: black ink, the brand green for numbers, lime as a highlighter.
private enum Print {
    static let ink = Color(hex: "#111311")
    static let green = Theme.brandGreen
    static let muted = Color(hex: "#6E716B")
    static let rule = Color(hex: "#C9CBC4")
    static let marker = Theme.lime.opacity(0.55)

    static func serif(_ size: CGFloat) -> Font { .system(size: size, weight: .regular, design: .serif) }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

/// Top line of every page: 001 · section · source … orguys.
private struct PrintRunningHead: View {
    let number: Int
    let section: String
    let host: String?
    var body: some View {
        HStack(spacing: 0) {
            Text(String(format: "%03d", number)).font(.ui(7.5, .semibold)).monospacedDigit()
                .frame(width: RecipeExport.narrow + RecipeExport.gutter, alignment: .leading)
            Text(section).font(.ui(7.5, .semibold)).frame(width: 150, alignment: .leading)
            if let host { Text("Q: \(host)").font(.ui(7.5)) }
            Spacer(minLength: 0)
            Text("orguys.").font(.ui(7.5, .semibold)).foregroundStyle(Print.green)
        }
        .lineLimit(1)
    }
}

/// Page one: kicker, serif title, photo beside the facts in ruled columns, then a strip of further photos.
private struct PrintHeader: View {
    let recipe: Recipe
    let shared: SharedRecipe
    let servings: Int
    let hero: NSImage?
    let strip: [NSImage]
    let host: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(kicker).font(.ui(10.5, .medium))
            Text(shared.title).font(Print.serif(30)).tracking(-0.3).lineSpacing(1)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
            if hero != nil { Text("[b1]").font(Print.mono(7)).foregroundStyle(Print.muted).padding(.top, 5) }
            HStack(alignment: .top, spacing: 18) {
                if let hero {
                    // The photo takes what the fact columns leave, so they stay inside the page.
                    let w = min(330, RecipeExport.content - 18 - CGFloat(facts.count) * (PrintFactColumn.width + 8))
                    Color.clear.frame(width: w, height: (w * 0.66).rounded())
                        .overlay { Image(nsImage: hero).resizable().scaledToFill() }
                        .clipped()
                }
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(facts.enumerated()), id: \.offset) { _, f in PrintFactColumn(icon: f.icon, lines: f.lines) }
                }
            }
            .padding(.top, hero == nil ? 16 : 4)
            if !strip.isEmpty {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(strip.enumerated()), id: \.offset) { i, img in
                        PrintFigure(image: img, caption: RecipeExport.caption(i + (hero == nil ? 1 : 2), host), height: 104)
                    }
                    // Keep the grid of thirds when there are only one or two.
                    ForEach(0..<(3 - strip.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
                .padding(.top, 22)
            }
        }
    }

    private var kicker: String {
        [recipe.category?.label, recipe.diet?.label].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? "Rezept"
    }

    private var facts: [(icon: String, lines: [String])] {
        var out: [(String, [String])] = []
        let times = [("Vorb.", recipe.prepMinutes), ("Kochen", recipe.cookMinutes), ("Gesamt", shared.minutes)]
            .compactMap { label, m in m.map { label.padding(toLength: 7, withPad: " ", startingAt: 0) + RecipeFormat.duration($0) } }
        if !times.isEmpty { out.append(("clock", times)) }
        var people = ["\(servings) \(servings == 1 ? "Portion" : "Portionen")"]
        if servings != shared.servings { people.append("Original \(shared.servings)") }
        people.append("\(IngredientTotals.of(shared).count) Zutaten")
        out.append(("person.2", people))
        if let m = recipe.displayMacros, m.kcal > 0 {
            out.append(("flame", ["\(Int(m.kcal.rounded())) kcal", "\(Int(m.protein.rounded())) g Eiweiß",
                                  "\(Int(m.carbs.rounded())) g KH", "\(Int(m.fat.rounded())) g Fett",
                                  "pro Portion"] + (m.estimated ? ["geschätzt"] : [])))
        }
        return out
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// Icon, then a short monospaced list, with a hairline on the left.
private struct PrintFactColumn: View {
    static let width: CGFloat = 86
    let icon: String
    let lines: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Image(systemName: icon).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Print.green)
            VStack(alignment: .leading, spacing: 2.5) {
                ForEach(lines, id: \.self) { Text($0).font(Print.mono(7.5)).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .padding(.leading, 10).padding(.bottom, 14)
        .frame(width: Self.width, alignment: .leading)
        .overlay(alignment: .leading) { Rectangle().fill(Print.rule).frame(width: 0.75) }
    }
}

/// A photo with its monospaced caption on top, square corners.
private struct PrintFigure: View {
    let image: NSImage
    let caption: String
    let height: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption).font(Print.mono(7)).foregroundStyle(Print.muted).lineLimit(1)
            Color.clear.frame(height: height).frame(maxWidth: .infinity)
                .overlay { Image(nsImage: image).resizable().scaledToFill() }
                .clipped()
        }
    }
}

private struct PrintColumnHead: View {
    let title: String
    let sub: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.ui(12, .semibold))
            Text(sub).font(Print.mono(7.5)).foregroundStyle(Print.muted)
        }
        .padding(.bottom, 12)
    }
}

/// Amount in its own little column, then the name and a quiet note.
private struct PrintIngredientRow: View {
    let ing: IngredientTotal
    let factor: Double
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(ing.amountText(factor: factor) ?? "").font(.ui(9.5, .semibold)).monospacedDigit()
                .frame(width: 50, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(ing.name).font(.ui(9.5)).fixedSize(horizontal: false, vertical: true)
                if let note = ing.scaledNote(factor: factor) { Text(note).font(.ui(8)).foregroundStyle(Print.muted).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .padding(.vertical, 3)
    }
}

/// A step across the grid: narrow column = 01 and the ingredients it needs (monospaced, one per line),
/// wide column = what to do, the time marked in lime.
private enum PrintStep {
    /// One row per step, so the paragraphs follow each other however long the list of ingredients is.
    static func row(recipe: SharedRecipe, index: Int, factor: Double) -> AnyView {
        let d = recipe.stepDetails.flatMap { $0.indices.contains(index) ? $0[index] : nil }
        let ings = (d?.ings ?? []).compactMap { recipe.ingredients.indices.contains($0) ? recipe.ingredients[$0] : nil }
        let lines = RecipeText.stepLines(recipe, index, factor: factor, counts: ServingText.countedNames(recipe))
        let ingLines = ings.map { i in
            (RecipeText.amount(i, factor: factor).map { $0 + " " } ?? "") + (i.name.isEmpty ? i.text : i.name)
        }
        let marks = [d?.minutes.map(RecipeFormat.duration), d?.passive == true ? "läuft nebenbei" : nil].compactMap { $0 }
        return AnyView(HStack(alignment: .top, spacing: RecipeExport.gutter) {
            VStack(alignment: .leading, spacing: 6) {
                Text(String(format: "%02d", index + 1)).font(Print.mono(10, .semibold)).foregroundStyle(Print.green)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(ingLines, id: \.self) {
                        Text($0).font(Print.mono(7.5)).foregroundStyle(Print.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(width: RecipeExport.narrow, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.ui(11)).lineSpacing(2.5).fixedSize(horizontal: false, vertical: true)
                }
                if !marks.isEmpty {
                    Text(marks.joined(separator: " · ")).font(.ui(9, .medium))
                        .padding(.horizontal, 2).padding(.vertical, 1).background(Print.marker)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        })
    }
}

/// Section title of the method: serif like the recipe title, smaller, with a monospaced line under it.
private struct PrintSectionHead: View {
    let title: String
    let sub: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(Print.serif(22))
            Text(sub).font(Print.mono(7.5)).foregroundStyle(Print.muted)
        }
        .padding(.bottom, 26)
    }
}

/// Divider between the parts of the method: "Glasur" and a hairline.
private struct PrintPartHead: View {
    let title: String
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.ui(9.5, .semibold)).foregroundStyle(Print.green)
            Rectangle().fill(Print.rule).frame(height: 0.75)
        }
        .padding(.bottom, 14)
    }
}

/// Page one: the ingredients in three columns of the grid, filled top to bottom.
private struct PrintIngredientGrid: View {
    let items: [IngredientTotal]
    let factor: Double
    let servings: Int
    var body: some View {
        // nil = the "Gewürze & Würzmittel" heading before the seasoning.
        let rows: [IngredientTotal?] = items.enumerated().flatMap { k, t -> [IngredientTotal?] in
            t.condiment && k > 0 && !items[k - 1].condiment ? [nil, t] : [t]
        }
        let per = max(1, (rows.count + 2) / 3)
        VStack(alignment: .leading, spacing: 0) {
            PrintColumnHead(title: "Zutaten", sub: "für \(servings) \(servings == 1 ? "Portion" : "Portionen") · \(items.count) Zutaten")
            HStack(alignment: .top, spacing: 18) {
                ForEach(0..<3, id: \.self) { c in
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(rows.enumerated().dropFirst(c * per).prefix(per)), id: \.offset) { _, row in
                            if let ing = row {
                                PrintIngredientRow(ing: ing, factor: factor)
                            } else {
                                Text(IngredientTotals.seasoningTitle).font(.ui(8, .semibold)).foregroundStyle(Print.muted)
                                    .padding(.top, 6).padding(.bottom, 2)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) { Rectangle().fill(Print.rule).frame(width: 0.75) }
                }
            }
        }
    }
}

/// Up to three photos side by side, on the thirds of the grid.
private struct PrintPhotoRow: View {
    let images: [NSImage]
    let first: Int
    let host: String?
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(Array(images.enumerated()), id: \.offset) { i, img in
                PrintFigure(image: img, caption: RecipeExport.caption(first + i, host), height: 104)
            }
            ForEach(0..<(3 - images.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }
    }
}

/// Share menu in the recipe: PDF or text, to other apps, a file or the clipboard.
struct RecipeShareMenu: View {
    let recipe: Recipe
    let servings: Int
    @Environment(AppStore.self) private var store
    @ViewState private var anchor = ShareAnchor()
    @ViewState private var copied = false
    @ViewState private var loading = false

    var body: some View {
        Menu {
            Group {
            Button { withPhotos { if let u = RecipeExport.temporaryPDF($0, servings: servings) { anchor.share([u]) } } } label: {
                Label("PDF teilen …", systemImage: "doc.richtext")
            }
            Button { withPhotos { RecipeExport.savePDF($0, servings: servings) } } label: { Label("Als PDF sichern …", systemImage: "square.and.arrow.down") }
            Divider()
            Button {
                RecipeExport.copyText(recipe, servings: servings)
                withAnimation(Theme.snappy) { copied = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation(Theme.snappy) { copied = false } }
            } label: { Label("Als Text kopieren", systemImage: "doc.on.doc") }
            Button { anchor.share([RecipeExport.text(recipe, servings: servings)]) } label: { Label("Text teilen …", systemImage: "text.alignleft") }
            }
            .labelStyle(.titleAndIcon) // also when the button itself only shows its symbol
        } label: {
            if loading { Label("Bilder laden …", systemImage: "photo.on.rectangle") }
            else { Label(copied ? "Kopiert" : "Teilen", systemImage: copied ? "checkmark" : "square.and.arrow.up") }
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(OutlineButtonStyle()).fixedSize()
        .disabled(loading)
        .background(AnchorView(anchor: anchor))
        .help("Rezept als PDF oder Text weitergeben")
    }

    /// Recipes saved before orguys kept more photos: look for them on the source page once (when
    /// „Rezepte aus Links laden“ is allowed), keep them with the recipe, then make the PDF.
    private func withPhotos(_ make: @escaping (Recipe) -> Void) {
        guard recipe.galleryFiles == nil, recipe.sourceURL != nil, NetworkPolicy.allows(.recipeImport) else { make(recipe); return }
        loading = true
        Task {
            let files = await RecipeImporter.loadGallery(for: recipe)
            var r = store.recipe(recipe.id) ?? recipe
            if let files {
                r.galleryFiles = files
                store.replaceRecipe(r)
            }
            loading = false
            make(r)
        }
    }
}
