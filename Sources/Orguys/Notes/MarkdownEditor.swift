import AppKit
import SwiftUI
import OrguysCore

// MARK: - Commands

/// One entry of the "/" menu, Notion style. The note stays plain Markdown (Notion exports the same).
struct SlashCommand: Identifiable, Hashable {
    let id: String
    let title: String
    let hint: String
    let icon: String
    /// Search words (German and English, like Notion: "/h2", "/todo", "/toggle").
    let keys: [String]
    /// Line prefix this block uses; nil = special insert.
    let prefix: String?

    static let all: [SlashCommand] = [
        .init(id: "text", title: "Text", hint: "Normaler Absatz", icon: "textformat", keys: ["text", "p", "absatz"], prefix: ""),
        .init(id: "h1", title: "Überschrift 1", hint: "# Große Überschrift", icon: "textformat.size.larger", keys: ["h1", "überschrift", "heading", "titel"], prefix: "# "),
        .init(id: "h2", title: "Überschrift 2", hint: "## Mittlere Überschrift", icon: "textformat.size", keys: ["h2", "überschrift", "heading"], prefix: "## "),
        .init(id: "h3", title: "Überschrift 3", hint: "### Kleine Überschrift", icon: "textformat.size.smaller", keys: ["h3", "überschrift", "heading"], prefix: "### "),
        .init(id: "todo", title: "To-do-Liste", hint: "- [ ] Zum Abhaken", icon: "checkmark.square", keys: ["todo", "to-do", "aufgabe", "checkbox", "check"], prefix: "- [ ] "),
        .init(id: "bullet", title: "Aufzählung", hint: "- Punkt", icon: "list.bullet", keys: ["liste", "aufzählung", "bullet", "ul", "punkt"], prefix: "- "),
        .init(id: "number", title: "Nummerierte Liste", hint: "1. Erster Punkt", icon: "list.number", keys: ["nummer", "nummeriert", "ol", "zahl", "numbered"], prefix: "1. "),
        .init(id: "toggle", title: "Toggle-Liste", hint: "▾ Aufklappbar, Inhalt eingerückt darunter", icon: "chevron.right.square", keys: ["toggle", "dropdown", "aufklappen", "klappen", "details"], prefix: "▾ "),
        .init(id: "quote", title: "Zitat", hint: "> Zitat", icon: "text.quote", keys: ["zitat", "quote", "blockquote"], prefix: "> "),
        .init(id: "callout", title: "Hinweis", hint: "💡 Hervorgehobener Kasten", icon: "lightbulb", keys: ["hinweis", "callout", "info", "box", "tipp"], prefix: "💡 "),
        .init(id: "divider", title: "Trennlinie", hint: "---", icon: "minus", keys: ["trennlinie", "divider", "linie", "hr", "trenner"], prefix: nil),
        .init(id: "code", title: "Code", hint: "``` Codeblock", icon: "chevron.left.forwardslash.chevron.right", keys: ["code", "codeblock", "snippet"], prefix: nil),
        .init(id: "table", title: "Tabelle", hint: "| Spalte | Spalte |, Tab springt weiter", icon: "tablecells", keys: ["tabelle", "table", "spalten"], prefix: nil),
        .init(id: "link", title: "Notiz verlinken", hint: "[[Titel]]", icon: "link", keys: ["link", "notiz", "verlinken", "verweis"], prefix: nil),
        .init(id: "date", title: "Datum heute", hint: "Fügt das heutige Datum ein", icon: "calendar", keys: ["datum", "heute", "date", "today"], prefix: nil),
    ]

    static func matching(_ q: String) -> [SlashCommand] {
        let q = q.lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { c in c.keys.contains { $0.hasPrefix(q) } || c.title.lowercased().contains(q) }
    }
}

/// State of the "/" menu, shared between the text view and the SwiftUI overlay.
@Observable
final class SlashMenu {
    var active = false
    var query = ""
    var index = 0
    /// Caret position in the editor's coordinates (top-left origin).
    var anchor: CGPoint = .zero
    /// Range of "/query" in the text, replaced when a command is chosen.
    var range = NSRange(location: 0, length: 0)
    /// After "[[": the menu offers notes instead of blocks.
    var linking = false
    @ObservationIgnored var noteTitles: () -> [String] = { [] }
    @ObservationIgnored var openLink: (String) -> Void = { _ in }
    @ObservationIgnored var pasteImage: (Data) -> Void = { _ in }
    var items: [SlashCommand] {
        guard linking else { return SlashCommand.matching(query) }
        return noteTitles().filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }.prefix(12)
            .map { SlashCommand(id: "note:" + $0, title: $0, hint: "Notiz", icon: "note.text", keys: [], prefix: nil) }
    }
    weak var textView: MarkdownTextView?

    func choose(_ c: SlashCommand) { textView?.apply(c) }
}

// MARK: - SwiftUI wrapper

