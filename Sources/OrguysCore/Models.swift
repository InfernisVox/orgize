import Foundation

// MARK: - Enums

public enum TaskKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case task, milestone, presentation, appointment, review, deadline, phase

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .task: "Aufgabe"
        case .milestone: "Meilenstein"
        case .presentation: "Präsentation"
        case .appointment: "Termin"
        case .review: "Review"
        case .deadline: "Abgabe"
        case .phase: "Phase"
        }
    }

    public var symbol: String {
        switch self {
        case .task: "square.fill"
        case .milestone: "diamond.fill"
        case .presentation: "diamond.fill"
        case .appointment: "circle.fill"
        case .review: "eye.fill"
        case .deadline: "flag.fill"
        case .phase: "rectangle.split.3x1.fill"
        }
    }

    /// Point-in-time items are drawn as markers (diamond / circle) on the timeline.
    public var isMarker: Bool { self == .milestone || self == .presentation }
}

public enum TaskStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case todo, doing, done
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .todo: "Offen"
        case .doing: "In Arbeit"
        case .done: "Erledigt"
        }
    }
}

public enum Priority: Int, Codable, CaseIterable, Identifiable, Comparable, Sendable {
    case low = 0, normal = 1, high = 2, urgent = 3
    public var id: Int { rawValue }
    public var label: String {
        switch self {
        case .low: "Niedrig"
        case .normal: "Normal"
        case .high: "Hoch"
        case .urgent: "Dringend"
        }
    }
    public var short: String {
        switch self {
        case .low: "Niedrig"
        case .normal: "Normal"
        case .high: "Hoch"
        case .urgent: "Dringend"
        }
    }
    public static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
}

// MARK: - Entities

public struct Point: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct Person: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Index into the avatar palette.
    public var colorIndex: Int

    public init(id: UUID = UUID(), name: String, colorIndex: Int) {
        self.id = id
        self.name = name
        self.colorIndex = colorIndex
    }

    public var monogram: String {
        let parts = name.split(whereSeparator: { $0 == " " || $0 == "-" }).filter { !$0.isEmpty }
        if parts.count >= 2, let a = parts.first?.first, let b = parts.last?.first {
            return "\(a)\(b)".uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }
}

