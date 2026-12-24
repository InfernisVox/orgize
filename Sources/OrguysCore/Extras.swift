import Foundation

/// Small step inside a task, without a node of its own.
public struct ChecklistItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var done: Bool
    public init(id: UUID = UUID(), title: String, done: Bool = false) { self.id = id; self.title = title; self.done = done }
}

/// A file stored in the attachments folder (a copy, so the original may move).
public struct Attachment: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// File name in the attachments folder.
    public var file: String
    /// Original name, shown to the user.
    public var name: String
    public init(id: UUID = UUID(), file: String, name: String) { self.id = id; self.file = file; self.name = name }
    public var isImage: Bool { ["png", "jpg", "jpeg", "heic", "gif", "tiff", "webp"].contains((file as NSString).pathExtension.lowercased()) }
}

/// A named combination of filters for board and list.
public struct SavedFilter: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var filter: TaskFilter
    public init(id: UUID = UUID(), name: String, filter: TaskFilter) { self.id = id; self.name = name; self.filter = filter }
}

public struct TrashedNote: Codable, Identifiable, Hashable, Sendable {
    public var note: Note
    public var deletedAt: Date
    public var id: UUID { note.id }
    public init(note: Note, deletedAt: Date = Date()) { self.note = note; self.deletedAt = deletedAt }
    public static let days = 30
}

public struct NotificationSettings: Codable, Hashable, Sendable {
    public var enabled = false
    /// Hour of the day for tasks without a time.
    public var hour = 9
    public var tasks = true
    /// Minutes before a planned time slot.
    public var slotLead = 10
    public var events = true
    public var eventLead = 10
    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? false
        hour = min(max((try? c.decode(Int.self, forKey: .hour)) ?? 9, 0), 23)
        tasks = (try? c.decode(Bool.self, forKey: .tasks)) ?? true
        slotLead = min(max((try? c.decode(Int.self, forKey: .slotLead)) ?? 10, 0), 240)
        events = (try? c.decode(Bool.self, forKey: .events)) ?? true
        eventLead = min(max((try? c.decode(Int.self, forKey: .eventLead)) ?? 10, 0), 240)
    }
}

// MARK: - Meal plan and pantry

public struct MealPlanEntry: Codable, Identifiable, Hashable, Sendable {
    public enum Meal: String, Codable, CaseIterable, Identifiable, Sendable {
        case breakfast, lunch, dinner
        public var id: String { rawValue }
        public var label: String { switch self { case .breakfast: "Frühstück"; case .lunch: "Mittag"; case .dinner: "Abend" } }
    }
    public var id: UUID
    public var day: Date
    public var meal: Meal
    public var recipeID: UUID?
    /// Free text when no recipe is behind it ("Reste").
    public var title: String?
    public var servings: Int
    public init(id: UUID = UUID(), day: Date, meal: Meal, recipeID: UUID? = nil, title: String? = nil, servings: Int = 2) {
        self.id = id; self.day = Cal.day(day); self.meal = meal; self.recipeID = recipeID; self.title = title; self.servings = max(1, servings)
    }
}

public struct PantryItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var emoji: String
    public var amount: String?
    public var expires: Date?
    public init(id: UUID = UUID(), name: String, emoji: String, amount: String? = nil, expires: Date? = nil) {
        self.id = id; self.name = name; self.emoji = emoji; self.amount = amount; self.expires = expires
    }
    public func daysLeft(now: Date = Date()) -> Int? { expires.map { Cal.days(from: now, to: $0) } }
    /// Same product? "Tomaten" covers "Tomate", but "Salz" does not cover "Salzstangen".
    public func covers(_ ingredient: String) -> Bool { Self.key(name) == Self.key(ingredient) }
    static func key(_ s: String) -> String {
        var k = s.lowercased().trimmingCharacters(in: .whitespaces)
        for e in ["en", "n", "e"] where k.count > e.count + 3 && k.hasSuffix(e) { k = String(k.dropLast(e.count)); break }
        return k
    }
}

// MARK: - Quantities on the shopping list

