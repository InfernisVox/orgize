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

    /// Translates title, ingredients and steps. Ingredients are rebuilt from their original line first, so
    /// units become metric and only the bare name is translated ("1 lb pork butt" → 450 g „Schweineschulter“).
    /// `stepsToo == false` repairs a recipe translated by an older version (its steps are German already).
    static func translate(_ r: Recipe, with session: TranslationSession, from lang: Locale.Language,
                          stepsToo: Bool = true) async throws -> Recipe {
        var t = r
        var states: [String?] = []
        for i in t.ingredients.indices {
            let ing = t.ingredients[i]
            guard ing.edited != true, !ing.text.isEmpty else { states.append(nil); continue }
            let line = RecipeMetric.ingredient(fromLine: ing.text)
            t.ingredients[i].amount = line.amount
            t.ingredients[i].unit = line.unit
            t.ingredients[i].name = line.name
            states.append(line.state)
        }
        if stepsToo { for i in t.steps.indices { t.steps[i].text = RecipeMetric.stepText(t.steps[i].text) } }

        var texts: [String] = []
        var apply: [(String) -> Void] = []
        func add(_ text: String, _ set: @escaping (String) -> Void) {
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            texts.append(text); apply.append(set)
        }
        var out = t
        if stepsToo && r.titleEdited != true { add(t.title) { out.title = $0 } }
        for i in t.ingredients.indices where t.ingredients[i].edited != true && !t.ingredients[i].text.isEmpty {
            add(t.ingredients[i].name) { out.ingredients[i].name = $0 }
            if let st = states[i] { add(st) { out.ingredients[i].note = $0 } } else { out.ingredients[i].note = nil }
        }
        if stepsToo { for i in t.steps.indices where t.steps[i].edited != true { add(t.steps[i].text) { out.steps[i].text = $0 } } }

        let requests = texts.enumerated().map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: "\($0.offset)") }
        for resp in try await session.translations(from: requests) {
            if let k = resp.clientIdentifier.flatMap(Int.init), k < apply.count { apply[k](resp.targetText) }
        }
        for i in out.ingredients.indices {
            // German capitalisation for the first letter of a noun-like name.
            if let f = out.ingredients[i].name.first, f.isLowercase { out.ingredients[i].name = f.uppercased() + out.ingredients[i].name.dropFirst() }
            if let n = out.ingredients[i].note, let f = n.first, f.isUppercase, n.count > 1 { out.ingredients[i].note = f.lowercased() + n.dropFirst() }
        }
        if !stepsToo { for i in out.steps.indices { out.steps[i].text = RecipeMetric.stepText(out.steps[i].text) } }
        out.servings = RecipeMetric.fixedServings(out.servings)
        out.translatedFrom = lang.languageCode?.identifier ?? "en"
        out.metric = RecipeMetric.version
        out.structured = nil
        if out.macros?.estimated != false { out.macros = nil }
        return RecipeStructure.apply(out)
    }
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
                let id = lang.minimalIdentifier
                for r in store.data.recipes {
                    if RecipeTranslator.foreignLanguage(r)?.minimalIdentifier == id {
                        if let t = try? await RecipeTranslator.translate(r, with: session, from: lang) { store.replaceRecipe(t) }
                    } else if r.metric == nil, let from = r.translatedFrom,
                              Locale.Language(identifier: from).minimalIdentifier == id {
                        if let t = try? await RecipeTranslator.translate(r, with: session, from: lang, stepsToo: false) { store.replaceRecipe(t) }
                    }
                }
                config = nil
                source = nil
                next()
            }
    }

    private func next() {
        guard config == nil, store.data.translateRecipes else { return }
        // New recipes in another language, or ones an older version translated with broken units.
        let lang = store.data.recipes.lazy.compactMap({ RecipeTranslator.foreignLanguage($0) }).first
            ?? store.data.recipes.lazy.filter { $0.metric == nil }.compactMap { $0.translatedFrom.map { Locale.Language(identifier: $0) } }.first
        guard let lang else { return }
        source = lang
        config = TranslationSession.Configuration(source: lang, target: Locale.Language(identifier: "de"))
    }
}

extension View {
    func autoTranslateRecipes() -> some View { modifier(AutoTranslateRecipes()) }
}
