import Foundation

/// A replacement for a missing ingredient: one or more parts that together taste similar.
/// "Trockener Weißwein + 1 Prise Zucker" for Shaoxing wine.
public struct IngredientSwap: Codable, Hashable, Sendable, Identifiable {
    public struct Part: Codable, Hashable, Sendable {
        /// Amount relative to the missing ingredient (1 = same amount). nil: `fixed` instead.
        public var ratio: Double?
        /// Own unit; nil = the missing ingredient's unit.
        public var unit: String?
        /// Fixed amount that does not scale, e.g. "1 Prise".
        public var fixed: String?
        public var name: String

        public init(ratio: Double? = nil, unit: String? = nil, fixed: String? = nil, name: String) {
            self.ratio = ratio; self.unit = unit; self.fixed = fixed; self.name = name
        }
    }

    public var id: String { title + parts.map(\.name).joined() }
    public var title: String
    public var parts: [Part]
    /// Why it works, one short line.
    public var why: String
    /// Suggested by the on-device model (not from the table).
    public var generated: Bool

    public init(title: String, parts: [Part], why: String, generated: Bool = false) {
        self.title = title; self.parts = parts; self.why = why; self.generated = generated
    }

    /// The ingredient as it should be shown or saved instead of `original` (same id, so steps keep it).
    public func applied(to original: RecipeIngredient) -> RecipeIngredient {
        var out = original
        guard let first = parts.first else { return out }
        func amount(_ p: Part) -> (Double?, String?) {
            guard let r = p.ratio, let a = original.amount else { return (nil, nil) }
            return (a * r, p.unit ?? original.unit)
        }
        func line(_ p: Part) -> String {
            if let f = p.fixed { return "\(f) \(p.name)" }
            if let r = p.ratio, let a = original.amount {
                return "\(Self.format(a * r)) \(p.unit ?? original.unit ?? "")".trimmingCharacters(in: .whitespaces) + " \(p.name)"
            }
            return p.name
        }
        if first.fixed == nil {
            (out.amount, out.unit) = amount(first)
            if out.amount == nil { out.amount = nil; out.unit = nil }
            out.name = ([first.name] + parts.dropFirst().map(line)).joined(separator: " + ")
        } else {
            out.amount = nil; out.unit = nil
            out.name = parts.map(line).joined(separator: " + ")
        }
        out.note = "statt \(original.name)"
        out.text = [out.amount.map { Self.format($0) }, out.unit, out.name].compactMap { $0 }.joined(separator: " ")
        out.edited = true
        return out
    }

    static func format(_ v: Double) -> String {
        let r = (v * 4).rounded() / 4
        return r == r.rounded() ? String(Int(r)) : String(r).replacingOccurrences(of: ".", with: ",")
    }
}

/// Hand-picked replacements that work in a home kitchen. Offline, instant, and the base the
/// on-device model builds on (it only adds ideas that fit the specific dish).
public enum Substitutions {
    /// Swaps for `name` ("Shaoxing-Wein", "2 EL helle Sojasauce" → "sojasauce"), best first.
    public static func lookup(_ name: String) -> [IngredientSwap] {
        let n = normalize(name)
        guard !n.isEmpty else { return [] }
        // Longest matching key wins ("helle sojasauce" before "sojasauce").
        var best: (Int, [IngredientSwap])?
        for (keys, swaps) in table {
            for k in keys where matches(n, k) && k.count > (best?.0 ?? 0) { best = (k.count, swaps) }
        }
        return best?.1 ?? []
    }

    /// Whole words or compound parts: "gemüsebrühe" has "brühe", "ingwerpulver" has "ingwer";
    /// short keys ("ei") only as a whole word, so "weißwein" is no egg.
    static func matches(_ n: String, _ key: String) -> Bool {
        if key.contains(" ") { return n.contains(key) }
        return n.split(separator: " ").contains { w in
            key.count < 4 ? w == key : (w.hasPrefix(key) || w.hasSuffix(key))
        }
    }

