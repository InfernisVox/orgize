import Foundation
import Testing
@testable import OrguysCore

struct RecipeStructureTests {
    @Test func statesAreSplitOff() {
        #expect(RecipeStructure.splitState("salted butter, softened") == ("salted butter", "zimmerwarm, weich"))
        #expect(RecipeStructure.splitState("Butter (zimmerwarm)") == ("Butter", "zimmerwarm"))
        #expect(RecipeStructure.splitState("Zwiebeln, fein gehackt").note == "fein gehackt")
        #expect(RecipeStructure.splitState("Mehl").note == nil)
    }

    @Test func minutesAndPassive() {
        #expect(RecipeStructure.minutes(in: "10–12 Minuten backen") == 12)
        #expect(RecipeStructure.minutes(in: "1 Stunde kühlen") == 60)
        #expect(RecipeStructure.isPassive("Im Ofen 20 Minuten backen"))
        #expect(!RecipeStructure.isPassive("Zwiebeln schneiden"))
    }

    @Test func stepsGetIngredientsAndTimelineOverlaps() {
        let butter = RecipeIngredient(text: "", amount: 113, unit: "g", name: "Butter, zimmerwarm")
        let sugar = RecipeIngredient(text: "", amount: 100, unit: "g", name: "Zucker")
        let lemon = RecipeIngredient(text: "", amount: 1, name: "Zitrone")
        var r = Recipe(title: "Kekse", ingredients: [butter, sugar, lemon], steps: [
            RecipeStep(text: "Butter und Zucker in einer Schüssel cremig aufschlagen."),
            RecipeStep(text: "Im Ofen 12 Minuten backen."),
            RecipeStep(text: "Inzwischen die Zitrone auspressen."),
        ])
        r = RecipeStructure.apply(r)
        #expect(r.ingredients[0].name == "Butter" && r.ingredients[0].note == "zimmerwarm")
        #expect(Set(r.steps[0].ingredientIDs ?? []) == [butter.id, sugar.id])
        #expect(r.steps[2].ingredientIDs == [lemon.id])
        let t = RecipeStructure.timeline(r)
        #expect(t[1].passive && t[1].minutes == 12)
        #expect(t[2].start < t[1].start + t[1].minutes, "the lemon can be pressed while the oven runs")
    }
}

struct RecipeKeywordTests {
    @Test func stepsBecomeKeywords() {
        let k = RecipeStructure.keywords("Die Butter mit dem Zucker in einer Schüssel cremig aufschlagen. Dann die Eier nach und nach unterrühren.")
        #expect(k == ["Butter mit Zucker in Schüssel cremig aufschlagen", "Eier nach und nach unterrühren"])
        #expect(RecipeStructure.keywords("Heizen Sie den Ofen auf 175 °C vor.") == ["Ofen auf 175 °C vorheizen"])
        #expect(RecipeStructure.keywords("Lassen Sie den Teig 30 Minuten ruhen.") == ["Teig 30 Minuten ruhen lassen"])
    }
}

struct RecipeLaneTests {
    @Test func ingredientsAndToolsGetLanes() {
        let egg = RecipeIngredient(text: "", amount: 2, name: "Eier")
        let pork = RecipeIngredient(text: "", amount: 450, unit: "g", name: "Schweinefleisch")
        var r = Recipe(title: "T", ingredients: [egg, pork], steps: [
            RecipeStep(text: "Schweinefleisch würfeln."),
            RecipeStep(text: "Schweinefleisch in der Pfanne 10 Minuten braten."),
            RecipeStep(text: "Eier verquirlen und dazugeben."),
        ])
        r = RecipeStructure.apply(r)
        let lanes = RecipeStructure.lanes(r)
        #expect(lanes.first?.name == "Pfanne" && lanes.first?.isTool == true)
        let porkLane = lanes.first { $0.name == "Schweinefleisch" }
        #expect(porkLane?.spans.count == 1 && porkLane?.spans.first?.steps == [0, 1], "two uses in a row merge")
        #expect(lanes.contains { $0.name == "Eier" })
    }
}
