import Foundation

/// Filter shared by the task list and the node board: text, status, people, priority and due date.
/// Empty sets mean "all".
public struct TaskFilter: Codable, Hashable, Sendable {
    public enum Due: String, Codable, CaseIterable, Identifiable, Sendable {
        case any, overdue, today, thisWeek, next14, noDate, someday
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .any: "Alle"
            case .overdue: "Überfällig"
            case .today: "Heute"
            case .thisWeek: "Diese Woche"
            case .next14: "Nächste 14 Tage"
            case .noDate: "Ohne Datum"
            case .someday: "Irgendwann"
            }
        }
    }

    public var text = ""
    public var statuses: Set<TaskStatus> = []
    public var people: Set<UUID> = []
    public var priorities: Set<Priority> = []
    public var due: Due = .any

    public init() {}

    public var isActive: Bool { activeCount > 0 }

    /// Number of filter groups in use (for the badge on the filter button).
    public var activeCount: Int {
        [!text.trimmingCharacters(in: .whitespaces).isEmpty, !statuses.isEmpty, !people.isEmpty, !priorities.isEmpty, due != .any]
            .filter { $0 }.count
    }

    public func matches(_ t: TaskItem, now: Date = Date()) -> Bool {
        if !statuses.isEmpty && !statuses.contains(t.status) { return false }
        if !priorities.isEmpty && !priorities.contains(t.priority) { return false }
        if !people.isEmpty && people.isDisjoint(with: t.people) { return false }
        let q = text.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            let words = q.lowercased().split(separator: " ").map(String.init)
            let hay = (t.title + " " + t.searchText).lowercased()
            if !words.allSatisfy({ hay.contains($0) }) { return false }
        }
        let today = Cal.day(now)
        switch due {
        case .any: return true
        case .noDate: return t.interval == nil && t.isSomeday != true
        case .someday: return t.isSomeday == true
        case .overdue:
            guard let i = t.interval else { return false }
            return !t.isDone && i.end < today
        case .today:
            guard let i = t.interval else { return false }
            return i.start <= today && i.end >= today
        case .thisWeek:
            guard let i = t.interval else { return false }
            let w = Cal.week(containing: now)
            return i.start < w.end && i.end >= w.start
        case .next14:
            guard let i = t.interval else { return false }
            return i.start < Cal.add(days: 14, to: today) && i.end >= today
        }
    }

    /// Tasks to show: the matches plus their parents (greyed in the list), so a hit keeps its context.
    public func visibleIDs(in tasks: [TaskItem], now: Date = Date()) -> (matches: Set<UUID>, context: Set<UUID>) {
        let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let hits = Set(tasks.filter { matches($0, now: now) }.map(\.id))
        var context: Set<UUID> = []
        for id in hits {
            var p = byID[id]?.parentID
            var guardCount = 0
            while let pid = p, guardCount < 50 {
                if !hits.contains(pid) { context.insert(pid) }
                p = byID[pid]?.parentID
                guardCount += 1
            }
        }
        return (hits, context)
    }
}

// MARK: - People without duplicate names

public extension AppData {
    /// Is `name` already used by another person (ignoring case and outer spaces)?
    func personNameTaken(_ name: String, except id: UUID? = nil) -> Bool {
        let n = name.trimmingCharacters(in: .whitespaces)
        return people.contains { $0.id != id && $0.name.trimmingCharacters(in: .whitespaces).compare(n, options: .caseInsensitive) == .orderedSame }
    }

    /// Two people with the same name become one: the first keeps its colour, tasks point to it.
    /// Returns how many duplicates were merged.
    @discardableResult
    mutating func mergeDuplicatePeople() -> Int {
        var keep: [String: UUID] = [:]
        var replace: [UUID: UUID] = [:]
        var out: [Person] = []
        for p in people {
            let key = p.name.trimmingCharacters(in: .whitespaces).lowercased()
            if let first = keep[key] { replace[p.id] = first } else { keep[key] = p.id; out.append(p) }
        }
        guard !replace.isEmpty else { return 0 }
        people = out
        for i in tasks.indices {
            var seen: Set<UUID> = []
            tasks[i].people = tasks[i].people.map { replace[$0] ?? $0 }.filter { seen.insert($0).inserted }
        }
        return replace.count
    }
}
