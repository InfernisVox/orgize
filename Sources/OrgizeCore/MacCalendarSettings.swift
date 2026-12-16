import Foundation

/// Calendars that macOS itself knows (Apple Kalender: iCloud, Outlook/Exchange, Google, CalDAV, subscriptions).
/// Orgize only reads them locally through EventKit; it makes no network connection for this.
public struct MacCalendarSettings: Codable, Hashable, Sendable {
    public var enabled = false
    /// EventKit calendar identifiers to read.
    public var readCalendarIDs: [String] = []
    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        readCalendarIDs = ((try? c.decodeIfPresent([String].self, forKey: .readCalendarIDs)) ?? nil) ?? []
    }

    /// Prefix of event ids that come from macOS calendars (Google events keep their own ids).
    public static let idPrefix = "ek:"
}

public extension AppData {
    /// The user's own name for a Google event colour ("Uni", "Sport" …), else Google's standard name.
    func colorName(_ id: String) -> String {
        if let n = colorNames[id], !n.isEmpty { return n }
        return GoogleEventColor.byID(id).name
    }
}
