import Testing
@testable import OrguysCore

struct QuickMarkdownTests {
    func type(_ text: String, then add: String) -> String { QuickMarkdown.apply(old: text, new: text + add) }

    @Test func shortcutsAtLineStart() {
        #expect(type("-", then: " ") == "• ")
        #expect(type("Einkauf\n[]", then: " ") == "Einkauf\n☐ ")
        #expect(type("[x]", then: " ") == "☑ ")
        #expect(type("A ->", then: " ") == "A → ")
        #expect(type("Mitte - x", then: " ") == "Mitte - x ", "only at line start")
    }

    @Test func listsContinueAndEnd() {
        #expect(type("• Milch", then: "\n") == "• Milch\n• ")
        #expect(type("☑ fertig", then: "\n") == "☑ fertig\n☐ ")
        #expect(type("1. eins", then: "\n") == "1. eins\n2. ")
        #expect(type("• Milch\n• ", then: "\n") == "• Milch\n")
    }

    @Test func deletingIsLeftAlone() {
        #expect(QuickMarkdown.apply(old: "• a", new: "• ") == "• ")
    }
}

struct NutritionEstimateTests {
    @Test func unitsInNamesAndEnglish() throws {
        let liqueur = [RecipeIngredient(text: "", amount: 2, unit: nil, name: "Liter Apfelsaft"),
                       RecipeIngredient(text: "", amount: 180, unit: "g", name: "brauner Zucker"),
                       RecipeIngredient(text: "", amount: 750, unit: "ml", name: "brauner Rum"),
                       RecipeIngredient(text: "", amount: 3, unit: nil, name: "Stange Zimt")]
        let m = try #require(RecipeParser.estimateMacros(liqueur, servings: 4))
        #expect(m.kcal > 500 && m.kcal < 900)
        let thai = [RecipeIngredient(text: "", amount: 2, unit: nil, name: "tbsp oil"),
                    RecipeIngredient(text: "", amount: 365, unit: "g", name: "ground pork"),
                    RecipeIngredient(text: "", amount: 2, unit: nil, name: "eggs")]
        let t = try #require(RecipeParser.estimateMacros(thai, servings: 2))
        #expect(t.kcal > 500 && t.protein > 30)
    }

    @Test func compoundNamesAreNotMixedUp() throws {
        func one(_ amount: Double, _ unit: String?, _ name: String, note: String? = nil) throws -> Macros {
            try #require(RecipeParser.estimateMacros([RecipeIngredient(text: "", amount: amount, unit: unit, name: name, note: note)], servings: 1))
        }
        #expect(try one(100, "g", "Nussbutter").protein == 22, "nut butter is not butter")
        #expect(try one(100, "g", "Vanille-Proteinpulver").protein == 75, "protein powder is not vanilla")
        #expect(try one(100, "g", "Hühnerbrust").protein == 23)
        #expect(try one(100, "g", "Sesamöl").fat == 100)
        #expect(try one(1, "Packung", "Champignons", note: "ca. 250 g").kcal == 55)
        #expect(try one(1, "Packung", "Backpulver").kcal < 10)
        #expect(try one(8, nil, "Reispapier").kcal < 300, "eight sheets are not 800 g of rice")
        #expect(try one(250, "g", "Maronen").carbs == 90)
        #expect(try one(40, "g", "Walnusskerne").fat == 26)
    }

    @Test func brokenSourceValuesAreReplaced() {
        var r = Recipe(title: "Kekse", servings: 10, ingredients: [RecipeIngredient(text: "", amount: 100, unit: "g", name: "Butter")])
        r.macros = Macros(kcal: 525, protein: 0, carbs: 0, fat: 0, estimated: false)
        #expect(r.displayMacros?.estimated == true)
        r.macros = Macros(kcal: 80, protein: 0, carbs: 1, fat: 8, estimated: false)
        #expect(r.displayMacros?.estimated == false)
    }
}
