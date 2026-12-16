import Foundation

/// American and British measures → metric (g, ml, °C, cm). Spoons stay EL / TL, which German kitchens use too.
public enum RecipeMetric {
    /// Unit words that may sit at the start of an ingredient name ("lb pork", "cups flour").
    static let unitWords: [String: String] = [
        "lb": "lb", "lbs": "lb", "pound": "lb", "pounds": "lb", "pfund": "lb",
        "oz": "oz", "ounce": "oz", "ounces": "oz", "unze": "oz", "unzen": "oz",
        "cup": "cup", "cups": "cup", "c": "cup", "tasse": "cup", "tassen": "cup",
        "tbsp": "EL", "tbs": "EL", "tablespoon": "EL", "tablespoons": "EL", "esslöffel": "EL", "el": "EL",
        "tsp": "TL", "teaspoon": "TL", "teaspoons": "TL", "teelöffel": "TL", "tl": "TL",
        "stick": "stick", "sticks": "stick", "quart": "quart", "quarts": "quart", "qt": "quart",
        "pint": "pint", "pints": "pint", "pt": "pint", "gallon": "gallon", "gallons": "gallon",
        "clove": "Zehe", "cloves": "Zehe", "pinch": "Prise", "can": "Dose", "cans": "Dose",
        "g": "g", "gram": "g", "grams": "g", "gramm": "g", "kg": "kg", "ml": "ml", "l": "l", "liter": "l", "litre": "l",
    ]

    /// Grams per US cup for dry or dense things; anything else in cups becomes ml (240 ml per cup).
    static let cupGrams: [(String, Double)] = [
        ("brown sugar", 220), ("brauner zucker", 220), ("powdered sugar", 120), ("icing sugar", 120), ("puderzucker", 120),
        ("sugar", 200), ("zucker", 200), ("flour", 125), ("mehl", 125), ("cornstarch", 128), ("corn starch", 128),
        ("speisestärke", 128), ("maisstärke", 128), ("butter", 227), ("cocoa", 85), ("kakao", 85), ("oats", 90),
        ("haferflocken", 90), ("rice", 185), ("reis", 185), ("chocolate chips", 170), ("schokolade", 170),
        ("shredded cheese", 100), ("grated cheese", 100), ("cheese", 110), ("käse", 110), ("parmesan", 100),
        ("almonds", 140), ("mandeln", 140), ("nuts", 120), ("walnuts", 120), ("nüsse", 120), ("raisins", 150),
        ("basil", 20), ("basilikum", 20), ("cilantro", 16), ("koriander", 16), ("parsley", 30), ("petersilie", 30),
        ("spinach", 30), ("spinat", 30), ("beans", 110), ("bohnen", 110), ("peas", 145), ("erbsen", 145),
        ("onion", 160), ("zwiebel", 160), ("breadcrumbs", 110), ("semmelbrösel", 110), ("coconut", 85), ("kokos", 85),
        ("honey", 340), ("honig", 340), ("peanut butter", 250), ("erdnussbutter", 250),
    ]