public struct TaskItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var notes: String
    public var kind: TaskKind
    public var status: TaskStatus
    public var priority: Priority
    /// Containing task ("Subtask von").
    public var parentID: UUID?
    /// Position on the node board (world coordinates).
    public var position: Point
    /// Timebox. Dates are stored as start-of-day; `end` is inclusive.
    public var start: Date?
    public var end: Date?
    /// Estimated effort in hours (optional).
    public var estimateHours: Double?
    public var people: [UUID]
    /// Pinned as "current task" for menu bar + widget.
    public var isFocus: Bool
    public var exportToCalendar: Bool
    public var googleEventID: String?
    /// Fingerprint of the last version exported to Google, to skip unchanged events.
    public var exportedFingerprint: String?
    public var createdAt: Date
    public var completedAt: Date?
    public var sortIndex: Int
    /// Note this task was created from (Notizen ↔ Board).
    public var noteID: UUID?
    /// Project the task belongs to (subtasks follow their parent).
    public var projectID: UUID? = nil
    /// Google event this task was pasted from; its dates follow the event on every sync.
    public var sourceEventID: String? = nil
    /// Own Google colour ("1"…"11", named by the user, e.g. "Master"); overrides the project colour
    /// in the Gantt and on export. Subtasks inherit it.
    public var googleColorID: String? = nil
    /// Labelled frame on the board this task sits in.
    public var groupID: UUID? = nil
    /// Moved into its project's archive (hidden on the board, see TaskArchive).
    public var archivedAt: Date? = nil
    /// Last taken out of the archive; the ten days until it is archived again count from here.
    public var unarchivedAt: Date? = nil
    /// Planned time on one day (hobby projects get these suggested); exported as a timed event.
    public var slot: TimeSlot? = nil
    /// Names said or typed for this task that are not in the people list. Never added silently:
    /// the details ask whether each becomes a person.
    public var pendingPeople: [String]? = nil
    /// Comes back after it is ticked off ("jeden Montag").
    public var recurrence: Recurrence? = nil
    /// "Irgendwann": an idea without a date; stays out of suggestions and counts.
    public var isSomeday: Bool? = nil
    public var checklist: [ChecklistItem]? = nil
    public var attachments: [Attachment]? = nil
    /// "Später" in a notification: remind again at this time.
    public var snoozedUntil: Date? = nil
    /// Dates of the original plan ("Plan festhalten"), drawn behind the bar in the Gantt.
    public var baselineStart: Date? = nil
    public var baselineEnd: Date? = nil
    /// Minutes counted by the focus timer.
    public var trackedMinutes: Int? = nil
    /// "Kurzbeschreibung": one or two sentences shown right on the node, unlike the longer notes.
    public var summary: String? = nil
    public var links: [TaskLink]? = nil

    public init(
        id: UUID = UUID(),
        title: String,
        notes: String = "",
        kind: TaskKind = .task,
        status: TaskStatus = .todo,
        priority: Priority = .normal,
        parentID: UUID? = nil,
        position: Point = Point(x: 0, y: 0),
        start: Date? = nil,
        end: Date? = nil,
        estimateHours: Double? = nil,
        people: [UUID] = [],
        isFocus: Bool = false,
        exportToCalendar: Bool = false,
        createdAt: Date = Date(),
        sortIndex: Int = 0
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.kind = kind
        self.status = status
        self.priority = priority
        self.parentID = parentID
        self.position = position
        self.start = start
        self.end = end
        self.estimateHours = estimateHours
        self.people = people
        self.isFocus = isFocus
        self.exportToCalendar = exportToCalendar
        self.googleEventID = nil
        self.exportedFingerprint = nil
        self.createdAt = createdAt
        self.completedAt = nil
        self.sortIndex = sortIndex
    }

    public var isDone: Bool { status == .done }

    /// Effective timebox: markers collapse to one day, a single date expands to one day.
    public var interval: (start: Date, end: Date)? {
        switch (start, end) {
        case let (s?, e?): return (min(s, e), max(s, e))
        case let (s?, nil): return (s, s)
        case let (nil, e?): return (e, e)
        default: return nil
        }
    }

    /// Content fingerprint for calendar export.
    public var exportFingerprint: String {
        let f = ISO8601DateFormatter()
        // exportText equals the notes without summary and links, so events exported earlier stay untouched.
        return [title, exportText, kind.rawValue, status.rawValue,
                start.map(f.string) ?? "-", end.map(f.string) ?? "-",
                slot.map { f.string(from: $0.start) + "+\($0.minutes)" } ?? "-"].joined(separator: "|")
    }
}

/// "from" must be finished before "to" can start.
public struct Dependency: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var from: UUID
    public var to: UUID
    public init(id: UUID = UUID(), from: UUID, to: UUID) {
        self.id = id
        self.from = from
        self.to = to
    }
}

/// Read-only copy of a Google Calendar event.
public struct CalendarEvent: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var calendarID: String
    public var title: String
    public var start: Date
    /// Exclusive end.
    public var end: Date
    public var isAllDay: Bool
    public var colorHex: String?
    /// True for events orguys itself exported (they are not shown twice).
    public var isFromOrgize: Bool
    /// Google event colour id ("1"…"11"), nil = calendar colour. Links events to projects.
    public var colorID: String? = nil
    public var location: String? = nil
    public var details: String? = nil
    /// Address of the video call, if the calendar names one.
    public var link: String? = nil

    public init(id: String, calendarID: String, title: String, start: Date, end: Date,
                isAllDay: Bool, colorHex: String?, isFromOrgize: Bool,
                colorID: String? = nil, location: String? = nil, details: String? = nil) {
        self.colorID = colorID
        self.location = location
        self.details = details
        self.id = id
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.colorHex = colorHex
        self.isFromOrgize = isFromOrgize
    }
}

public struct GoogleCalendarInfo: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var colorHex: String?
    public var isPrimary: Bool
    public var canWrite: Bool
    public init(id: String, name: String, colorHex: String?, isPrimary: Bool, canWrite: Bool) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.isPrimary = isPrimary
        self.canWrite = canWrite
    }
}

