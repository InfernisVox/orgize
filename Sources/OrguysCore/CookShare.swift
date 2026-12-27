import CryptoKit
import Foundation

// "Gemeinsam kochen": end-to-end encrypted cooking sessions shared by link.
// Wire format matches orgize-share/public/crypto.js:
//   blob = base64url( 12-byte nonce | AES-256-GCM ciphertext | 16-byte tag )  (= CryptoKit's `combined`)
//   plaintext = JSON event {t: "recipe" | "step" | "servings" | "timer" | "hello" | "end", …, by}
// The key travels only in the link's #fragment, so the relay server never sees it.

public struct ShareSettings: Codable, Hashable, Sendable {
    /// Base address of the user's own relay (their Vercel project), e.g. https://orgize-share.vercel.app
    public var serverURL: String = ""
    /// Shown to friends next to ticks made in orguys (optional, empty = nothing).
    public var displayName: String = ""

    public init() {}

    enum CodingKeys: String, CodingKey { case serverURL, displayName }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        serverURL = (try? c.decodeIfPresent(String.self, forKey: .serverURL)) ?? ""
        displayName = (try? c.decodeIfPresent(String.self, forKey: .displayName)) ?? ""
    }

    public var server: URL? { Self.normalizedServer(serverURL) }

    /// Accepts "orgize-share.vercel.app", "https://…/" etc. Only HTTPS on the default port, no credentials,
    /// no path. (Debug builds also accept plain HTTP to the loopback address, for the local test server.)
    public static func normalizedServer(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" ") else { return nil }
        if !t.contains("://") { t = "https://" + t }
        guard let c = URLComponents(string: t), let host = c.host?.lowercased(), !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.path.isEmpty || c.path == "/" else { return nil }
        let loopback = host == "127.0.0.1" || host == "localhost"
        switch c.scheme?.lowercased() {
        case "https":
            guard c.port == nil || c.port == 443, host.contains("."), !loopback else { return nil }
            return URL(string: "https://\(host)")
        case "http" where allowLoopbackHTTP && loopback:
            return URL(string: "http://\(host)\(c.port.map { ":\($0)" } ?? "")")
        default:
            return nil
        }
    }

    #if DEBUG
    public static let allowLoopbackHTTP = true
    #else
    public static let allowLoopbackHTTP = false
    #endif

    /// True when `url` points at exactly this server (same scheme, host and port), so requests can never leave it.
    public static func allows(_ url: URL?, server: URL) -> Bool {
        guard let url, url.user == nil, url.password == nil,
              url.scheme?.lowercased() == server.scheme?.lowercased(),
              url.host?.lowercased() == server.host?.lowercased(),
              url.port == server.port else { return false }
        return true
    }
}

public struct SharedIngredient: Codable, Hashable, Sendable {
    public var text: String
    public var amount: Double?
    public var unit: String
    public var name: String
    /// "gewürfelt", "zimmerwarm" … (shown small under the name, like in orguys).
    public var note: String?
}

/// How orguys shows one step, so the web page can use the same three columns:
/// number · the ingredients it needs · what to do (as short lines, or the whole text).
public struct SharedStep: Codable, Hashable, Sendable {
    /// Indices into `SharedRecipe.ingredients`.
    public var ings: [Int]
    public var lines: [String]
    public var minutes: Int?
    public var passive: Bool?
    /// Minutes for a timer, only when the step's text names a time itself ("20 Minuten backen").
    /// `minutes` may be an estimate for the timeline; this one never is.
    public var timer: Int?
}

public struct SharedRecipe: Codable, Hashable, Sendable {
    public var title: String
    public var servings: Int
    public var minutes: Int?
    public var ingredients: [SharedIngredient]
    public var steps: [String]
    /// Layout per step (same order as `steps`). Optional: older pages only read `steps`.
    public var stepDetails: [SharedStep]?
    /// English version of every text, translated on the Mac. Each friend picks German or English on the page.
    /// nil = German only (older orguys versions, or not asked for).
    public var en: SharedTranslation?
    /// The ingredient list with each ingredient once (indices into `ingredients`) and what it is for
    /// ("Päckchen, Glasur"), like orguys shows it. nil from older orguys versions: one line per ingredient.
    public var overview: [SharedTotal]?
    /// The parts of the method ("Päckchen", "Glasur", "Salat"), shown as dividers between the steps.
    public var sections: [StepSection]?
    /// Web page the recipe came from, linked below the title. nil without one or from older orguys versions.
    public var source: String?

