import Foundation

/// Turns recipe web pages (schema.org JSON-LD, used by Chefkoch & most recipe sites)
/// or pasted text into a short, clear `Recipe`.
public enum RecipeParser {
    public enum ParseError: Error, LocalizedError {
        case noRecipe
        public var errorDescription: String? {
            "Auf der Seite wurde kein Rezept gefunden. Kopiere den Rezepttext und füge ihn unter „Text“ ein."
        }
    }

    /// Parsed page data before the image is downloaded.
    public struct Page: Sendable {
        public var recipe: Recipe
        public var imageURL: URL?
        /// More photos of the recipe (step photos, further shots), without the main one; at most `maxGallery`.
        public var galleryURLs: [URL] = []
    }

    // MARK: HTML / JSON-LD

    public static func parse(html: String, url: URL?) throws -> Page {
        for obj in jsonLDObjects(in: html) {
            if let r = findRecipe(obj) {
                var p = page(from: r, url: url)
                p.galleryURLs = galleryURLs(recipe: r, html: html, main: p.imageURL, base: url)
                return p
            }
        }
        throw ParseError.noRecipe
    }

    static func jsonLDObjects(in html: String) -> [Any] {
        let pattern = #"<script[^>]*type\s*=\s*["']application/ld\+json["'][^>]*>(.*?)</script>"#
        guard let re = try? CachedRegex.get(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        var out: [Any] = []
        for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let r = Range(m.range(at: 1), in: html) else { continue }
            let raw = String(html[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = raw.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: data) { out.append(obj) }
        }
        return out
    }

    static func findRecipe(_ obj: Any) -> [String: Any]? {
        if let dict = obj as? [String: Any] {
            if isRecipe(dict["@type"]) { return dict }
            if let graph = dict["@graph"], let r = findRecipe(graph) { return r }
            if let main = dict["mainEntity"], let r = findRecipe(main) { return r }
        } else if let arr = obj as? [Any] {
            for x in arr { if let r = findRecipe(x) { return r } }
        }
        return nil
    }

    static func isRecipe(_ type: Any?) -> Bool {
        if let s = type as? String { return s == "Recipe" }
        if let a = type as? [String] { return a.contains("Recipe") }
        return false
    }

    static func page(from r: [String: Any], url: URL?) -> Page {
        let title = clean(r["name"] as? String ?? "Rezept")
        let servings = yield(r["recipeYield"]) ?? 2
        let ingredients = (r["recipeIngredient"] as? [String] ?? (r["ingredients"] as? [String] ?? []))
            .map(clean).filter { !$0.isEmpty }.map(parseIngredient)
        let steps = simplify(instructions(r["recipeInstructions"]))
        var macros: Macros?
        if let n = r["nutrition"] as? [String: Any], let kcal = number(n["calories"]) {
            macros = Macros(kcal: kcal, protein: number(n["proteinContent"]) ?? 0,
                            carbs: number(n["carbohydrateContent"]) ?? 0, fat: number(n["fatContent"]) ?? 0, estimated: false)
        }
        var recipe = Recipe(title: title, sourceURL: url?.absoluteString, servings: servings,
                            prepMinutes: minutes(r["prepTime"] as? String),
                            cookMinutes: minutes(r["cookTime"] as? String),
                            totalMinutes: minutes(r["totalTime"] as? String),
                            ingredients: ingredients, steps: steps.map { RecipeStep(text: $0) }, macros: macros)
        if recipe.macros == nil { recipe.macros = estimateMacros(ingredients, servings: servings) }
        let site = [r["recipeCategory"], r["recipeCuisine"], r["keywords"]].compactMap { v -> String? in
            if let s = v as? String { return s }
            if let a = v as? [String] { return a.joined(separator: ", ") }
            return nil
        }.joined(separator: ", ")
        recipe.category = RecipeCategory.guess(title: title, siteCategory: site.isEmpty ? nil : site)
        recipe.diet = RecipeDiet.guess(ingredients: ingredients)
        return Page(recipe: recipe, imageURL: imageURL(r["image"], base: url))
    }

    static func imageURL(_ any: Any?, base: URL?) -> URL? {
        var s: String?
        if let x = any as? String { s = x }
        else if let a = any as? [Any] { return a.lazy.compactMap { imageURL($0, base: base) }.first }
        else if let d = any as? [String: Any] { s = d["url"] as? String ?? d["contentUrl"] as? String }
        guard let s else { return nil }
        return URL(string: s, relativeTo: base)?.absoluteURL
    }

    // MARK: More photos

    public static let maxGallery = 6

    /// More photos for the recipe, best first: further entries of `image`, photos of the steps, then
    /// pictures in the page that sit in the same image folder as the main photo (other shots of this dish).
    /// Size variants of one photo (…/crop-960x720/…, -300x200.jpg) count once.
    public static func galleryURLs(html: String, url: URL?) -> [URL] {
        for obj in jsonLDObjects(in: html) {
            if let r = findRecipe(obj) {
                return galleryURLs(recipe: r, html: html, main: imageURL(r["image"], base: url), base: url)
            }
        }
        return []
    }

    static func galleryURLs(recipe r: [String: Any], html: String, main: URL?, base: URL?) -> [URL] {
        var candidates = allImageURLs(r["image"], base: base)
        candidates += stepImageURLs(r["recipeInstructions"], base: base)
        if let main { candidates += pageImages(html: html, near: main, base: base) }
        var seen = Set<String>(), out: [URL] = []
        if let main { seen.insert(photoKey(main)) }
        for u in candidates where u.scheme?.lowercased().hasPrefix("http") == true && !looksLikeDecoration(u) {
            guard seen.insert(photoKey(u)).inserted else { continue }
            out.append(u)
            if out.count == maxGallery { break }
        }
        return out
    }

    static func allImageURLs(_ any: Any?, base: URL?) -> [URL] {
        if let a = any as? [Any] { return a.flatMap { allImageURLs($0, base: base) } }
        return imageURL(any, base: base).map { [$0] } ?? []
    }

    /// `image` of HowToStep entries (also inside HowToSection).
    static func stepImageURLs(_ any: Any?, base: URL?) -> [URL] {
        guard let arr = any as? [Any] else { return [] }
        var out: [URL] = []
        for x in arr {
            guard let d = x as? [String: Any] else { continue }
            if let items = d["itemListElement"] { out += stepImageURLs(items, base: base) }
            out += allImageURLs(d["image"], base: base)
        }
        return out
    }

    /// <img>/<source> addresses (src, data-src, srcset …) in the same folder as the main photo, also when an
    /// image CDN serves them (i0.wp.com/www.site.com/wp-content/…). Thumbnails under 400 px are left out.
    static func pageImages(html: String, near main: URL, base: URL?) -> [URL] {
        let dirs = main.pathComponents.filter { $0 != "/" }.dropLast().map { $0.lowercased() }
        // Chefkoch: /rezepte/<id>/bilder/<photo>/crop-960x720/name.jpg → /rezepte/<id>/bilder/ holds all photos of the dish.
        // WordPress: /wp-content/uploads/2023/10/ → that month's folder.
        let shared = dirs.count >= 5 ? Array(dirs.dropLast(2)) : Array(dirs)
        guard shared.count >= 2, let host = main.host?.lowercased() else { return [] }
        let folder = "/" + shared.joined(separator: "/") + "/"
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let pattern = #"(?:src|data-src|data-lazy-src|data-original|srcset|data-srcset)\s*=\s*["']([^"']+)["']"#
        guard let re = try? CachedRegex.get(pattern: pattern, options: .caseInsensitive) else { return [] }
        var out: [URL] = []
        for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let r = Range(m.range(at: 1), in: html) else { continue }
            // srcset: "a.jpg 300w, b.jpg 960w" → the last (largest) entry.
            let raw = html[r].split(separator: ",").last.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
            let first = raw.split(separator: " ").first.map(String.init) ?? raw
            let s = first.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#038;", with: "&")
            guard let u = URL(string: s, relativeTo: base)?.absoluteURL else { continue }
            let text = u.absoluteString.lowercased()
            guard text.contains(site), text.contains(folder), !isThumbnail(text) else { continue }
            out.append(u)
        }
        return out
    }