    /// Converts amount and unit to metric. `name` helps with cups (flour → g, milk → ml).
    public static func convert(amount: Double?, unit: String?, name: String) -> (Double?, String?) {
        guard let u = unit.flatMap({ unitWords[$0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))] }) else {
            return (amount, unit)
        }
        guard let a = amount else { return (nil, ["lb", "oz", "cup", "stick", "quart", "pint", "gallon"].contains(u) ? nil : u) }
        let n = name.lowercased()
        switch u {
        case "lb": return (round(a * 453.6), "g")
        case "oz": return n.contains("fl") ? (round(a * 29.6), "ml") : (round(a * 28.35), "g")
        case "stick": return (round(a * 113), "g")
        case "cup":
            if let g = cupGrams.first(where: { n.contains($0.0) })?.1 { return (round(a * g), "g") }
            return (round(a * 240), "ml")
        case "quart": return (round(a * 946), "ml")
        case "pint": return (round(a * 473), "ml")
        case "gallon": return (round(a * 3785), "ml")
        default: return (a, u)
        }
    }

    /// Kitchen rounding: 5 g steps above 50, 10 g steps above 300; small amounts to 1 g.
    static func round(_ v: Double) -> Double {
        if v >= 300 { return (v / 10).rounded() * 10 }
        if v >= 50 { return (v / 5).rounded() * 5 }
        return max(v.rounded(), 1)
    }

    /// Rebuilds an ingredient from its original line ("1 lb (~450 g) pork butt, cut into pieces"):
    /// amount, metric unit, bare name (for translation) and the state after the comma.
    public static func ingredient(fromLine line: String) -> (amount: Double?, unit: String?, name: String, state: String?) {
        var p = RecipeParser.parseIngredient(line)
        // A metric amount the source already gives in brackets wins: "1 lb (~450 g)" → 450 g.
        var metric: (Double, String)?
        if let r = line.range(of: #"\([^)]*?(?:~|ca\.?|about)?\s*(\d+(?:[.,]\d+)?)\s*(g|kg|ml|l)\b"#, options: [.regularExpression, .caseInsensitive]) {
            let inner = String(line[r]).components(separatedBy: CharacterSet(charactersIn: ",;")).last { $0.range(of: #"\d\s*(g|kg|ml|l)\b"#, options: [.regularExpression, .caseInsensitive]) != nil } ?? String(line[r])
            let num = inner.range(of: #"\d+(?:[.,]\d+)?"#, options: .regularExpression).flatMap { Double(inner[$0].replacingOccurrences(of: ",", with: ".")) }
            let unit = inner.range(of: #"(g|kg|ml|l)\b"#, options: [.regularExpression, .caseInsensitive]).map { inner[$0].lowercased() }
            if let num, let unit { metric = (num, unit) }
        }
        var name = p.name
        // Unit words left at the start of the name.
        if (p.unit ?? "").isEmpty, let first = name.split(separator: " ").first.map(String.init),
           unitWords[first.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,"))] != nil {
            p.unit = first.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
            name = String(name.dropFirst(first.count)).trimmingCharacters(in: .whitespaces)
        }
        if name.lowercased().hasPrefix("of ") { name = String(name.dropFirst(3)) }
        var (amount, unit) = convert(amount: p.amount, unit: p.unit, name: name)
        if let m = metric, p.amount != nil, ["lb", "oz", "cup", "stick"].contains(unitWords[(p.unit ?? "").lowercased()] ?? "") {
            amount = m.0; unit = m.1
        }
        if let u = unit, u == u.lowercased(), !["g", "kg", "ml", "l"].contains(u) { unit = unitWords[u] ?? u }
        // State: text after the first comma, without notes like "to preference".
        var state: String?
        if let comma = line.firstIndex(of: ",") {
            let s = line[line.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            if !s.isEmpty, s.count < 80 { state = s }
        }
        name = name.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        return (amount, unit, name, state)
    }

    /// °F → °C and inches → cm inside step text.
    public static func stepText(_ text: String) -> String {
        var t = text
        if let re = try? NSRegularExpression(pattern: #"(\d{3})\s*(?:°|º|degrees?\s*)\s*F(?:ahrenheit)?\b"#, options: .caseInsensitive) {
            for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
                guard let r = Range(m.range, in: t), let nr = Range(m.range(at: 1), in: t), let f = Double(t[nr]) else { continue }
                let c = Int((((f - 32) * 5 / 9) / 5).rounded() * 5)
                t.replaceSubrange(r, with: "\(c) °C")
            }
        }
        if let re = try? NSRegularExpression(pattern: #"(\d+(?:[.,]\d+)?)(?:\s*-\s*(\d+(?:[.,]\d+)?))?\s*(?:-?inch(?:es)?|-?zoll|")"#, options: .caseInsensitive) {
            for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
                guard let r = Range(m.range, in: t), let ar = Range(m.range(at: 1), in: t),
                      let a = Double(t[ar].replacingOccurrences(of: ",", with: ".")) else { continue }
                func cm(_ v: Double) -> String { let c = (v * 2.54 * 2).rounded() / 2; return c == c.rounded() ? "\(Int(c))" : String(format: "%.1f", c).replacingOccurrences(of: ".", with: ",") }
                var s = cm(a)
                if let br = Range(m.range(at: 2), in: t), let b = Double(t[br].replacingOccurrences(of: ",", with: ".")) { s += "–" + cm(b) }
                t.replaceSubrange(r, with: s + " cm")
            }
        }
        return t
    }

    /// "3-4" servings stored as 34 by an older import → 3.
    public static func fixedServings(_ s: Int) -> Int {
        guard (22...99).contains(s) else { return s }
        let a = s / 10, b = s % 10
        return b == a + 1 ? a : s
    }

    /// Words a translation leaves in front of a German name ("Stab gesalzene Butter", "Eine Esslöffel …").
    static let germanLeftovers = ["ein ", "eine ", "einen ", "stab ", "stäbchen ", "stück ", "tassenvoll ", "tasse ", "tassen ",
                                  "esslöffel ", "teelöffel ", "pfund ", "unze ", "unzen ", "liter ", "gramm ", "becher ", "mit "]

    static func cleanGermanName(_ name: String) -> String {
        var n = name.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"^[\d\s/½¼¾.,]+"#, with: "", options: .regularExpression)
        var changed = true
        while changed {
            changed = false
            for w in germanLeftovers where n.lowercased().hasPrefix(w) && n.count > w.count + 2 {
                n = String(n.dropFirst(w.count)).trimmingCharacters(in: .whitespaces); changed = true
            }
        }
        n = n.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: #"\s*\(.*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " )]"))
        if let f = n.first, f.isLowercase { n = f.uppercased() + n.dropFirst() }
        return n
    }

    /// A recipe an older version translated: amounts and units come again from the original line (metric),
    /// the German name stays (cleaned of unit words). Works without the translation service.
    public static func repairTranslated(_ r: Recipe) -> Recipe {
        var out = r
        for i in out.ingredients.indices where out.ingredients[i].edited != true && !out.ingredients[i].text.isEmpty {
            let line = ingredient(fromLine: out.ingredients[i].text)
            out.ingredients[i].amount = line.amount
            out.ingredients[i].unit = line.unit
            out.ingredients[i].name = cleanGermanName(out.ingredients[i].name)
        }
        for s in out.steps.indices { out.steps[s].text = stepText(out.steps[s].text) }
        out.servings = fixedServings(out.servings)
        if out.macros?.estimated != false { out.macros = nil }
        out.metric = version
        return out
    }

    /// Converts a German (not translated) recipe in place: units in ingredients and °F / inches in steps.
    public static func apply(_ r: Recipe) -> Recipe {
        var out = r
        for i in out.ingredients.indices where out.ingredients[i].edited != true {
            let ing = out.ingredients[i]
            var unit = ing.unit, name = ing.name
            if (unit ?? "").isEmpty, let first = name.split(separator: " ").first.map(String.init),
               let u = unitWords[first.lowercased()], ["lb", "oz", "cup", "stick", "quart", "pint", "gallon", "g", "kg", "ml", "l", "EL", "TL"].contains(u),
               name.split(separator: " ").count > 1 {
                unit = first; name = String(name.dropFirst(first.count)).trimmingCharacters(in: .whitespaces)
            }
            let (a, u) = convert(amount: ing.amount, unit: unit, name: name)
            if u != ing.unit || a != ing.amount { out.ingredients[i].amount = a; out.ingredients[i].unit = u; out.ingredients[i].name = name }
        }
        for s in out.steps.indices { out.steps[s].text = stepText(out.steps[s].text) }
        out.servings = fixedServings(out.servings)
        out.metric = RecipeMetric.version
        return out
    }

    public static let version = 2
}