    /// Only what cooking together needs: no photo, no notes, no IDs.
    /// `bullets`: steps as short lines like orguys shows them (off = whole text, „Schritte als ganzer Text“).
    public init(_ r: Recipe, bullets: Bool = true) {
        title = r.title
        servings = max(1, r.servings)
        minutes = r.totalMinutes ?? {
            let sum = (r.prepMinutes ?? 0) + (r.cookMinutes ?? 0)
            return sum > 0 ? sum : nil
        }()
        ingredients = r.ingredients.map {
            SharedIngredient(text: $0.text, amount: $0.amount, unit: $0.unit ?? "", name: $0.name,
                             note: $0.note.flatMap { $0.isEmpty ? nil : $0 })
        }
        steps = r.steps.map(\.text)
        let index = Dictionary(r.ingredients.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        stepDetails = r.steps.map { s in
            SharedStep(ings: (s.ingredientIDs ?? []).compactMap { index[$0] },
                       lines: bullets ? RecipeStructure.keywords(s.text) : [s.text],
                       minutes: s.minutes, passive: s.passive == true ? true : nil,
                       timer: RecipeStructure.timerMinutes(s.text))
        }
        overview = IngredientTotals.of(self).map { SharedTotal(ings: $0.indices, note: $0.note, condiment: $0.condiment ? true : nil) }
        let parts = RecipeStructure.sections(r)
        sections = parts.isEmpty ? nil : parts
        source = SafeFile.webURL(r.sourceURL)?.absoluteString
    }

    /// Heading of the part step `i` belongs to.
    public func section(at i: Int) -> StepSection? { sections?.last { $0.start <= i } }

    /// Every text a translation has to cover (title, ingredients, steps and their short lines), each once.
    public var translatableTexts: [String] {
        var seen = Set<String>(), out: [String] = []
        func add(_ t: String?) {
            guard let t, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, seen.insert(t).inserted else { return }
            out.append(t)
        }
        add(title)
        for i in ingredients { add(i.name); add(i.note); add(i.text) }
        overview?.forEach { add($0.note) }
        sections?.forEach { add($0.title) }
        steps.forEach(add)
        stepDetails?.forEach { $0.lines.forEach(add) }
        return out
    }

    /// The same recipe plus its English version, taken from `translations` (German → English) with units
    /// in English. Texts missing from the table stay German there. Amounts, layout and timers are shared.
    public func withEnglish(_ translations: [String: String]) -> SharedRecipe {
        func t(_ s: String) -> String { translations[s].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } ?? s }
        var r = self
        r.en = SharedTranslation(
            title: t(title),
            ingredients: ingredients.map {
                SharedTranslation.Ingredient(text: t($0.text), name: t($0.name), note: $0.note.map(t),
                                             unit: Self.englishUnit($0.unit, amount: $0.amount))
            },
            steps: steps.map(t),
            lines: stepDetails?.map { $0.lines.map(t) },
            overview: overview?.map { $0.note.map(t) },
            sections: sections?.map { t($0.title) })
        return r
    }

    /// "EL" → "tbsp", "Zehe" → "clove"/"cloves" … ; metric units and unknown ones stay.
    public static func englishUnit(_ unit: String, amount: Double?) -> String {
        let plural = (amount ?? 1) > 1
        switch unit.trimmingCharacters(in: .whitespaces).lowercased() {
        case "el", "esslöffel": return "tbsp"
        case "tl", "teelöffel": return "tsp"
        case "msp", "msp.", "messerspitze": return plural ? "pinches" : "pinch"
        case "prise", "prisen": return plural ? "pinches" : "pinch"
        case "zehe", "zehen": return plural ? "cloves" : "clove"
        case "bund": return plural ? "bunches" : "bunch"
        case "dose", "dosen": return plural ? "cans" : "can"
        case "packung", "pck", "pck.", "päckchen", "pkg": return plural ? "packs" : "pack"
        case "scheibe", "scheiben": return plural ? "slices" : "slice"
        case "becher": return plural ? "tubs" : "tub"
        case "glas", "gläser": return plural ? "jars" : "jar"
        case "tasse", "tassen": return plural ? "cups" : "cup"
        case "handvoll": return plural ? "handfuls" : "handful"
        case "zweig", "zweige": return plural ? "sprigs" : "sprig"
        case "blatt", "blätter": return plural ? "leaves" : "leaf"
        case "stück", "stk", "stk.": return ""
        case "stange", "stangen": return plural ? "stalks" : "stalk"
        case "kopf", "köpfe": return plural ? "heads" : "head"
        case "würfel": return plural ? "cubes" : "cube"
        case "schuss": return "dash"
        case "tropfen": return plural ? "drops" : "drop"
        default: return unit
        }
    }
}