    /// Size hints in the address (-150x150.jpg, resize=380%2C380, w=300) below 400 px.
    static func isThumbnail(_ s: String) -> Bool {
        let patterns = [#"(\d{2,4})x(\d{2,4})"#, #"resize=(\d{2,4})%2c(\d{2,4})"#, #"[?&]w=(\d{2,4})()"#]
        for p in patterns {
            guard let re = try? CachedRegex.get(pattern: p),
                  let m = re.matches(in: s, range: NSRange(s.startIndex..., in: s)).last else { continue }
            let nums = (1...2).compactMap { Range(m.range(at: $0), in: s).flatMap { Int(s[$0]) } }
            if let big = nums.max() { return big < 400 }
        }
        return false
    }

    /// The same photo in other sizes or through an image CDN gives the same key.
    static func photoKey(_ u: URL) -> String {
        let parts = u.pathComponents.filter { $0 != "/" }.map { $0.lowercased() }
            .filter { $0.range(of: #"^((crop-|resize-)?\d{2,4}x\d{2,4}|[wh]\d{2,4})$"#, options: .regularExpression) == nil }
        return parts.suffix(3).joined(separator: "/")
            .replacingOccurrences(of: #"-\d{2,4}x\d{2,4}(?=\.)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"-(scaled|large|medium|thumb|thumbnail)(?=\.)"#, with: "", options: .regularExpression)
    }

    static func looksLikeDecoration(_ u: URL) -> Bool {
        let p = u.path.lowercased()
        if p.hasSuffix(".svg") || p.hasSuffix(".gif") || p.hasSuffix(".ico") { return true }
        return ["logo", "icon", "avatar", "sprite", "placeholder", "profil", "author", "badge", "emoji"].contains { p.contains($0) }
    }

    static func yield(_ any: Any?) -> Int? {
        if let i = any as? Int { return max(1, i) }
        if let d = any as? Double { return max(1, Int(d)) }
        // "3-4 Portionen" → 3 (the first number, not "34").
        if let s = any as? String, let r = s.range(of: #"\d+"#, options: .regularExpression) { return Int(s[r]).map { max(1, min($0, 99)) } }
        if let a = any as? [Any] { return a.lazy.compactMap(yield).first }
        return nil
    }

    static func number(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        guard let s = any as? String else { return nil }
        let t = s.replacingOccurrences(of: ",", with: ".")
        guard let r = t.range(of: #"\d+(\.\d+)?"#, options: .regularExpression) else { return nil }
        return Double(t[r])
    }

    /// ISO 8601 duration ("PT1H30M", "P0DT0H20M") → minutes.
    public static func minutes(_ iso: String?) -> Int? {
        guard let iso, iso.hasPrefix("P") else { return nil }
        var total = 0.0, num = "", inTime = false
        for ch in iso.dropFirst() {
            if ch == "T" { inTime = true; continue }
            if ch.isNumber || ch == "." { num.append(ch); continue }
            let v = Double(num) ?? 0; num = ""
            switch ch {
            case "D": total += v * 1440
            case "H": total += v * 60
            case "M": total += inTime ? v : v * 43200
            case "S": total += v / 60
            default: break
            }
        }
        let m = Int(total.rounded())
        return m > 0 ? m : nil
    }

    static func instructions(_ any: Any?) -> [String] {
        if let s = any as? String { return [clean(s)] }
        guard let arr = any as? [Any] else { return [] }
        var out: [String] = []
        for x in arr {
            if let s = x as? String { out.append(clean(s)) }
            else if let d = x as? [String: Any] {
                if let items = d["itemListElement"] { out += instructions(items) }
                else if let t = d["text"] as? String ?? d["name"] as? String { out.append(clean(t)) }
            }
        }
        return out.filter { !$0.isEmpty }
    }

    // MARK: Text

    /// Pasted recipe text: first line title, quantity lines are ingredients, the rest are steps.
    public static func parse(text: String) -> Recipe {
        var lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let title = lines.isEmpty ? "Rezept" : lines.removeFirst()
        var ingredients: [RecipeIngredient] = [], steps: [String] = []
        var mode = 0 // 0 unknown, 1 ingredients, 2 steps
        var servings: Int?, minutes: Int?, part: String?
        for raw in lines {
            let lower = raw.lowercased()
            if let m = timeLine(lower) { minutes = max(minutes ?? 0, m); continue }
            if lower.hasPrefix("zutaten") {
                mode = 1
                servings = lower.range(of: #"\d{1,2}"#, options: .regularExpression).flatMap { Int(lower[$0]) } ?? servings
                continue
            }
            if lower.hasPrefix("zubereitung") || lower.hasPrefix("anleitung") || lower.hasPrefix("schritte") { mode = 2; continue }
            var line = raw
            for b in ["- ", "• ", "* ", "– "] where line.hasPrefix(b) { line = String(line.dropFirst(b.count)) }
            // "Für den Teig:" names what the following ingredients are for.
            if mode == 1, line.hasSuffix(":"), line.count < 50 {
                let name = line.dropLast().replacingOccurrences(of: #"^für (den|die|das|dem|der)?\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
                part = name.trimmingCharacters(in: .whitespaces).isEmpty ? nil : name.trimmingCharacters(in: .whitespaces)
                continue
            }
            var ing = parseIngredient(line)
            if ing.note == nil, let part { ing.note = part }
            let looksLikeIngredient = ing.amount != nil && line.count < 60
            if mode == 1 || (mode == 0 && looksLikeIngredient) {
                if mode == 1 && line.count > 80 { steps.append(line); mode = 2 } else { ingredients.append(ing) }
            } else {
                steps.append(line.replacingOccurrences(of: #"^\d+[.)]\s*"#, with: "", options: .regularExpression))
            }
        }
        var r = Recipe(title: title, ingredients: ingredients, steps: simplify(steps).map { RecipeStep(text: $0) })
        if let servings, servings > 0 { r.servings = servings }
        if let minutes { r.totalMinutes = minutes }
        r.macros = estimateMacros(ingredients, servings: r.servings)
        r.category = RecipeCategory.guess(title: title)
        r.diet = RecipeDiet.guess(ingredients: ingredients)
        return r
    }

    /// "Zubereitungszeit: 1 Std. 20 Min." → 80. Only lines that say little else.
    static func timeLine(_ lower: String) -> Int? {
        guard lower.count < 60, lower.range(of: #"^(zubereitungs|gesamt|arbeits|back|koch|vorbereitungs)zeit\b"#, options: .regularExpression) != nil else { return nil }
        func n(_ p: String) -> Int { lower.range(of: p, options: .regularExpression).flatMap { Int(lower[$0].prefix { $0.isNumber }) } ?? 0 }
        let m = n(#"\d+ ?(std|stunde|h\b)"#) * 60 + n(#"\d+ ?min"#)
        return m > 0 ? m : nil
    }

    // MARK: Ingredients

    static let units = ["g", "kg", "mg", "ml", "l", "cl", "dl", "el", "tl", "msp", "prise", "prisen", "pck", "päckchen",
                        "stück", "stk", "bund", "dose", "dosen", "becher", "tasse", "tassen", "zehe", "zehen",
                        "scheibe", "scheiben", "glas", "handvoll", "packung", "würfel", "zweig", "zweige", "blatt", "blätter"]

    public static func parseIngredient(_ line: String) -> RecipeIngredient {
        var rest = line.trimmingCharacters(in: .whitespaces)
        var amount: Double?
        let fractions: [Character: Double] = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3]
        if let r = rest.range(of: #"^\d+\s+\d+\s*/\s*\d+"#, options: .regularExpression) {
            // Mixed number "1 1/2"
            let parts = rest[r].split(whereSeparator: { $0 == " " || $0 == "/" }).compactMap { Double($0) }
            if parts.count == 3 { amount = parts[0] + parts[1] / max(parts[2], 1) }
            rest = String(rest[r.upperBound...])
        } else if let r = rest.range(of: #"^(\d+)\s*/\s*(\d+)"#, options: .regularExpression) {
            let parts = rest[r].split(separator: "/").map { Double($0.trimmingCharacters(in: .whitespaces)) ?? 1 }
            amount = parts[0] / max(parts[1], 1)
            rest = String(rest[r.upperBound...])
        } else if let r = rest.range(of: #"^\d+([.,]\d+)?(\s*-\s*\d+([.,]\d+)?)?"#, options: .regularExpression) {
            let token = rest[r].replacingOccurrences(of: ",", with: ".")
            let nums = token.split(separator: "-").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            amount = nums.isEmpty ? nil : nums.reduce(0, +) / Double(nums.count)
            rest = String(rest[r.upperBound...])
            if let f = rest.trimmingCharacters(in: .whitespaces).first, let v = fractions[f] {
                amount = (amount ?? 0) + v
                rest = String(rest.trimmingCharacters(in: .whitespaces).dropFirst())
            }
        } else if let f = rest.first, let v = fractions[f] {
            amount = v
            rest = String(rest.dropFirst())
        }
        rest = rest.trimmingCharacters(in: .whitespaces)
        var unit: String?
        if amount != nil, let word = rest.split(separator: " ").first {
            let w = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,()"))
                .replacingOccurrences(of: "(n)", with: "")
            if units.contains(w) || units.contains(String(w.prefix(while: { $0 != "(" }))) {
                unit = String(word).trimmingCharacters(in: CharacterSet(charactersIn: ","))
                rest = String(rest.dropFirst(word.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        var name = rest
        if let comma = name.firstIndex(of: ",") { name = String(name[..<comma]) }
        name = name.replacingOccurrences(of: "(n)", with: "n").replacingOccurrences(of: "(e)", with: "e")
            .replacingOccurrences(of: "(s)", with: "s")
            .replacingOccurrences(of: #"\s*\(.*?\)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return RecipeIngredient(text: line, amount: amount, unit: unit, name: name.isEmpty ? line : name)
    }

    // MARK: Steps

    static let fillers = ["Nun ", "Jetzt ", "Anschließend ", "Danach ", "Dann ", "Zunächst ", "Zuerst ", "Als Nächstes ",
                          "Zum Schluss ", "Im Anschluss ", "Nachdem das erledigt ist, "]
    static let dropped = ["guten appetit", "viel spaß", "lasst es euch schmecken", "lass es dir schmecken", "fertig!"]

    /// Short, numbered steps: one sentence each, fillers removed, merged when there are too many.
    public static func simplify(_ texts: [String], maxSteps: Int = 12) -> [String] {
        var sentences: [String] = []
        for t in texts {
            // Split on sentence ends, but not after abbreviations like "ca." / "z. B." / "EL."
            let protected = t.replacingOccurrences(of: #"\b(ca|z\. ?B|bzw|evtl|etc|EL|TL|Pck|Std|Min|min|ggf|u\. ?a)\."#,
                                                   with: "$1§", options: .regularExpression)
            for part in protected.components(separatedBy: CharacterSet(charactersIn: ".!;\n")) {
                var s = part.replacingOccurrences(of: "§", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
                guard s.count > 2 else { continue }
                if dropped.contains(where: { s.lowercased().contains($0) }) { continue }
                for f in fillers where s.hasPrefix(f) { s = String(s.dropFirst(f.count)) }
                s = s.replacingOccurrences(of: "  ", with: " ")
                if let first = s.first { s = first.uppercased() + s.dropFirst() }
                sentences.append(s)
            }
        }
        // Merge very short sentences into the previous one.
        var merged: [String] = []
        for s in sentences {
            if let last = merged.last, s.count < 28, last.count < 110 {
                merged[merged.count - 1] = last + ", " + s.prefix(1).lowercased() + s.dropFirst()
            } else {
                merged.append(s)
            }
        }
        while merged.count > maxSteps {
            var next: [String] = []
            var i = 0
            while i < merged.count {
                if i + 1 < merged.count { next.append(merged[i] + ". " + merged[i + 1]); i += 2 } else { next.append(merged[i]); i += 1 }
            }
            merged = next
        }
        return merged.map { $0.hasSuffix(".") ? $0 : $0 + "." }
    }

    // MARK: Macros (rough)

    struct Nutrient { let keys: [String]; let kcal, p, c, f: Double; var piece: Double = 100; var spoon: Double = 15 }

    /// Per 100 g, meat and fish raw (recipes weigh them raw). `piece` = grams per "Stück", `spoon` = grams per EL.
    static let table: [Nutrient] = baseTable + NutritionData.foods
    static let baseTable: [Nutrient] = [
        Nutrient(keys: ["spaghetti", "nudel", "pasta", "penne", "fusilli", "tagliatelle", "lasagne"], kcal: 355, p: 12, c: 71, f: 1.5),
        Nutrient(keys: ["reis"], kcal: 350, p: 7, c: 78, f: 0.6),
        Nutrient(keys: ["kartoffel"], kcal: 77, p: 2, c: 17, f: 0.1, piece: 150),
        Nutrient(keys: ["mehl"], kcal: 350, p: 10, c: 72, f: 1, spoon: 10),
        Nutrient(keys: ["zucker"], kcal: 400, p: 0, c: 100, f: 0, spoon: 12),
        Nutrient(keys: ["butter"], kcal: 740, p: 0.7, c: 0.6, f: 82, spoon: 12),
        Nutrient(keys: ["olivenöl", "rapsöl", "sonnenblumenöl", "öl"], kcal: 884, p: 0, c: 0, f: 100, spoon: 12),
        Nutrient(keys: ["sahne", "schlagsahne", "kochsahne"], kcal: 290, p: 2.4, c: 3.2, f: 30),
        Nutrient(keys: ["schmand", "crème fraîche", "creme fraiche", "saure sahne"], kcal: 240, p: 2.6, c: 3.5, f: 24),
        Nutrient(keys: ["milch"], kcal: 64, p: 3.4, c: 4.8, f: 3.5),
        Nutrient(keys: ["quark"], kcal: 70, p: 12, c: 4, f: 0.3),
        Nutrient(keys: ["joghurt"], kcal: 62, p: 3.5, c: 4.5, f: 3.5),
        Nutrient(keys: ["mozzarella"], kcal: 250, p: 18, c: 1, f: 19, piece: 125),
        Nutrient(keys: ["feta"], kcal: 265, p: 14, c: 4, f: 21),
        Nutrient(keys: ["parmesan", "käse", "gouda", "emmentaler", "cheddar"], kcal: 380, p: 26, c: 0, f: 30),
        Nutrient(keys: ["ei", "eier"], kcal: 155, p: 13, c: 1.1, f: 11, piece: 60),
        Nutrient(keys: ["hackfleisch", "hack"], kcal: 250, p: 20, c: 0, f: 19),
        Nutrient(keys: ["hähnchen", "hühnchen", "huhn", "pute", "geflügel"], kcal: 120, p: 22, c: 0, f: 3.5, piece: 150),
        Nutrient(keys: ["rind", "steak"], kcal: 170, p: 21, c: 0, f: 9),
        Nutrient(keys: ["schweinebauch", "pork belly", "bauchfleisch"], kcal: 520, p: 9, c: 0, f: 53),
        Nutrient(keys: ["schweineschulter", "schweinenacken", "pork shoulder", "pork butt",
                        "schweinehinterteil", "schinkenbacken"], kcal: 230, p: 17, c: 0, f: 18),
        Nutrient(keys: ["schwein", "schweine"], kcal: 160, p: 21, c: 0, f: 8),
        Nutrient(keys: ["eiweiß", "egg white"], kcal: 50, p: 11, c: 0.7, f: 0.2, piece: 33),
        Nutrient(keys: ["speck", "bacon", "pancetta"], kcal: 450, p: 15, c: 1, f: 42),
        Nutrient(keys: ["lachs"], kcal: 200, p: 20, c: 0, f: 13, piece: 125),
        Nutrient(keys: ["thunfisch"], kcal: 130, p: 28, c: 0, f: 1),
        Nutrient(keys: ["garnele", "shrimp"], kcal: 85, p: 20, c: 0, f: 0.5),
        Nutrient(keys: ["tofu"], kcal: 120, p: 13, c: 2, f: 7),
        Nutrient(keys: ["zwiebel"], kcal: 40, p: 1.1, c: 9, f: 0.1, piece: 100),
        Nutrient(keys: ["knoblauch"], kcal: 149, p: 6, c: 33, f: 0.5, piece: 5),
        Nutrient(keys: ["passierte tomaten", "gehackte tomaten", "dosentomaten"], kcal: 32, p: 1.5, c: 5, f: 0.2),
        Nutrient(keys: ["tomate"], kcal: 18, p: 0.9, c: 3.9, f: 0.2, piece: 120),
        Nutrient(keys: ["paprika"], kcal: 30, p: 1, c: 6, f: 0.3, piece: 150),
        Nutrient(keys: ["möhre", "karotte", "möhren", "karotten"], kcal: 41, p: 0.9, c: 10, f: 0.2, piece: 80),
        Nutrient(keys: ["zucchini"], kcal: 17, p: 1.2, c: 3.1, f: 0.3, piece: 200),
        Nutrient(keys: ["brokkoli"], kcal: 34, p: 2.8, c: 7, f: 0.4),
        Nutrient(keys: ["spinat"], kcal: 23, p: 2.9, c: 3.6, f: 0.4),
        Nutrient(keys: ["champignon", "pilz"], kcal: 22, p: 3.1, c: 3.3, f: 0.3, piece: 20),
        Nutrient(keys: ["aubergine"], kcal: 25, p: 1, c: 6, f: 0.2, piece: 300),
        Nutrient(keys: ["linsen"], kcal: 350, p: 25, c: 60, f: 1),
        Nutrient(keys: ["kichererbsen"], kcal: 160, p: 9, c: 27, f: 2.6),
        Nutrient(keys: ["bohnen", "kidneybohnen"], kcal: 90, p: 6, c: 13, f: 0.5),
        Nutrient(keys: ["mais"], kcal: 86, p: 3.3, c: 19, f: 1.4),
        Nutrient(keys: ["brot", "brötchen", "toast"], kcal: 250, p: 9, c: 49, f: 3, piece: 60),
        Nutrient(keys: ["haferflocken"], kcal: 370, p: 13, c: 60, f: 7),
        Nutrient(keys: ["nüsse", "mandeln", "walnüsse", "cashew"], kcal: 600, p: 20, c: 15, f: 55),
        Nutrient(keys: ["kokosmilch"], kcal: 190, p: 1.8, c: 3, f: 19),
        Nutrient(keys: ["honig"], kcal: 304, p: 0.3, c: 82, f: 0, spoon: 20),
        Nutrient(keys: ["apfel", "äpfel"], kcal: 52, p: 0.3, c: 14, f: 0.2, piece: 150),
        Nutrient(keys: ["banane"], kcal: 89, p: 1.1, c: 23, f: 0.3, piece: 120),
        Nutrient(keys: ["zitrone", "limette"], kcal: 29, p: 1.1, c: 9, f: 0.3, piece: 100),
        Nutrient(keys: ["avocado"], kcal: 160, p: 2, c: 9, f: 15, piece: 200),
        Nutrient(keys: ["schokolade"], kcal: 540, p: 6, c: 55, f: 32),
    ]

    /// "ca. 250 g", "400 ml, gern auch 2" → 250, 400.
    static func noteWeight(_ note: String?) -> Double? {
        guard let note, let r = note.range(of: #"\d+([.,]\d+)?\s*(g|ml)\b"#, options: .regularExpression) else { return nil }
        return Double(note[r].prefix { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: "."))
    }

    static func grams(_ i: RecipeIngredient, _ n: Nutrient) -> Double? {
        guard let a = i.amount else { return nil }
        let u = (i.unit ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        // "1 Packung … (ca. 250 g)": the weight in the note beats a guess for the container.
        if ["dose", "dosen", "becher", "glas", "pck", "päckchen", "packung", "packungen"].contains(u), let w = noteWeight(i.note) {
            return a * w
        }
        switch u {
        case "g": return a
        case "kg": return a * 1000
        case "mg": return a / 1000
        case "ml": return a
        case "l": return a * 1000
        case "cl": return a * 10
        case "dl": return a * 100
        case "el", "tbsp", "tablespoon", "tablespoons": return a * n.spoon
        case "tl", "tsp", "teaspoon", "teaspoons": return a * n.spoon / 3
        case "msp", "prise", "prisen": return a * 0.5
        case "dose", "dosen": return a * 400
        case "becher": return a * 200
        case "tasse", "tassen": return a * 150
        case "glas": return a * 300
        // Baking powder, vanilla sugar, mozzarella …: a pack is the known piece.
        case "pck", "päckchen", "packung", "packungen": return a * (n.piece != 100 && n.piece != 20 ? n.piece : 200)
        case "zehe", "zehen": return a * 5
        case "scheibe", "scheiben": return a * 30
        case "bund", "handvoll": return a * 40
        case "oz": return a * 28.35
        case "lb", "lbs": return a * 453.6
        case "cup", "cups": return a * (n.kcal > 300 && n.f < 50 ? 130 : 240)
        case "stick", "sticks": return a * 113
        case "stange", "stangen", "schote", "schoten": return a * (n.kcal == 0 ? 3 : n.piece)
        case "", "stück", "stk", "clove", "cloves": return a * n.piece
        case "pfund": return a * 500
        default: return nil
        }
    }

    /// The nutrition table's entry for an ingredient: the most specific (longest) matching key.
    static func lookup(_ i: RecipeIngredient) -> Nutrient? {
        let name = i.name.lowercased()
        let words = Set(name.split(whereSeparator: { !$0.isLetter }).map(String.init))
        return table.compactMap { n -> (Nutrient, Int)? in
            var k = n.keys.filter { key in key.count <= 3 ? words.contains(key) : name.contains(key) }.map(\.count).max()
            // "Sesamöl", "Kokosöl": oil, not sesame or coconut.
            if n.keys.contains("öl"), let oil = words.filter({ $0.hasSuffix("öl") }).map(\.count).max() { k = max(k ?? 0, oil) }
            return k.map { (n, $0) }
        }.max { $0.1 < $1.1 }?.0
    }

    /// Rough weight in grams ("1 EL Öl" ≈ 13 g, "2 Zehen" ≈ 10 g), to compare amounts in different units.
    public static func estimatedGrams(_ raw: RecipeIngredient) -> Double? {
        let i = NutritionData.normalized(raw)
        guard let n = lookup(i) else {
            // Unknown ingredient: a piece ("1 Lorbeerblatt") cannot be weighed; units can.
            let u = (i.unit ?? "").lowercased()
            return ["", "stück", "stk", "stk."].contains(u) ? nil : grams(i, Nutrient(keys: [], kcal: 0, p: 0, c: 0, f: 0))
        }
        return grams(i, n)
    }

    public static func estimateMacros(_ ingredients: [RecipeIngredient], servings: Int) -> Macros? {
        var kcal = 0.0, p = 0.0, c = 0.0, f = 0.0, matched = 0
        for raw in ingredients {
            var i = NutritionData.normalized(raw)
            var hit = lookup(i)
            // Translated names can be odd ("Schweinehinterteil"): fall back to the original line.
            // So does a line whose unit got lost ("1 Pfund …" as name) while the source says grams.
            let unitLost = (raw.unit ?? "").isEmpty && raw.name.first?.isNumber == true
            if hit == nil || grams(i, hit!) == nil || unitLost, !raw.text.isEmpty, raw.edited != true {
                let line = RecipeMetric.ingredient(fromLine: raw.text)
                let alt = NutritionData.normalized(RecipeIngredient(text: raw.text, amount: line.amount, unit: line.unit, name: line.name))
                if let n = lookup(alt), grams(alt, n) != nil { i = alt; hit = n }
            }
            guard let n = hit, let g = grams(i, n) else { continue }
            let factor = g / 100
            kcal += n.kcal * factor; p += n.p * factor; c += n.c * factor; f += n.f * factor
            matched += 1
        }
        guard matched > 0 else { return nil }
        let s = Double(max(servings, 1))
        return Macros(kcal: (kcal / s).rounded(), protein: (p / s).rounded(), carbs: (c / s).rounded(),
                      fat: (f / s).rounded(), estimated: true)
    }

    // MARK: Helpers

    static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        let entities = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " ", "&lt;": "<", "&gt;": ">",
                        "&auml;": "ä", "&ouml;": "ö", "&uuml;": "ü", "&Auml;": "Ä", "&Ouml;": "Ö", "&Uuml;": "Ü", "&szlig;": "ß"]
        for (k, v) in entities { t = t.replacingOccurrences(of: k, with: v) }
        if let re = try? CachedRegex.get(pattern: "&#(\\d+);") {
            for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
                if let r = Range(m.range, in: t), let nr = Range(m.range(at: 1), in: t),
                   let code = UInt32(t[nr]), let sc = Unicode.Scalar(code) {
                    t.replaceSubrange(r, with: String(Character(sc)))
                }
            }
        }
        return t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
}

/// Display helpers for recipes.
public enum RecipeFormat {
    /// "1,5 EL", "400 g", "½", "2".
    public static func amount(_ a: Double, unit: String?) -> String {
        let fractions: [(Double, String)] = [(0.25, "¼"), (1.0 / 3, "⅓"), (0.5, "½"), (2.0 / 3, "⅔"), (0.75, "¾")]
        var s: String
        let whole = floor(a), frac = a - whole
        if let f = fractions.first(where: { abs($0.0 - frac) < 0.04 }), a < 10 {
            s = whole > 0 ? "\(Int(whole)) \(f.1)" : f.1
        } else if a >= 10 {
            s = "\(Int(a.rounded()))"
        } else {
            let r = (a * 10).rounded() / 10
            s = r == r.rounded() ? "\(Int(r))" : String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
        }
        if let unit, !unit.isEmpty { s += " " + unit }
        return s
    }

    /// "1 h 15 min" / "25 min".
    public static func duration(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60) h" + (minutes % 60 > 0 ? " \(minutes % 60) min" : "") : "\(minutes) min"
    }
}
