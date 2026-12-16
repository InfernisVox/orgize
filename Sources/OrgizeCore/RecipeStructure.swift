import Foundation

/// Turns a flat recipe into the cooking layout: for every step the ingredients it needs (with the state they
/// should be in, e.g. "zimmerwarm") and a rough duration; passive steps (baking, resting) can overlap others.
/// Rule-based and offline.
public enum RecipeStructure {
    /// State words (English and German) → German wording shown under the ingredient.
    static let states: [(String, String)] = [
        ("room temperature", "zimmerwarm"), ("softened", "zimmerwarm, weich"), ("melted", "geschmolzen"),
        ("finely chopped", "fein gehackt"), ("roughly chopped", "grob gehackt"), ("chopped", "gehackt"),
        ("minced", "fein gehackt"), ("diced", "gewürfelt"), ("sliced", "in Scheiben"), ("grated", "gerieben"),
        ("shredded", "geraspelt"), ("beaten", "verquirlt"), ("whisked", "verquirlt"), ("sifted", "gesiebt"),
        ("packed", "fest gedrückt"), ("cold", "kalt"), ("chilled", "gekühlt"), ("divided", "aufgeteilt"),
        ("peeled", "geschält"), ("crushed", "zerdrückt"), ("toasted", "geröstet"), ("cooked", "gekocht"),
        ("drained", "abgetropft"), ("juiced", "gepresst"), ("zested", "abgerieben"), ("at room temp", "zimmerwarm"),
        ("ground", "gemahlen"), ("finely ground", "fein gemahlen"), ("frozen", "gefroren"), ("thawed", "aufgetaut"),
        ("zimmerwarm", "zimmerwarm"), ("weich", "weich"), ("geschmolzen", "geschmolzen"), ("fein gehackt", "fein gehackt"),
        ("gehackt", "gehackt"), ("gewürfelt", "gewürfelt"), ("gerieben", "gerieben"), ("geschält", "geschält"),
        ("in scheiben", "in Scheiben"), ("in ringe", "in Ringen"), ("in streifen", "in Streifen"), ("kalt", "kalt"),
        ("lauwarm", "lauwarm"), ("verquirlt", "verquirlt"), ("gesiebt", "gesiebt"), ("abgetropft", "abgetropft"),
    ]

    static let passiveWords = ["backen", "bake", "ruhen", "rest", "kühlen", "chill", "refrigerate", "kalt stellen",
                               "ziehen lassen", "steep", "köcheln", "simmer", "marinieren", "marinate", "gehen lassen",
                               "rise", "bissfest", "boil", "kochen lassen", "abkühlen", "cool", "einfrieren", "freeze", "im ofen", "in the oven", "garen"]

    /// Splits "salted butter, softened" / "Butter (zimmerwarm)" into name and state.
    public static func splitState(_ name: String) -> (name: String, note: String?) {
        var base = name
        var parts: [String] = []
        if let r = base.range(of: #"\(([^)]*)\)?"#, options: .regularExpression) {
            parts.append(String(base[r]).trimmingCharacters(in: CharacterSet(charactersIn: "() ")))
            base.removeSubrange(r)
        }
        if let comma = base.firstIndex(of: ",") {
            parts.append(String(base[base.index(after: comma)...]))
            base = String(base[..<comma])
        }
        var notes: [String] = []
        let lowerAll = (parts + [base]).joined(separator: " ").lowercased()
        for (word, german) in states where lowerAll.contains(word) && !notes.contains(german)
            && !notes.contains(where: { $0.contains(german) || german.contains($0) }) {
            notes.append(german)
        }
        // States written in front of the name ("softened butter") are removed from the name.
        var clean = base
        for (word, _) in states where clean.lowercased().hasPrefix(word + " ") { clean = String(clean.dropFirst(word.count + 1)) }
        clean = clean.trimmingCharacters(in: .whitespaces)
        return (clean.isEmpty ? name : clean, notes.isEmpty ? nil : notes.joined(separator: ", "))
    }

