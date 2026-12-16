import Foundation
import NaturalLanguage
import SwiftUI
import Translation
import OrgizeCore

/// Translates recipes that are not in German, on this Mac with Apple's Translation framework
/// (the language pack is downloaded once by macOS; the recipe text never leaves the Mac).
enum RecipeTranslator {
    /// Language of the recipe text, nil when it is German or unclear.
    static func foreignLanguage(_ r: Recipe) -> Locale.Language? {
        guard r.translatedFrom == nil else { return nil }
        let text = ([r.title] + r.ingredients.map(\.name) + r.steps.map(\.text)).joined(separator: "\n")
        let rec = NLLanguageRecognizer()
        rec.processString(text)
        guard let lang = rec.dominantLanguage, lang != .german, lang != .undetermined,
              (rec.languageHypotheses(withMaximum: 1)[lang] ?? 0) > 0.6 else { return nil }
        return Locale.Language(identifier: lang.rawValue)
    }

    /// Translates title, ingredient names and states, and steps; units in names become German ones.
    static func translate(_ r: Recipe, with session: TranslationSession, from lang: Locale.Language) async throws -> Recipe {
        var texts: [String] = [r.title]
        texts += r.ingredients.map(\.name)
        texts += r.ingredients.map { $0.note ?? "" }
        texts += r.steps.map(\.text)
        let requests = texts.enumerated().map { TranslationSession.Request(sourceText: $0.element.isEmpty ? " " : $0.element, clientIdentifier: "\($0.offset)") }
        let responses = try await session.translations(from: requests)
        var out = texts
        for resp in responses { if let i = resp.clientIdentifier.flatMap(Int.init), i < out.count, !texts[i].isEmpty { out[i] = resp.targetText } }
        var t = r
        var k = 0
        if r.titleEdited != true { t.title = out[0] }
        k = 1
        for i in t.ingredients.indices {
            t.ingredients[i].name = germanUnits(out[k + i], &t.ingredients[i])
        }
        k += t.ingredients.count
        for i in t.ingredients.indices where !(t.ingredients[i].note ?? "").isEmpty {
            t.ingredients[i].note = out[k + i]
        }
        k += t.ingredients.count
        for i in t.steps.indices { t.steps[i].text = out[k + i] }
        t.translatedFrom = lang.languageCode?.identifier ?? "en"
        t.structured = nil
        return RecipeStructure.apply(t)
    }

    /// Cups, tablespoons, pounds … → German kitchen units where it is safe; the name loses the unit word.
    private static func germanUnits(_ name: String, _ ing: inout RecipeIngredient) -> String {
        var n = name.trimmingCharacters(in: .whitespaces)
        let units: [(String, String, Double)] = [   // word in name, German unit, factor
            ("EL ", "EL", 1), ("Esslöffel ", "EL", 1), ("TL ", "TL", 1), ("Teelöffel ", "TL", 1),
            ("Tasse ", "Tasse", 1), ("Tassen ", "Tasse", 1), ("Becher ", "Tasse", 1), ("Pfund ", "g", 453.6),
            ("Unze ", "g", 28.35), ("Unzen ", "g", 28.35), ("Zehen ", "Zehe", 1), ("Zehe ", "Zehe", 1),
        ]
        if (ing.unit ?? "").isEmpty {
            for (w, u, f) in units where n.hasPrefix(w) {
                n = String(n.dropFirst(w.count))
                ing.unit = u
                if let a = ing.amount { ing.amount = (a * f).rounded(toPlaces: f == 1 ? 2 : 0) }
                break
            }
        }
        return n
    }
}

private extension Double {
    func rounded(toPlaces p: Int) -> Double { let m = pow(10, Double(p)); return (self * m).rounded() / m }
}

/// Attach to a view: translates every recipe that is not in German, one language at a time.
/// macOS asks once to download the language if it is not installed yet.
struct AutoTranslateRecipes: ViewModifier {
    @Environment(AppStore.self) private var store
    @ViewState private var config: TranslationSession.Configuration?
    @ViewState private var source: Locale.Language?

    func body(content: Content) -> some View {
        content
            .onAppear(perform: next)
            .onChange(of: store.data.recipes.count) { next() }
            .translationTask(config) { session in
                guard let lang = source else { return }
                for r in store.data.recipes where RecipeTranslator.foreignLanguage(r)?.minimalIdentifier == lang.minimalIdentifier {
                    if let t = try? await RecipeTranslator.translate(r, with: session, from: lang) {
                        store.replaceRecipe(t)
                    }
                }
                config = nil
                source = nil
                next()
            }
    }

    private func next() {
        guard config == nil, store.data.translateRecipes else { return }
        guard let lang = store.data.recipes.lazy.compactMap({ RecipeTranslator.foreignLanguage($0) }).first else { return }
        source = lang
        config = TranslationSession.Configuration(source: lang, target: Locale.Language(identifier: "de"))
    }
}

extension View {
    func autoTranslateRecipes() -> some View { modifier(AutoTranslateRecipes()) }
}
