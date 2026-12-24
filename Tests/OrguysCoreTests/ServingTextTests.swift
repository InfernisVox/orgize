import Foundation
import Testing
@testable import OrguysCore

/// The same examples run against the web page (orgize-share/test/amounts.test.js).
@Suite struct ServingTextTests {
    @Test(arguments: [
        ("Mit 1 EL Öl und ⅓ TL Salz einreiben.", 2.0, "Mit 2 EL Öl und ⅔ TL Salz einreiben."),
        ("Mit 16g Zucker verrühren.", 2, "Mit 32g Zucker verrühren."),
        ("3–4 EL Milch, 1,5 kg Mehl und 1.000 ml Wasser", 2, "6–8 EL Milch, 3 kg Mehl und 2000 ml Wasser"),
        ("1 ½ TL Zimt und 1 1/2 Tassen Mehl", 2, "3 TL Zimt und 3 Tassen Mehl"),
        ("1 Prise Salz, 2 Zehen Knoblauch", 0.5, "½ Prise Salz, 1 Zehe Knoblauch"),
        ("1 Prise Salz", 3, "3 Prisen Salz"),
        ("Bei 200 °C 25 Minuten backen, in 2 cm große Würfel schneiden.", 2, "Bei 200 °C 25 Minuten backen, in 2 cm große Würfel schneiden."),
        ("In 1-cm-Würfel und in 4 Stücke schneiden.", 2, "In 1-cm-Würfel und in 4 Stücke schneiden."),
        ("12 Kekse zu je etwa 2 EL Teig abstechen.", 2, "12 Kekse zu je etwa 2 EL Teig abstechen."),
        ("Je 1 TL Salz und Pfeffer zugeben.", 2, "Je 2 TL Salz und Pfeffer zugeben."),
        ("Jeweils 1 EL Füllung daraufgeben, 5 g pro Stück.", 2, "Jeweils 1 EL Füllung daraufgeben, 5 g pro Stück."),
        ("Wasser in Schritten von ½ TL zugeben.", 2, "Wasser in Schritten von ½ TL zugeben."),
        ("1 Dose (400 g) Tomaten zugeben.", 2, "2 Dosen (400 g) Tomaten zugeben."),
        ("Vier Flaschen (à 700 ml Fassungsvermögen) bereitstellen.", 2, "Vier Flaschen (à 700 ml Fassungsvermögen) bereitstellen."),
        ("In 400 ml Wasser 15 Minuten kochen.", 1.5, "In 600 ml Wasser 15 Minuten kochen."),
        ("2 Eier und 3 große Zwiebeln, 4 Bleche", 2, "4 Eier und 6 große Zwiebeln, 4 Bleche"),
        ("Add 2 tbsp oil and 1 clove garlic.", 2, "Add 4 tbsp oil and 2 cloves garlic."),
    ] as [(String, Double, String)])
    func steps(text: String, factor: Double, expected: String) {
        #expect(ServingText.scale(text, by: factor, counts: ["Eier", "rote Zwiebel"]) == expected)
        #expect(ServingText.scale(text, by: 1) == text)
    }

    @Test func notes() {
        func n(_ t: String, _ u: String? = nil) -> String { ServingText.scaleNote(t, unit: u, by: 2) }
        #expect(n("Päckchen · 16 g, geschält") == "Päckchen · 32 g, geschält")
        #expect(n("Salat · 1–2 feste, entkernt") == "Salat · 2–4 feste, entkernt")
        #expect(n("fein gemahlen, etwa 3 Teebeutel") == "fein gemahlen, etwa 6 Teebeutel")
        #expect(n("Kekse · Type 405") == "Kekse · Type 405")
        #expect(n("Päckchen · Ø 22 cm") == "Päckchen · Ø 22 cm")
        #expect(n("frisch, in 2 cm Stücken") == "frisch, in 2 cm Stücken")
        #expect(n("400 ml, gern auch 2", "Dose") == "400 ml, gern auch 2")
        #expect(n("3 EL für die Sauce, 1 EL für den Tofu", "EL") == "6 EL für die Sauce, 2 EL für den Tofu")
        #expect(n("mind. 70 % Kakao") == "mind. 70 % Kakao")
        #expect(ServingText.scaleNote("1–2 feste, 80 g Kerne", unit: nil, by: 1.25) == "1–3 feste, 100 g Kerne")
    }