public struct CalendarSettings: Codable, Hashable, Sendable {
    /// OAuth client ID of a "Desktop app" client from Google Cloud Console.
    public var clientID: String = ""
    public var isConnected: Bool = false
    public var accountHint: String = ""
    public var calendars: [GoogleCalendarInfo] = []
    /// Calendars whose events are read into orguys.
    public var readCalendarIDs: [String] = []
    /// Calendar that exported tasks are written to.
    public var exportCalendarID: String = "primary"
    /// Google event color id ("1"..."11").
    public var exportColorID: String = "5"
    public var autoExport: Bool = true
    public var lastSync: Date?
    /// Google event ids that should be deleted on the next sync.
    public var pendingDeletes: [String] = []

    public init() {}
}

public struct BoardViewport: Codable, Hashable, Sendable {
    public var offsetX: Double = 0
    public var offsetY: Double = 0
    public var zoom: Double = 1
    public init() {}
}

public struct AppData: Codable, Sendable {
    public var version: Int = 1
    public var tasks: [TaskItem] = []
    public var dependencies: [Dependency] = []
    public var people: [Person] = []
    public var events: [CalendarEvent] = []
    public var calendar = CalendarSettings()
    public var viewport = BoardViewport()
    public var showFocusInMenuBar: Bool = true
    public var notes: [Note] = []
    public var shopping: [ShoppingItem] = []
    public var quickNotes: [QuickNote] = QuickNote.defaults
    /// Note that receives captures from Spotlight and the island.
    public var inboxNoteID: UUID?
    public var islandEnabled: Bool = true
    /// Refine note suggestions with the on-device Apple Intelligence model (off by default: costs CPU/GPU).
    public var useAppleIntelligence: Bool = false
    public var projects: [Project] = []
    public var recipes: [Recipe] = []
    /// iPhone inbox through the Reminders list "orguys".
    public var reminders = ReminderSettings()
    public var share = ShareSettings()
    public var island = IslandSettings()
    /// Calendar events the user chose to show in the Gantt chart (none by default).
    public var ganttEventIDs: [String] = []
    public var macCalendars = MacCalendarSettings()
    /// Recipes in other languages are translated to German on this Mac.
    public var translateRecipes: Bool = true
    /// Own names for Google's eleven event colours (Google's API does not hand out the labels set there).
    public var colorNames: [String: String] = [:]
    /// Frames around nodes and saved task blocks on the board.
    public var groups: [TaskGroup] = []
    public var presets: [TaskPreset] = []
    /// Receipts for the tax return; the files themselves are in the receipts folder.
    public var receipts: [Receipt] = []
    /// Which features may use the internet (all off until allowed).
    public var network = NetworkSettings()
    public var savedFilters: [SavedFilter] = []
    /// Deleted notes, kept for 30 days.
    public var trashedNotes: [TrashedNote] = []
    public var notifications = NotificationSettings()
    public var backup = BackupSettings()
    /// Federal state whose holidays count.
    public var holidayState: GermanState = .bw
    public var mealPlan: [MealPlanEntry] = []
    public var pantry: [PantryItem] = []
    /// Whole projects to start again with all tasks and relative dates.
    public var templates: [ProjectTemplate] = []
    /// Receipts are only shown after Touch ID or the Mac's password.
    public var receiptsLocked = false
    /// Glücksrad: own lists and what was drawn last.
    public var wheel = WheelState()
    /// Film watchlist, seen films included.
    public var movies: [Movie] = []

    public init() {}

    enum CodingKeys: String, CodingKey {
        case version, tasks, dependencies, people, events, calendar, viewport, showFocusInMenuBar
        case notes, shopping, quickNotes, inboxNoteID, islandEnabled, useAppleIntelligence
        case projects, recipes, reminders, share, island, ganttEventIDs, macCalendars, translateRecipes, colorNames, groups, presets, network, receipts
        case savedFilters, trashedNotes, notifications, backup, holidayState, mealPlan, pantry, templates, receiptsLocked, wheel, movies
    }