    public static func normalize(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// "1×trockener Sherry + Prise:Zucker" → parts. `0.5×` scales, `x:` is a fixed amount, `@EL` sets a unit.
    public static func swap(_ title: String, _ spec: String, _ why: String) -> IngredientSwap {
        let parts = spec.components(separatedBy: " + ").map { raw -> IngredientSwap.Part in
            if let x = raw.range(of: "×") {
                var ratioText = String(raw[..<x.lowerBound]); var unit: String?
                if let at = ratioText.range(of: "@") { unit = String(ratioText[at.upperBound...]); ratioText = String(ratioText[..<at.lowerBound]) }
                return .init(ratio: Double(ratioText) ?? 1, unit: unit, name: String(raw[x.upperBound...]))
            }
            if let c = raw.range(of: ":") {
                return .init(fixed: String(raw[..<c.lowerBound]), name: String(raw[c.upperBound...]))
            }
            return .init(name: raw)
        }
        return IngredientSwap(title: title, parts: parts, why: why)
    }

    static let table: [([String], [IngredientSwap])] = [
        // Asian
        (["shaoxing", "shao xing", "reiswein", "chinesischer kochwein"], [
            swap("Trockener Sherry", "1×trockener Sherry (Fino)", "Kommt dem nussig-oxidativen Geschmack am nächsten."),
            swap("Weißwein + Zucker", "1×trockener Weißwein + 1 Prise:Zucker", "Säure und Süße wie Shaoxing, etwas fruchtiger."),
            swap("Mirin, weniger Zucker", "1×Mirin", "Süßer: Zucker im Rezept etwas reduzieren."),
            swap("Brühe + Reisessig", "1×Hühnerbrühe + 0.25×Reisessig", "Ohne Alkohol: Umami und etwas Säure."),
        ]),
        (["mirin"], [
            swap("Sake + Zucker", "1×Sake + 1 TL:Zucker", "Mirin ist im Grunde süßer Reiswein."),
            swap("Trockener Sherry + Zucker", "1×trockener Sherry + 1 TL:Zucker", "Ähnliche Tiefe, Süße ergänzt."),
            swap("Reisessig + Zucker", "0.5×Reisessig + 0.5×Wasser + 1 TL:Zucker", "Ohne Alkohol; etwas säuerlicher."),
        ]),
        (["sake"], [
            swap("Trockener Sherry", "1×trockener Sherry", "Ähnlich trocken und aromatisch."),
            swap("Trockener Weißwein", "1×trockener Weißwein", "Etwas fruchtiger, funktioniert in Marinaden gut."),
        ]),
        (["reisessig"], [
            swap("Apfelessig, mild", "0.75×Apfelessig + 0.25×Wasser + 1 Prise:Zucker", "Mild und leicht süß wie Reisessig."),
            swap("Weißweinessig", "0.75×Weißweinessig + 1 Prise:Zucker", "Etwas schärfer, daher weniger nehmen."),
        ]),
        (["fischsauce"], [
            swap("Sojasauce + Limette", "1×Sojasauce + 1 Spritzer:Limettensaft", "Salz und Umami; Limette hebt es."),
            swap("Sardellen", "1 Stück:Sardellenfilet, zerdrückt + 0.5×Sojasauce", "Gleiches fermentiertes Fischaroma."),
        ]),
        (["austernsauce"], [
            swap("Sojasauce + Zucker", "0.75×Sojasauce + 1 TL:brauner Zucker", "Salzig-süß; etwas dünner."),
            swap("Hoisin + Sojasauce", "0.5×Hoisinsauce + 0.5×Sojasauce", "Dicker und süßer, gut für Wok-Gerichte."),
        ]),
        (["helle sojasauce", "sojasauce", "soja sauce", "shoyu"], [
            swap("Tamari", "1×Tamari", "Glutenfrei, etwas kräftiger."),
            swap("Worcestershire + Salz", "0.5×Worcestershiresauce + 0.5×Wasser + 1 Prise:Salz", "Umami-Ersatz in kleinen Mengen."),
            swap("Miso in Wasser", "0.5×Misopaste + 0.5×Wasser", "Salzig und fermentiert."),
        ]),
        (["dunkle sojasauce"], [
            swap("Helle Sojasauce + Zucker", "1×helle Sojasauce + 1 Prise:brauner Zucker", "Dunkle ist süßer und färbt stärker."),
        ]),
        (["hoisin"], [
            swap("Sojasauce + Erdnussbutter + Honig", "0.5×Sojasauce + 0.25×Erdnussbutter + 0.25×Honig", "Süß, salzig, nussig wie Hoisin."),
        ]),
        (["sesamöl"], [
            swap("Geröstete Sesamsaat in Öl", "1×neutrales Öl + 1 TL:Sesam, geröstet", "Das Röstaroma kommt vom Sesam."),
            swap("Tahini + Öl", "0.5×Tahini + 0.5×neutrales Öl", "Nussig, etwas cremiger."),
        ]),
        (["gochujang"], [
            swap("Sriracha + Miso", "0.5×Sriracha + 0.5×Misopaste + 1 Prise:Zucker", "Scharf, fermentiert, leicht süß."),
        ]),
        (["miso"], [
            swap("Sojasauce + Tahini", "0.5×Sojasauce + 0.5×Tahini", "Salzig und cremig."),
        ]),
        (["agar agar", "agar"], [
            swap("Gelatine", "1 Blatt pro 100 ml:Gelatine", "Geliert zuverlässig, aber nicht vegan."),
            swap("Speisestärke", "1 EL:Speisestärke + 2 EL:kaltes Wasser", "Bindet beim Aufkochen; wird weicher als Agar."),
            swap("Gelierzucker 2:1", "1 EL pro 100 ml:Gelierzucker 2:1", "Pektin geliert vegan, süßt mit."),
        ]),
        (["gelatine"], [
            swap("Agar Agar", "½ TL pro 100 ml:Agar Agar", "Vegan; muss 2 Min. kochen."),
        ]),
        (["feta", "schafskäse"], [
            swap("Hirtenkäse", "1×Hirtenkäse", "Gleiche Salzlake, milder."),
            swap("Ricotta + Zitrone", "1×Ricotta + 1 Spritzer:Zitronensaft + 1 Prise:Salz", "Cremig; Zitrone und Salz bringen die Würze."),
        ]),
        (["zitronengras"], [
            swap("Zitronenschale", "1 TL:Zitronenabrieb + 1 Blatt:Basilikum", "Frische Zitrusnote."),
        ]),
        (["ingwer"], [
            swap("Ingwerpulver", "0.25×Ingwerpulver", "Getrocknet viel stärker: ein Viertel."),
        ]),
        // Dairy
        (["buttermilch"], [
            swap("Milch + Zitrone", "1×Milch + 1 EL:Zitronensaft", "5 Minuten stehen lassen, dann wie Buttermilch."),
            swap("Joghurt + Milch", "0.75×Joghurt + 0.25×Milch", "Gleiche Säure und Dicke."),
        ]),
        (["schmand", "saure sahne", "sauerrahm"], [
            swap("Crème fraîche", "1×Crème fraîche", "Etwas fetter, verträgt Hitze besser."),
            swap("Griechischer Joghurt", "1×griechischer Joghurt", "Leichter; nicht kochen lassen."),
        ]),
        (["crème fraîche", "creme fraiche", "crème fraiche"], [
            swap("Schmand", "1×Schmand", "Fast gleich, etwas säuerlicher."),
            swap("Sahne + Zitrone", "1×Sahne + 1 Spritzer:Zitronensaft", "Dünner, aber gleiche Richtung."),
        ]),
        (["sahne", "schlagsahne", "kochsahne"], [
            swap("Milch + Butter", "0.75×Milch + 0.25×Butter", "Zum Kochen; nicht zum Aufschlagen."),
            swap("Kokosmilch", "1×Kokosmilch", "Pflanzlich; schmeckt leicht nach Kokos."),
        ]),
        (["mascarpone"], [
            swap("Frischkäse + Sahne", "0.75×Frischkäse + 0.25×Sahne", "Cremig, etwas säuerlicher."),
        ]),
        (["ricotta"], [
            swap("Hüttenkäse, glatt", "1×Hüttenkäse, püriert", "Gleiche Frische und Textur."),
        ]),
        (["parmesan", "parmigiano"], [
            swap("Grana Padano", "1×Grana Padano", "Sehr ähnlich, milder."),
            swap("Pecorino", "0.75×Pecorino", "Salziger: etwas weniger nehmen."),
        ]),
        (["pecorino"], [
            swap("Parmesan + Salz", "1×Parmesan + 1 Prise:Salz", "Milder, Salz gleicht aus."),
        ]),
        (["butter"], [
            swap("Olivenöl", "0.75×Olivenöl", "Zum Braten; beim Backen anders."),
            swap("Margarine", "1×Margarine", "1 : 1, auch zum Backen."),
        ]),
        (["erdnussbutter", "erdnussmus"], [
            swap("Mandelmus", "1×Mandelmus", "Gleiche Konsistenz, milder."),
            swap("Tahini + Honig", "1×Tahini + 1 TL:Honig", "Nussig; Honig gleicht die Bitterkeit aus."),
        ]),
        (["joghurt"], [
            swap("Schmand", "1×Schmand", "Reichhaltiger."),
            swap("Buttermilch", "1×Buttermilch", "Flüssiger; für Teige gut."),
        ]),
        // Meat & fish
        (["guanciale"], [
            swap("Pancetta", "1×Pancetta", "Am nächsten dran, etwas weniger fett."),
            swap("Durchwachsener Speck", "1×durchwachsener Speck", "Leicht rauchig, funktioniert gut."),
        ]),
        (["pancetta"], [
            swap("Durchwachsener Speck", "1×durchwachsener Speck", "Rauchiger, sonst gleich."),
        ]),
        (["sardellen"], [
            swap("Kapern + Sojasauce", "1×Kapern + 1 TL:Sojasauce", "Salz und Umami ohne Fisch."),
        ]),
        // Wine, vinegar, acid
        (["weißwein", "weisswein"], [
            swap("Brühe + Essig", "1×Gemüsebrühe + 1 TL:Weißweinessig", "Ohne Alkohol: Säure bleibt."),
            swap("Trockener Wermut", "1×trockener Wermut", "Kräuteriger, sehr guter Kochersatz."),
        ]),
        (["rotwein"], [
            swap("Brühe + Balsamico", "1×Rinderbrühe + 1 EL:Balsamico", "Tiefe und Säure ohne Alkohol."),
            swap("Traubensaft + Essig", "1×roter Traubensaft + 1 EL:Rotweinessig", "Fruchtig; Säure gleicht die Süße aus."),
        ]),
        (["zitronensaft"], [
            swap("Limettensaft", "1×Limettensaft", "1 : 1."),
            swap("Weißweinessig", "0.5×Weißweinessig", "Schärfer: halbe Menge."),
        ]),
        (["limette"], [
            swap("Zitrone", "1×Zitrone", "Etwas weniger blumig."),
        ]),
        (["balsamico"], [
            swap("Rotweinessig + Honig", "1×Rotweinessig + 1 TL:Honig", "Säure plus Süße wie Balsamico."),
        ]),
        (["weißweinessig", "weissweinessig", "apfelessig"], [
            swap("Zitronensaft", "1×Zitronensaft", "Frischer, weniger scharf."),
        ]),
        // Sauces & seasoning
        (["worcestershire"], [
            swap("Sojasauce + Essig", "0.75×Sojasauce + 0.25×Apfelessig + 1 Prise:Zucker", "Salzig, sauer, süß wie das Original."),
        ]),
        (["dijonsenf", "dijon senf", "dijon"], [
            swap("Mittelscharfer Senf", "1×mittelscharfer Senf", "Milder; etwas mehr nehmen."),
        ]),
        (["tomatenmark"], [
            swap("Passata, eingekocht", "3×Passata, eingekocht", "Dreifache Menge, etwas einkochen."),
            swap("Ketchup", "1×Ketchup", "Süßer; Zucker im Rezept weglassen."),
        ]),
        (["brühe", "fond"], [
            swap("Wasser + Sojasauce", "1×Wasser + 1 TL:Sojasauce", "Würze ohne Brühwürfel."),
        ]),
        (["paprikapulver geräuchert", "geräuchertes paprikapulver", "pimentón", "pimenton"], [
            swap("Paprika + Kreuzkümmel", "1×edelsüßes Paprikapulver + 1 Prise:Kreuzkümmel", "Rauch fehlt, Wärme bleibt."),
        ]),
        (["kreuzkümmel", "cumin"], [
            swap("Koriandersaat + Paprika", "0.5×gemahlener Koriander + 0.5×Paprikapulver", "Warm und erdig."),
        ]),
        (["chiliflocken", "chili"], [
            swap("Cayennepfeffer", "0.5×Cayennepfeffer", "Schärfer: halbe Menge."),
        ]),
        (["tahini", "tahin"], [
            swap("Erdnussbutter + Sesamöl", "1×Erdnussbutter + 1 TL:Sesamöl", "Cremig und nussig."),
        ]),
        (["kapern"], [
            swap("Gehackte grüne Oliven", "1×grüne Oliven, gehackt", "Salzig-säuerlich."),
        ]),
        // Vegetables & herbs
        (["schalotte"], [
            swap("Rote Zwiebel", "0.5×rote Zwiebel", "Milder als weiße Zwiebel, halbe Menge."),
        ]),
        (["frühlingszwiebel", "lauchzwiebel"], [
            swap("Schnittlauch + Zwiebel", "1×Schnittlauch + 0.25×Zwiebel, fein", "Grün und Zwiebelaroma getrennt."),
        ]),
        (["knoblauch"], [
            swap("Knoblauchpulver", "1 TL:Knoblauchpulver", "⅛ TL pro Zehe."),
        ]),
        (["koriander"], [
            swap("Petersilie + Limette", "1×glatte Petersilie + 1 Spritzer:Limettensaft", "Frisch und grün."),
        ]),
        (["basilikum"], [
            swap("Petersilie + Minze", "0.75×Petersilie + 0.25×Minze", "Frisch-süß wie Basilikum."),
        ]),
        (["lauch", "porree"], [
            swap("Zwiebel", "0.5×Zwiebel", "Kräftiger: halbe Menge."),
        ]),
        // Baking & pantry
        (["ei", "eier"], [
            swap("Leinsamen-Ei", "1 EL:Leinsamen, gemahlen + 3 EL:Wasser", "Pro Ei; bindet in Teigen."),
            swap("Apfelmus", "1×Apfelmus", "Pro Ei ca. 60 g; für süße Teige."),
        ]),
        (["speisestärke", "maisstärke"], [
            swap("Mehl", "2×Mehl", "Doppelte Menge, etwas länger köcheln."),
        ]),
        (["backpulver"], [
            swap("Natron + Säure", "0.25×Natron + 0.5×Zitronensaft", "Natron braucht Säure zum Treiben."),
        ]),
        (["honig"], [
            swap("Ahornsirup", "1×Ahornsirup", "1 : 1, etwas dünner."),
            swap("Brauner Zucker + Wasser", "1×brauner Zucker + 1 EL:Wasser", "Süße ohne Honigaroma."),
        ]),
        (["ahornsirup"], [
            swap("Honig", "1×Honig", "1 : 1."),
        ]),
        (["brauner zucker", "rohrzucker"], [
            swap("Zucker + Honig", "1×Zucker + 1 TL:Honig", "Die Melasse-Note kommt vom Honig."),
        ]),
        (["kokosmilch"], [
            swap("Sahne", "1×Sahne", "Nicht pflanzlich, ähnlich cremig."),
            swap("Joghurt + Wasser", "0.75×Joghurt + 0.25×Wasser", "Leichter, säuerlicher."),
        ]),
        (["panko", "semmelbrösel", "paniermehl"], [
            swap("Zerdrückte Cornflakes", "1×Cornflakes, zerdrückt", "Knusprig wie Panko."),
        ]),
        (["pinienkerne"], [
            swap("Sonnenblumenkerne", "1×Sonnenblumenkerne, geröstet", "Geröstet ähnlich nussig."),
        ]),
    ]
}
