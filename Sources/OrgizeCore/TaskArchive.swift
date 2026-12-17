import Foundation

/// Old tasks (done, or their timebox is over) are greyed out on the board and, ten days later,
/// moved into their project's archive: hidden from the board, but kept and restorable.
public enum TaskArchive {
    public static let days = 10

    /// Since when a task counts as old: its completion for done tasks, the day after its end for past ones.
    public static func oldSince(_ t: TaskItem, now: Date = Date()) -> Date? {
        if t.isDone { return t.completedAt ?? t.end ?? t.createdAt }
        if let i = t.interval, i.end < Cal.day(now) { return Cal.add(days: 1, to: i.end) }
        return nil
    }

    public static func isOld(_ t: TaskItem, now: Date = Date()) -> Bool { oldSince(t, now: now) != nil }

    /// Tasks to archive now: old for at least `days` days (counted again from a restore), and every subtask
    /// below them is archived already or goes along, so a tree never loses a still-active branch.
    public static func due(_ data: AppData, now: Date = Date()) -> Set<UUID> {
        var kids: [UUID: [TaskItem]] = [:]
        for t in data.tasks { if let p = t.parentID { kids[p, default: []].append(t) } }
        var memo: [UUID: Bool] = [:]
        func ready(_ t: TaskItem, depth: Int = 0) -> Bool {
            if t.archivedAt != nil { return true }
            if let m = memo[t.id] { return m }
            memo[t.id] = false // guards against parent cycles
            var ok = false
            if depth < 50, let since = oldSince(t, now: now) {
                let ref = max(since, t.unarchivedAt ?? .distantPast)
                ok = now.timeIntervalSince(ref) >= Double(days) * 86_400
                    && (kids[t.id] ?? []).allSatisfy { ready($0, depth: depth + 1) }
            }
            memo[t.id] = ok
            return ok
        }
        return Set(data.tasks.filter { $0.archivedAt == nil && ready($0) }.map(\.id))
    }
}
