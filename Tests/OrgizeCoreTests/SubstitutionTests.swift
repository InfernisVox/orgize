import Foundation
import Testing
@testable import OrgizeCore

struct SubstitutionTests {
    @Test func findsTheRightEntry() {
        #expect(Substitutions.lookup("Shaoxing-Wein").first?.title == "Trockener Sherry")
        #expect(Substitutions.lookup("helle Sojasauce").first?.title == "Tamari")
        #expect(Substitutions.lookup("Gemüsebrühe").isEmpty == false)
        #expect(Substitutions.lookup("Eier").first?.title == "Leinsamen-Ei")
        #expect(Substitutions.lookup("Weißwein").first?.title == "Brühe + Essig") // not the egg
        #expect(Substitutions.lookup("Erdnussbutter").first?.title == "Mandelmus") // not butter
        #expect(Substitutions.lookup("Blaubeeren").isEmpty)
    }

    @Test func appliesAmountsAndKeepsTheID() {
        let ing = RecipeIngredient(text: "2 EL Shaoxing-Wein", amount: 2, unit: "EL", name: "Shaoxing-Wein")
        let swaps = Substitutions.lookup(ing.name)
        let wine = swaps[1].applied(to: ing)
        #expect(wine.id == ing.id && wine.amount == 2 && wine.unit == "EL")
        #expect(wine.name == "trockener Weißwein + 1 Prise Zucker" && wine.note == "statt Shaoxing-Wein")
        let broth = swaps[3].applied(to: ing)
        #expect(broth.name == "Hühnerbrühe + 0,5 EL Reisessig")
    }
}

struct FlavorRoleTests {
    let fish = RecipeIngredient(text: "3 EL Fischsauce", amount: 3, unit: "EL", name: "Fischsauce")

    @Test func parsesModelAnswers() {
        #expect(FlavorRole.parse("ROLLEN: umami, salz") == [.umami, .salz])
        #expect(FlavorRole.parse("Rollen: Gelieren, bindung, quatsch, säure, salz") == [.gelieren, .bindung, .säure])
        #expect(FlavorRole.parse("keine Ahnung").isEmpty)
    }

    @Test func picksWhatDoesTheMainJob() {
        let s = Substitutions.forRoles([.umami, .salz], missing: fish, recipeIngredients: ["Reisnudeln", "Sojasauce"])
        #expect(s.first?.title == "Sojasauce" && s.first?.applied(to: fish).amount == 3)
        // Every suggestion covers the main role; none is the missing ingredient.
        let wine = RecipeIngredient(text: "200 ml Rotwein", amount: 200, unit: "ml", name: "Rotwein")
        let w = Substitutions.forRoles([.wein, .säure], missing: wine, recipeIngredients: [])
        #expect(!w.isEmpty && w.allSatisfy { !$0.title.lowercased().contains("rotwein") })
        #expect(w.contains { $0.title == "Brühe + Essig" && $0.applied(to: wine).amount == 200 })
    }

    @Test func strongCondimentsDoNotScaleWithBigAmounts() {
        let speck = RecipeIngredient(text: "150 g Guanciale", amount: 150, unit: "g", name: "Guanciale")
        let s = Substitutions.forRoles([.salz, .umami], missing: speck, recipeIngredients: [])
        #expect(s.allSatisfy { ($0.applied(to: speck).amount ?? 0) < 100 })
    }
}
