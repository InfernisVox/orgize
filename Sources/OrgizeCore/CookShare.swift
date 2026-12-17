import CryptoKit
import Foundation

// "Gemeinsam kochen": end-to-end encrypted cooking sessions shared by link.
// Wire format matches orgize-share/public/crypto.js:
//   blob = base64url( 12-byte nonce | AES-256-GCM ciphertext | 16-byte tag )  (= CryptoKit's `combined`)
//   plaintext = JSON event {t: "recipe" | "step" | "servings" | "hello" | "end", …, by}
// The key travels only in the link's #fragment, so the relay server never sees it.

public struct ShareSettings: Codable, Hashable, Sendable {
    /// Base address of the user's own relay (their Vercel project), e.g. https://orgize-share.vercel.app
    public var serverURL: String = ""
    /// Shown to friends next to ticks made in Orgize (optional, empty = nothing).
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
    /// "gewürfelt", "zimmerwarm" … (shown small under the name, like in Orgize).
    public var note: String?
}

/// How Orgize shows one step, so the web page can use the same three columns:
/// number · the ingredients it needs · what to do (as short lines, or the whole text).
public struct SharedStep: Codable, Hashable, Sendable {
    /// Indices into `SharedRecipe.ingredients`.
    public var ings: [Int]
    public var lines: [String]
    public var minutes: Int?
    public var passive: Bool?
}

public struct SharedRecipe: Codable, Hashable, Sendable {
    public var title: String
    public var servings: Int
    public var minutes: Int?
    public var ingredients: [SharedIngredient]
    public var steps: [String]
    /// Layout per step (same order as `steps`). Optional: older pages only read `steps`.
    public var stepDetails: [SharedStep]?

    /// Only what cooking together needs: no photo, no source link, no notes, no IDs.
    /// `bullets`: steps as short lines like Orgize shows them (off = whole text, „Schritte als ganzer Text“).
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
                       minutes: s.minutes, passive: s.passive == true ? true : nil)
        }
    }
}

public enum CookEvent: Equatable, Sendable {
    case recipe(SharedRecipe, done: [Bool], by: String)
    case step(index: Int, done: Bool, by: String)
    case servings(Int, by: String)
    /// Someone joined, or (with `was`) changed their name from `was` to `by`.
    case hello(by: String, was: String? = nil)
    case end
    case unknown

    public var by: String {
        switch self {
        case .recipe(_, _, let by), .step(_, _, let by), .servings(_, let by), .hello(let by, _): by
        case .end, .unknown: ""
        }
    }
}

extension CookEvent: Codable {
    enum CodingKeys: String, CodingKey { case t, recipe, done, i, n, by, was }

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
        case "hello":
            let was = String(((try? c.decodeIfPresent(String.self, forKey: .was)) ?? "").prefix(40))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            self = .hello(by: by, was: was.isEmpty || was == by ? nil : was)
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
        case .hello(let by, let was):
            try c.encode("hello", forKey: .t); try c.encode(by, forKey: .by); try c.encodeIfPresent(was, forKey: .was)
        case .end, .unknown:
            try c.encode("end", forKey: .t)
        }
    }
}

public enum CookShareCrypto {
    public enum Failure: Error { case badKey, badBlob }

    public static func newSessionID() -> String { Base64URL.encode(random(16)) }
    public static func newKey() -> String { Base64URL.encode(random(32)) }
    /// Secret that lets only this Orgize start and end sessions on the relay.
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
