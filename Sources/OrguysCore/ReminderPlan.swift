import Foundation

/// A notification orguys wants macOS to show at a certain time.
public struct PlannedNotice: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var body: String
    public var date: Date
    public var taskID: UUID?
    public var link: URL?
}

public enum ReminderPlan {
    /// Upcoming notifications, soonest first. macOS keeps 64 pending ones per app, so the list is cut.
    public static func notices(_ data: AppData, now: Date = Date(), limit: Int = 50) -> [PlannedNotice] {
        let s = data.notifications
        guard s.enabled else { return [] }
        var out: [PlannedNotice] = []
        if s.tasks {
            for t in data.tasks where !t.isDone && t.archivedAt == nil && t.isSomeday != true && t.kind != .phase && t.sourceEventID == nil {
                let title = t.title.isEmpty ? "Ohne Titel" : t.title
                if let z = t.snoozedUntil, z > now {
                    out.append(.init(id: "task-\(t.id)", title: title, body: "Erinnerung", date: z, taskID: t.id, link: nil))
                } else if let slot = t.slot {
                    let at = slot.start.addingTimeInterval(-Double(s.slotLead) * 60)
                    out.append(.init(id: "task-\(t.id)", title: title, body: "Geplant: \(Fmt.time.string(from: slot.start))–\(Fmt.time.string(from: slot.end))",
                                     date: at, taskID: t.id, link: nil))
                } else if let i = t.interval, let at = Cal.shared.date(bySettingHour: s.hour, minute: 0, second: 0, of: i.end) {
                    let project = data.projects.first { $0.id == t.projectID }?.name
                    out.append(.init(id: "task-\(t.id)", title: title, body: "Heute fällig" + (project.map { " · \($0)" } ?? ""), date: at, taskID: t.id, link: nil))
                }
            }
        }
        if s.events {
            for e in data.events where !e.isAllDay && !e.isFromOrgize {
                let at = e.start.addingTimeInterval(-Double(s.eventLead) * 60)
                let place = e.location.flatMap { $0.isEmpty || $0.contains("://") ? nil : " · " + $0 } ?? ""
                out.append(.init(id: "event-\(e.id)", title: e.title, body: "Beginnt um \(Fmt.time.string(from: e.start))" + place, date: at, taskID: nil, link: e.meetingURL))
            }
        }
        return Array(out.filter { $0.date > now }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(limit))
    }
}

/// One hit of the search across everything (⌘K).
public struct SearchHit: Identifiable, Hashable, Sendable {
    public enum Target: Hashable, Sendable {
        case task(UUID), note(UUID), recipe(UUID), project(UUID), event(String), shopping(UUID), receipt(UUID), movie(UUID)
    }
    public var target: Target
    public var title: String
    public var detail: String
    public var symbol: String
    public var score: Int
    public var id: Target { target }
}

public enum GlobalSearch {
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")) }

    /// How well `title` (or else `body`) matches all words of the query; nil = no match.
    public static func score(_ query: String, title: String, body: String = "") -> Int? {
        let q = fold(query).split(separator: " ").map(String.init)
        guard !q.isEmpty else { return nil }
        let t = fold(title)
        var sum = 0
        var foldedBody: String?
        for w in q {
            if t == w { sum += 120 } else if t.hasPrefix(w) { sum += 100 }
            else if t.contains(" " + w) { sum += 80 } else if t.contains(w) { sum += 50 }
            else {
                if foldedBody == nil { foldedBody = fold(body) }
                guard foldedBody!.contains(w) else { return nil }
                sum += 15
            }
        }
        return sum / q.count
    }

