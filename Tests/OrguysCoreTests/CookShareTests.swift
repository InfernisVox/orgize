import Foundation
import Testing
@testable import OrguysCore

struct CookShareTests {
    // Produced by orgize-share/public/crypto.js (the web page) with this key.
    let jsKey = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
    let jsStep = "8JcURrZai_3zWbuvw8vXs76QhUZdhvsPpx_TMigySLLpQ0y3hxn78S8eIHLiUUWYVNHpA5xFfycEDlxVQPx6gHS0vowJ5A"
    let jsServings = "K2KWmnrQUprPqPGNOlpFwOCsGklSxN6Rc1pL2c6FyAMGX_GLcR0AGCs1XTdd0RyeewG9U9OcDkRcLg"

    @Test func testOpensBlobsFromTheWebPage() throws {
        let key = try CookShareCrypto.key(jsKey)
        #expect(try CookShareCrypto.open(jsStep, key: key) == .step(index: 3, done: true, by: "Lena"))
        #expect(try CookShareCrypto.open(jsServings, key: key) == .servings(6, by: ""))
        let other = try CookShareCrypto.key(CookShareCrypto.newKey())
        #expect(throws: (any Error).self) { try CookShareCrypto.open(jsStep, key: other) }
        var tampered = Array(jsStep); tampered[30] = tampered[30] == "A" ? "B" : "A"
        #expect(throws: (any Error).self) { try CookShareCrypto.open(String(tampered), key: key) }
    }

    @Test func testRoundTripAndWireFormat() throws {
        var r = Recipe(title: "Carbonara", servings: 2, prepMinutes: 10, cookMinutes: 15,
                       ingredients: [RecipeIngredient(text: "200 g Spaghetti", amount: 200, unit: "g", name: "Spaghetti"),
                                     RecipeIngredient(text: "Pfeffer", name: "Pfeffer")],
                       steps: [RecipeStep(text: "Kochen"), RecipeStep(text: "Mischen")])
        r.steps[0].done = true
        r.sourceURL = "https://example.com/carbonara"
        r.remark = "geheime Notiz"; r.imageFile = "bild.jpg"
        let shared = SharedRecipe(r)
        #expect(shared.minutes == 25)
        #expect(shared.steps == ["Kochen", "Mischen"])
        let event = CookEvent.recipe(shared, done: r.steps.map(\.done), by: "")

        let json = String(decoding: try JSONEncoder().encode(event), as: UTF8.self)
        #expect(json.contains(#""t":"recipe""#))
        #expect(shared.source == "https://example.com/carbonara")
        #expect(!(json.contains("geheime Notiz")))
        r.sourceURL = "file:///etc/passwd"
        #expect(SharedRecipe(r).source == nil)
        r.sourceURL = nil
        #expect(SharedRecipe(r).source == nil)
        #expect(!(json.contains("imageFile")))

        let keyText = CookShareCrypto.newKey()
        let key = try CookShareCrypto.key(keyText)
        let blob = try CookShareCrypto.seal(event, key: key)
        #expect(blob.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil)
        #expect(try CookShareCrypto.open(blob, key: key) == event)
        #expect(try CookShareCrypto.seal(event, key: key) != blob)
    }

    @Test func testIDsKeysAndLinks() throws {
        let id = CookShareCrypto.newSessionID()
        #expect(CookShareCrypto.isSessionID(id))
        #expect(!(CookShareCrypto.isSessionID("../../etc/passwd.....")))
        #expect(CookShareCrypto.newKey().count == 43)
        #expect(throws: (any Error).self) { try CookShareCrypto.key("kurz") }
        let server = try #require(ShareSettings.normalizedServer("orgize-share.vercel.app"))
        let link = try #require(CookShareCrypto.link(server: server, id: id, key: jsKey))
        #expect(link.absoluteString == "https://orgize-share.vercel.app/k/\(id)#\(jsKey)")
        #expect(link.fragment == jsKey)
    }

    @Test func testPasswords() {
        let pins = (0..<200).map { _ in CookShareCrypto.newPIN() }
        #expect(pins.allSatisfy { $0.count == 6 && $0.allSatisfy(\.isNumber) })
        #expect(Set(pins).count > 190)
        #expect(CookShareCrypto.formatPIN("482913") == "482 913")
        #expect(CookShareCrypto.formatPIN("007") == "007")
    }

    @Test func testServerAddressRules() {
        let n = ShareSettings.normalizedServer
        #expect(n("https://orgize-share.vercel.app/")?.absoluteString == "https://orgize-share.vercel.app")
        #expect(n("  Kochen.Example.de ")?.absoluteString == "https://kochen.example.de")
        #expect(n("http://orgize-share.vercel.app") == nil)
        #expect(n("https://user:pw@orgize-share.vercel.app") == nil)
        #expect(n("https://orgize-share.vercel.app:8443") == nil)
        #expect(n("https://orgize-share.vercel.app/api") == nil)
        #expect(n("https://orgize-share.vercel.app?x=1") == nil)
        #expect(n("ftp://orgize-share.vercel.app") == nil)
        #expect(n("") == nil)
        #expect(n("https://localhost") == nil)

        let server = n("orgize-share.vercel.app")!
        #expect(ShareSettings.allows(URL(string: "https://orgize-share.vercel.app/api/session?id=x"), server: server))
        #expect(!(ShareSettings.allows(URL(string: "https://evil.example/api/session"), server: server)))
        #expect(!(ShareSettings.allows(URL(string: "http://orgize-share.vercel.app/api/session"), server: server)))
        #expect(!(ShareSettings.allows(URL(string: "https://orgize-share.vercel.app:444/api"), server: server)))
    }

