import Foundation

/// Every feature of orguys that may connect to the internet. Nothing else in the app opens a connection.
public enum NetworkFeature: String, CaseIterable, Codable, Sendable, Identifiable {
    /// oauth2.googleapis.com and www.googleapis.com, only while the calendar is connected.
    case googleCalendar
    /// The recipe page the user pasted, and its photo.
    case recipeImport
    /// The user's own relay for „Gemeinsam kochen“, only during a session.
    case cookShare
    /// The open film catalogue Cinemeta (titles, ratings) and its covers, only for films the user looks up.
    case movies

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .googleCalendar: "Google Kalender"
        case .recipeImport: "Rezepte aus Links laden"
        case .cookShare: "Gemeinsam kochen und einkaufen"
        case .movies: "Filmsuche"
        }
    }

    public var detail: String {
        switch self {
        case .googleCalendar: "Termine lesen und Aufgaben eintragen. Nur oauth2.googleapis.com und www.googleapis.com."
        case .recipeImport: "Nur die Seite, deren Link du einfügst, und ihre Fotos. Nichts im lokalen Netz."
        case .cookShare: "Nur zur Adresse deines eigenen Vercel-Projekts und nur während du ein Rezept oder die Einkaufsliste teilst."
        case .movies: "Der Titel, den du suchst, und die IMDb-Nummer gefundener Filme gehen an den offenen Filmkatalog Cinemeta (strem.io). Cover kommen von metahub.space."
        }
    }

    public var symbol: String {
        switch self {
        case .googleCalendar: "calendar"
        case .recipeImport: "link"
        case .cookShare: "person.2.wave.2"
        case .movies: "film"
        }
    }

    /// Shown when a request was stopped because the feature is switched off.
    public var blockedMessage: String {
        "Internetzugriff für „\(label)“ ist ausgeschaltet. Erlaube ihn unter Einstellungen › Datenschutz."
    }
}

/// Which features may use the internet. Everything is off until the user allows it.
public struct NetworkSettings: Codable, Hashable, Sendable {
    public var googleCalendar = false
    public var recipeImport = false
    public var cookShare = false
    public var movies = false

    public init() {}

    public subscript(_ f: NetworkFeature) -> Bool {
        get {
            switch f {
            case .googleCalendar: googleCalendar
            case .recipeImport: recipeImport
            case .cookShare: cookShare
            case .movies: movies
            }
        }
        set {
            switch f {
            case .googleCalendar: googleCalendar = newValue
            case .recipeImport: recipeImport = newValue
            case .cookShare: cookShare = newValue
            case .movies: movies = newValue
            }
        }
    }

    public var anyAllowed: Bool { NetworkFeature.allCases.contains { self[$0] } }

    enum CodingKeys: String, CodingKey { case googleCalendar, recipeImport, cookShare, movies }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        googleCalendar = (try? c.decodeIfPresent(Bool.self, forKey: .googleCalendar)) ?? false
        recipeImport = (try? c.decodeIfPresent(Bool.self, forKey: .recipeImport)) ?? false
        cookShare = (try? c.decodeIfPresent(Bool.self, forKey: .cookShare)) ?? false
        movies = (try? c.decodeIfPresent(Bool.self, forKey: .movies)) ?? false
    }
}

/// The process-wide gate every network client asks right before it sends. Kept in sync with the saved settings
/// by the app; readable from any thread.
public enum NetworkPolicy {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var settings = NetworkSettings()

    public static func update(_ s: NetworkSettings) {
        lock.lock(); defer { lock.unlock() }
        settings = s
    }

    public static func allows(_ f: NetworkFeature) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return settings[f]
    }

    public struct Blocked: LocalizedError, Sendable {
        public let feature: NetworkFeature
        public var errorDescription: String? { feature.blockedMessage }
    }

    /// Throws `Blocked` when the feature may not use the internet.
    public static func check(_ f: NetworkFeature) throws {
        guard allows(f) else { throw Blocked(feature: f) }
    }
}