/// Notion-like Markdown editor: headings, lists, to-dos (click to tick), toggles (click ▸ to fold),
/// quotes, callouts, dividers, code; "/" opens the block menu. Markers are foldedRanges except on the line
/// you are typing in.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    let menu: SlashMenu

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let tv = MarkdownTextView(usingTextLayoutManager: false)
        tv.menuState = menu
        menu.textView = tv
        tv.delegate = context.coordinator
        tv.layoutManager?.delegate = tv
        tv.textStorage?.delegate = tv
        tv.isRichText = false
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.textContainerInset = NSSize(width: 4, height: 8)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        tv.string = text
        tv.restyle()
        scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? MarkdownTextView else { return }
        context.coordinator.parent = self
        if tv.string != text && !context.coordinator.editing {
            tv.string = text
            tv.restyle()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor
        var editing = false
        init(_ p: MarkdownEditor) { parent = p }

        func textDidChange(_ n: Notification) {
            guard let tv = n.object as? MarkdownTextView else { return }
            editing = true
            tv.restyle()
            tv.updateSlashMenu()
            parent.text = tv.string
            DispatchQueue.main.async { self.editing = false }
        }

        func textViewDidChangeSelection(_ n: Notification) {
            guard let tv = n.object as? MarkdownTextView else { return }
            tv.caretLineChanged()
        }

        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            guard let tv = tv as? MarkdownTextView else { return false }
            return tv.handle(sel)
        }
    }
}

// MARK: - Text view

final class MarkdownTextView: NSTextView, NSLayoutManagerDelegate, NSTextStorageDelegate {
    weak var menuState: SlashMenu?
    private var caretLine = NSRange(location: NSNotFound, length: 0)
    /// Character ranges foldedRanges by folded toggles.
    private var foldedRanges: [NSRange] = []

    /// Set while printing: no caret, so every marker is drawn as its symbol.
    var exporting = false
    private var caret: Int { exporting ? NSNotFound : selectedRange().location }

    static let base = NSFont.systemFont(ofSize: 16)
    private let dim = NSColor.tertiaryLabelColor

    // MARK: Line kinds

    enum Kind { case h1, h2, h3, bullet, todo, done, number, toggleOpen, toggleClosed, quote, callout, divider, code, table, plain }

    static func kind(_ line: String, inCode: Bool) -> (Kind, Int) {
        if inCode || line.hasPrefix("```") { return (.code, 0) }
        let t = line.drop { $0 == "\t" || $0 == " " }
        let indent = line.count - t.count
        func p(_ s: String) -> Bool { t.hasPrefix(s) }
        if p("# ") { return (.h1, indent + 2) }
        if p("## ") { return (.h2, indent + 3) }
        if p("### ") { return (.h3, indent + 4) }
        if p("- [x] ") || p("- [X] ") || p("☑ ") { return (.done, indent + (p("☑ ") ? 2 : 6)) }
        if p("- [ ] ") || p("☐ ") { return (.todo, indent + (p("☐ ") ? 2 : 6)) }
        if p("- ") || p("* ") || p("• ") { return (.bullet, indent + 2) }
        if p("▾ ") { return (.toggleOpen, indent + 2) }
        if p("▸ ") { return (.toggleClosed, indent + 2) }
        if p("> ") || p("▎ ") { return (.quote, indent + 2) }
        if p("💡 ") { return (.callout, indent + 3) }
        if t == "---" || t == "***" || t.hasPrefix("──") { return (.divider, line.count) }
        if MarkdownTable.isRow(line) { return (.table, 0) }
        let digits = t.prefix { $0.isNumber }
        if !digits.isEmpty, t.dropFirst(digits.count).hasPrefix(". ") { return (.number, indent + digits.count + 2) }
        return (.plain, indent)
    }

    /// Lines with their ranges and kinds (code fences tracked).
    func lines() -> [(range: NSRange, text: String, kind: Kind, marker: Int)] {
        let ns = string as NSString
        var out: [(NSRange, String, Kind, Int)] = []
        var inCode = false
        var loc = 0
        while loc <= ns.length {
            let r = ns.lineRange(for: NSRange(location: loc, length: 0))
            var line = ns.substring(with: r)
            if line.hasSuffix("\n") { line.removeLast() }
            let (k, m) = Self.kind(line, inCode: inCode)
            if line.hasPrefix("```") { inCode.toggle() }
            out.append((NSRange(location: r.location, length: (line as NSString).length), line, k, m))
            if r.length == 0 { break }
            if NSMaxRange(r) >= ns.length {
                // Text ending in a newline: the empty last line counts too (that is where you type).
                if ns.length > 0, ns.character(at: ns.length - 1) == 10 {
                    out.append((NSRange(location: ns.length, length: 0), "", inCode ? .code : .plain, 0))
                }
                break
            }
            loc = NSMaxRange(r)
        }
        return out
    }

    // MARK: Styling

    /// What the look of a line depends on.
    private struct LineLook: Equatable { var text: String; var kind: Kind; var onCaret: Bool }
    private var styled: [LineLook] = []
    /// Text that came in since the last styling; it does not have its attributes yet, even if it reads the same.
    private var touched: NSRange?