    /// `hideLocked`: locked notes are found by title only, locked receipts not at all.
    public static func run(_ query: String, in d: AppData, limit: Int = 40, hideLocked: Bool = false) -> [SearchHit] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        var out: [SearchHit] = []
        func add(_ target: SearchHit.Target, _ title: String, _ body: String, _ detail: String, _ symbol: String, _ bonus: Int = 0) {
            guard let s = score(query, title: title, body: body) else { return }
            out.append(SearchHit(target: target, title: title.isEmpty ? "Ohne Titel" : title, detail: detail, symbol: symbol, score: s + bonus))
        }
        let projects = Dictionary(d.projects.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        for p in d.projects { add(.project(p.id), p.name, "", "Projekt", "square.stack.3d.up", 8) }
        for t in d.tasks {
            let state = t.archivedAt != nil ? "Archiv" : t.isDone ? "Erledigt" : t.interval.map { Fmt.due($0.end) }
            add(.task(t.id), t.title, t.searchText,
                [t.projectID.flatMap { projects[$0] }, state].compactMap { $0 }.joined(separator: " · "),
                t.isDone ? "checkmark.circle" : "circle", t.isDone || t.archivedAt != nil ? -20 : 5)
        }
        for n in d.notes {
            let hidden = hideLocked && n.isLocked == true
            add(.note(n.id), n.title, hidden ? "" : n.body + " " + (n.tags ?? []).joined(separator: " "), hidden ? "Gesperrte Notiz" : "Notiz", hidden ? "lock" : "note.text")
        }
        for r in d.recipes { add(.recipe(r.id), r.title, r.ingredients.map(\.name).joined(separator: " ") + " " + (r.remark ?? ""), "Rezept", "fork.knife") }
        for e in d.events where !e.isFromOrgize {
            add(.event(e.id), e.title, (e.location ?? "") + " " + (e.details ?? ""), "Termin · " + e.start.formatted(.dateTime.day().month().year().locale(Locale(identifier: "de_DE"))), "calendar", -5)
        }
        for i in d.shopping { add(.shopping(i.id), i.name, "", i.done ? "Gekauft" : "Einkaufsliste", "cart", -10) }
        for m in d.movies { add(.movie(m.id), m.title, (m.tags + m.genres + m.directors + m.cast).joined(separator: " "), m.isWatched ? "Gesehener Film" : "Film auf deiner Liste", "film") }
        for r in d.receipts where !(hideLocked && d.receiptsLocked) { add(.receipt(r.id), r.merchant, r.note ?? "", "Beleg", "doc.text.viewfinder", -5) }
        return Array(out.sorted { ($0.score, $1.title) > ($1.score, $0.title) }.prefix(limit))
    }
}

/// Order and choice of tasks for planning a day.
public enum DayPlan {
    /// Projects with overdue tasks first (the one waiting longest on top); the others keep the user's order.
    public static func attentionFirst(_ projects: [Project], overdue: [UUID: [TaskItem]]) -> [Project] {
        func oldest(_ p: Project) -> Date? { overdue[p.id]?.compactMap { $0.interval?.end }.min() }
        let late = projects.compactMap { p in oldest(p).map { (p, $0) } }.enumerated()
            .sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
        return late + projects.filter { oldest($0) == nil }
    }

    public static func overdue(_ d: AppData, now: Date = Date()) -> [TaskItem] {
        let today = Cal.day(now)
        return d.tasks.filter { t in
            guard !t.isDone, t.archivedAt == nil, t.isSomeday != true, t.kind != .phase, t.sourceEventID == nil, let i = t.interval else { return false }
            return i.end < today
        }.sorted { ($0.interval!.end, $0.sortIndex) < ($1.interval!.end, $1.sortIndex) }
    }
    /// Tasks running on `day` that have no time on that day yet.
    public static func unscheduled(_ d: AppData, on day: Date) -> [TaskItem] {
        let day = Cal.day(day)
        return d.tasks.filter { t in
            guard !t.isDone, t.archivedAt == nil, t.isSomeday != true, t.kind != .phase, t.sourceEventID == nil, let i = t.interval else { return false }
            if let s = t.slot, Cal.day(s.start) == day { return false }
            return i.start <= day && i.end >= day
        }.sorted { ($1.priority, $0.interval!.end, $0.sortIndex) < ($0.priority, $1.interval!.end, $1.sortIndex) }
    }
    public static func scheduled(_ d: AppData, on day: Date) -> [TaskItem] {
        let day = Cal.day(day)
        return d.tasks.filter { $0.slot.map { Cal.day($0.start) == day } ?? false && $0.archivedAt == nil }
            .sorted { $0.slot!.start < $1.slot!.start }
    }
    /// Planned hours plus timed events, for "4,5 von 8 Std. verplant".
    public static func bookedMinutes(_ d: AppData, on day: Date) -> Int {
        let start = Cal.day(day), end = Cal.add(days: 1, to: start)
        var blocks = scheduled(d, on: day).compactMap(\.slot).map { ($0.start, $0.end) }
        blocks += d.events.filter { !$0.isAllDay && !$0.isFromOrgize && $0.start < end && $0.end > start }.map { (max($0.start, start), min($0.end, end)) }
        blocks.sort { $0.0 < $1.0 }
        var sum = 0.0, cursor = start
        for b in blocks { let s = max(b.0, cursor); if b.1 > s { sum += b.1.timeIntervalSince(s); cursor = b.1 } }
        return Int(sum / 60)
    }
}
