import Foundation

/// One change applied to several tasks at once (several nodes selected on the board).
public enum BulkEdit: Equatable, Sendable {
    /// New timebox: `start`/`end` nil leave that side as it is; `clear` removes both dates.
    case dates(start: Date?, end: Date?)
    case clearDates
    /// Moves start and end by whole days (tasks without dates stay without).
    case shiftDays(Int)
    case status(TaskStatus)
    case priority(Priority)
    case addPerson(UUID)
    case removePerson(UUID)

    public func apply(to t: inout TaskItem) {
        switch self {
        case let .dates(s, e):
            var start = s.map(Cal.day) ?? t.start
            var end = e.map(Cal.day) ?? t.end
            if start == nil { start = end }
            if end == nil { end = start }
            if let a = start, let b = end, b < a {
                // Only one side was given and it crosses the other: keep the given one, move the other along.
                if s != nil && e == nil { end = a } else { start = b }
            }
            // Milestones and presentations sit on one day.
            if t.kind.isMarker { start = e.map(Cal.day) ?? start; end = start }
            t.start = start; t.end = end
        case .clearDates:
            t.start = nil; t.end = nil
        case .shiftDays(let n):
            t.start = t.start.map { Cal.add(days: n, to: $0) }
            t.end = t.end.map { Cal.add(days: n, to: $0) }
        case .status(let s): t.status = s
        case .priority(let p): t.priority = p
        case .addPerson(let id): if !t.people.contains(id) { t.people.append(id) }
        case .removePerson(let id): t.people.removeAll { $0 == id }
        }
    }

    /// Undo label.
    public var label: String {
        switch self {
        case .dates, .clearDates, .shiftDays: "Zeitraum für mehrere"
        case .status: "Status für mehrere"
        case .priority: "Priorität für mehrere"
        case .addPerson, .removePerson: "Personen für mehrere"
        }
    }
}