public struct Quantity: Codable, Hashable, Sendable {
    public var amount: Double
    public var unit: String
    public init(_ amount: Double, _ unit: String = "") { self.amount = amount; self.unit = unit }

    static let units: [String: (String, Double)] = [
        "g": ("g", 1), "gramm": ("g", 1), "kg": ("g", 1000), "kilo": ("g", 1000), "ml": ("ml", 1), "l": ("ml", 1000), "liter": ("ml", 1000),
        "cl": ("ml", 10), "el": ("EL", 1), "tl": ("TL", 1), "prise": ("Prise", 1), "prisen": ("Prise", 1), "bund": ("Bund", 1),
        "pck": ("Pck.", 1), "pck.": ("Pck.", 1), "packung": ("Pck.", 1), "packungen": ("Pck.", 1), "päckchen": ("Pck.", 1),
        "dose": ("Dose", 1), "dosen": ("Dose", 1), "glas": ("Glas", 1), "gläser": ("Glas", 1), "flasche": ("Flasche", 1), "flaschen": ("Flasche", 1),
        "stück": ("", 1), "stk": ("", 1), "stk.": ("", 1), "x": ("", 1), "zehe": ("Zehe", 1), "zehen": ("Zehe", 1),
        "scheibe": ("Scheibe", 1), "scheiben": ("Scheibe", 1), "becher": ("Becher", 1), "tüte": ("Tüte", 1), "tüten": ("Tüte", 1), "kiste": ("Kiste", 1), "kisten": ("Kiste", 1),
    ]
    /// Smallest common unit, so 1 kg and 200 g add up.
    var base: Quantity {
        guard let (u, f) = Self.units[unit.lowercased()] else { return self }
        return Quantity(amount * f, u)
    }
    public var label: String {
        func n(_ d: Double) -> String {
            let r = (d * 100).rounded() / 100
            return r == r.rounded() ? String(Int(r)) : String(r).replacingOccurrences(of: ".", with: ",")
        }
        if unit == "g", amount >= 1000 { return n(amount / 1000) + " kg" }
        if unit == "ml", amount >= 1000 { return n(amount / 1000) + " l" }
        return unit.isEmpty ? n(amount) + "×" : n(amount) + " " + unit
    }
    /// Adds amounts of the same kind, keeps different kinds next to each other.
    public static func adding(_ q: Quantity, to list: [Quantity]) -> [Quantity] {
        var out = list.map(\.base)
        let b = q.base
        if let i = out.firstIndex(where: { $0.unit.lowercased() == b.unit.lowercased() }) { out[i].amount += b.amount } else { out.append(b) }
        return out
    }
    public static func label(_ list: [Quantity]) -> String? { list.isEmpty ? nil : list.map(\.label).joined(separator: " + ") }

    /// Back from a label: "3×", "500 g + 2 Dosen". Nil when it is just text.
    public static func list(from label: String) -> [Quantity]? {
        var out: [Quantity] = []
        for part in label.components(separatedBy: " + ") {
            let p = part.trimmingCharacters(in: .whitespaces)
            if p.hasSuffix("×"), let n = Double(p.dropLast().replacingOccurrences(of: ",", with: ".")), n > 0, n < 100_000 { out.append(Quantity(n)); continue }
            guard case (let q?, "x") = split(p + " x"), !q.unit.isEmpty else { return nil }
            out.append(q)
        }
        return out.isEmpty ? nil : out
    }

    /// "2 l Milch" → 2 l, Milch. "7 Up" and "3-Korn-Brot" keep their number only when nothing would be left.
    public static func split(_ text: String) -> (Quantity?, String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let re = try? NSRegularExpression(pattern: #"^(\d+(?:[.,]\d+)?)\s*([\p{L}]+\.?)?\s*(.*)$"#),
              let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return (nil, t) }
        func g(_ i: Int) -> String { Range(m.range(at: i), in: t).map { String(t[$0]) } ?? "" }
        guard let n = Double(g(1).replacingOccurrences(of: ",", with: ".")), n > 0, n < 100_000 else { return (nil, t) }
        let word = g(2), rest = g(3).trimmingCharacters(in: .whitespaces)
        if units[word.lowercased()] != nil, !rest.isEmpty { return (Quantity(n, word), rest) }
        guard !word.isEmpty, g(1).count <= 3, t.dropFirst(g(1).count).first == " " else { return (nil, t) }
        return (Quantity(n), (word + " " + rest).trimmingCharacters(in: .whitespaces))
    }
}

