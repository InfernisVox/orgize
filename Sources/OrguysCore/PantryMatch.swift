import Foundation

/// "Was kann ich kochen?": recipes ordered by what is in the pantry and what has to be used up.
public struct PantryMatch: Identifiable, Sendable {
    public var recipe: Recipe
    /// Main ingredients that are there, and those that are not. Spices, oil and the like do not count.
    public var have: [String]
    public var missing: [String]
    /// Pantry items it uses that expire within a week, the soonest first.
    public var expiring: [PantryItem]
    /// Seasoning that is not in the pantry list (worth a look, most people have it).
    public var seasoning: [String]
    public var id: UUID { recipe.id }
    public var isComplete: Bool { missing.isEmpty }

    static let always: Set<String> = ["wasser", "leitungswasser", "warmes wasser", "kaltes wasser", "heißes wasser", "eiswürfel", "water"]
    /// Words that only describe the product: "frische Tomaten", "rote Zwiebel" are covered by "Tomaten", "Zwiebeln".
    static let describing: Set<String> = [
        "frische", "frischer", "frisches", "frischen", "große", "großer", "großes", "großen", "kleine", "kleiner", "kleines", "kleinen", "mittelgroße",
        "reife", "reifer", "reifes", "gehackte", "gehackter", "gehacktes", "geriebener", "geriebene", "geriebenes", "gekochte", "gekochter",
        "bio", "etwas", "weiche", "weicher", "kalte", "kalter", "warme", "warmer", "rote", "roter", "gelbe", "gelber",
        "festkochende", "mehligkochende", "vorwiegend",
    ]

    static func covers(_ item: PantryItem, _ ingredient: String) -> Bool {
        if item.covers(ingredient) { return true }
        // Only the recipe's describing words may be missing in the pantry list, not the other way round:
        // "Tomaten" there cover "reife Tomaten", but "getrocknete Tomaten" there do not cover "Tomaten".
        func core(_ s: String) -> [String] { s.lowercased().split(separator: " ").map(String.init).filter { !describing.contains($0) } }
        let a = core(ingredient), b = item.name.lowercased().split(separator: " ").map(String.init)
        return !a.isEmpty && a.count == b.count && zip(a, b).allSatisfy { PantryItem.key($0) == PantryItem.key($1) }
    }

    /// Recipes with at least one ingredient in the pantry. Expired items do not count as available.
    public static func rank(_ recipes: [Recipe], pantry: [PantryItem], now: Date = Date()) -> [PantryMatch] {
        let usable = pantry.filter { ($0.daysLeft(now: now) ?? 0) >= 0 }
        guard !usable.isEmpty else { return [] }
        let scored = recipes.compactMap { r -> (PantryMatch, Double)? in
            var have: [String] = [], missing: [String] = [], seasoning: [String] = []
            var used: [UUID: PantryItem] = [:]
            for t in IngredientTotals.of(r) {
                let hits = usable.filter { covers($0, t.name) }
                for h in hits { used[h.id] = h }
                if always.contains(t.name.lowercased()) { continue }
                if t.condiment { if hits.isEmpty { seasoning.append(t.name) } }
                else if hits.isEmpty { missing.append(t.name) } else { have.append(t.name) }
            }
            guard !have.isEmpty else { return nil }
            let soon = used.values.filter { ($0.daysLeft(now: now) ?? 99) <= 7 }.sorted { ($0.expires!, $0.name) < ($1.expires!, $1.name) }
            let share = Double(have.count) / Double(have.count + missing.count)
            // Something that spoils tomorrow is worth about half a complete recipe; each further one adds less.
            var urgency = 0.0
            for (i, s) in soon.enumerated() { urgency += (0.5 - 0.05 * Double(max(s.daysLeft(now: now) ?? 7, 0))) / Double(i + 1) }
            // One missing thing of three weighs as much in the shop as one of ten.
            let score = share - 0.04 * Double(min(missing.count, 10)) + min(urgency, 0.9) + (r.isFavorite ? 0.03 : 0)
            return (PantryMatch(recipe: r, have: have, missing: missing, expiring: soon, seasoning: seasoning), score)
        }
        return scored.sorted { ($0.1, $1.0.recipe.title) > ($1.1, $0.0.recipe.title) }.map(\.0)
    }
}