    @Test func wholeRecipe() {
        var r = Recipe(title: "T", servings: 2, ingredients: [RecipeIngredient(text: "", amount: 1, unit: "Stück", name: "Ingwer", note: "16 g, geschält"),
                                                              RecipeIngredient(text: "", amount: 2, name: "Eier")],
                       steps: [RecipeStep(text: "2 Eier mit 1 EL Zucker verrühren.")])
        r = ServingText.scaled(r, to: 6)
        #expect(r.servings == 6)
        #expect(r.ingredients.map(\.amount) == [3, 6])
        #expect(r.ingredients[0].note == "48 g, geschält")
        #expect(r.steps[0].text == "6 Eier mit 3 EL Zucker verrühren.")
    }
}

@Suite struct StepSectionTests {
    private func recipe(_ ings: [(String, String?)], _ steps: [String]) -> Recipe {
        RecipeStructure.apply(Recipe(title: "T", servings: 2, ingredients: ings.map { RecipeIngredient(text: $0.0, amount: 1, name: $0.0, note: $0.1) },
                                     steps: steps.map { RecipeStep(text: $0) }))
    }

    @Test func partsGetTheirHeading() {
        let r = recipe([("Pilze", "Päckchen"), ("Reispapier", "Päckchen"), ("Orangensaft", "Glasur"), ("Kartoffeln", "Kartoffeln"), ("Radicchio", "Salat")],
                       ["Päckchen: Pilze anbraten.", "Glasur: Orangensaft einkochen.", "Reispapier befeuchten und Päckchen formen.",
                        "Mit einem Teil der Glasur bepinseln.", "Kartoffeln: einschneiden.", "Kartoffeln backen.", "Salat: Radicchio schneiden."])
        #expect(RecipeStructure.sections(r) == [.init(title: "Päckchen", start: 0), .init(title: "Glasur", start: 1), .init(title: "Päckchen", start: 2),
                                                .init(title: "Kartoffeln", start: 4), .init(title: "Salat", start: 6)])
        #expect(RecipeStructure.withoutHeading("Salat: radicchio schneiden.", "Salat") == "Radicchio schneiden.")
        #expect(RecipeStructure.withoutPart("Salat · 80 g Kerne", "Salat") == "80 g Kerne")
        #expect(RecipeStructure.withoutPart("Salat", "Salat") == nil && RecipeStructure.withoutPart("zimmerwarm", "Salat") == "zimmerwarm")
        #expect(RecipeStructure.withoutHeading("Radicchio schneiden.", "Salat") == "Radicchio schneiden.")
    }

    @Test func whatBelongsToNoPartComesLast() {
        let r = recipe([("Sojasauce", "Marinade"), ("Stärke", "Marinade · fein"), ("Fond", "Sauce"), ("Essig", "Sauce"), ("Zitrone", "Saft"), ("Gurke", nil)],
                       ["Sojasauce und Stärke verrühren.", "Fond und Essig verrühren.", "Gurke schneiden, Saft zugeben.", "Alles mischen."])
        #expect(RecipeStructure.sections(r).map(\.title) == ["Marinade", "Sauce", RecipeStructure.finishTitle])
    }

    @Test func onePartNeedsNoDivider() {
        #expect(RecipeStructure.sections(recipe([("Nudeln", nil), ("Käse", nil)], ["Nudeln kochen.", "Tipp: Käse darüber."])).isEmpty)
        #expect(RecipeStructure.sections(recipe([("Kürbis", "Suppe")], ["Suppe: Kürbis kochen.", "Pürieren."])).isEmpty)
    }
}