    // Tolerant decoding so new fields never break old data files.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        tasks = try c.decodeIfPresent([TaskItem].self, forKey: .tasks) ?? []
        dependencies = try c.decodeIfPresent([Dependency].self, forKey: .dependencies) ?? []
        people = try c.decodeIfPresent([Person].self, forKey: .people) ?? []
        events = try c.decodeIfPresent([CalendarEvent].self, forKey: .events) ?? []
        calendar = try c.decodeIfPresent(CalendarSettings.self, forKey: .calendar) ?? CalendarSettings()
        viewport = try c.decodeIfPresent(BoardViewport.self, forKey: .viewport) ?? BoardViewport()
        showFocusInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showFocusInMenuBar) ?? true
        notes = try c.decodeIfPresent([Note].self, forKey: .notes) ?? []
        shopping = try c.decodeIfPresent([ShoppingItem].self, forKey: .shopping) ?? []
        quickNotes = try c.decodeIfPresent([QuickNote].self, forKey: .quickNotes) ?? QuickNote.defaults
        if quickNotes.count < 4 { quickNotes = QuickNote.defaults }
        inboxNoteID = try c.decodeIfPresent(UUID.self, forKey: .inboxNoteID)
        islandEnabled = try c.decodeIfPresent(Bool.self, forKey: .islandEnabled) ?? true
        useAppleIntelligence = try c.decodeIfPresent(Bool.self, forKey: .useAppleIntelligence) ?? false
        projects = try c.decodeIfPresent([Project].self, forKey: .projects) ?? []
        recipes = try c.decodeIfPresent([Recipe].self, forKey: .recipes) ?? []
        reminders = try c.decodeIfPresent(ReminderSettings.self, forKey: .reminders) ?? ReminderSettings()
        share = (try? c.decodeIfPresent(ShareSettings.self, forKey: .share)) ?? ShareSettings()
        island = (try? c.decodeIfPresent(IslandSettings.self, forKey: .island)) ?? IslandSettings()
        ganttEventIDs = (try? c.decodeIfPresent([String].self, forKey: .ganttEventIDs)) ?? []
        macCalendars = (try? c.decodeIfPresent(MacCalendarSettings.self, forKey: .macCalendars)) ?? MacCalendarSettings()
        translateRecipes = (try? c.decodeIfPresent(Bool.self, forKey: .translateRecipes)) ?? true
        colorNames = (try? c.decodeIfPresent([String: String].self, forKey: .colorNames)) ?? [:]
        groups = (try? c.decodeIfPresent([TaskGroup].self, forKey: .groups)) ?? []
        presets = (try? c.decodeIfPresent([TaskPreset].self, forKey: .presets)) ?? []
        receipts = (try? c.decodeIfPresent([Receipt].self, forKey: .receipts)) ?? []
        savedFilters = (try? c.decodeIfPresent([SavedFilter].self, forKey: .savedFilters)) ?? []
        trashedNotes = (try? c.decodeIfPresent([TrashedNote].self, forKey: .trashedNotes)) ?? []
        notifications = (try? c.decodeIfPresent(NotificationSettings.self, forKey: .notifications)) ?? NotificationSettings()
        backup = (try? c.decodeIfPresent(BackupSettings.self, forKey: .backup)) ?? BackupSettings()
        holidayState = (try? c.decodeIfPresent(GermanState.self, forKey: .holidayState)) ?? .bw
        mealPlan = (try? c.decodeIfPresent([MealPlanEntry].self, forKey: .mealPlan)) ?? []
        pantry = (try? c.decodeIfPresent([PantryItem].self, forKey: .pantry)) ?? []
        templates = (try? c.decodeIfPresent([ProjectTemplate].self, forKey: .templates)) ?? []
        receiptsLocked = (try? c.decodeIfPresent(Bool.self, forKey: .receiptsLocked)) ?? false
        wheel = (try? c.decodeIfPresent(WheelState.self, forKey: .wheel)) ?? WheelState()
        movies = (try? c.decodeIfPresent([Movie].self, forKey: .movies)) ?? []
        if let n = try? c.decodeIfPresent(NetworkSettings.self, forKey: .network) {
            network = n
        } else {
            // Files from before the switch: what was already set up stays allowed, everything else is off.
            network.googleCalendar = calendar.isConnected
            network.cookShare = !share.serverURL.trimmingCharacters(in: .whitespaces).isEmpty
        }
        migrateProjects()
        mergeDuplicatePeople()
    }

    /// Every task belongs to a project: older files get one default project.
    public mutating func migrateProjects() {
        if projects.isEmpty && !tasks.isEmpty {
            projects = [Project(name: "Mein Projekt", colorIndex: 0)]
        }
        guard let first = projects.first?.id else { return }
        let known = Set(projects.map(\.id))
        let byID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        for i in tasks.indices {
            // Subtasks inherit the project of their top-level task.
            var root = tasks[i], hops = 0
            while let pid = root.parentID, let parent = byID[pid], hops < 64 { root = parent; hops += 1 }
            let pid = root.projectID.flatMap { known.contains($0) ? $0 : nil } ?? first
            if tasks[i].projectID != pid { tasks[i].projectID = pid }
        }
    }
}

