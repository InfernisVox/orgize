import Foundation

/// Turns the text pieces found on a photographed cookbook page into the plain form `RecipeParser.parse(text:)` reads:
/// title, "Zutaten", one per line, "Zubereitung", one step per line. The user checks this text before it is saved.
public enum RecipeScan {
    /// A recognised piece of text; coordinates 0…1, y counted from the top.
    public struct Piece: Hashable, Sendable {
        public var text: String
        public var x, y, width, height: Double
        public init(_ text: String, x: Double, y: Double, width: Double, height: Double) {
            self.text = text; self.x = x; self.y = y; self.width = width; self.height = height
        }
        var midY: Double { y + height / 2 }
        var maxX: Double { x + width }
        var maxY: Double { y + height }
    }
    struct Line { var text: String; var y: Double; var height: Double; var x: Double; var maxX: Double; var block: Int }

    /// `pages`: one list of pieces per photo, in reading order.
    public static func text(pages: [[Piece]]) -> String {
        var lines: [Line] = [], block = 0
        for p in pages { let l = order(clean(p), &block); lines += l; block += 1 }
        return compose(lines)
    }

    // MARK: Reading order

    static func clean(_ pieces: [Piece]) -> [Piece] {
        pieces.compactMap { p in
            var p = p
            p.text = p.text.replacingOccurrences(of: "\u{00AD}", with: "").trimmingCharacters(in: .whitespaces)
            // Page numbers at the edge of the page.
            if p.text.range(of: #"^\d{1,3}$"#, options: .regularExpression) != nil, p.y < 0.06 || p.maxY > 0.94 { return nil }
            return p.text.isEmpty ? nil : p
        }
    }

    static let amountOnly = #"^(ca\. ?)?[\d½¼¾⅓⅔.,/\-– ]+ ?(g|kg|mg|ml|l|cl|dl|EL|TL|Msp\.?|Pr(ise|\.)?n?|Pck\.?|Päckchen|Stück|Stk\.?|Bund|Dosen?|Becher|Tassen?|Zehen?|Scheiben?|Gl(a|ä)s(er)?)?$"#
    static func isAmount(_ s: String) -> Bool { s.range(of: amountOnly, options: [.regularExpression, .caseInsensitive]) != nil }

    /// Splits the page into columns where a vertical gap runs through it; lines across the gap (title, introduction)
    /// separate the parts above and below them.
    static func order(_ pieces: [Piece], _ block: inout Int, depth: Int = 0) -> [Line] {
        guard let gap = gutter(pieces), depth < 3 else { let l = rows(pieces, block); block += 1; return l }
        var out: [Line] = [], band: [Piece] = []
        func flush() {
            guard !band.isEmpty else { return }
            out += order(band.filter { $0.x + $0.width / 2 < gap }, &block, depth: depth + 1)
            out += order(band.filter { $0.x + $0.width / 2 >= gap }, &block, depth: depth + 1)
            band = []
        }
        var across: [Piece] = []
        for p in pieces.sorted(by: { $0.midY < $1.midY }) {
            if p.x < gap - 0.02 && p.maxX > gap + 0.02 {
                flush(); across.append(p)
            } else {
                if !across.isEmpty { out += rows(across, block); block += 1; across = [] }
                band.append(p)
            }
        }
        if !across.isEmpty { out += rows(across, block); block += 1 }
        flush()
        return out
    }

    static func gutter(_ pieces: [Piece]) -> Double? {
        guard pieces.count >= 8 else { return nil }
        var best: (x: Double, crossing: Int, width: Double)?
        for step in 20...80 {
            let x = Double(step) / 100
            let crossing = pieces.filter { $0.x < x - 0.004 && $0.maxX > x + 0.004 }.count
            guard crossing <= max(1, pieces.count * 15 / 100) else { continue }
            let left = pieces.filter { $0.maxX <= x + 0.004 }, right = pieces.filter { $0.x >= x - 0.004 }
            guard left.count >= 3, right.count >= 3 else { continue }
            // A column of amounts belongs to the names next to it.
            guard left.filter({ isAmount($0.text) }).count * 2 < left.count else { continue }
            // Pieces that sit on one line all the way down are a table, not two columns of text… unless one side is prose.
            let width = (right.map(\.x).min() ?? x) - (left.map(\.maxX).max() ?? x)
            if best == nil || crossing < best!.crossing || (crossing == best!.crossing && width > best!.width) { best = (x, crossing, width) }
        }
        return best?.x
    }

    /// Pieces on one height become one line.
    static func rows(_ pieces: [Piece], _ block: Int) -> [Line] {
        var out: [[Piece]] = []
        for p in pieces.sorted(by: { $0.midY < $1.midY }) {
            if let last = out.last?.last, abs(last.midY - p.midY) < min(last.height, p.height) * 0.5 { out[out.count - 1].append(p) } else { out.append([p]) }
        }
        return out.map { row in
            let r = row.sorted { $0.x < $1.x }
            return Line(text: r.map(\.text).joined(separator: " "), y: r.map(\.y).min()!, height: r.map(\.height).max()!,
                        x: r[0].x, maxX: r.map(\.maxX).max()!, block: block)
        }
    }

    // MARK: Meaning

    static func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
    static func isIngredientHeading(_ s: String) -> Bool { matches(s, #"^(die )?zutaten\b"#) || matches(s, #"^für \d+ (personen|portionen)"#) }
    static func isStepHeading(_ s: String) -> Bool { matches(s, #"^(die )?(zubereitung|anleitung|so geht'?s|und so geht'?s)\s*:?$"#) }
    static func isMeta(_ s: String) -> Bool {
        matches(s, #"^((arbeits|zubereitungs|back|koch|gar|ruhe|kühl|gesamt|vorbereitungs)zeit|dauer|schwierigkeit|nährwerte?|pro (portion|stück)|kcal|kj|eiweiß|fett|kohlenhydrate|ergibt|portionen|personen)\b"#)
            || matches(s, #"^(ca\. ?)?\d+ ?(kcal|kj)\b"#) || matches(s, #"^(ca\. ?)?\d+ ?(min(uten|\.)?|std\.?|stunden?)( .{0,24})?$"#)
    }
    /// "250 g Mehl", "1 Zwiebel", "½ Bund Petersilie", "Salz, Pfeffer". A numbered step is not one.
    static func isIngredient(_ s: String) -> Bool {
        guard s.count < 70, !matches(s, #"^\d{1,2}[.)] ?\p{L}"#) else { return false }
        return matches(s, #"^(ca\. ?|etwa )?[\d½¼¾⅓⅔]"#) || matches(s, #"^(etwas|einige|eine? (prise|handvoll|spritzer|schuss|msp)|prise|salz|pfeffer|öl|butter|fett)\b"#)
    }

    /// "Für 4 Portionen · Zubereitungszeit 45 Minuten" says two things.
    static func parts(_ l: Line) -> [Line] {
        let p = l.text.components(separatedBy: CharacterSet(charactersIn: "·|•")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard p.count > 1, p.contains(where: { isMeta($0) || portions($0) != nil }) else { return [l] }
        return p.map { var x = l; x.text = $0; return x }
    }

    /// Text recognition takes the l in "1 l Brühe" for a 1: "11 Brühe", "1 1 Brühe", "½ 1 Milch".
    static func litres(_ s: String) -> String {
        s.replacingOccurrences(of: #"^((?:ca\. ?)?(?:\d{1,2}|\d[.,/]\d{1,2}|\d? ?[½¼¾⅓⅔])) ?[1I|] (?=(\p{L}+[ -])?\p{L}*(brühe|bouillon|fond|wasser|milch|sahne|wein|saft|öl|bier|sekt|molke)\b)"#,
                               with: "$1 l ", options: [.regularExpression, .caseInsensitive])
    }

    static func compose(_ found: [Line]) -> String {
        let lines = found.flatMap(parts)
        guard !lines.isEmpty else { return "" }
        let sizes = lines.map(\.height).sorted(), normal = sizes[sizes.count / 2]

        // Title: the biggest line in the first half that is neither heading nor ingredient, with its second line.
        let limit = max(1, (lines.count + 1) / 2)
        let titleAt = lines.indices.prefix(limit).filter {
            let t = lines[$0].text
            return t.count >= 3 && t.count < 90 && !isIngredientHeading(t) && !isStepHeading(t) && !isMeta(t) && !isIngredient(t)
        }.max { lines[$0].height < lines[$1].height || (lines[$0].height == lines[$1].height && $0 > $1) }
        var title = "Rezept", used: Set<Int> = []
        if let i = titleAt {
            title = lines[i].text; used.insert(i)
            var j = i + 1
            while j < lines.count, lines[j].height > normal * 1.35, abs(lines[j].height - lines[i].height) < lines[i].height * 0.25,
                  !isIngredientHeading(lines[j].text), !isStepHeading(lines[j].text) {
                title = join(title, lines[j].text); used.insert(j); j += 1
            }
        }

        var meta: [String] = [], ingredients: [String] = [], steps: [String] = [], before: [String] = []
        var servings: String?
        enum Mode { case none, ingredients, steps }
        var mode = Mode.none
        var last: Line?
        let hasStepHeading = lines.contains { isStepHeading($0.text) }
        for (i, l) in lines.enumerated() where !used.contains(i) {
            let t = l.text
            if servings == nil, let n = portions(t) { servings = n }
            if isIngredientHeading(t) { mode = .ingredients; last = nil; continue }
            if isStepHeading(t) { mode = .steps; last = nil; continue }
            if isMeta(t) { if matches(t, #"\d"#) { meta.append(t) }; continue }
            // Without a heading the first ingredient starts the list, and full sentences start the steps.
            let prose = t.count > 38 && !isIngredient(t)
            if mode == .none {
                if isIngredient(t) { mode = .ingredients } else if !hasStepHeading, matches(t, #"^1[.)] ?\p{L}"#) { mode = .steps } else { before.append(t); continue }
            } else if mode == .ingredients, !hasStepHeading, matches(t, #"^1[.)] ?\p{L}"#) || (prose && last.map { $0.block != l.block } ?? true) {
                mode = .steps; last = nil
            } else if mode == .steps, !hasStepHeading, isIngredient(t), last?.block != l.block, ingredients.isEmpty {
                mode = .ingredients; last = nil
            }
            if mode == .ingredients { add(ingredient: t, after: last, l, to: &ingredients) } else { add(step: t, after: last, l, to: &steps) }
            last = l
        }
        // A page without ingredients or headings: keep every word, so nothing the user would have to look up is lost.
        if ingredients.isEmpty && steps.isEmpty { steps = before; before = [] }
        var out = [title]
        if let time = meta.first(where: { matches($0, #"(min|std|stunde)"#) }) { out.append(matches(time, #"zeit"#) ? time : "Gesamtzeit: " + time) }
        out.append("")
        out.append(servings.map { "Zutaten für \($0) Portionen" } ?? "Zutaten")
        out += ingredients
        out += ["", "Zubereitung"] + steps
        return out.joined(separator: "\n")
    }

    static func portions(_ s: String) -> String? {
        guard let r = s.range(of: #"\d{1,2}(?=( ?[-–] ?\d{1,2})? (personen|portionen|stück))"#, options: [.regularExpression, .caseInsensitive]),
              matches(s, #"(für|ergibt|zutaten|portionen|personen)"#), s.count < 50 else { return nil }
        return String(s[r])
    }

    /// "Kar-" + "toffeln" → "Kartoffeln"; "Salz-" + "und Pfeffer" keeps its hyphen.
    static func join(_ a: String, _ b: String) -> String {
        guard a.hasSuffix("-"), let f = b.first else { return a + " " + b }
        if b.hasPrefix("und ") || b.hasPrefix("oder ") { return a + " " + b }
        return f.isLowercase ? String(a.dropLast()) + b : a + b
    }

    private static func add(ingredient t: String, after last: Line?, _ l: Line, to out: inout [String]) {
        var t = litres(t)
        for b in ["• ", "· ", "- ", "– ", "* "] where t.hasPrefix(b) { t = String(t.dropFirst(b.count)) }
        guard let prev = out.last, let last, last.block == l.block, l.y - (last.y + last.height) < last.height * 1.2 else { out.append(t); return }
        // "Speck, in feine" | "Würfel geschnitten": the last word asks for more.
        let open = prev.hasSuffix(",") || prev.hasSuffix("-") || matches(prev, #" (und|oder|in|im|zum|zur|mit|ohne|aus|für|von|vom|nach|ca\.|z\. ?b\.)$"#)
            || prev.range(of: #" \p{Ll}+e$"#, options: .regularExpression) != nil
            || prev.filter { $0 == "(" }.count > prev.filter { $0 == ")" }.count
        let continues = t.first?.isLowercase == true || t.hasPrefix("(")
        // An amount alone on its line belongs to the name on the next.
        if !isIngredient(t) && (open || continues || isAmount(prev)) && !prev.hasSuffix(":") { out[out.count - 1] = join(prev, t) } else { out.append(t) }
    }

    private static func add(step t: String, after last: Line?, _ l: Line, to out: inout [String]) {
        let numbered = matches(t, #"^\d{1,2}[.)] ?\p{L}"#), lone = matches(t, #"^\d{1,2}[.)]?$"#)
        if lone { out.append(""); return } // the number stands in the margin, the text follows
        guard let prev = out.last, let last, !numbered else { put(t, &out); return }
        if prev.isEmpty { out[out.count - 1] = t; return }
        let ended = prev.hasSuffix(".") || prev.hasSuffix("!") || prev.hasSuffix(":")
        let far = last.block == l.block && l.y - (last.y + last.height) > last.height * 0.9
        if ended && far { put(t, &out) } else { out[out.count - 1] = join(prev, t) }
    }
    private static func put(_ t: String, _ out: inout [String]) { if out.last?.isEmpty == true { out[out.count - 1] = t } else { out.append(t) } }
}