/// The English texts of a `SharedRecipe`, in the same order as its ingredients and steps.
public struct SharedTranslation: Codable, Hashable, Sendable {
    public struct Ingredient: Codable, Hashable, Sendable {
        public var text: String
        public var name: String
        public var note: String?
        public var unit: String
    }
    public var title: String
    public var ingredients: [Ingredient]
    public var steps: [String]
    /// Short lines per step, like `SharedStep.lines`.
    public var lines: [[String]]?
    /// What each line of `SharedRecipe.overview` is for, same order.
    public var overview: [String?]? = nil
    /// Titles of `SharedRecipe.sections`, same order.
    public var sections: [String]? = nil
}

/// One line of the shared ingredient list: the ingredients it adds up and what they are for.
public struct SharedTotal: Codable, Hashable, Sendable {
    public var ings: [Int]
    public var note: String?
    /// Seasoning (salt, spices, oil …): listed after the real ingredients under its own heading.
    public var condiment: Bool?
    public init(ings: [Int], note: String?, condiment: Bool? = nil) { self.ings = ings; self.note = note; self.condiment = condiment }
}

/// A kitchen timer everybody in the session sees. It is sent once with the moment it ends, so all devices count
/// down to the same second; stopping or confirming it anywhere removes it everywhere.
public struct SharedTimer: Equatable, Sendable {
    /// Chosen by whoever starts it; a stopped one never comes back under the same id.
    public var id: String
    /// Index of the recipe step it belongs to; nil = a free timer.
    public var step: Int?
    public var title: String
    public var minutes: Double
    /// nil = stopped.
    public var end: Date?
    public init(id: String, step: Int? = nil, title: String = "", minutes: Double = 0, end: Date?) {
        self.id = id; self.step = step; self.title = title; self.minutes = minutes; self.end = end
    }

    public static let maxCount = 20
    public static func isID(_ s: String) -> Bool {
        (4...40).contains(s.count) && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}

public enum CookEvent: Equatable, Sendable {
    case recipe(SharedRecipe, done: [Bool], by: String)
    case step(index: Int, done: Bool, by: String)
    case servings(Int, by: String)
    case timer(SharedTimer, by: String)
    /// Someone joined, or (with `was`) changed their name from `was` to `by`.
    /// `ref` names their browser's sign-in (hash of its token), so orguys can remove them.
    case hello(by: String, was: String? = nil, ref: String? = nil)
    /// orguys removed `who` from the session (their sign-in no longer works).
    case leave(who: String, by: String)
    case end
    case unknown

