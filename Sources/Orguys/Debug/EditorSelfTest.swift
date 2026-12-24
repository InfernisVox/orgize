import AppKit
import OrguysCore

/// `orguys --editor-test`: types, deletes, pastes and moves the caret at random in a long note and checks after each
/// step that styling only the changed lines gives exactly what styling everything gives. Prints the times and exits.
@MainActor
enum EditorSelfTest {
    private static func editor(partial: Bool, _ text: String) -> MarkdownTextView {
        let tv = MarkdownTextView(usingTextLayoutManager: false)
        tv.appearance = NSAppearance(named: .darkAqua)
        tv.isRichText = false
        tv.frame = NSRect(x: 0, y: 0, width: 600, height: 800)
        tv.isVerticallyResizable = true
        tv.layoutManager?.delegate = tv
        if partial { tv.textStorage?.delegate = tv }
        tv.string = text
        tv.restyle()
        return tv
    }

    private static func describe(_ a: MarkdownTextView, _ b: MarkdownTextView, _ step: String) {
        let sa = a.textStorage!, sb = b.textStorage!, ns = a.string as NSString
        for i in 0..<ns.length where !(sa.attributes(at: i, effectiveRange: nil) as NSDictionary).isEqual(to: sb.attributes(at: i, effectiveRange: nil)) {
            let x = sa.attributes(at: i, effectiveRange: nil), y = sb.attributes(at: i, effectiveRange: nil)
            let keys = Set(x.keys).union(y.keys).filter { !((x[$0] as? NSObject)?.isEqual(y[$0] as? NSObject) ?? (y[$0] == nil)) }
            print("  \(step), Zeichen \(i) in \(ns.substring(with: ns.lineRange(for: NSRange(location: i, length: 0))).debugDescription):", keys.map { "\($0.rawValue): \(x[$0] ?? "–") | \(y[$0] ?? "–")" })
            return
        }
    }

    static func runIfRequested() {
        guard CommandLine.arguments.contains("--editor-test") else { return }
        let block = "# Titel\nEin Absatz mit **fett**, *kursiv* und `code`.\n- Punkt\n\t- tiefer\n- [ ] offen\n- [x] fertig\n1. eins\n> Zitat\n💡 Hinweis\n|a|b|\n|---|---|\nSiehe [[Umzug]] und https://example.org/a.\n---\n```\nlet x = 1\n```\n\nEnde\n"
        let snippets = ["a", " ", "\n", "**", "`", "```\n", "- ", "# ", "- [ ] x\n", "|1|2|\n", "[[Umzug]]", "---\n", "\t", "🎉", "Ein Absatz\n", "\n\n", "▾ auf\n\tinnen\n"]
        // Same steps in every run, so a failure can be looked at again.
        struct Seeded: RandomNumberGenerator {
            var s: UInt64 = 0x9E37_79B9_7F4A_7C15
            mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
        }
        var rng = Seeded()
        var bad = 0, steps = 0
        for round in 0..<30 {
            // Every fourth note has a folded part.
            let start = String(repeating: block, count: 3) + (round % 4 == 3 ? "▸ zu\n\tversteckt\nda\n" : "")
            let a = editor(partial: true, start), b = editor(partial: false, start)
            for _ in 0..<150 {
                let len = (a.string as NSString).length
                let loc = Int.random(in: 0...len, using: &rng)
                var r = (a.string as NSString).rangeOfComposedCharacterSequences(for: NSRange(location: loc, length: min(len - loc, [0, 0, 0, 1, 6, 40].randomElement(using: &rng)!)))
                if r.length > len - r.location { r.length = len - r.location }
                let move = Bool.random(using: &rng), text = Int.random(in: 0..<8, using: &rng) == 0 ? (a.string as NSString).substring(with: r) : snippets.randomElement(using: &rng)!
                for tv in [a, b] {
                    if move { tv.setSelectedRange(NSRange(location: r.location, length: 0)) }
                    else { tv.textStorage?.replaceCharacters(in: r, with: text); tv.setSelectedRange(NSRange(location: r.location + (text as NSString).length, length: 0)) }
                    tv.restyle()
                }
                steps += 1
                if a.string != b.string || !a.textStorage!.isEqual(to: b.textStorage!) {
                    bad += 1
                    if bad <= 3 { describe(a, b, move ? "Cursor \(r.location)" : "\(r) → \(text.debugDescription)") }
                }
            }
        }
        print("CHECK Editor: \(steps) Schritte, \(bad) Abweichungen")

        let long = String(repeating: block, count: 40)
        for (name, partial) in [("ganz", false), ("nur geänderte Zeilen", true)] {
            let tv = editor(partial: partial, long)
            if let tc = tv.textContainer { tv.layoutManager?.ensureLayout(for: tc) }
            let mid = (long as NSString).length / 2
            tv.setSelectedRange(NSRange(location: mid, length: 0)); tv.restyle()
            let t = ContinuousClock().measure {
                for i in 0..<20 {
                    tv.textStorage?.replaceCharacters(in: NSRange(location: mid + i, length: 0), with: "x")
                    tv.setSelectedRange(NSRange(location: mid + i + 1, length: 0))
                    tv.restyle()
                    if let tc = tv.textContainer { tv.layoutManager?.ensureLayout(for: tc) }
                }
            }
            print("CHECK Tastendruck bei \(long.split(separator: "\n", omittingEmptySubsequences: false).count) Zeilen (\(name)): \(t / 20)")
        }
        exit(bad == 0 ? 0 : 1)
    }
}