    func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters) else { return }
        guard let t = touched else { touched = range; return }
        let start = min(t.location, range.location)
        touched = NSRange(location: start, length: max(NSMaxRange(t) + abs(delta), NSMaxRange(range)) - start)
    }

    /// The lines that look different from last time. Everything else keeps its attributes and its layout, so typing
    /// in a long note costs one line, not the whole note. nil = all (first time, or with folded parts, whose
    /// hidden text depends on other lines).
    private func changedLines(_ looks: [LineLook], _ all: [(range: NSRange, text: String, kind: Kind, marker: Int)]) -> Range<Int>? {
        guard textStorage?.delegate === self, !styled.isEmpty, foldedRanges.isEmpty, !looks.contains(where: { $0.kind == .toggleClosed }) else { return nil }
        let limit = min(looks.count, styled.count)
        var top = 0
        while top < limit, looks[top] == styled[top] { top += 1 }
        var bottom = 0
        while bottom < limit - top, looks[looks.count - 1 - bottom] == styled[styled.count - 1 - bottom] { bottom += 1 }
        var out = top..<(looks.count - bottom)
        if let t = touched {
            // Including the line break: a line next to the edit may have received a new one.
            let hit = all.indices.filter { all[$0].range.location <= NSMaxRange(t) && NSMaxRange(all[$0].range) + 1 >= t.location }
            if let a = hit.first, let b = hit.last { out = out.isEmpty ? a..<(b + 1) : min(a, out.lowerBound)..<max(b + 1, out.upperBound) }
        }
        return out
    }

    func restyle() {
        guard let storage = textStorage else { return }
        let all = lines()
        let caret = self.caret
        let looks = all.map { l in LineLook(text: l.text, kind: l.kind, onCaret: NSLocationInRange(caret, NSRange(location: l.range.location, length: l.range.length + 1))) }
        let part = changedLines(looks, all) ?? 0..<all.count
        styled = looks
        touched = nil
        let from = part.isEmpty ? 0 : all[part.lowerBound].range.location
        let to = part.isEmpty ? 0 : (part.upperBound < all.count ? all[part.upperBound].range.location : storage.length)
        let full = NSRange(location: from, length: to - from)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 5
        para.paragraphSpacing = 4
        storage.beginEditing()
        storage.setAttributes([.font: Self.base, .foregroundColor: NSColor.labelColor, .paragraphStyle: para], range: full)
        foldedRanges = []
        for i in part {
            let l = all[i], onCaret = looks[i].onCaret
            let markerRange = NSRange(location: l.range.location, length: min(l.marker, l.range.length))
            let p = NSMutableParagraphStyle()
            p.lineSpacing = 5
            p.paragraphSpacing = 4
            let indentLevel = CGFloat(l.text.prefix { $0 == "\t" }.count)
            var font = Self.base
            switch l.kind {
            case .h1: font = .systemFont(ofSize: 28, weight: .bold); p.paragraphSpacingBefore = 14
            case .h2: font = .systemFont(ofSize: 22, weight: .semibold); p.paragraphSpacingBefore = 10
            case .h3: font = .systemFont(ofSize: 18, weight: .semibold); p.paragraphSpacingBefore = 6
            case .code, .table: font = .monospacedSystemFont(ofSize: 13.5, weight: .regular)
            default: break
            }
            p.firstLineHeadIndent = indentLevel * 22
            p.headIndent = indentLevel * 22 + ([.plain, .code, .table].contains(l.kind) ? 0 : 22)
            if l.kind == .quote || l.kind == .callout { p.headIndent += 6; p.firstLineHeadIndent += 6 }
            if l.kind == .table { p.lineBreakMode = .byClipping } // before it is handed over: the text keeps this very object
            storage.addAttributes([.font: font, .paragraphStyle: p], range: NSRange(location: l.range.location, length: l.range.length + (NSMaxRange(l.range) < storage.length ? 1 : 0)))
            switch l.kind {
            case .done:
                storage.addAttributes([.foregroundColor: NSColor.secondaryLabelColor, .strikethroughStyle: NSUnderlineStyle.single.rawValue],
                                      range: NSRange(location: NSMaxRange(markerRange), length: l.range.length - markerRange.length))
            case .quote:
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: l.range)
            case .table:
                let ns = l.text as NSString
                for k in 0..<ns.length where MarkdownTable.isSeparator(l.text) || ns.character(at: k) == 124 {
                    storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: l.range.location + k, length: 1))
                }
            case .divider, .code:
                if l.kind == .divider && !onCaret { storage.addAttribute(.foregroundColor, value: NSColor.clear, range: l.range) }
                if l.kind == .code && l.text.hasPrefix("```") { storage.addAttribute(.foregroundColor, value: dim, range: l.range) }
            default: break
            }
            // Markers: foldedRanges (drawn as symbols) unless you are on that line; numbers and toggles stay visible.
            if markerRange.length > 0, l.kind != .plain, l.kind != .code, l.kind != .divider, l.kind != .table {
                let indentLen = l.text.prefix { $0 == "\t" || $0 == " " }.count
                let mr = NSRange(location: markerRange.location + indentLen, length: markerRange.length - indentLen)
                switch l.kind {
                case .number:
                    storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: mr)
                case .toggleOpen, .toggleClosed:
                    storage.addAttribute(.foregroundColor, value: NSColor(Theme.accent), range: NSRange(location: mr.location, length: 1))
                case .callout:
                    break
                default:
                    storage.addAttribute(.foregroundColor, value: onCaret ? dim : NSColor.clear, range: mr)
                    if !onCaret {
                        storage.addAttribute(.font, value: NSFont.systemFont(ofSize: 1), range: mr)
                        // Bullets, to-dos and quotes get a fixed gap for the drawn symbol.
                        let room: CGFloat = [.bullet: 20, .todo: 24, .done: 24, .quote: 16][l.kind] ?? 0
                        if room > 0, mr.length > 0 {
                            storage.addAttribute(.kern, value: room, range: NSRange(location: NSMaxRange(mr) - 1, length: 1))
                        }
                    }
                }
            }
            if l.kind != .code { styleInline(storage, l.range, onCaret: onCaret, font: font) }
            // Folded toggle: hide the indented lines below it.
            if l.kind == .toggleClosed {
                let level = l.text.prefix { $0 == "\t" }.count
                var j = i + 1
                var end = NSMaxRange(l.range)
                while j < all.count {
                    let next = all[j]
                    let nl = next.text.prefix { $0 == "\t" }.count
                    if next.text.isEmpty || nl > level { end = NSMaxRange(next.range); j += 1 } else { break }
                }
                // keep a trailing empty line visible
                if end > NSMaxRange(l.range) { foldedRanges.append(NSRange(location: NSMaxRange(l.range), length: end - NSMaxRange(l.range))) }
            }
        }
        storage.endEditing()
        layoutManager?.invalidateGlyphs(forCharacterRange: full, changeInLength: 0, actualCharacterRange: nil)
        layoutManager?.invalidateLayout(forCharacterRange: full, actualCharacterRange: nil)
        caretLine = (string as NSString).lineRange(for: NSRange(location: min(selectedRange().location, (string as NSString).length), length: 0))
        needsDisplay = true
    }

    /// **fett**, *kursiv*, `code`, ~~durch~~.
    private func styleInline(_ s: NSTextStorage, _ r: NSRange, onCaret: Bool, font: NSFont) {
        let text = s.string as NSString
        let rules: [(String, (NSFont) -> [NSAttributedString.Key: Any], Int)] = [
            (#"\*\*([^*]+)\*\*"#, { f in [.font: NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask)] }, 2),
            (#"(?<![*\w])\*([^*]+)\*(?![*\w])"#, { f in [.font: NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask)] }, 1),
            (#"`([^`]+)`"#, { _ in [.font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular), .backgroundColor: NSColor.quaternaryLabelColor] }, 1),
            (#"~~([^~]+)~~"#, { _ in [.strikethroughStyle: NSUnderlineStyle.single.rawValue] }, 2),
        ]
        // [[Notiz]] and web addresses.
        for link in links(in: r) {
            s.addAttribute(.foregroundColor, value: NSColor(Theme.accent), range: link.text)
            s.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: link.text)
            guard link.note != nil else { continue }
            for mk in [NSRange(location: link.range.location, length: 2), NSRange(location: NSMaxRange(link.range) - 2, length: 2)] {
                s.addAttribute(.foregroundColor, value: onCaret ? dim : NSColor.clear, range: mk)
                if !onCaret { s.addAttribute(.font, value: NSFont.systemFont(ofSize: 1), range: mk) }
            }
        }
        for (pattern, attrs, m) in rules {
            guard let re = try? CachedRegex.get(pattern: pattern) else { continue }
            for match in re.matches(in: text as String, range: r) {
                let inner = match.range(at: 1)
                s.addAttributes(attrs(font), range: inner)
                let marks = [NSRange(location: match.range.location, length: m), NSRange(location: NSMaxRange(match.range) - m, length: m)]
                for mk in marks { s.addAttribute(.foregroundColor, value: onCaret ? dim : NSColor.clear, range: mk) }
                if !onCaret { for mk in marks { s.addAttribute(.font, value: NSFont.systemFont(ofSize: 1), range: mk) } }
            }
        }
    }

    private static let noteLink = try? NSRegularExpression(pattern: #"\[\[([^\[\]\n]+)\]\]"#)
    private static let webLink = try? NSRegularExpression(pattern: #"https?://[^\s<>()\[\]"]+"#)
    private struct Link { var range: NSRange; var text: NSRange; var note: String?; var url: URL? }
    private func links(in r: NSRange) -> [Link] {
        let ns = string as NSString
        var out = (Self.noteLink?.matches(in: string, range: r) ?? []).map { m in
            Link(range: m.range, text: m.range(at: 1), note: ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces), url: nil)
        }
        for m in Self.webLink?.matches(in: string, range: r) ?? [] {
            var range = m.range
            while range.length > 0, ".,;:!?*".contains(ns.substring(with: NSRange(location: NSMaxRange(range) - 1, length: 1))) { range.length -= 1 }
            out.append(Link(range: range, text: range, note: nil, url: URL(string: ns.substring(with: range))))
        }
        return out
    }

    func insertLink(_ title: String) {
        window?.makeFirstResponder(self)
        insertText("[[\(title)]]", replacementRange: selectedRange())
    }
    func jump(to offset: Int) {
        guard offset <= (string as NSString).length else { return }
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: offset, length: 0))
        // The heading goes to the top, not just into view.
        if let lm = layoutManager, lm.numberOfGlyphs > 0 {
            let g = min(lm.glyphIndexForCharacter(at: offset), lm.numberOfGlyphs - 1)
            let y = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY
            scroll(NSPoint(x: 0, y: max(0, y - 8)))
        }
    }
    func find(replace: Bool) {
        window?.makeFirstResponder(self)
        let item = NSMenuItem()
        item.tag = (replace ? NSTextFinder.Action.showReplaceInterface : .showFindInterface).rawValue
        performTextFinderAction(item)
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let f = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        if window?.firstResponder === self, event.charactersIgnoringModifiers?.lowercased() == "f" {
            if f == .command { find(replace: false); return true }
            if f == [.command, .option] { find(replace: true); return true }
        }
        return super.performKeyEquivalent(with: event)
    }
    /// A copied picture becomes a file of the note.
    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        if pb.string(forType: .string) == nil, let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            menuState?.pasteImage(png)
        } else { pasteAsPlainText(sender) }
    }

    func caretLineChanged() {
        let ns = string as NSString
        let l = ns.lineRange(for: NSRange(location: min(selectedRange().location, ns.length), length: 0))
        if l != caretLine { restyle() }
        if menuState?.active == true { updateSlashMenu() }
    }

    // MARK: Folding (TextKit 1 glyph hiding)

    func layoutManager(_ lm: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
                       characterIndexes: UnsafePointer<Int>, font: NSFont, forGlyphRange range: NSRange) -> Int {
        guard !foldedRanges.isEmpty else { return 0 }
        let n = range.length
        let newProps = UnsafeMutablePointer<NSLayoutManager.GlyphProperty>.allocate(capacity: n)
        defer { newProps.deallocate() }
        var any = false
        for i in 0..<n {
            let c = characterIndexes[i]
            if foldedRanges.contains(where: { NSLocationInRange(c, $0) }) { newProps[i] = .null; any = true } else { newProps[i] = props[i] }
        }
        guard any else { return 0 }
        lm.setGlyphs(glyphs, properties: newProps, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
        return n
    }

    // MARK: Drawing (bullets, checkboxes, quote bars, callouts, dividers, code)

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let lm = layoutManager, let tc = textContainer, lm.numberOfGlyphs > 0 else { return }
        let origin = textContainerOrigin
        let caret = self.caret
        var codeStart: CGFloat?
        // Only what is being drawn; code fences always, their box may start above and end below.
        let area = lm.characterRange(forGlyphRange: lm.glyphRange(forBoundingRect: rect.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: 0, dy: -30), in: tc),
                                     actualGlyphRange: nil)
        for l in lines() {
            guard (l.range.location <= NSMaxRange(area) && NSMaxRange(l.range) >= area.location) || (l.kind == .code && l.text.hasPrefix("```")) else { continue }
            guard !foldedRanges.contains(where: { NSLocationInRange(l.range.location, $0) }) || l.range.length == 0 else { continue }
            let glyphs = lm.glyphRange(forCharacterRange: NSRange(location: l.range.location, length: max(l.range.length, 0)), actualCharacterRange: nil)
            var box = lm.boundingRect(forGlyphRange: glyphs, in: tc)
            if l.range.length == 0 { box = lm.extraLineFragmentRect }
            box = box.offsetBy(dx: origin.x, dy: origin.y)
            let lineRect = lm.lineFragmentRect(forGlyphAt: max(glyphs.location, 0), effectiveRange: nil).offsetBy(dx: origin.x, dy: origin.y)
            let onCaret = NSLocationInRange(caret, NSRange(location: l.range.location, length: l.range.length + 1))
            let indent = CGFloat(l.text.prefix { $0 == "\t" }.count) * 22 + origin.x + tc.lineFragmentPadding
            let midY = box.minY + Self.base.ascender * 0.62 + 4
            switch l.kind {
            case .bullet where !onCaret:
                NSColor.labelColor.withAlphaComponent(0.75).setFill()
                NSBezierPath(ovalIn: NSRect(x: indent + 4, y: midY - 2.5, width: 5.5, height: 5.5)).fill()
            case .todo where !onCaret, .done where !onCaret:
                let r = NSRect(x: indent + 1, y: midY - 7.5, width: 15, height: 15)
                let path = NSBezierPath(roundedRect: r, xRadius: 3.5, yRadius: 3.5)
                if l.kind == .done {
                    NSColor(Theme.accent).setFill(); path.fill()
                    let check = NSBezierPath()
                    check.move(to: NSPoint(x: r.minX + 3.5, y: r.midY))
                    check.line(to: NSPoint(x: r.minX + 6.5, y: r.maxY - 3.5))
                    check.line(to: NSPoint(x: r.maxX - 3, y: r.minY + 3.5))
                    check.lineWidth = 1.8
                    NSColor(Theme.onAccent).setStroke(); check.stroke()
                } else {
                    NSColor.secondaryLabelColor.setStroke(); path.lineWidth = 1.3; path.stroke()
                }
            case .quote:
                NSColor.labelColor.withAlphaComponent(0.7).setFill()
                NSRect(x: indent + 1, y: lineRect.minY + 2, width: 3, height: lineRect.height - 4).fill()
            case .callout:
                NSColor(Theme.accent).withAlphaComponent(0.09).setFill()
                NSBezierPath(roundedRect: NSRect(x: indent - 6, y: lineRect.minY - 1, width: bounds.width - indent - 10, height: lineRect.height + 2),
                             xRadius: 6, yRadius: 6).fill()
            case .divider where !onCaret:
                NSColor.separatorColor.setFill()
                NSRect(x: indent, y: lineRect.midY, width: bounds.width - indent - 16, height: 1).fill()
            case .code:
                if l.text.hasPrefix("```") {
                    if let s = codeStart {
                        NSColor.labelColor.withAlphaComponent(0.06).setFill()
                        NSBezierPath(roundedRect: NSRect(x: origin.x, y: s, width: bounds.width - origin.x * 2 - 8, height: lineRect.maxY - s),
                                     xRadius: 6, yRadius: 6).fill()
                        codeStart = nil
                    } else { codeStart = lineRect.minY }
                }
            default: break
            }
        }
    }

    // MARK: Mouse: tick to-dos, fold toggles

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let idx = characterIndexForInsertion(at: p)
        let ns = string as NSString
        // Links open with a click, unless you are just writing on that line (then with ⌘).
        if event.clickCount == 1, let lm = layoutManager, let tc = textContainer, lm.numberOfGlyphs > 0 {
            let q = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y)
            let g = lm.glyphIndex(for: q, in: tc)
            let c = lm.characterIndexForGlyph(at: g)
            if lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc).contains(q), c < ns.length {
                let line = ns.lineRange(for: NSRange(location: c, length: 0))
                let writing = window?.firstResponder === self && NSLocationInRange(selectedRange().location, line)
                if !writing || event.modifierFlags.contains(.command), let link = links(in: line).first(where: { NSLocationInRange(c, $0.range) }) {
                    if let n = link.note { menuState?.openLink(n) } else if let u = link.url { NSWorkspace.shared.open(u) }
                    return
                }
            }
        }
        if idx <= ns.length, let l = lines().first(where: { NSLocationInRange(idx, NSRange(location: $0.range.location, length: $0.range.length + 1)) }) {
            let indent = l.text.prefix { $0 == "\t" || $0 == " " }.count
            let markerEnd = l.range.location + l.marker
            let lineStartX = CGFloat(l.text.prefix { $0 == "\t" }.count) * 22 + textContainerOrigin.x
            let nearMarker = p.x < lineStartX + 26
            if nearMarker, idx <= markerEnd {
                let at = l.range.location + indent
                switch l.kind {
                case .todo where l.text.dropFirst(indent).hasPrefix("- [ ]"):
                    replace(NSRange(location: at, length: 5), with: "- [x]"); return
                case .done where l.text.dropFirst(indent).hasPrefix("- [") :
                    replace(NSRange(location: at, length: 5), with: "- [ ]"); return
                case .todo: replace(NSRange(location: at, length: 1), with: "☑"); return
                case .done: replace(NSRange(location: at, length: 1), with: "☐"); return
                case .toggleOpen: replace(NSRange(location: at, length: 1), with: "▸"); return
                case .toggleClosed: replace(NSRange(location: at, length: 1), with: "▾"); return
                default: break
                }
            }
        }
        super.mouseDown(with: event)
    }

    private func replace(_ r: NSRange, with s: String) {
        guard shouldChangeText(in: r, replacementString: s) else { return }
        textStorage?.replaceCharacters(in: r, with: s)
        didChangeText()
    }

    // MARK: Keys

    func handle(_ sel: Selector) -> Bool {
        if let m = menuState, m.active {
            switch sel {
            case #selector(moveDown(_:)): m.index = min(m.index + 1, max(m.items.count - 1, 0)); return true
            case #selector(moveUp(_:)): m.index = max(m.index - 1, 0); return true
            case #selector(insertNewline(_:)), #selector(insertTab(_:)):
                if m.items.indices.contains(m.index) { apply(m.items[m.index]); return true }
                m.active = false; return false
            case #selector(cancelOperation(_:)): m.active = false; return true
            default: break
            }
        }
        switch sel {
        case #selector(insertNewline(_:)): return continueList()
        case #selector(insertTab(_:)): return tableStep() || indent(by: 1)
        case #selector(insertBacktab(_:)): return indent(by: -1)
        default: return false
        }
    }

    private func currentLine() -> (range: NSRange, text: String, kind: Kind, marker: Int)? {
        let c = selectedRange().location
        return lines().first { NSLocationInRange(c, NSRange(location: $0.range.location, length: $0.range.length + 1)) }
    }

    /// Return continues lists, to-dos, quotes; on an empty item it ends the list (like Notion).
    private func continueList() -> Bool {
        guard let l = currentLine(), selectedRange().length == 0 else { return false }
        let indentStr = String(l.text.prefix { $0 == "\t" || $0 == " " })
        let body = l.text.dropFirst(indentStr.count)
        var next: String?
        switch l.kind {
        case .bullet: next = String(body.prefix(2))
        case .todo, .done: next = body.hasPrefix("- [") ? "- [ ] " : "☐ "
        case .quote: next = String(body.prefix(2))
        case .number:
            let n = Int(body.prefix { $0.isNumber }) ?? 1
            next = "\(n + 1). "
        case .toggleOpen, .toggleClosed:
            // Content of a toggle goes indented below it.
            insertText("\n" + indentStr + "\t", replacementRange: selectedRange())
            return true
        default: return false
        }
        guard let marker = next else { return false }
        if l.range.length <= l.marker {   // empty item → end the list
            replace(l.range, with: indentStr.isEmpty ? "" : String(indentStr.dropLast()))
            return true
        }
        insertText("\n" + indentStr + marker, replacementRange: selectedRange())
        return true
    }

    /// Tab in a table: straightens the columns and goes to the next cell, after the last one to a new row.
    private func tableStep() -> Bool {
        let all = lines()
        let c = selectedRange().location
        guard let i = all.firstIndex(where: { NSLocationInRange(c, NSRange(location: $0.range.location, length: $0.range.length + 1)) }), all[i].kind == .table else { return false }
        var a = i, b = i
        while a > 0, all[a - 1].kind == .table { a -= 1 }
        while b + 1 < all.count, all[b + 1].kind == .table { b += 1 }
        let before = (string as NSString).substring(with: NSRange(location: all[i].range.location, length: c - all[i].range.location))
        var row = i - a, cell = max(0, before.filter { $0 == "|" }.count - 1) + 1
        var rows = all[a...b].map(\.text)
        let columns = rows.map { MarkdownTable.cells($0).count }.max() ?? 1
        if cell >= columns { cell = 0; row += 1; while row < rows.count, MarkdownTable.isSeparator(rows[row]) { row += 1 } }
        if row >= rows.count { rows.append("|" + String(repeating: "  |", count: columns)) }
        let out = MarkdownTable.align(rows)
        replace(NSRange(location: all[a].range.location, length: NSMaxRange(all[b].range) - all[a].range.location), with: out.joined(separator: "\n"))
        // Start of the wanted cell in the straightened row.
        var at = all[a].range.location + out[..<row].reduce(0) { $0 + ($1 as NSString).length + 1 }
        let ns = out[row] as NSString
        var bars = 0, k = 0
        while k < ns.length { if ns.character(at: k) == 124 { bars += 1; if bars == cell + 1 { break } }; k += 1 }
        at += min(k + 2, ns.length)
        let content = MarkdownTable.cells(out[row])
        setSelectedRange(NSRange(location: at, length: cell < content.count ? (content[cell] as NSString).length : 0))
        return true
    }

    private func indent(by d: Int) -> Bool {
        guard let l = currentLine(), l.kind != .plain || d < 0 else { return false }
        if d > 0 { replace(NSRange(location: l.range.location, length: 0), with: "\t"); return true }
        if l.text.hasPrefix("\t") { replace(NSRange(location: l.range.location, length: 1), with: ""); return true }
        return false
    }

    // MARK: Slash menu

    func updateSlashMenu() {
        guard let m = menuState else { return }
        let ns = string as NSString
        let caret = selectedRange().location
        let lineRange = ns.lineRange(for: NSRange(location: min(caret, ns.length), length: 0))
        let before = ns.substring(with: NSRange(location: lineRange.location, length: caret - lineRange.location))
        // "/" at the start of a line or after a space, followed by letters/digits only.
        if let r = before.range(of: #"\[\[[^\[\]]{0,60}$"#, options: .regularExpression) {
            let length = (String(before[r]) as NSString).length
            m.linking = true
            m.query = String(before[r].dropFirst(2))
            place(m, NSRange(location: caret - length, length: length))
            m.active = !m.items.isEmpty
        } else if let r = before.range(of: #"(^|\s)/([\p{L}\d-]{0,20})$"#, options: .regularExpression) {
            let match = String(before[r])
            let slashOffset = (before as NSString).length - (match as NSString).length + (match.hasPrefix("/") ? 0 : 1)
            let q = String(match.drop { $0 != "/" }.dropFirst())
            m.linking = false
            m.query = q
            place(m, NSRange(location: lineRange.location + slashOffset, length: caret - (lineRange.location + slashOffset)))
            m.active = !m.items.isEmpty || q.isEmpty
        } else {
            m.active = false
        }
    }

    private func place(_ m: SlashMenu, _ range: NSRange) {
        m.range = range
        if !m.active { m.index = 0 }
        m.index = min(m.index, max(m.items.count - 1, 0))
        guard let lm = layoutManager, let tc = textContainer else { return }
        let g = lm.glyphIndexForCharacter(at: max(range.location, 0))
        var rect = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc)
        if range.location >= (string as NSString).length { rect = lm.extraLineFragmentRect }
        let p = NSPoint(x: rect.minX + textContainerOrigin.x, y: rect.maxY + textContainerOrigin.y)
        let inScroll = enclosingScrollView.map { convert(p, to: $0) } ?? p
        m.anchor = CGPoint(x: inScroll.x, y: inScroll.y)
    }

    func apply(_ c: SlashCommand) {
        guard let m = menuState else { return }
        m.active = false
        let ns = string as NSString
        guard NSMaxRange(m.range) <= ns.length else { return }
        if c.id.hasPrefix("note:") {
            var r = m.range
            // Brackets already closed behind the caret are not doubled.
            if NSMaxRange(r) + 2 <= ns.length, ns.substring(with: NSRange(location: NSMaxRange(r), length: 2)) == "]]" { r.length += 2 }
            let link = "[[\(c.title)]]"
            replace(r, with: link)
            setSelectedRange(NSRange(location: r.location + (link as NSString).length, length: 0))
            return
        }
        // Remove "/query".
        replace(m.range, with: "")
        setSelectedRange(NSRange(location: m.range.location, length: 0))
        guard let l = currentLine() else { return }
        let indentStr = String(l.text.prefix { $0 == "\t" || $0 == " " })
        let markerRange = NSRange(location: l.range.location + indentStr.count, length: max(l.marker - indentStr.count, 0))
        if let prefix = c.prefix {
            // Turn the line into this block (replaces an existing marker, keeps the text).
            replace(l.kind == .plain ? NSRange(location: markerRange.location, length: 0) : markerRange, with: prefix)
            let end = (currentLine()?.range).map(NSMaxRange) ?? selectedRange().location
            setSelectedRange(NSRange(location: end, length: 0))
        } else {
            let caret = selectedRange()
            switch c.id {
            case "divider": insertText((l.text.trimmingCharacters(in: .whitespaces).isEmpty ? "" : "\n") + "---\n", replacementRange: caret)
            case "code":
                insertText("```\n\n```", replacementRange: caret)
                setSelectedRange(NSRange(location: caret.location + 4, length: 0))
            case "link":
                insertText("[[", replacementRange: caret)
                updateSlashMenu()
            case "table":
                let own = l.text.trimmingCharacters(in: .whitespaces).isEmpty
                insertText((own ? "" : "\n") + MarkdownTable.template + "\n", replacementRange: caret)
                setSelectedRange(NSRange(location: caret.location + (own ? 2 : 3), length: 8))
            case "date":
                insertText(Date().formatted(.dateTime.day().month(.wide).year()), replacementRange: caret)
            default: break
            }
        }
        restyle()
    }
}