// MARK: - Google event colors

public struct GoogleEventColor: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let hex: String

    public static let all: [GoogleEventColor] = [
        .init(id: "1", name: "Lavendel", hex: "#7986CB"),
        .init(id: "2", name: "Salbei", hex: "#33B679"),
        .init(id: "3", name: "Traube", hex: "#8E24AA"),
        .init(id: "4", name: "Flamingo", hex: "#E67C73"),
        .init(id: "5", name: "Banane", hex: "#F6BF26"),
        .init(id: "6", name: "Mandarine", hex: "#F4511E"),
        .init(id: "7", name: "Pfau", hex: "#039BE5"),
        .init(id: "8", name: "Graphit", hex: "#616161"),
        .init(id: "9", name: "Heidelbeere", hex: "#3F51B5"),
        .init(id: "10", name: "Basilikum", hex: "#0B8043"),
        .init(id: "11", name: "Tomate", hex: "#D50000"),
    ]

    public static func byID(_ id: String) -> GoogleEventColor {
        all.first { $0.id == id } ?? all[4]
    }
}

// MARK: - Notes, quick notes, shopping

public struct Note: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var body: String
    public var createdAt: Date
    public var updatedAt: Date
    public var isPinned: Bool
    /// Suggestion keys the user dismissed or already accepted.
    public var handledSuggestions: [String]
    /// Free tags like „DIY“ or „Langzeitprojekt“. Optional so older data files still load.
    public var tags: [String]?
    public var attachments: [Attachment]? = nil
    /// Only shown after Touch ID or the Mac's password (see AppLock).
    public var isLocked: Bool? = nil

    public init(id: UUID = UUID(), body: String = "", createdAt: Date = Date(), tags: [String]? = nil) {
        self.tags = tags
        self.id = id
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.isPinned = false
        self.handledSuggestions = []
    }

    private var lines: [Substring] {
        body.split(separator: "\n", omittingEmptySubsequences: true)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Like Apple Notes: the first line is the title.
    public var title: String {
        lines.first.map { Note.plain(String($0)) } ?? "Neue Notiz"
    }

    public var preview: String {
        lines.dropFirst().first.map { Note.plain(String($0)) } ?? ""
    }

    /// A Markdown line without its markers ("## Titel" → "Titel", "**fett**" → "fett").
    public static func plain(_ line: String) -> String {
        var t = line.trimmingCharacters(in: .whitespaces)
        for p in ["### ", "## ", "# ", "- [ ] ", "- [x] ", "- [X] ", "- ", "* ", "> ", "▾ ", "▸ "] where t.hasPrefix(p) {
            t = String(t.dropFirst(p.count)); break
        }
        return t.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "~~", with: "")
            .replacingOccurrences(of: "`", with: "")
    }
}

/// One of the four quick-note slots in the island.
public struct QuickNote: Codable, Identifiable, Hashable, Sendable {
    public var id: Int
    public var symbol: String
    public var label: String
    public var text: String
    public var updatedAt: Date?

    public init(id: Int, symbol: String, label: String, text: String = "") {
        self.id = id
        self.symbol = symbol
        self.label = label
        self.text = text
    }

    public static let defaults: [QuickNote] = [
        QuickNote(id: 0, symbol: "lightbulb.fill", label: "Idee"),
        QuickNote(id: 1, symbol: "checklist", label: "To-do"),
        QuickNote(id: 2, symbol: "cart.fill", label: "Einkauf"),
        QuickNote(id: 3, symbol: "phone.fill", label: "Anruf"),
    ]
}

