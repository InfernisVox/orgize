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

    /// Minutes for a step timer: only when the text itself names a time ("30 Minuten marinieren",
    /// "20 min backen"), never the estimate in `RecipeStep.minutes`.
    public static func timerMinutes(_ text: String) -> Int? {
        guard let m = minutes(in: text), m <= 24 * 60 else { return nil }
        return m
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

// MARK: Keywords

public extension RecipeStructure {
    /// Words that carry no instruction ("dann", "vorsichtig", articles …).
    static let fillerWords: Set<String> = [
        "dann", "nun", "jetzt", "anschließend", "danach", "zunächst", "zuerst", "zuletzt", "schließlich", "einfach",
        "etwas", "bitte", "gut", "gründlich", "vorsichtig", "langsam", "ganz", "kurz", "nochmals", "noch", "einmal", "ca", "ca.",
        "circa", "ungefähr", "etwa", "sie", "du", "man", "ihr", "wir", "es", "die", "der", "das", "den", "dem", "des", "ein",
        "eine", "einen", "einem", "einer", "eines", "alle", "allen", "alles", "beiseite", "dabei", "dazu", "hierfür", "hierzu",
        "sowie", "so", "sehr", "leicht", "sorgfältig", "jeweils", "inzwischen", "währenddessen", "mittlerweile", "zum", "zur",
    ]

    /// A step as short keyword lines: one per sentence or clause, filler and articles removed.
    /// "Die Butter mit dem Zucker in einer Schüssel cremig aufschlagen. Dann die Eier nach und nach unterrühren."
    /// → ["Butter mit Zucker in Schüssel cremig aufschlagen", "Eier nach und nach unterrühren"]
    static func keywords(_ text: String) -> [String] {
        var t = text.replacingOccurrences(of: #"\([^)]*\)"#, with: "", options: .regularExpression)
        for sep in [", dann ", ", danach ", ", anschließend ", " und dann ", ", bis ", "; "] {
            t = t.replacingOccurrences(of: sep, with: sep == ", bis " ? ". Bis " : ". ", options: .caseInsensitive)
        }
        let sentences = t.split(whereSeparator: { ".!?".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var out: [String] = []
        for s in sentences {
            // "Heizen Sie den Ofen auf 175 °C vor" → "Ofen auf 175 °C vorheizen" (recipe infinitive style).
            var parts = s.split(separator: " ").map(String.init)
            if parts.count > 2, parts[1].lowercased() == "sie" {
                let verb = parts[0].lowercased()
                parts.removeFirst(2)
                let particles: Set<String> = ["vor", "an", "auf", "ab", "aus", "ein", "zu", "mit", "unter", "um", "durch", "weg",
                                              "hinzu", "dazu", "zurück", "nach", "heraus", "hinein", "unter", "über", "bei", "fest"]
                if let last = parts.last?.trimmingCharacters(in: CharacterSet(charactersIn: ",")), particles.contains(last.lowercased()) {
                    parts.removeLast(); parts.append(last.lowercased() + verb)
                } else { parts.append(verb) }
            }
            // Keep "°C", numbers and units; drop filler words.
            var words: [String] = []
            for raw in parts {
                let w = String(raw)
                let key = w.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",:"))
                if fillerWords.contains(key) { continue }
                words.append(w)
            }
            var line = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-"))
            line = line.replacingOccurrences(of: #"\s*,\s*,"#, with: ",", options: .regularExpression)
            guard line.split(separator: " ").count >= 1, line.count > 2 else { continue }
            if let f = line.first, f.isLowercase { line = f.uppercased() + line.dropFirst() }
            out.append(line)
        }
        return out.isEmpty ? [text] : out
    }
}

// MARK: Element lanes (ingredients and equipment over time)

public extension RecipeStructure {
    struct Span: Sendable, Hashable {
        public var start: Int
        public var end: Int
        public var steps: [Int]
        public var passive: Bool
    }

    struct Lane: Sendable, Hashable, Identifiable {
        public var id: String
        public var name: String
        public var detail: String?
        public var isTool: Bool
        public var spans: [Span]
    }

    /// Equipment named in steps: (shown name, words that point to it).
    static let tools: [(String, [String])] = [
        ("Ofen", ["ofen", "backofen", "oven", "backen", "bake", "überbacken"]),
        ("Grill", ["grill"]),
        ("Pfanne", ["pfanne", "skillet", "pan ", "braten", "anbraten"]),
        ("Wok", ["wok"]),
        ("Topf", ["topf", "pot ", "kochen", "köcheln", "aufkochen", "simmer", "boil"]),
        ("Backblech", ["blech", "baking sheet", "tray"]),
        ("Schüssel", ["schüssel", "bowl"]),
        ("Mixer", ["mixer", "rührgerät", "küchenmaschine", "pürieren", "stabmixer", "blender", "mixen"]),
        ("Sieb", ["sieb", "abgießen", "abtropfen", "drain", "sieve"]),
        ("Kühlschrank", ["kühlschrank", "kühlen", "kalt stellen", "chill", "refrigerat", "fridge"]),
        ("Heißluftfritteuse", ["heißluftfritteuse", "airfryer", "air fryer"]),
        ("Mikrowelle", ["mikrowelle", "microwave"]),
    ]

    /// Lanes for the time line: equipment first, then ingredients in order of first use.
    /// Neighbouring uses of the same thing merge into one bar.
    static func lanes(_ r: Recipe) -> [Lane] {
        let slots = timeline(r)
        var out: [Lane] = []
        func add(_ id: String, _ name: String, _ detail: String?, tool: Bool, slot: Slot) {
            let span = Span(start: slot.start, end: slot.start + slot.minutes, steps: [slot.step], passive: slot.passive)
            if let i = out.firstIndex(where: { $0.id == id }) {
                if var last = out[i].spans.last, span.start <= last.end + 1 {
                    last.end = max(last.end, span.end); last.steps.append(slot.step); last.passive = last.passive && span.passive
                    out[i].spans[out[i].spans.count - 1] = last
                } else { out[i].spans.append(span) }
            } else {
                out.append(Lane(id: id, name: name, detail: detail, isTool: tool, spans: [span]))
            }
        }
        for s in slots {
            let step = r.steps[s.step]
            let text = " " + step.text.lowercased() + " "
            for (name, words) in tools where words.contains(where: { text.contains($0) }) {
                add("tool:" + name, name, nil, tool: true, slot: s)
            }
            for id in step.ingredientIDs ?? [] {
                guard let ing = r.ingredients.first(where: { $0.id == id }) else { continue }
                let amount = ing.amount.map { RecipeFormat.amount($0, unit: ing.unit) }
                let detail = [amount, ing.note].compactMap { $0 }.joined(separator: " · ")
                add(id.uuidString, ing.name, detail.isEmpty ? nil : detail, tool: false, slot: s)
            }
        }
        // Equipment on top, then ingredients by first use.
        return out.filter(\.isTool).sorted { ($0.spans.first?.start ?? 0) < ($1.spans.first?.start ?? 0) }
            + out.filter { !$0.isTool }.sorted { ($0.spans.first?.start ?? 0) < ($1.spans.first?.start ?? 0) }
    }
}