    /// Words of an ingredient name worth looking for in step texts ("brauner Zucker" → ["zucker", "brauner"]).
    static func searchWords(_ name: String) -> [String] {
        let stop: Set<String> = ["und", "oder", "with", "and", "the", "for", "fresh", "frisch", "frische", "large", "small",
                                 "groß", "klein", "große", "kleine", "plant-based", "pflanzlich", "optional", "etwas"]
        let words = name.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "-" }).map(String.init)
            .filter { $0.count >= 3 && !stop.contains($0) }
        return words.reversed()  // the noun is usually last
    }

    static func stem(_ w: String) -> String {
        var s = w
        for suffix in ["en", "es", "er", "n", "s", "e"] where s.count > 4 && s.hasSuffix(suffix) { s = String(s.dropLast(suffix.count)); break }
        return s
    }

    /// Minutes mentioned in a step ("10–12 Minuten", "1 Stunde", "for 30 minutes"); upper bound of ranges.
    public static func minutes(in text: String) -> Int? {
        let t = text.lowercased()
        let pattern = #"(\d+)(?:\s*(?:-|–|bis|to)\s*(\d+))?\s*(minuten|minute|min|minutes|stunden|stunde|std|hours|hour|hrs|hr)\b"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        var total = 0
        for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
            func g(_ i: Int) -> String? { Range(m.range(at: i), in: t).map { String(t[$0]) } }
            let n = Int(g(2) ?? g(1) ?? "0") ?? 0
            let unit = g(3) ?? ""
            total += unit.hasPrefix("st") || unit.hasPrefix("h") ? n * 60 : n
        }
        return total > 0 ? total : nil
    }

    public static func isPassive(_ text: String) -> Bool {
        let t = text.lowercased()
        return passiveWords.contains { t.contains($0) }
    }

    /// Fills states, step ingredients, durations. Keeps what the user edited.
    public static func apply(_ recipe: Recipe) -> Recipe {
        var r = recipe
        for i in r.ingredients.indices where r.ingredients[i].note == nil && r.ingredients[i].edited != true {
            let (name, note) = splitState(r.ingredients[i].name)
            r.ingredients[i].name = name
            r.ingredients[i].note = note
        }
        var used = Set<UUID>()
        for s in r.steps.indices {
            let text = r.steps[s].text.lowercased()
            let textStems = Set(text.split(whereSeparator: { !$0.isLetter }).map { stem(String($0)) })
            if r.steps[s].edited != true || r.steps[s].ingredientIDs == nil {
                r.steps[s].ingredientIDs = r.ingredients.filter { ing in
                    searchWords(ing.name).prefix(2).contains { w in text.contains(w) || textStems.contains(stem(w)) }
                }.map(\.id)
            }
            used.formUnion(r.steps[s].ingredientIDs ?? [])
            if r.steps[s].minutes == nil { r.steps[s].minutes = minutes(in: r.steps[s].text) }
            if r.steps[s].passive == nil { r.steps[s].passive = isPassive(r.steps[s].text) }
        }
        // Ingredients no step mentions go to the first step (mise en place).
        let unused = r.ingredients.map(\.id).filter { !used.contains($0) }
        if !unused.isEmpty, !r.steps.isEmpty {
            r.steps[0].ingredientIDs = unused + (r.steps[0].ingredientIDs ?? []).filter { !unused.contains($0) }
        }
        r.structured = true
        return r
    }

    // MARK: Timeline

    public struct Slot: Sendable, Hashable {
        public var step: Int
        public var start: Int
        public var minutes: Int
        public var passive: Bool
        /// Steps this one waits for.
        public var after: [Int]
    }

    /// Lays the steps out in time. Active steps follow one another; a passive step (oven, fridge) runs on
    /// while the next active steps continue, unless they need what it makes (shared ingredients or "danach").
    public static func timeline(_ r: Recipe) -> [Slot] {
        var slots: [Slot] = []
        var activeFree = 0
        for (i, s) in r.steps.enumerated() {
            let dur = max(s.minutes ?? (s.passive == true ? 15 : 5), 1)
            var after: [Int] = []
            if i > 0 { after.append(i - 1) }
            let mine = Set(s.ingredientIDs ?? [])
            let t = s.text.lowercased()
            let waitsForAll = ["danach", "then", "anschließend", "herausnehmen", "remove from", "abgekühlt", "once cool", "servieren", "serve"].contains { t.contains($0) }
            var start = activeFree
            for prev in slots where prev.passive {
                let shares = !mine.isDisjoint(with: Set(r.steps[prev.step].ingredientIDs ?? []))
                if shares || waitsForAll || s.passive == true {
                    start = max(start, prev.start + prev.minutes)
                    if !after.contains(prev.step) { after.append(prev.step) }
                }
            }
            if i > 0, let last = slots.last, !last.passive { start = max(start, last.start + last.minutes) }
            slots.append(Slot(step: i, start: start, minutes: dur, passive: s.passive == true, after: after))
            if s.passive != true { activeFree = start + dur } else { activeFree = max(activeFree, start + min(dur, 2)) }
        }
        return slots
    }
}
