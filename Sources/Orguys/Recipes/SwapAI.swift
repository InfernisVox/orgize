import Foundation
import FoundationModels
import OrguysCore

/// Replacement ideas from Apple's on-device model, fitted to the dish. Runs locally, no network.
/// The hand-picked table comes first; the model only adds what fits this recipe.
enum SwapAI {
    /// Which model answers: the local Qwen when its file is installed, else Apple Intelligence, else none.
    static var engine: String? {
        if LocalLLM.isInstalled { return "Qwen3.5 4B (lokal)" }
        return NoteAI.isAvailable ? "Apple Intelligence" : nil
    }

    static let instructions = """
    You are an experienced chef. Someone is cooking a dish and lacks one ingredient.
    Decide what the missing ingredient contributes to THIS dish. Pick 1 to 3 roles, most important first, ONLY from this list:
    säure, süße, salz, umami, fett, bindung, gelieren, lockern, wein, schärfe, kräuterfrische, zitrusaroma, rauch, cremig, knusprig, würze
    Meaning: bindung = holds dough or sauce together (eggs, starch); gelieren = sets a cream or jelly; lockern = leavening; \
    wein = alcohol/wine depth; würze = warm spices; cremig = creamy dairy body.
    Answer with exactly one line and nothing else:
    ROLLEN: <role>, <role>

    Examples:
    Missing: 2 EL Shaoxing-Wein (Kung Pao) → ROLLEN: wein, säure, süße
    Missing: 3 EL Fischsauce (Pad Thai) → ROLLEN: umami, salz
    Missing: 2 Eier (Rührkuchen) → ROLLEN: bindung, lockern
    Missing: 2 TL Agar Agar (Creme) → ROLLEN: gelieren
    Missing: 100 g Feta (Salat) → ROLLEN: salz, cremig, säure
    """

    static func prompt(missing: RecipeIngredient, in recipe: Recipe, known: [IngredientSwap]) -> String {
        let amount = missing.amount.map { RecipeFormat.amount($0, unit: missing.unit) + " " } ?? ""
        let others = recipe.ingredients.filter { $0.id != missing.id }.map(\.name).prefix(25).joined(separator: ", ")
        let steps = recipe.steps.prefix(6).map { String($0.text.prefix(140)) }.joined(separator: " / ")
        return """
        Gericht: \(recipe.title)
        Andere Zutaten: \(others)
        Schritte: \(steps)
        Es fehlt: \(amount)\(missing.name)
        """
    }

    /// What the missing ingredient does in this dish, from the local model (1–2 s). Empty without a model.
    static func roles(missing: RecipeIngredient, in recipe: Recipe) async -> [FlavorRole] {
        let user = prompt(missing: missing, in: recipe, known: [])
        let text: String?
        if LocalLLM.isInstalled {
            text = await LocalLLM.shared.generate(system: instructions, user: user, maxTokens: 30, temperature: 0.1)
        } else if NoteAI.isAvailable {
            text = try? await LanguageModelSession(instructions: instructions).respond(to: user).content
        } else {
            text = nil
        }
        return text.map(FlavorRole.parse) ?? []
    }

    /// Replacements that do the same job in this dish: the model names the roles, the role table supplies
    /// tried substitutes (preferring what the recipe already uses).
    static func suggest(missing: RecipeIngredient, in recipe: Recipe, known: [IngredientSwap]) async -> ([FlavorRole], [IngredientSwap]) {
        let roles = await roles(missing: missing, in: recipe)
        let swaps = Substitutions.forRoles(roles, missing: missing,
                                           recipeIngredients: recipe.ingredients.filter { $0.id != missing.id }.map(\.name),
                                           exclude: known.map(\.title))
            .map { var s = $0; s.generated = true; return s }
        return (roles, swaps)
    }
}