// MARK: - Video calls

public enum MeetingLink {
    static let hosts = ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com", "meet.jit.si"]
    /// First video call address in a text. Only HTTPS and only known services, so a calendar invite
    /// cannot put any other page behind "Beitreten".
    public static func find(in texts: [String?]) -> URL? {
        for t in texts.compactMap({ $0 }) {
            guard let re = try? NSRegularExpression(pattern: #"https://[^\s<>"']+"#, options: .caseInsensitive) else { return nil }
            for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
                guard let r = Range(m.range, in: t) else { continue }
                let s = String(t[r]).replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: CharacterSet(charactersIn: ".,;)]"))
                if let u = URL(string: s), accepts(u) { return u }
            }
        }
        return nil
    }
    public static func accepts(_ u: URL) -> Bool {
        guard u.scheme?.lowercased() == "https", u.user == nil, u.password == nil, let h = u.host?.lowercased() else { return false }
        return hosts.contains { h == $0 || h.hasSuffix("." + $0) }
    }
}

public extension CalendarEvent {
    var meetingURL: URL? { MeetingLink.find(in: [link, location, details]) }
}

// MARK: - Critical path

public enum CriticalPath {
    /// The chain that decides when the plan ends: from the last linked task back, always to the predecessor that
    /// finishes last. Free days in between do not break it, since plans here rarely follow each other day by day.
    public static func compute(_ data: AppData) -> Set<UUID> {
        let parents = Set(data.tasks.compactMap(\.parentID))
        let items = data.tasks.filter { $0.archivedAt == nil && $0.interval != nil }
        let by = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let deps = data.dependencies.filter { by[$0.from] != nil && by[$0.to] != nil }
        guard !deps.isEmpty else { return [] }
        let linked = Set(deps.flatMap { [$0.from, $0.to] })
        let relevant = items.filter { linked.contains($0.id) || !parents.contains($0.id) }
        guard let end = relevant.filter({ linked.contains($0.id) }).compactMap({ $0.interval?.end }).max() else { return [] }
        var out: Set<UUID> = [], queue = items.filter { linked.contains($0.id) && $0.interval!.end == end }.map(\.id)
        while let id = queue.popLast() {
            guard out.insert(id).inserted, let start = by[id]?.interval?.start else { continue }
            let before = deps.filter { $0.to == id }.compactMap { by[$0.from] }
            guard let latest = before.compactMap({ $0.interval?.end }).max() else { continue }
            queue += before.filter { $0.interval!.end == latest }.map(\.id)
        }
        return out.count > 1 ? out : []
    }
}

// MARK: - Links between notes

public enum NoteLinks {
    /// Titles written as [[Titel]] in a note.
    public static func targets(in body: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"\[\[([^\[\]\n]+)\]\]"#) else { return [] }
        return re.matches(in: body, range: NSRange(body.startIndex..., in: body)).compactMap { m in
            Range(m.range(at: 1), in: body).map { body[$0].trimmingCharacters(in: .whitespaces) }
        }
    }
    static func same(_ a: String, _ b: String) -> Bool { a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    public static func note(titled t: String, in notes: [Note]) -> Note? { notes.first { same($0.title, t) } }
    public static func backlinks(to note: Note, in notes: [Note]) -> [Note] {
        notes.filter { n in n.id != note.id && targets(in: n.body).contains { same($0, note.title) } }
    }
    /// Renaming a note's first line keeps the links that point to it.
    public static func renaming(_ old: String, to new: String, in body: String) -> String {
        var out = body
        for t in Set(targets(in: body)) where same(t, old) { out = out.replacingOccurrences(of: "[[\(t)]]", with: "[[\(new)]]") }
        return out
    }
}
