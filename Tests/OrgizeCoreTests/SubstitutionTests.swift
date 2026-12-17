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