public struct ShoppingItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var emoji: String
    public var categoryID: String
    public var done: Bool
    public var createdAt: Date
    public var noteID: UUID?
    /// Amount hint, e.g. "400 g" (from recipes).
    public var note: String? = nil
    /// Amounts behind `note`, so the same product from two recipes adds up.
    public var quantities: [Quantity]? = nil

    public init(id: UUID = UUID(), name: String, emoji: String, categoryID: String, noteID: UUID? = nil) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.categoryID = categoryID
        self.done = false
        self.createdAt = Date()
        self.noteID = noteID
    }
}


// MARK: - Projects

public struct Project: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var colorIndex: Int
    public var createdAt: Date
    /// Matching Google Calendar event colour ("1"…"11"). Events in this colour belong to the project,
    /// exported tasks get it, and the project takes on that colour everywhere (board, Gantt, cluster).
    public var googleColorID: String? = nil
    /// "Rückblick": days between two reviews (nil = weekly, 0 = never) and when the last one was.
    public var reviewDays: Int? = nil
    public var reviewedAt: Date? = nil

    public init(id: UUID = UUID(), name: String, colorIndex: Int, createdAt: Date = Date(), googleColorID: String? = nil) {
        self.id = id; self.name = name; self.colorIndex = colorIndex; self.createdAt = createdAt
        self.googleColorID = googleColorID
    }

    /// Distinct, calm project colours (Tailwind 500 tones).
    public static let palette = ["#3B82F6", "#22C55E", "#F59E0B", "#EC4899", "#8B5CF6", "#14B8A6", "#EF4444", "#64748B"]
    public var colorHex: String {
        if let g = googleColorID, let c = GoogleEventColor.all.first(where: { $0.id == g }) { return c.hex }
        return Project.palette[colorIndex % Project.palette.count]
    }
}

// MARK: - Recipes

public enum RecipeCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case main, starter, soup, side, dessert, baking, breakfast, snack, drink, preserves, sauce

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .main: "Hauptgericht"
        case .starter: "Vorspeise & Salat"
        case .soup: "Suppe"
        case .side: "Beilage"
        case .dessert: "Dessert"
        case .baking: "Backen"
        case .breakfast: "Frühstück"
        case .snack: "Snack"
        case .drink: "Getränk"
        case .preserves: "Eingemachtes"
        case .sauce: "Saucen & Dips"
        }
    }
    public var emoji: String {
        switch self {
        case .main: "🍝"
        case .starter: "🥗"
        case .soup: "🍲"
        case .side: "🥔"
        case .dessert: "🍮"
        case .baking: "🥐"
        case .breakfast: "🥣"
        case .snack: "🥨"
        case .drink: "🍹"
        case .preserves: "🫙"
        case .sauce: "🥫"
        }
    }

    /// Keywords for guessing: title and the site's own category ("recipeCategory") are checked.
    static let keywords: [(RecipeCategory, [String])] = [
        (.preserves, ["einmach", "eingemacht", "einkoch", "eingekocht", "marmelade", "konfitüre", "gelee", "chutney",
                      "eingelegt", "einlegen", "pickles", "relish", "kompott", "preserve", "fermentiert", "kimchi", "sauerkraut"]),
        (.drink, ["likör", "cocktail", "smoothie", "limonade", "punsch", "glühwein", "sirup", "eistee", "drink", "getränk", "shake", "bowle", "schnaps"]),
        (.dessert, ["dessert", "nachtisch", "pudding", "mousse", "tiramisu", "panna cotta", "eis ", "eiscreme", "sorbet", "creme brulee", "crème", "parfait", "tarte tatin"]),
        (.baking, ["kuchen", "torte", "brot", "brötchen", "muffin", "cookie", "keks", "plätzchen", "gebäck", "backen", "waffel", "zopf", "hefe", "brownie", "cheesecake", "stollen", "baking"]),
        (.soup, ["suppe", "eintopf", "brühe", "soup", "chili con", "gulaschsuppe", "ramen", "minestrone"]),
        (.sauce, ["sauce", "soße", "dip", "pesto", "dressing", "aioli", "hummus", "guacamole", "salsa", "mayonnaise"]),
        (.breakfast, ["frühstück", "porridge", "müsli", "granola", "pancake", "pfannkuchen", "omelett", "rührei", "overnight", "breakfast"]),
        (.starter, ["salat", "vorspeise", "bruschetta", "carpaccio", "antipasti", "starter", "appetizer"]),
        (.side, ["beilage", "kartoffelpüree", "püree", "pommes", "reis ", "knödel", "spätzle", "ofengemüse", "side dish"]),
        (.snack, ["snack", "fingerfood", "häppchen", "chips", "cracker", "energy ball", "riegel"]),
        (.main, ["hauptgericht", "hauptspeise", "main", "pasta", "spaghetti", "lasagne", "risotto", "curry", "auflauf", "gratin",
                 "braten", "schnitzel", "steak", "burger", "pizza", "bowl", "pfanne", "gulasch", "carbonara", "filet", "hähnchen", "lachs"]),
    ]

    /// Best guess from the title and the site's category text; nil when nothing fits.
    public static func guess(title: String, siteCategory: String? = nil) -> RecipeCategory? {
        let site = (siteCategory ?? "").lowercased()
        let t = " " + title.lowercased() + " "
        for (c, words) in keywords where words.contains(where: { site.contains($0.trimmingCharacters(in: .whitespaces)) }) { return c }
        for (c, words) in keywords where words.contains(where: { t.contains($0) }) { return c }
        return nil
    }
}

