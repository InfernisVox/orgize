import Foundation
import Testing
@testable import OrgizeCore

struct RecipeMetricTests {
    @Test func linesBecomeMetric() {
        let pork = RecipeMetric.ingredient(fromLine: "1 lb (~450 g) pork butt or pork shoulder, cut into bite-sized pieces")
        #expect(pork.amount == 450 && pork.unit == "g")
        #expect(pork.name == "pork butt or pork shoulder")
        #expect(pork.state == "cut into bite-sized pieces")
        let flour = RecipeMetric.ingredient(fromLine: "1/2 cup cornstarch")
        #expect(flour.amount == 65 && flour.unit == "g")
        let water = RecipeMetric.ingredient(fromLine: "1/3 cup water")
        #expect(water.amount == 80 && water.unit == "ml")
        let soda = RecipeMetric.ingredient(fromLine: "1/2 tsp baking soda")
        #expect(soda.amount == 0.5 && soda.unit == "TL" && soda.name == "baking soda")
        let mixed = RecipeMetric.ingredient(fromLine: "1 1/2 cups all-purpose flour")
        #expect(mixed.amount == 190 && mixed.unit == "g")
        #expect(RecipeMetric.cleanGermanName("1/2 Tasse Allzweckmehl") == "Allzweckmehl")
        #expect(RecipeMetric.cleanGermanName("Puderzucker)") == "Puderzucker")
        let garlic = RecipeMetric.ingredient(fromLine: "6 cloves garlic")
        #expect(garlic.unit == "Zehe" && garlic.name == "garlic")
        let butter = RecipeMetric.ingredient(fromLine: "1 stick salted butter, softened")
        #expect(butter.amount == 115 && butter.unit == "g")
    }

    @Test func stepsAndServings() {
        #expect(RecipeMetric.stepText("Bake at 350°F for 12 minutes") == "Bake at 175 °C for 12 minutes")
        #expect(RecipeMetric.stepText("cut into 1-inch pieces") == "cut into 2,5 cm pieces")
        #expect(RecipeMetric.fixedServings(34) == 3)
        #expect(RecipeMetric.fixedServings(24) == 24)
        #expect(RecipeParser.yield("3-4 servings") == 3)
    }

    @Test func porkProteinIsRealistic() {
        // The broken import: amount 1, name with "Pfund" inside, 34 portions.
        let ings = [RecipeIngredient(text: "1 lb (~450 g) pork butt or pork shoulder, cut into bite-sized pieces", amount: 1,
                                     name: "1 Pfund Schweinebauch oder Schweinehinterteil")]
        let m = RecipeParser.estimateMacros(ings, servings: 3)
        #expect((m?.protein ?? 0) > 20, "450 g pork for 3 people is well over 20 g protein each")
    }
}

struct RecipeRepairTests {
    @Test func olderTranslationIsRepaired() {
        func ing(_ text: String, _ name: String, _ amount: Double?, _ unit: String? = nil) -> RecipeIngredient {
            RecipeIngredient(text: text, amount: amount, unit: unit, name: name)
        }
        var r = Recipe(title: "Kekse", ingredients: [
            ing("1 stick salted plant-based butter* (1/2 cup, 8 tablespoons, or ~113g) (softened to room temperature)", "Stab gesalzene pflanzliche Butter*", 1),
            ing("1 tablespoon finely ground earl grey tea leaves ((about 3 bags of tea, or use loose-leaf))", "Eine Esslöffel fein gemahlene Earl-Grey-Teeblätter", 1),
            ing("3/4 cup packed dark brown sugar", "mit dunkelbrauner Zuckerfüllung", 0.75, "Tasse"),
            ing("1/4 cup cane sugar", "Tassenvoll Rohrzucker", 0.25),
            ing("2 tablespoons non-dairy milk", "pflanzliches Milchprodukt", 2, "EL"),
        ])
        r.translatedFrom = "en"
        r = RecipeMetric.repairTranslated(r)
        #expect(r.ingredients[0].amount == 113 && r.ingredients[0].unit == "g" && r.ingredients[0].name == "Gesalzene pflanzliche Butter")
        #expect(r.ingredients[1].amount == 1 && r.ingredients[1].unit == "EL" && r.ingredients[1].name.hasPrefix("Fein gemahlene"))
        #expect(r.ingredients[2].amount == 165 && r.ingredients[2].unit == "g")
        #expect(r.ingredients[3].amount == 50 && r.ingredients[3].unit == "g" && r.ingredients[3].name == "Rohrzucker")
        #expect(r.ingredients[4].unit == "EL")
        #expect(r.metric == RecipeMetric.version)
    }

    @Test func germanUnitInName() {
        var r = Recipe(title: "Likör", ingredients: [RecipeIngredient(text: "2 Liter Apfelsaft", amount: 2, name: "Liter Apfelsaft")])
        r = RecipeMetric.apply(r)
        #expect(r.ingredients[0].unit == "l" && r.ingredients[0].name == "Apfelsaft")
    }
}
