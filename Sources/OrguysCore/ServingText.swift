import Foundation

/// Amounts that stand inside a text ("Mit 1 EL Öl einreiben", note "16 g, geschält") for another number of
/// servings. Only amounts of food change: times, temperatures, sizes ("2 cm große Würfel"), amounts per piece
/// ("zu je 2 EL") and the size of a pack ("1 Dose (400 g)") stay as they are.
/// The page for cooking together follows the same rules (orgize-share/public/amounts.js), so change both.
public enum ServingText {
    static let number = #"\d{1,3}\.\d{3}(?!\d)|\d+[.,]\d+|\d+ ?[¼⅓½⅔¾]|\d+ \d/\d|\d/\d|\d+|[¼⅓½⅔¾]"#
    static let measures = "kg|mg|g|ml|cl|dl|l|Liter|Gramm|Kilo|EL|TL|Esslöffel|Teelöffel|Msp\\.?|Messerspitzen?|Prisen?"
        + "|tbsp|tsp|tablespoons?|teaspoons?|cups?|oz|lbs?|pinch(?:es)?"
    static let counted = "Zehen?|Bund|Dosen?|Packung(?:en)?|Pck\\.?|Päckchen|Becher|Gläser|Glas|Tassen?|Handvoll|Zweige?|Blatt|Blätter"
        + "|Scheiben?|Stück|Stangen?|Würfel|Tropfen|Spritzer|Schuss|cloves?|bunch(?:es)?|cans?|packs?|jars?|handfuls?|sprigs?|slices?|stalks?"
    static let packs = "Dosen?|Packung(?:en)?|Pck\\.?|Becher|Gläser|Glas|Flaschen?|Tüten?|Beutel|cans?|packs?|jars?|bottles?"
    static let about = #"(?:(?:etwa|ca\.?|circa|rund|knapp|gut|about|around) ?)?"#

