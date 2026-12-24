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

    @Test func stepsListOnlyWhatTheyWorkOn() {
        func ing(_ name: String, _ note: String) -> RecipeIngredient { RecipeIngredient(text: "", name: name, note: note) }
        let pilze = ing("Pilze", "Päckchen"), tofu = ing("Räuchertofu", "Päckchen · fest"), zwiebel = ing("rote Zwiebel", "Päckchen")
        let knoblauch = ing("Knoblauchzehen", "Päckchen"), thymian = ing("Thymianblätter", "Päckchen · frisch")
        let salz = ing("Salz", "Päckchen"), zimt = ing("Zimt", "Päckchen"), papier = ing("Reispapier", "Päckchen")
        let saft = ing("Orangensaft", "Glasur"), zimtGlasur = ing("Zimt", "Glasur")
        let kartoffeln = ing("kleine Kartoffeln", "Kartoffeln"), oel = ing("Olivenöl", "Kartoffeln"), salzK = ing("Salz", "Kartoffeln")
        var r = Recipe(title: "Päckchen", ingredients: [pilze, tofu, zwiebel, knoblauch, thymian, salz, zimt, papier, saft, zimtGlasur,
                                                         kartoffeln, oel, salzK], steps: [
            RecipeStep(text: "Päckchen: Pilze klein hacken und kräftig anbraten."),
            RecipeStep(text: "Räuchertofu zerbröseln, Zwiebel klein würfeln und beides zu den Pilzen geben."),
            RecipeStep(text: "Knoblauch fein würfeln, Thymian dazugeben."),
            RecipeStep(text: "Mit Salz und Zimt würzen."),
            RecipeStep(text: "Glasur: Zutaten in einem Topf köcheln lassen."),
            RecipeStep(text: "Reispapier befeuchten und Füllung darauf geben."),
            RecipeStep(text: "Kartoffeln: einschneiden, mit 1 EL Öl und Salz einreiben."),
        ])
        r = RecipeStructure.apply(r)
        #expect(r.steps[0].ingredientIDs == [pilze.id], "nothing else lands in step 1")
        #expect(r.steps[1].ingredientIDs == [tofu.id, zwiebel.id], "the mushrooms are only what the rest goes to")
        #expect(r.steps[2].ingredientIDs == [knoblauch.id, thymian.id])
        #expect(r.steps[3].ingredientIDs == [salz.id, zimt.id], "the glaze's cinnamon and the potatoes' salt stay out")
        #expect(r.steps[4].ingredientIDs == [saft.id, zimtGlasur.id])
        #expect(r.steps[5].ingredientIDs == [papier.id], "back to the parcels after the glaze step")
        #expect(r.steps[6].ingredientIDs == [kartoffeln.id, oel.id, salzK.id])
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

struct IngredientTotalTests {
    @Test func sameIngredientIsListedOnceWithWhatItIsFor() {
        func ing(_ a: Double?, _ u: String?, _ name: String, _ note: String?) -> RecipeIngredient {
            RecipeIngredient(text: "", amount: a, unit: u, name: name, note: note)
        }
        let r = Recipe(title: "P", ingredients: [
            ing(0.5, "TL", "Salz", "Päckchen"), ing(1, "TL", "Rosmarin", "Päckchen · frisch gehackt"),
            ing(1.0 / 3, "TL", "Zimt", "Päckchen"), ing(1, "Prise", "Zimt", "Glasur"), ing(1, "EL", "Ahornsirup", "Glasur"),
            ing(1.0 / 3, "TL", "Salz", "Salat"), ing(1, "TL", "Ahornsirup", "Salat"),
            ing(2.0 / 3, "TL", "Salz", "Kartoffeln"), ing(2, "TL", "Rosmarin", "Kartoffeln · frisch gehackt"),
            ing(nil, nil, "Pilze", "Päckchen"),
        ], steps: [RecipeStep(text: "Päckchen: …"), RecipeStep(text: "Glasur: …"), RecipeStep(text: "Salat: …"),
                   RecipeStep(text: "Kartoffeln: …")])
        let t = IngredientTotals.of(r)
        func line(_ name: String) -> IngredientTotal { t.first { $0.name == name }! }
        #expect(t.count == 5 && t.first?.name == "Pilze", "real ingredients before the seasoning")
        #expect(line("Salz").amountText(factor: 1) == "1 ½ TL" && line("Salz").note == "Päckchen, Salat, Kartoffeln")
        #expect(line("Salz").indices == [0, 5, 7])
        #expect(line("Rosmarin").amountText(factor: 1) == "3 TL" && line("Rosmarin").note == "Päckchen, Kartoffeln · frisch gehackt")
        #expect(line("Zimt").amountText(factor: 1) == "⅓ TL + 1 Prise" && line("Zimt").note == "Päckchen, Glasur")
        #expect(line("Ahornsirup").amountText(factor: 2) == "2 EL + 2 TL")
        #expect(line("Pilze").note == "Päckchen", "a single entry keeps its own note")
    }
}

struct IngredientOrderTests {
    @Test func ingredientsByAmountThenSeasoning() {
        func ing(_ a: Double?, _ u: String?, _ name: String) -> RecipeIngredient { RecipeIngredient(text: "", amount: a, unit: u, name: name) }
        let r = Recipe(title: "K", ingredients: [
            ing(1, "Prise", "Salz"), ing(100, "g", "Zucker"), ing(2, "EL", "Olivenöl"), ing(250, "g", "Mehl"),
            ing(2, nil, "Eier"), ing(1, "TL", "Zucker, braun"), ing(1, "Pck", "Backpulver"), ing(200, "ml", "Rotwein"),
            ing(1, "EL", "Shaoxing-Kochwein"),
        ])
        let t = IngredientTotals.of(r)
        #expect(t.filter { !$0.condiment }.map(\.name) == ["Mehl", "Rotwein", "Eier", "Zucker"],
                "200 ml wine and 100 g sugar are ingredients, by weight")
        #expect(Set(t.filter(\.condiment).map(\.name)) == ["Salz", "Olivenöl", "Zucker, braun", "Backpulver", "Shaoxing-Kochwein"])
        #expect(t.last?.name == "Salz", "a pinch is the smallest")
    }
}