/// Diet tag. Vegan recipes also count as vegetarian when filtering.
public enum RecipeDiet: String, Codable, CaseIterable, Identifiable, Sendable {
    case vegetarian, vegan

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .vegetarian: "Vegetarisch"
        case .vegan: "Vegan"
        }
    }
    public var emoji: String {
        switch self {
        case .vegetarian: "🥕"
        case .vegan: "🌱"
        }
    }
    /// Short form for small chips.
    public var short: String {
        switch self {
        case .vegetarian: "Veggie"
        case .vegan: "Vegan"
        }
    }

    /// Does a recipe with this tag fit the filter `f`? Vegan fits "vegetarisch" too.
    public func fits(_ f: RecipeDiet) -> Bool { self == f || (self == .vegan && f == .vegetarian) }

    static let meat = ["fleisch", "hähnchen", "huhn", "hühnchen", "hühner", "pute", "rind", "schwein", "speck", "schinken", "salami",
                       "wurst", "hackfleisch", "lamm", "kalb", " ente", " gans", "wildschwein", " reh ", "chorizo", "bacon", "pancetta", "prosciutto",
                       "fisch", "lachs", "thunfisch", "garnele", "shrimp", "krabbe", "sardelle", "anchovi", "muschel", "tintenfisch",
                       "gelatine", "brühe vom", "chicken", "beef", "pork", "ham", "turkey", "lamb", "fish", "salmon", "tuna",
                       "prawn", "anchov", "sausage", "gelatin", "worcester"]
    static let animal = ["milch", "butter", "sahne", "rahm", "käse", "quark", "joghurt", "jogurt", "schmand", "creme fraiche", "crème fraîche",
                         "mascarpone", "mozzarella", "parmesan", "feta", "ricotta", "ei", "eier", "eigelb", "eiweiß", "honig", "ghee",
                         "milk", "cheese", "cream", "yogurt", "yoghurt", "egg", "eggs", "honey"]
    static let plantBased = ["vegan", "pflanzlich", "hafer", "soja", "mandel", "kokos", "erdnuss", "nussbutter", "plant", "oat", "almond", "coconut", "peanut"]

    /// Rough guess from ingredient names; nil when meat or fish shows up.
    public static func guess(ingredients: [RecipeIngredient]) -> RecipeDiet? {
        guard !ingredients.isEmpty else { return nil }
        let names = ingredients.map { " " + $0.name.lowercased() + " " }
        func has(_ n: String, _ words: [String]) -> Bool {
            words.contains { w in w.count <= 3 ? n.contains(" \(w) ") : n.contains(w) }
        }
        if names.contains(where: { has($0, meat) && !has($0, ["vegan", "vegetar", "plant"]) }) { return nil }
        let animalBased = names.contains { has($0, animal) && !has($0, plantBased) }
        return animalBased ? .vegetarian : .vegan
    }
}