    @Test func testUnknownEventsAndOldDataFiles() throws {
        let e = try JSONDecoder().decode(CookEvent.self, from: Data(#"{"t":"dance","by":"x"}"#.utf8))
        #expect(e == .unknown)
        let old = try JSONDecoder().decode(AppData.self, from: Data(#"{"version":1}"#.utf8))
        #expect(old.share == ShareSettings())
    }

    @Test func englishVersionTravelsAlongsideGerman() throws {
        let r = Recipe(title: "Pasta", servings: 2,
                       ingredients: [RecipeIngredient(text: "2 EL Öl", amount: 2, unit: "EL", name: "Öl"),
                                     RecipeIngredient(text: "1 Zehe Knoblauch", amount: 1, unit: "Zehe", name: "Knoblauch"),
                                     RecipeIngredient(text: "Salz", name: "Salz")],
                       steps: [RecipeStep(text: "Wasser 10 Minuten kochen. Nudeln darin garen.")])
        let shared = SharedRecipe(r)
        #expect(shared.en == nil)
        let texts = shared.translatableTexts
        #expect(texts.first == "Pasta")
        #expect(Set(texts).count == texts.count)
        #expect(texts.contains("Knoblauch") && texts.contains("Wasser 10 Minuten kochen. Nudeln darin garen."))

        let both = shared.withEnglish(["Pasta": "Pasta", "Öl": "Oil", "Knoblauch": "Garlic", "Salz": "Salt"])
        let en = try #require(both.en)
        #expect(both.ingredients == shared.ingredients) // German stays as it is
        #expect(both.steps == shared.steps)
        #expect(en.ingredients.map(\.name) == ["Oil", "Garlic", "Salt"])
        #expect(en.ingredients.map(\.unit) == ["tbsp", "clove", ""])
        #expect(en.steps == shared.steps) // missing in the table: unchanged
        #expect(en.lines?.count == shared.stepDetails?.count)
        #expect(SharedRecipe.englishUnit("Zehe", amount: 3) == "cloves")
        #expect(SharedRecipe.englishUnit("g", amount: 200) == "g")

        let json = String(decoding: try JSONEncoder().encode(both), as: UTF8.self)
        #expect(json.contains(#""en":{"#))
        #expect(!String(decoding: try JSONEncoder().encode(shared), as: UTF8.self).contains(#""en""#))
        let event = CookEvent.recipe(both, done: [false], by: "")
        let key = try CookShareCrypto.key(CookShareCrypto.newKey())
        #expect(try CookShareCrypto.open(CookShareCrypto.seal(event, key: key), key: key) == event)
    }

    @Test func testStepLayoutAndRename() throws {
        var r = Recipe(title: "Pasta", servings: 2,
                       ingredients: [RecipeIngredient(text: "200 g Nudeln", amount: 200, unit: "g", name: "Nudeln"),
                                     RecipeIngredient(text: "Salz", name: "Salz")],
                       steps: [RecipeStep(text: "Wasser kochen. Nudeln darin garen."), RecipeStep(text: "Abgießen")])
        r.ingredients[0].note = "kurz"
        r.steps[0].ingredientIDs = [r.ingredients[1].id, r.ingredients[0].id, UUID()]
        r.steps[0].minutes = 10
        let shared = SharedRecipe(r)
        #expect(shared.stepDetails?[0].ings == [1, 0])
        #expect(shared.stepDetails?[0].minutes == 10)
        #expect((shared.stepDetails?[0].lines.count ?? 0) == 2)
        #expect(shared.ingredients[0].note == "kurz")
        #expect(SharedRecipe(r, bullets: false).stepDetails?[0].lines == ["Wasser kochen. Nudeln darin garen."])

        let rename = try JSONDecoder().decode(CookEvent.self, from: Data(#"{"t":"hello","by":"Neu","was":"Alt"}"#.utf8))
        #expect(rename == .hello(by: "Neu", was: "Alt"))
        let plain = try JSONDecoder().decode(CookEvent.self, from: Data(#"{"t":"hello","by":"Neu"}"#.utf8))
        #expect(plain == .hello(by: "Neu"))
        #expect(!String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("was"))
    }

    @Test func timersOnlyForTimesNamedInTheRecipe() {
        #expect(RecipeStructure.timerMinutes("Mindestens 30 Minuten marinieren, am besten über Nacht.") == 30)
        #expect(RecipeStructure.timerMinutes("Bei 200 °C 20 min im Ofen backen.") == 20)
        #expect(RecipeStructure.timerMinutes("Knoblauch zugeben und 1–2 Minuten mitrösten.") == 2)
        #expect(RecipeStructure.timerMinutes("Zwiebeln andünsten.") == nil)
        #expect(RecipeStructure.timerMinutes("Hähnchen goldbraun anbraten.") == nil)

        var r = Recipe(title: "Curry", servings: 2, ingredients: [],
                       steps: [RecipeStep(text: "30 Minuten marinieren."), RecipeStep(text: "Goldbraun anbraten.")])
        r.steps[1].minutes = 8 // estimate for the timeline: no timer
        let d = SharedRecipe(r).stepDetails
        #expect(d?[0].timer == 30)
        #expect(d?[1].timer == nil)
        #expect(d?[1].minutes == 8)
    }

    @Test func helloCarriesTheSignInAndLeaveRemovesSomeone() throws {
        let ref = String(repeating: "A", count: 43)
        let hello = try JSONDecoder().decode(CookEvent.self, from: Data(#"{"t":"hello","by":"Lena","ref":"\#(ref)"}"#.utf8))
        #expect(hello == .hello(by: "Lena", ref: ref))
        let junk = try JSONDecoder().decode(CookEvent.self, from: Data(#"{"t":"hello","by":"Lena","ref":"kurz"}"#.utf8))
        #expect(junk == .hello(by: "Lena"))
        let leave = CookEvent.leave(who: "Lena", by: "Mac")
        let back = try JSONDecoder().decode(CookEvent.self, from: try JSONEncoder().encode(leave))
        #expect(back == leave)
    }
}

struct SharedOverviewTests {
    @Test func sharedRecipeCarriesTheMergedListAndItsEnglishNotes() throws {
        let r = Recipe(title: "P", ingredients: [
            RecipeIngredient(text: "", amount: 0.5, unit: "TL", name: "Salz", note: "Päckchen"),
            RecipeIngredient(text: "", amount: 300, unit: "g", name: "Pilze", note: "Päckchen"),
            RecipeIngredient(text: "", amount: 1, unit: "TL", name: "Salz", note: "Salat"),
        ], steps: [RecipeStep(text: "Päckchen: Pilze braten."), RecipeStep(text: "Salat: anmachen.")])
        let s = SharedRecipe(r)
        #expect(s.overview == [SharedTotal(ings: [1], note: "Päckchen"), SharedTotal(ings: [0, 2], note: "Päckchen, Salat", condiment: true)],
                "the mushrooms first, the salt with the seasoning")
        #expect(s.translatableTexts.contains("Päckchen, Salat"))
        let en = s.withEnglish(["Päckchen, Salat": "Parcels, salad"])
        #expect(en.en?.overview == ["Päckchen", "Parcels, salad"])
        let back = try JSONDecoder().decode(SharedRecipe.self, from: JSONEncoder().encode(en))
        #expect(back.overview == s.overview)
    }

    @Test func timersTravelWithTheirEnd() throws {
        let key = try CookShareCrypto.key(CookShareCrypto.newKey())
        let end = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 300).rounded())
        for t in [SharedTimer(id: "abc-1", step: 3, minutes: 5, end: end), SharedTimer(id: "abc-2", title: "Reis", minutes: 1.5, end: end), SharedTimer(id: "abc-1", end: nil)] {
            #expect(try CookShareCrypto.open(try CookShareCrypto.seal(.timer(t, by: "Igel"), key: key), key: key) == .timer(t, by: "Igel"))
        }
        func read(_ json: String) throws -> CookEvent { try JSONDecoder().decode(CookEvent.self, from: Data(json.utf8)) }
        // Nothing that cannot be a timer: no id, no end, days away.
        #expect(try read(#"{"t":"timer","k":"x","end":1}"#) == .unknown)
        #expect(try read(#"{"t":"timer","k":"abcd"}"#) == .unknown)
        #expect(try read(#"{"t":"timer","k":"abcd","end":4e15}"#) == .unknown)
    }

    @Test func partsAreSharedAndTranslated() {
        var r = Recipe(title: "T", servings: 2, ingredients: [RecipeIngredient(text: "", amount: 1, name: "Mehl", note: "Teig"), RecipeIngredient(text: "", amount: 16, unit: "g", name: "Zucker", note: "Glasur")],
                       steps: [RecipeStep(text: "Teig: Mehl sieben."), RecipeStep(text: "Glasur: 16 g Zucker rühren.")])
        r = RecipeStructure.apply(r)
        let s = SharedRecipe(r)
        #expect(s.sections == [StepSection(title: "Teig", start: 0), StepSection(title: "Glasur", start: 1)])
        #expect(s.translatableTexts.contains("Glasur"))
        #expect(s.withEnglish(["Teig": "Dough", "Glasur": "Glaze"]).en?.sections == ["Dough", "Glaze"])
        let text = RecipeText.plain(s, servings: 4)
        #expect(text.contains("— Glasur —\n2. 32 g Zucker rühren"))
        #expect(!text.contains("16 g"))
    }
}
