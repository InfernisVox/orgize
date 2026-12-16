import Foundation
import Testing
@testable import OrgizeCore

struct MealQuizTests {
    private func recipe(_ t: String, _ min: Int, _ kcal: Double, _ cat: RecipeCategory, _ ing: [String] = []) -> Recipe {
        Recipe(title: t, totalMinutes: min, ingredients: ing.map { RecipeIngredient(text: $0, name: $0) },
               macros: Macros(kcal: kcal, protein: 10, carbs: 10, fat: 10, estimated: true)).with(category: cat)
    }
    private var all: [Recipe] { [
        recipe("Spaghetti", 25, 650, .main, ["Spaghetti", "Zucchini"]),
        recipe("Gulasch", 120, 700, .main, ["Rind"]),
        recipe("Salat", 10, 250, .starter, ["Gurke"]),
        recipe("Kuchen", 60, 400, .dessert),
    ] }

    @Test func timeAndMoodNarrowDown() {
        var q = MealQuiz(); q.time = .quick; q.mood = .main
        #expect(q.ranked(all).recipes.map(\.title) == ["Spaghetti"])
    }

    @Test func ingredientToUseUpComesFirst() {
        var q = MealQuiz(); q.ingredient = "zucchini"
        #expect(q.ranked(all).recipes.first?.title == "Spaghetti")
    }

    @Test func looseningWhenNothingFits() {
        var q = MealQuiz(); q.mood = .soup
        let r = q.ranked(all)
        #expect(r.relaxed && !r.recipes.isEmpty)
        var l = MealQuiz(); l.hunger = .light
        #expect(Set(l.ranked(all).recipes.map(\.title)) == ["Salat", "Kuchen"])
    }
}

private extension Recipe {
    func with(category: RecipeCategory) -> Recipe { var r = self; r.category = category; return r }
}
