import Foundation

/// The ingredient list of a recipe with each ingredient once: "Salz" from the filling, the salad and the
/// potatoes becomes one line with the whole amount to buy and, below it, what it is for ("Päckchen, Salat,
/// Kartoffeln"). The steps keep their own lines with the amount each one needs.
public struct IngredientTotal: Hashable, Sendable {
    public struct Amount: Hashable, Sendable {
        public var value: Double
        public var unit: String
    }
    public var name: String
    /// Summed per unit, in the order the units first appear ("1 EL + 1 TL" stays two).
    public var amounts: [Amount]
    /// What it is for when it was listed more than once, else the ingredient's own note.
    public var note: String?
    /// Positions of the merged ingredients in the recipe's list.
    public var indices: [Int]
    /// Seasoning rather than a real ingredient: salt, spices, herbs, oil, vinegar, sauces, a spoon of sugar …
    public var condiment: Bool = false
    /// Rough weight of all of it (grams), for the order; nil when it cannot be told.
    public var grams: Double? = nil

    /// The note for `factor` times the servings ("16 g, geschält" → "32 g, geschält").
    public func scaledNote(factor: Double) -> String? { note.map { ServingText.scaleNote($0, unit: amounts.first?.unit, by: factor) } }

    public func amountText(factor: Double) -> String? {
        amounts.isEmpty ? nil : amounts.map { RecipeFormat.amount($0.value * factor, unit: $0.unit) }.joined(separator: " + ")
    }
}

public enum IngredientTotals {
    public struct Item: Sendable {
        public var name: String
        public var amount: Double?
        public var unit: String?
        public var note: String?
        public init(name: String, amount: Double?, unit: String?, note: String?) {
            self.name = name; self.amount = amount; self.unit = unit; self.note = note
        }
    }

    public static func of(_ r: Recipe) -> [IngredientTotal] {
        merge(r.ingredients.map { Item(name: $0.name, amount: $0.amount, unit: $0.unit, note: $0.note) },
              parts: RecipeStructure.parts(notes: r.ingredients.map(\.note), steps: r.steps.map(\.text)))
    }

    public static func of(_ r: SharedRecipe) -> [IngredientTotal] {
        merge(r.ingredients.map { Item(name: $0.name.isEmpty ? $0.text : $0.name, amount: $0.amount, unit: $0.unit, note: $0.note) },
              parts: RecipeStructure.parts(notes: r.ingredients.map(\.note), steps: r.steps))
    }

    /// `parts`: lowercased names of the recipe's parts (see `RecipeStructure.parts`).
    public static func merge(_ items: [Item], parts: Set<String>) -> [IngredientTotal] {
        var order: [String] = []
        var members: [String: [Int]] = [:]
        for (i, it) in items.enumerated() {
            let key = it.name.trimmingCharacters(in: .whitespaces).lowercased()
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(i)
        }
        return order.map { key in
            let idx = members[key]!
            var amounts: [IngredientTotal.Amount] = []
            for i in idx {
                guard let a = items[i].amount else { continue }
                let unit = items[i].unit ?? ""
                if let k = amounts.firstIndex(where: { $0.unit.lowercased() == unit.lowercased() }) { amounts[k].value += a }
                else { amounts.append(.init(value: a, unit: unit)) }
            }
            let note = idx.count == 1 ? items[idx[0]].note : purpose(idx.map { items[$0].note }, parts: parts)
            let weights = idx.map { i in
                RecipeParser.estimatedGrams(RecipeIngredient(text: "", amount: items[i].amount, unit: items[i].unit,
                                                             name: items[i].name, note: items[i].note))
            }
            let grams = weights.contains(where: { $0 == nil }) && weights.allSatisfy({ $0 == nil }) ? nil : weights.compactMap { $0 }.reduce(0, +)
            var t = IngredientTotal(name: items[idx[0]].name, amounts: amounts, note: note, indices: idx)
            t.grams = grams
            t.condiment = isCondiment(items[idx[0]].name, grams: grams)
            return t
        }
        .enumerated()
        // Real ingredients first, then seasoning; each by amount, the largest first; unknown amounts last.
        .sorted { a, b in
            if a.element.condiment != b.element.condiment { return !a.element.condiment }
            switch (a.element.grams, b.element.grams) {
            case let (x?, y?) where x != y: return x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.offset < b.offset
            }
        }
        .map(\.element)
    }

