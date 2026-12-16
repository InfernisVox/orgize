import Foundation

/// "Was koche ich heute?": four quick questions (time, hunger, mood, an ingredient that must go) narrow the
/// recipes down. Pure logic; the quiz screen only shows the questions and the picks.
public struct MealQuiz: Sendable, Equatable {
    public enum Time: String, CaseIterable, Sendable { case quick, medium, any
        public var label: String { switch self { case .quick: "Schnell, bis 30 Min."; case .medium: "Bis eine Stunde"; case .any: "Ist egal" } }
        var limit: Int? { switch self { case .quick: 30; case .medium: 60; case .any: nil } }
    }
    public enum Hunger: String, CaseIterable, Sendable { case light, normal, hearty, any
        public var label: String { switch self { case .light: "Etwas Leichtes"; case .normal: "Normal"; case .hearty: "Richtig satt"; case .any: "Ist egal" } }
        func fits(_ kcal: Double) -> Bool {
            switch self { case .light: kcal < 450; case .normal: (300...700).contains(kcal); case .hearty: kcal > 600; case .any: true }
        }
    }
    public enum Mood: String, CaseIterable, Sendable { case main, soup, salad, sweet, breakfast, snack, any
        public var label: String {
            switch self {
            case .main: "🍝 Hauptgericht"; case .soup: "🍲 Suppe"; case .salad: "🥗 Salat & Vorspeise"
            case .sweet: "🍮 Etwas Süßes"; case .breakfast: "🥣 Frühstück"; case .snack: "🥨 Snack"; case .any: "Überrasch mich"
            }
        }
        var categories: Set<RecipeCategory> {
            switch self {
            case .main: [.main, .side]; case .soup: [.soup]; case .salad: [.starter]
            case .sweet: [.dessert, .baking]; case .breakfast: [.breakfast]; case .snack: [.snack]; case .any: []
            }
        }
    }

    public var time: Time = .any
    public var hunger: Hunger = .any
    public var mood: Mood = .any
    /// Something that should be used up ("Zucchini"); several words separated by comma or space.
    public var ingredient = ""

    public init() {}

    /// Recipes ranked for the answers. If nothing fits strictly, the constraints loosen step by step
    /// (hunger, then time, then mood) and `relaxed` says so.
    public func ranked(_ recipes: [Recipe]) -> (recipes: [Recipe], relaxed: Bool) {
        let steps: [(Bool, Bool, Bool)] = [(true, true, true), (false, true, true), (false, false, true), (false, false, false)]
        for (i, s) in steps.enumerated() {
            let hits = recipes.compactMap { r -> (Recipe, Double)? in
                score(r, hunger: s.0, time: s.1, mood: s.2).map { (r, $0) }
            }
            if !hits.isEmpty { return (hits.sorted { $0.1 > $1.1 }.map(\.0), i > 0) }
        }
        return ([], true)
    }

    private var words: [String] {
        ingredient.lowercased().split { $0 == "," || $0 == " " || $0 == ";" }.map(String.init).filter { $0.count > 2 }
    }

    func score(_ r: Recipe, hunger useHunger: Bool, time useTime: Bool, mood useMood: Bool) -> Double? {
        var s = 0.0
        if useMood, mood != .any {
            if !mood.categories.contains(r.category ?? .main) { return nil }
        } else if r.category == .drink || r.category == .preserves || r.category == .sauce { s -= 2 }
        if useTime, let limit = time.limit {
            if let m = r.minutes { if m > limit { return nil } else { s += 1 } } else { s -= 0.5 }
        }
        if useHunger, hunger != .any {
            if let k = r.macros?.kcal { if hunger.fits(k) { s += 1 } else { return nil } } else { s -= 0.5 }
        }
        let names = r.ingredients.map { $0.name.lowercased() }
        let hit = words.filter { w in names.contains { $0.contains(w) } }.count
        if !words.isEmpty { if hit == 0 { return nil }; s += Double(hit) * 3 }
        if r.isFavorite { s += 1 }
        return s
    }
}
