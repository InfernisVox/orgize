import Foundation

/// A recipe as plain text to paste anywhere: same content and order as the shared page
/// (title, ingredients, steps with the ingredients they need).
public enum RecipeText {
    public static func plain(_ r: SharedRecipe, servings: Int, kcal: Double? = nil, source: String? = nil) -> String {
        let factor = Double(servings) / Double(max(r.servings, 1))
        var out = [r.title]
        out.append(meta(r, servings: servings, kcal: kcal).joined(separator: " · "))
        out += ["", "ZUTATEN"]
        let totals = IngredientTotals.of(r)
        for (k, t) in totals.enumerated() {
            if t.condiment, k > 0, !totals[k - 1].condiment { out += ["", IngredientTotals.seasoningTitle] }
            out.append("• " + (t.amountText(factor: factor).map { "\($0) " } ?? "") + t.name + (t.note.map { " (\($0))" } ?? ""))
        }
        out += ["", "ZUBEREITUNG"]
        for (i, text) in r.steps.enumerated() {
            let d = r.stepDetails.flatMap { $0.indices.contains(i) ? $0[i] : nil }
            let lines = d?.lines ?? [text]
            out.append("\(i + 1). " + (lines.first ?? text) + suffix(d))
            out += lines.dropFirst().map { "   " + $0 }
            let ings = (d?.ings ?? []).compactMap { r.ingredients.indices.contains($0) ? r.ingredients[$0] : nil }
            if !ings.isEmpty { out.append("   → " + ings.map { line($0, factor: factor) }.joined(separator: ", ")) }
        }
        if let source, !source.isEmpty { out += ["", "Quelle: \(source)"] }
        return out.joined(separator: "\n") + "\n"
    }

    public static func meta(_ r: SharedRecipe, servings: Int, kcal: Double? = nil) -> [String] {
        [r.minutes.map(RecipeFormat.duration), "\(servings) \(servings == 1 ? "Portion" : "Portionen")",
         "\(r.steps.count) \(r.steps.count == 1 ? "Schritt" : "Schritte")",
         kcal.map { "\(Int($0)) kcal pro Portion" }].compactMap { $0 }
    }

    public static func amount(_ i: SharedIngredient, factor: Double) -> String? {
        i.amount.map { RecipeFormat.amount($0 * factor, unit: i.unit) }
    }

    static func line(_ i: SharedIngredient, factor: Double) -> String {
        let name = i.name.isEmpty ? i.text : i.name
        return amount(i, factor: factor).map { "\($0) \(name)" } ?? name
    }

    private static func suffix(_ d: SharedStep?) -> String {
        let parts = [d?.minutes.map(RecipeFormat.duration), d?.passive == true ? "läuft nebenbei" : nil].compactMap { $0 }
        return parts.isEmpty ? "" : " [\(parts.joined(separator: ", "))]"
    }
}