    /// Heading above the seasoning part of the list.
    public static let seasoningTitle = "Gewürze & Würzmittel"

    /// Always seasoning, whatever the amount. Matched as a word or the start or end of one
    /// ("Meersalz", "Pfefferkörner", "Kreuzkümmel"), so "gesalzene Butter" is not salt.
    static let seasonings = ["salz", "pfeffer", "zimt", "muskat", "paprikapulver", "rosenpaprika", "kurkuma", "kümmel",
                             "koriander", "garam masala", "curry", "chiliflocken", "chilipulver", "cayenne", "oregano",
                             "thymian", "rosmarin", "basilikum", "petersilie", "schnittlauch", "dill", "minze", "majoran",
                             "salbei", "estragon", "liebstöckel", "lorbeer", "nelke", "kardamom", "anis", "piment",
                             "fenchelsaat", "vanille", "backpulver", "natron", "sahnesteif", "agar", "gelatine", "abrieb",
                             "gewürz", "senf", "sojasauce", "sojasoße", "fischsauce", "fischsoße", "austern", "worcester",
                             "sriracha", "tabasco", "kala namak", "msg", "glutamat", "hühnerpulver", "brühpulver",
                             "salt", "pepper", "cinnamon", "spice", "soy sauce"]
    /// Seasoning only up to this many grams: a spoon of sugar or oil, not 200 g sugar in a jam,
    /// 150 ml oil in a cake or a glass of wine in a sauce.
    static let smallSeasonings: [(String, Double)] = [
        ("öl", 100), ("oil", 100), ("essig", 100), ("sauce", 60), ("soße", 60), ("sosse", 60), ("ketchup", 60),
        ("sirup", 30), ("honig", 30), ("dicksaft", 30), ("zucker", 30), ("tomatenmark", 40), ("saft", 30), ("stärke", 40),
        ("wein", 30), ("paste", 40), ("brühe", 30), ("fond", 30), ("chili", 40), ("ingwer", 40), ("sesam", 30),
        ("mayonnaise", 40),
    ]
    /// Main ingredients that only sound like seasoning ("Vanille-Proteinpulver").
    static let notSeasoning = ["proteinpulver", "erdnussbutter", "nussbutter"]

    public static func isCondiment(_ name: String, grams: Double?) -> Bool {
        let n = name.lowercased()
        if notSeasoning.contains(where: { n.contains($0) }) { return false }
        let words = n.split(whereSeparator: { !$0.isLetter }).map(String.init)
        func named(_ k: String) -> Bool {
            k.contains(" ") ? n.contains(k) : words.contains { $0 == k || $0.hasSuffix(k) || (k.count >= 4 && $0.hasPrefix(k)) }
        }
        if seasonings.contains(where: named) { return true }
        guard let limit = smallSeasonings.first(where: { named($0.0) })?.1 else { return false }
        return (grams ?? 0) <= limit
    }

    /// "Päckchen, Kartoffeln · frisch gehackt"; "Päckchen (fest), Salat"; without parts the distinct notes.
    static func purpose(_ notes: [String?], parts: Set<String>) -> String? {
        var labels: [String] = [], rests: [String?] = []
        var plain: [String] = []
        for n in notes {
            let pieces = (n ?? "").components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespaces) }
            if let head = pieces.first, parts.contains(head.lowercased()) {
                labels.append(head)
                let rest = pieces.dropFirst().joined(separator: " · ")
                rests.append(rest.isEmpty ? nil : rest)
            } else if let n, !n.isEmpty {
                plain.append(n)
                labels.append(""); rests.append(n)
            } else {
                labels.append(""); rests.append(nil)
            }
        }
        guard labels.contains(where: { !$0.isEmpty }) else {
            var seen = Set<String>()
            let distinct = plain.filter { seen.insert($0.lowercased()).inserted }
            return distinct.isEmpty ? nil : distinct.joined(separator: ", ")
        }
        var out: [String] = []
        if Set(rests.map { $0 ?? "" }).count == 1 {
            var seen = Set<String>()
            out = labels.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            let text = out.joined(separator: ", ")
            return rests[0].map { text + " · " + $0 } ?? text
        }
        for (l, r) in zip(labels, rests) {
            let entry = l.isEmpty ? (r ?? "") : r.map { "\(l) (\($0))" } ?? l
            if !entry.isEmpty, !out.contains(entry) { out.append(entry) }
        }
        return out.joined(separator: ", ")
    }
}
