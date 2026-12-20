import Foundation
import OrguysCore

/// `orguys --llm-test`: asks the local model for substitutions in a few real cases, prints them and exits.
enum LLMSelfTest {
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--llm-test") else { return }
        let cases: [(String, [String], String, Double, String)] = [
            ("Kung Pao Hähnchen", ["Hähnchenbrust", "Erdnüsse", "Sojasauce", "Reisessig", "Zucker", "Chili", "Knoblauch", "Ingwer"], "Shaoxing-Wein", 2, "EL"),
            ("Risotto mit Pilzen", ["Risottoreis", "Champignons", "Zwiebel", "Gemüsebrühe", "Parmesan", "Butter"], "Weißwein", 150, "ml"),
            ("Pad Thai", ["Reisnudeln", "Ei", "Tofu", "Erdnüsse", "Limette", "Zucker", "Tamarindenpaste"], "Fischsauce", 3, "EL"),
            ("Veganes Zitronen-Tiramisu", ["Mehl", "Mandeln", "Zucker", "veganer Frischkäse", "vegane Schlagcreme"], "Agar Agar", 2, "TL"),
            ("Shakshuka", ["Eier", "Tomaten", "Paprika", "Zwiebel", "Knoblauch", "Kreuzkümmel"], "Feta", 100, "g"),
            ("Bananenbrot", ["Mehl", "Bananen", "Zucker", "Butter", "Backpulver", "Zimt"], "Eier", 2, ""),
            ("Thai Curry", ["Hähnchen", "Kokosmilch", "rote Currypaste", "Paprika", "Limette"], "Zitronengras", 1, "Stange"),
            ("Chili con Carne", ["Hackfleisch", "Kidneybohnen", "Tomaten", "Zwiebel", "Chili"], "Kreuzkümmel", 2, "TL"),
            ("Pfannkuchen", ["Mehl", "Milch", "Eier", "Salz"], "Backpulver", 1, "TL"),
            ("Caesar Salad", ["Römersalat", "Croutons", "Parmesan", "Knoblauch", "Zitrone"], "Sardellen", 4, "Stück"),
            ("Gulasch", ["Rindfleisch", "Zwiebeln", "Paprikapulver", "Tomatenmark", "Brühe"], "Rotwein", 200, "ml"),
            ("Carbonara", ["Spaghetti", "Eier", "Pecorino", "Pfeffer"], "Guanciale", 150, "g"),
        ]
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            for (title, others, name, amount, unit) in cases {
                var r = Recipe(title: title)
                r.ingredients = others.map { RecipeIngredient(text: $0, name: $0) }
                let miss = RecipeIngredient(text: "\(amount) \(unit) \(name)", amount: amount, unit: unit, name: name)
                r.ingredients.append(miss)
                let t0 = Date()
                let table = Substitutions.lookup(name)
                let (roles, ideas) = await SwapAI.suggest(missing: miss, in: r, known: table)
                print("== \(title): \(amount) \(unit) \(name)  (\(String(format: "%.1f", Date().timeIntervalSince(t0))) s)  Tabelle: \(table.map(\.title))")
                print("ROLLEN:", roles.map(\.label))
                for i in ideas { print("  →", i.title, "|", i.applied(to: miss).text, "|", i.why) }
            }
            sem.signal()
        }
        sem.wait()
        exit(0)
    }
}
