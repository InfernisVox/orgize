import Foundation

/// Phone inbox via Apple Reminders: everything added to the list "Orgize" on the iPhone
/// (by hand or "Hey Siri, erinnere mich in Orgize an …") is picked up by the Mac app.
public struct ReminderSettings: Codable, Hashable, Sendable {
    public var enabled = false
    /// EventKit calendar identifier of the list.
    public var listID: String?
    public var listName = "Orgize"
    /// Tasks without a project name land here (nil: first project).
    public var targetProjectID: UUID?
    public var lastImport: Date?
    public var importedCount = 0
    /// Reminders already turned into tasks (in case marking them done fails). Capped.
    public var importedIDs: [String] = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        listID = try c.decodeIfPresent(String.self, forKey: .listID)
        listName = try c.decodeIfPresent(String.self, forKey: .listName) ?? "Orgize"
        targetProjectID = try c.decodeIfPresent(UUID.self, forKey: .targetProjectID)
        lastImport = try c.decodeIfPresent(Date.self, forKey: .lastImport)
        importedCount = try c.decodeIfPresent(Int.self, forKey: .importedCount) ?? 0
        importedIDs = try c.decodeIfPresent([String].self, forKey: .importedIDs) ?? []
    }

    public mutating func remember(_ id: String) {
        importedIDs.append(id)
        if importedIDs.count > 500 { importedIDs.removeFirst(importedIDs.count - 500) }
    }
}

/// What a reminder becomes in Orgize.
public enum ReminderInbound: Hashable, Sendable {
    case task(VoiceTask)
    case shopping([String])
}

public enum ReminderInbox {
    /// Turns one reminder into a task or shopping items.
    /// - priority: EventKit value (0 none, 1 = !!!, 1…4 high, 5 medium, 6…9 low).
    public static func interpret(title rawTitle: String, notes rawNotes: String?, due: Date?, dueHasTime: Bool,
                                 priority: Int, now: Date = Date(), knownPeople: [String] = [],
                                 projects: [String] = []) -> ReminderInbound? {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        if let items = shoppingItems(title) { return .shopping(items) }

        var v = VoiceTaskParser.parse(String(title.prefix(600)), now: now, knownPeople: knownPeople, projects: projects)
        if v.title.isEmpty { v.title = String(title.prefix(120)) }
        if let due { v.due = due }
        switch priority {
        case 1: v.priority = .urgent
        case 2...4: v.priority = .high
        case 6...9: v.priority = .low
        default: break
        }
        if let due, dueHasTime {
            v.notes.insert("um \(timeFormatter.string(from: due)) Uhr", at: 0)
        }
        let extra = (rawNotes ?? "").split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•*\t")) }
            .filter { !$0.isEmpty }
            .prefix(12)
            .map { String($0.prefix(300)) }
        v.notes += extra
        v.notes.append("Vom iPhone (Erinnerungen)")
        return .task(v)
    }

    /// "Einkauf: Milch, Eier" · "Kaufen: Schrauben" · "Milch und Eier kaufen" · "Milch zu kaufen".
    static func shoppingItems(_ title: String) -> [String]? {
        let lower = title.lowercased()
        var body: Substring?
        for prefix in ["einkaufsliste", "einkaufen", "einkauf", "kaufen", "besorgen"] where lower.hasPrefix(prefix) {
            let rest = title.dropFirst(prefix.count)
            if rest.isEmpty || rest.first == ":" || rest.first == " " || rest.first == "-" {
                body = rest.drop { ": -".contains($0) }
                break
            }
        }
        if body == nil {
            for suffix in [" zu kaufen", " kaufen", " besorgen", " einkaufen"] where lower.hasSuffix(suffix) {
                body = title.dropLast(suffix.count)
                break
            }
        }
        // "Milch und Eier" (Siri: „Füge Milch und Eier zu Orgize hinzu“): only known products, no verb.
        if body == nil {
            let parts = splitItems(Substring(title))
            if !parts.isEmpty, parts.count <= 12,
               parts.allSatisfy({ p in p.split(separator: " ").count <= 3 && Catalog.match(p.lowercased()) != nil }) {
                return parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }
            }
        }
        guard let body else { return nil }
        let items = splitItems(body)
        guard !items.isEmpty, items.count <= 30 else { return nil }
        // Capitalise like the shopping list does ("milch" → "Milch").
        return items.map { $0.prefix(1).uppercased() + $0.dropFirst() }
    }

    static func splitItems(_ body: Substring) -> [String] {
        String(body)
            .replacingOccurrences(of: #"\s+(und|&|sowie)\s+"#, with: ",", options: [.regularExpression, .caseInsensitive])
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.replacingOccurrences(of: #"^(noch |etwas |ein paar |neue |neuen )"#, with: "", options: .regularExpression) }
            .filter { !$0.isEmpty && $0.count <= 60 }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "HH:mm"
        return f
    }()
}