    /// `counts`: names of ingredients counted without a unit ("Eier"), so "2 Eier unterrühren" changes too.
    /// `note`: a note under an ingredient, where a bare number is a count as well ("oder 2 kleine").
    public static func scale(_ text: String, by factor: Double, counts: [String] = [], note: Bool = false) -> String {
        guard factor > 0, abs(factor - 1) > 0.0001, text.contains(where: { $0.isNumber }),
              let re = try? CachedRegex.get(pattern: "(?<![\\p{L}\\d.,/–-])(\(number))(?:( ?(?:-|–|bis|to|oder|or) ?)(\(number)))?( ?)(?:(\(measures))|(\(counted)))?(?![\\p{L}\\d/])")
        else { return text }
        let ns = text as NSString
        var out = "", last = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            let before = ns.substring(to: m.range.location)
            let after = ns.substring(from: m.range.location + m.range.length)
            let measure = g(5), count = g(6)
            guard changes(before: before, after: after, measured: measure != nil, counted: count != nil, counts: counts, note: note),
                  let a = value(g(1)!) else { continue }
            let b = g(3).flatMap(value)
            // A bare count in a note is a rough one ("1–2 feste"): whole numbers, not "1 ¼–2 ½".
            func show(_ v: Double) -> String {
                let x = v * factor
                return RecipeFormat.amount(note && measure == nil && count == nil && x >= 1 ? x.rounded() : x, unit: nil)
            }
            var s = show(a)
            if let b { s += g(2)! + show(b) }
            s += g(4) ?? ""
            if let unit = measure ?? count { s += inflect(unit, from: b ?? a, to: (b ?? a) * factor) }
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last)) + s
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }

    /// The recipe with every amount, in fields and in texts, for `servings`.
    public static func scaled(_ r: Recipe, to servings: Int) -> Recipe {
        let f = Double(servings) / Double(max(r.servings, 1))
        guard servings > 0, abs(f - 1) > 0.0001 else { return r }
        var out = r
        let names = countedNames(r.ingredients.map { ($0.name, $0.amount, $0.unit) })
        for i in out.ingredients.indices {
            out.ingredients[i].amount = r.ingredients[i].amount.map { $0 * f }
            out.ingredients[i].note = r.ingredients[i].note.map { scaleNote($0, unit: r.ingredients[i].unit, by: f) }
        }
        for i in out.steps.indices { out.steps[i].text = scale(r.steps[i].text, by: f, counts: names) }
        out.servings = servings
        return out
    }

    static func countedNames(_ list: [(String, Double?, String?)]) -> [String] {
        list.compactMap { name, amount, unit in amount != nil && (unit ?? "").isEmpty ? name : nil }
    }
    public static func countedNames(_ r: SharedRecipe) -> [String] { countedNames(r.ingredients.map { ($0.name, $0.amount, $0.unit) }) }

    /// A note under an ingredient. For packs it names the size of one ("1 Dose Kokosmilch · 400 ml") and stays.
    public static func scaleNote(_ note: String, unit: String?, by factor: Double) -> String {
        if let unit, !unit.isEmpty, matches(unit, "^(?:\(packs))$") { return note }
        return scale(note, by: factor, note: true)
    }

    // MARK: - Rules

    private static func changes(before: String, after: String, measured: Bool, counted: Bool, counts: [String], note: Bool) -> Bool {
        // Per piece or per portion: "zu je etwa 2 EL", "à 200 g", "jeweils 1 EL Füllung", "2 EL pro Keks".
        if matches(before, "(?i)(?:^|[^\\p{L}])(?:zu je|à|pro|per|jeweils|jedes|each|Schritten von|steps of) ?\(about)$") { return false }
        if matches(after, #"^ [\p{L}-]+ (?:pro|per|je|each|at a time)(?!\p{L}| ?\d)"#) || matches(after, #"^ (?:pro|per|each)(?!\p{L})"#) { return false }
        // "je 1 TL Salz und Pfeffer" means each of them; "je 2 EL Teig abstechen" is per piece.
        if matches(before, "(?i)(?:^|[^\\p{L}])je ?\(about)$"), !matches(after, #"^ [\p{L}-]+(?:,| (?:und|and|sowie) )"#) { return false }
        // The size of a pack: "1 Dose (400 g)"; of a dish: "Form mit 2 l Fassungsvermögen".
        if matches(before, "(?i)(?:^|[^\\p{L}])(?:\(packs))(?: [\\p{L}-]+)? ?\\( ?(?:à )?\(about)$") { return false }
        if matches(after, #"^ (?:Fassungsvermögen|Inhalt|Volumen)"#) { return false }
        if measured { return true }
        // "in 4 Stücke schneiden" cuts, it does not count.
        let cuts = matches(before, "(?i)(?:^|[^\\p{L}])(?:in|into) ?\(about)$")
        if counted { return !cuts }
        if note {
            return !cuts && !matches(before, #"(?:Type|Typ|Tipo|Nr\.?|Ø|Stufe|Größe|No\.?|x|×) ?$"#)
                && !matches(after, #"^ ?(?:-|–|:|%|°|(?:cm|mm|m|x|×|Grad|Prozent|kcal|Std|Stunden?|Min|Minuten?|Sek|Sekunden?|Tage?n?|Wochen?|Monate?n?|Jahre?|hours?|min|minutes?|days?|weeks?)(?!\p{L}))"#)
        }
        guard !cuts, !counts.isEmpty else { return false }
        // "2 Eier", "die 2 großen Zwiebeln": the number stands right before the ingredient, or one adjective before it.
        let next = after.split(whereSeparator: { !$0.isLetter && $0 != "-" }).prefix(2).map(String.init)
        guard after.hasPrefix(" "), let first = next.first else { return false }
        let words = first.first?.isLowercase == true ? next : [first]
        return words.contains { w in
            counts.contains { name in
                guard let head = name.split(separator: " ").last else { return false }
                return RecipeStructure.stem(w.lowercased()) == RecipeStructure.stem(head.lowercased())
            }
        }
    }

    static func value(_ s: String) -> Double? {
        let fractions: [Character: Double] = ["¼": 0.25, "⅓": 1.0 / 3, "½": 0.5, "⅔": 2.0 / 3, "¾": 0.75]
        func slash(_ t: Substring) -> Double? {
            let p = t.split(separator: "/").compactMap { Double($0) }
            return p.count == 2 && p[1] > 0 ? p[0] / p[1] : nil
        }
        if let c = s.last, let f = fractions[c] {
            let whole = s.dropLast().trimmingCharacters(in: .whitespaces)
            return whole.isEmpty ? f : Double(whole).map { $0 + f }
        }
        if s.contains("/") {
            let p = s.split(separator: " ")
            guard let f = p.last.flatMap(slash) else { return nil }
            return p.count == 2 ? Double(p[0]).map { $0 + f } : f
        }
        if matches(s, #"^\d{1,3}\.\d{3}$"#) { return Double(s.replacingOccurrences(of: ".", with: "")) }
        return Double(s.replacingOccurrences(of: ",", with: "."))
    }

    /// "1 Prise" → "2 Prisen", "2 cloves" → "1 clove"; most units look the same.
    static func inflect(_ unit: String, from old: Double, to new: Double) -> String {
        let pairs = [("Prise", "Prisen"), ("Messerspitze", "Messerspitzen"), ("Zehe", "Zehen"), ("Dose", "Dosen"), ("Packung", "Packungen"),
                     ("Glas", "Gläser"), ("Tasse", "Tassen"), ("Zweig", "Zweige"), ("Blatt", "Blätter"), ("Scheibe", "Scheiben"), ("Stange", "Stangen"),
                     ("cup", "cups"), ("pinch", "pinches"), ("clove", "cloves"), ("bunch", "bunches"), ("can", "cans"), ("pack", "packs"),
                     ("jar", "jars"), ("handful", "handfuls"), ("sprig", "sprigs"), ("slice", "slices"), ("stalk", "stalks"),
                     ("tablespoon", "tablespoons"), ("teaspoon", "teaspoons")]
        if new > 1.001 { return pairs.first { $0.0 == unit }?.1 ?? unit }
        return old > 1.001 ? pairs.first { $0.1 == unit }?.0 ?? unit : unit
    }

    static func matches(_ s: String, _ pattern: String) -> Bool {
        guard let re = try? CachedRegex.get(pattern: pattern) else { return false }
        return re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
}
