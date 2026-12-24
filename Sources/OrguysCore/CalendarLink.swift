import Foundation

/// Google events ↔ tasks: paste an event onto the board, keep the task's dates in step with the event,
/// and tie events to projects through their Google colour.
public extension CalendarEvent {
    /// Inclusive day span (all-day ends are exclusive in Google; a meeting ending at 00:00 belongs to the day before).
    var days: (start: Date, end: Date) {
        let s = Cal.day(start)
        let e = isAllDay ? Cal.add(days: -1, to: Cal.day(end)) : Cal.day(end.addingTimeInterval(-1))
        return (s, max(s, e))
    }

    /// "ganztägig" or "10:00–11:30".
    var timeText: String {
        if isAllDay { return "ganztägig" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE"); f.dateFormat = "HH:mm"
        return "\(f.string(from: start))–\(f.string(from: end))"
    }

    /// Plain text for the clipboard (when pasted somewhere else than orguys).
    var clipboardText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEEE, d. MMMM"
        var lines = ["\(title) · \(f.string(from: start)), \(timeText)"]
        if let location, !location.isEmpty { lines.append("Ort: \(location)") }
        if let details, !details.isEmpty { lines.append(details) }
        return lines.joined(separator: "\n")
    }

    /// Notes for a task created from this event.
    var taskNotes: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEE d.M."
        var lines = ["Termin: \(f.string(from: start)), \(timeText)"]
        if let location, !location.isEmpty { lines.append("Ort: \(location)") }
        if let details, !details.isEmpty {
            let d = details.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !d.isEmpty { lines.append(String(d.prefix(600))) }
        }
        lines.append("Aus Google Kalender übernommen")
        return lines.joined(separator: "\n")
    }
}

/// What orguys puts on the pasteboard when an event is copied (⌘C in the calendar).
public struct EventClip: Codable, Sendable {
    public static let pasteboardType = "de.orgize.calendar-event"
    public var events: [CalendarEvent]
    public init(events: [CalendarEvent]) { self.events = events }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
    /// Other apps can put anything on the pasteboard under this type: size and count are limited.
    public static func decode(_ data: Data) -> EventClip? {
        guard data.count <= 2 * 1024 * 1024, let c = try? JSONDecoder().decode(EventClip.self, from: data), c.events.count <= 500 else { return nil }
        return c
    }
}

public extension AppData {
    /// Project whose Google colour matches the event's colour.
    func project(forEvent e: CalendarEvent) -> Project? {
        guard let c = e.colorID else { return nil }
        return projects.first { $0.googleColorID == c }
    }

    /// Task linked to an event, if any.
    func task(linkedTo eventID: String) -> TaskItem? {
        tasks.first { $0.sourceEventID == eventID }
    }

    /// Turns an event into a task (title, dates, time/place/description as notes) in the given project,
    /// or in the project of the event's colour. Pasting the same event twice returns the existing task.
    @discardableResult
    mutating func addTask(from e: CalendarEvent, projectID: UUID?, at position: Point) -> UUID {
        if let existing = task(linkedTo: e.id) { return existing.id }
        if projects.isEmpty { projects = [Project(name: "Mein Projekt", colorIndex: 0)] }
        let pid = project(forEvent: e)?.id
            ?? projectID.flatMap { id in projects.contains { $0.id == id } ? id : nil }
            ?? projects[0].id
        let d = e.days
        var t = TaskItem(title: e.title, notes: e.taskNotes, kind: .appointment, position: BoardLayout.snap(position),
                         start: d.start, end: d.end)
        t.projectID = pid
        t.sourceEventID = e.id
        t.sortIndex = (tasks.map(\.sortIndex).max() ?? 0) + 1
        tasks.append(t)
        return t.id
    }

    /// After a sync: moves linked tasks to their event's current dates and title. Returns true if anything changed.
    @discardableResult
    mutating func followLinkedEvents() -> Bool {
        let byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var changed = false
        for i in tasks.indices {
            guard let eid = tasks[i].sourceEventID, let e = byID[eid], !tasks[i].isDone else { continue }
            let d = e.days
            if tasks[i].start != d.start || tasks[i].end != d.end {
                tasks[i].start = d.start; tasks[i].end = d.end; changed = true
            }
            if tasks[i].title != e.title && !e.title.isEmpty { tasks[i].title = e.title; changed = true }
        }
        return changed
    }
}
