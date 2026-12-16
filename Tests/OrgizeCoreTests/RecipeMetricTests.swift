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