    public var by: String {
        switch self {
        case .recipe(_, _, let by), .step(_, _, let by), .servings(_, let by), .timer(_, let by), .hello(let by, _, _), .leave(_, let by): by
        case .end, .unknown: ""
        }
    }
}

extension CookEvent: Codable {
    enum CodingKeys: String, CodingKey { case t, recipe, done, i, n, by, was, ref, who, k, title, end, min, off }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let by = String(((try? c.decodeIfPresent(String.self, forKey: .by)) ?? "").prefix(40))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        switch try c.decode(String.self, forKey: .t) {
        case "recipe":
            let r = try c.decode(SharedRecipe.self, forKey: .recipe)
            self = .recipe(r, done: (try? c.decodeIfPresent([Bool].self, forKey: .done)) ?? [], by: by)
        case "step":
            self = .step(index: try c.decode(Int.self, forKey: .i), done: (try? c.decode(Bool.self, forKey: .done)) ?? false, by: by)
        case "servings":
            self = .servings(try c.decode(Int.self, forKey: .n), by: by)
        case "timer":
            let k = (try? c.decode(String.self, forKey: .k)) ?? ""
            let off = (try? c.decodeIfPresent(Bool.self, forKey: .off)) ?? false
            let end = (try? c.decodeIfPresent(Double.self, forKey: .end)) ?? nil
            // A day at most in either direction, so a broken clock or a forged event cannot leave one running forever.
            let date = end.flatMap { $0.isFinite ? Date(timeIntervalSince1970: $0 / 1000) : nil }
            guard SharedTimer.isID(k), off || date.map({ abs($0.timeIntervalSinceNow) <= 25 * 3600 }) == true else { self = .unknown; return }
            let title = String(((try? c.decodeIfPresent(String.self, forKey: .title)) ?? "").prefix(60)).trimmingCharacters(in: .whitespacesAndNewlines)
            let min = (try? c.decodeIfPresent(Double.self, forKey: .min)) ?? 0
            self = .timer(SharedTimer(id: k, step: (try? c.decodeIfPresent(Int.self, forKey: .i)) ?? nil, title: title,
                                      minutes: Swift.max(0, Swift.min(24 * 60, min)), end: off ? nil : date), by: by)
        case "hello":
            let was = String(((try? c.decodeIfPresent(String.self, forKey: .was)) ?? "").prefix(40))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let ref = (try? c.decodeIfPresent(String.self, forKey: .ref)) ?? ""
            self = .hello(by: by, was: was.isEmpty || was == by ? nil : was,
                          ref: ref.count == 43 && Base64URL.decode(ref) != nil ? ref : nil)
        case "leave":
            let who = String(((try? c.decodeIfPresent(String.self, forKey: .who)) ?? "").prefix(40))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            self = who.isEmpty ? .unknown : .leave(who: who, by: by)
        case "end": self = .end
        default: self = .unknown
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .recipe(let r, let done, let by):
            try c.encode("recipe", forKey: .t); try c.encode(r, forKey: .recipe); try c.encode(done, forKey: .done); try c.encode(by, forKey: .by)
        case .step(let i, let done, let by):
            try c.encode("step", forKey: .t); try c.encode(i, forKey: .i); try c.encode(done, forKey: .done); try c.encode(by, forKey: .by)
        case .servings(let n, let by):
            try c.encode("servings", forKey: .t); try c.encode(n, forKey: .n); try c.encode(by, forKey: .by)
        case .timer(let t, let by):
            try c.encode("timer", forKey: .t); try c.encode(t.id, forKey: .k); try c.encode(by, forKey: .by)
            guard let end = t.end else { try c.encode(true, forKey: .off); break }
            try c.encodeIfPresent(t.step, forKey: .i)
            if !t.title.isEmpty { try c.encode(t.title, forKey: .title) }
            try c.encode((end.timeIntervalSince1970 * 1000).rounded(), forKey: .end); try c.encode(t.minutes, forKey: .min)
        case .hello(let by, let was, let ref):
            try c.encode("hello", forKey: .t); try c.encode(by, forKey: .by); try c.encodeIfPresent(was, forKey: .was)
            try c.encodeIfPresent(ref, forKey: .ref)
        case .leave(let who, let by):
            try c.encode("leave", forKey: .t); try c.encode(who, forKey: .who); try c.encode(by, forKey: .by)
        case .end, .unknown:
            try c.encode("end", forKey: .t)
        }
    }
}

public enum CookShareCrypto {
    public enum Failure: Error { case badKey, badBlob }

    public static func newSessionID() -> String { Base64URL.encode(random(16)) }
    public static func newKey() -> String { Base64URL.encode(random(32)) }
    /// Secret that lets only this orguys start and end sessions on the relay.
    public static func newOwnerSecret() -> String { Base64URL.encode(random(32)) }

    /// 6-digit password (uniform, from the system CSPRNG) that friends need to join; valid 30 minutes.
    public static func newPIN() -> String {
        var g = SystemRandomNumberGenerator()
        return String(format: "%06d", Int.random(in: 0..<1_000_000, using: &g))
    }

    /// "482913" → "482 913"
    public static func formatPIN(_ pin: String) -> String {
        pin.count == 6 ? "\(pin.prefix(3)) \(pin.suffix(3))" : pin
    }

    public static let pinLifetime: TimeInterval = 30 * 60

