import Foundation
import FoundationModels
import OrgizeCore

/// Replacement ideas from Apple's on-device model, fitted to the dish. Runs locally, no network.
/// The hand-picked table comes first; the model only adds what fits this recipe.
enum SwapAI {
    static func suggest(missing: RecipeIngredient, in recipe: Recipe, known: [IngredientSwap]) async -> [IngredientSwap] {
        guard NoteAI.isAvailable else { return [] }
        let amount = missing.amount.map { RecipeFormat.amount($0, unit: missing.unit) + " " } ?? ""
        let others = recipe.ingredients.filter { $0.id != missing.id }.map(\.name).prefix(25).joined(separator: ", ")
        let steps = recipe.steps.prefix(6).map { String($0.text.prefix(140)) }.joined(separator: " / ")
        let session = LanguageModelSession(instructions: """
        Du bist ein erfahrener Koch. Jemandem fehlt eine Zutat. Schlage Ersatz vor, der den Geschmack \
        nachbaut (Säure, Süße, Salz, Umami, Aroma) und zum Gericht passt. Nur Zutaten, die man in einer \
        deutschen Küche meist hat. Mengen für genau die fehlende Menge. Auf Deutsch, knapp.
        """)
        let prompt = """
        Gericht: \(recipe.title)
        Andere Zutaten: \(others)
        Schritte: \(steps)
        Es fehlt: \(amount)\(missing.name)
        Schon bekannt (nicht wiederholen): \(known.map(\.title).joined(separator: "; "))
        """
        guard let r = try? await session.respond(to: prompt) else { return [] }
        return parse(r.content, missing: missing, known: known)
    }

    /// "Name | 2 EL Sherry; 1 Prise Zucker | warum" per line; anything else is ignored.
    static func parse(_ text: String, missing: RecipeIngredient, known: [IngredientSwap]) -> [IngredientSwap] {
        let knownTitles = Set(known.map { $0.title.lowercased() })
        var out: [IngredientSwap] = []
        for line in text.components(separatedBy: .newlines) {
            let cols = line.trimmingCharacters(in: CharacterSet(charactersIn: " -*•0123456789.")).components(separatedBy: "|")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard cols.count >= 3, !cols[0].isEmpty, !knownTitles.contains(cols[0].lowercased()) else { continue }
            let parts = cols[1].components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.prefix(4).map { part(String($0.prefix(80)), missing: missing) }
            // The small model sometimes "replaces" an ingredient with itself: drop those.
            let missingKey = Substitutions.normalize(missing.name).split(separator: " ").last.map(String.init) ?? ""
            guard !parts.isEmpty, missingKey.count < 3 || !parts.contains(where: {
                Substitutions.normalize($0.name).contains(missingKey)
            }) else { continue }
            out.append(IngredientSwap(title: String(cols[0].prefix(60)), parts: Array(parts),
                                      why: String(cols[2].prefix(160)), generated: true))
            if out.count == 3 { break }
        }
        return out
    }

    /// "2 EL trockener Sherry" → scales with servings when the unit matches the missing ingredient.
    static func part(_ line: String, missing: RecipeIngredient) -> IngredientSwap.Part {
        let p = RecipeParser.parseIngredient(line)
        let name = p.name.isEmpty ? line : p.name
        guard let a = p.amount else { return .init(name: name) }
        if let m = missing.amount, m > 0, (p.unit ?? "").lowercased() == (missing.unit ?? "").lowercased() {
            return .init(ratio: a / m, name: name)
        }
        return .init(fixed: RecipeFormat.amount(a, unit: p.unit), name: name)
    }
}