public struct RecipeIngredient: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// Original line, e.g. "200 g Spaghetti".
    public var text: String
    public var amount: Double?
    public var unit: String?
    public var name: String
    /// State it should be in, e.g. "zimmerwarm", "fein gehackt" (shown dimmed under the name).
    public var note: String?
    /// Changed or added by the user (shown with a faint tint).
    public var edited: Bool?

    public init(id: UUID = UUID(), text: String, amount: Double? = nil, unit: String? = nil, name: String,
                note: String? = nil, edited: Bool? = nil) {
        self.id = id; self.text = text; self.amount = amount; self.unit = unit; self.name = name
        self.note = note; self.edited = edited
    }
}

public struct RecipeStep: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var text: String
    public var done: Bool
    /// Ingredients used in this step (ids of `Recipe.ingredients`).
    public var ingredientIDs: [UUID]?
    /// Rough duration in minutes, read from the text ("10 Minuten backen").
    public var minutes: Int?
    /// Runs by itself (baking, resting, chilling): the cook can do other steps meanwhile.
    public var passive: Bool?
    public var edited: Bool?
    public init(id: UUID = UUID(), text: String, done: Bool = false) { self.id = id; self.text = text; self.done = done }
}

public struct Macros: Codable, Hashable, Sendable {
    public var kcal: Double
    public var protein: Double
    public var carbs: Double
    public var fat: Double
    /// true = rough estimate from the ingredient table, false = taken from the source page.
    public var estimated: Bool
    public init(kcal: Double, protein: Double, carbs: Double, fat: Double, estimated: Bool) {
        self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat; self.estimated = estimated
    }
}

public struct Recipe: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var sourceURL: String?
    /// File name inside the app's images folder.
    public var imageFile: String?
    /// More photos from the source page (step photos, further shots), same folder as `imageFile`.
    /// nil = not looked for yet; [] = the page had none.
    public var galleryFiles: [String]? = nil
    public var servings: Int
    public var prepMinutes: Int?
    public var cookMinutes: Int?
    public var totalMinutes: Int?
    public var ingredients: [RecipeIngredient]
    public var steps: [RecipeStep]
    /// Per serving.
    public var macros: Macros?
    public var createdAt: Date
    public var isFavorite: Bool
    /// Hauptgericht, Dessert, Eingemachtes … (guessed on import, editable).
    public var category: RecipeCategory? = nil
    /// Language the recipe came in ("en" …) when orguys translated it to German; nil = German from the start.
    public var translatedFrom: String? = nil
    /// Set once steps were linked to ingredients (RecipeStructure); re-run after edits.
    public var structured: Bool? = nil
    /// Title was changed by the user.
    public var titleEdited: Bool? = nil
    /// Units converted to metric (RecipeMetric.version); nil = not yet.
    public var metric: Int? = nil
    /// Vegetarian or vegan (guessed on import, editable); nil = neither.
    public var diet: RecipeDiet? = nil
    /// Own rating, 1 to 5.
    public var rating: Int? = nil
    /// Own remarks ("nächstes Mal weniger Salz").
    public var remark: String? = nil
    public var lastCookedAt: Date? = nil

    public init(id: UUID = UUID(), title: String, sourceURL: String? = nil, imageFile: String? = nil, servings: Int = 2,
                prepMinutes: Int? = nil, cookMinutes: Int? = nil, totalMinutes: Int? = nil,
                ingredients: [RecipeIngredient] = [], steps: [RecipeStep] = [], macros: Macros? = nil,
                createdAt: Date = Date(), isFavorite: Bool = false) {
        self.id = id; self.title = title; self.sourceURL = sourceURL; self.imageFile = imageFile; self.servings = servings
        self.prepMinutes = prepMinutes; self.cookMinutes = cookMinutes; self.totalMinutes = totalMinutes
        self.ingredients = ingredients; self.steps = steps; self.macros = macros
        self.createdAt = createdAt; self.isFavorite = isFavorite
    }

    public var minutes: Int? { totalMinutes ?? ((prepMinutes ?? 0) + (cookMinutes ?? 0) == 0 ? nil : (prepMinutes ?? 0) + (cookMinutes ?? 0)) }
    public var sourceHost: String? { sourceURL.flatMap { URL(string: $0)?.host?.replacingOccurrences(of: "www.", with: "") } }
}