    public static func isSessionID(_ s: String) -> Bool {
        s.count == 22 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    public static func key(_ text: String) throws -> SymmetricKey {
        guard let d = Base64URL.decode(text), d.count == 32 else { throw Failure.badKey }
        return SymmetricKey(data: d)
    }

    public static func seal(_ event: CookEvent, key: SymmetricKey) throws -> String {
        let plain = try JSONEncoder().encode(event)
        guard let combined = try AES.GCM.seal(plain, using: key).combined else { throw Failure.badBlob }
        return Base64URL.encode(combined)
    }

    public static func open(_ blob: String, key: SymmetricKey) throws -> CookEvent {
        guard let d = Base64URL.decode(blob), d.count > 28 else { throw Failure.badBlob }
        let plain = try AES.GCM.open(try AES.GCM.SealedBox(combined: d), using: key)
        return try JSONDecoder().decode(CookEvent.self, from: plain)
    }

    /// https://server/k/<id>#<key>
    public static func link(server: URL, id: String, key: String) -> URL? {
        URL(string: "\(server.absoluteString)/k/\(id)#\(key)")
    }

    private static func random(_ n: Int) -> Data {
        var g = SystemRandomNumberGenerator()
        return Data((0..<n).map { _ in UInt8.random(in: 0...255, using: &g) })
    }
}

public enum Base64URL {
    public static func encode(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    public static func decode(_ s: String) -> Data? {
        guard s.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }
}

/// Every participant gets an animal as picture, the same on Mac and phone.
/// New participants get a random name like "Flinker Fuchs"; its animal is their picture.
/// Other names fall back to an animal derived from the name. Same tables as orgize-share/public/crypto.js.
public enum ShareAvatar {
    public static let animals = ["🐸", "🐭", "🦊", "🐼", "🐨", "🐯", "🦁", "🐮", "🐷", "🐵", "🐧", "🐙", "🦉", "🐢", "🦔", "🐰"]

    /// (name, emoji, gender: m/f/n)
    public static let creatures: [(String, String, Character)] = [
        ("Fuchs", "🦊", "m"), ("Panda", "🐼", "m"), ("Koala", "🐨", "m"), ("Tiger", "🐯", "m"), ("Löwe", "🦁", "m"),
        ("Frosch", "🐸", "m"), ("Maus", "🐭", "f"), ("Kuh", "🐮", "f"), ("Schwein", "🐷", "n"), ("Affe", "🐵", "m"),
        ("Pinguin", "🐧", "m"), ("Oktopus", "🐙", "m"), ("Eule", "🦉", "f"), ("Schildkröte", "🐢", "f"), ("Igel", "🦔", "m"),
        ("Hase", "🐰", "m"), ("Bär", "🐻", "m"), ("Otter", "🦦", "m"), ("Waschbär", "🦝", "m"), ("Faultier", "🦥", "n"),
        ("Einhorn", "🦄", "n"), ("Biene", "🐝", "f"), ("Wal", "🐳", "m"), ("Flamingo", "🦩", "m"),
    ]
    public static let adjectives = ["Flink", "Mutig", "Fröhlich", "Schlau", "Wild", "Sanft", "Hungrig", "Kühn", "Munter",
                                    "Gemütlich", "Frech", "Tapfer", "Neugierig", "Flauschig", "Eifrig", "Verschmitzt"]

    /// "Flinker Fuchs", "Hungrige Maus", "Gemütliches Faultier"; avoids names in `taken`.
    public static func randomName(avoiding taken: [String] = []) -> String {
        var g = SystemRandomNumberGenerator()
        for _ in 0..<40 {
            let (animal, _, gender) = creatures.randomElement(using: &g)!
            let adj = adjectives.randomElement(using: &g)!
            let name = adj + (gender == "m" ? "er" : gender == "f" ? "e" : "es") + " " + animal
            if !taken.contains(name) { return name }
        }
        return "Koch \(Int.random(in: 10...99, using: &g))"
    }

    public static func emoji(for name: String) -> String {
        let last = name.split(separator: " ").last.map { $0.lowercased() } ?? ""
        if let c = creatures.first(where: { $0.0.lowercased() == last }) { return c.1 }
        var h: UInt32 = 2166136261
        for b in name.lowercased().utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        return animals[Int(h % UInt32(animals.count))]
    }
}