// MARK: - Menu view

/// The "/" popup, Notion style: icon, name, Markdown hint; arrows + Return, or click.
struct SlashMenuView: View {
    @Bindable var menu: SlashMenu

    var body: some View {
        let items = menu.items
        VStack(alignment: .leading, spacing: 0) {
            Text(menu.linking ? "Notiz verlinken" : menu.query.isEmpty ? "Blöcke" : "„/\(menu.query)“")
                .font(.ui(11, .semibold)).foregroundStyle(Theme.mutedText)
                .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 4)
            if items.isEmpty {
                Text("Nichts gefunden").font(.ui(13)).foregroundStyle(Theme.mutedText).padding(10)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, c in
                            Button { menu.choose(c) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: c.icon).font(.system(size: 13))
                                        .frame(width: 30, height: 30)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.cardColor))
                                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.border))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(c.title).font(.ui(13.5, .medium))
                                        Text(c.hint).font(.ui(11.5)).foregroundStyle(Theme.mutedText).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 6).padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(i == menu.index ? Theme.muted : .clear))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(c.id)
                            .onHover { if $0 { menu.index = i } }
                        }
                    }
                    .padding(4)
                }
                .onChange(of: menu.index) { _, i in
                    if items.indices.contains(i) { proxy.scrollTo(items[i].id) }
                }
            }
        }
        .frame(width: 280, height: min(CGFloat(max(items.count, 1)) * 44 + 40, 340))
        .background(RoundedRectangle(cornerRadius: 10).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.border))
        .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
    }
}
