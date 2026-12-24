import Foundation

// MARK: - Calendar helpers

public enum Cal {
    public static let shared: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "de_DE")
        c.firstWeekday = 2 // Monday
        c.minimumDaysInFirstWeek = 4 // ISO weeks
        c.timeZone = .current
        return c
    }()

    public static func day(_ d: Date) -> Date { shared.startOfDay(for: d) }

    public static func add(days: Int, to d: Date) -> Date {
        shared.date(byAdding: .day, value: days, to: d) ?? d
    }

    public static func days(from a: Date, to b: Date) -> Int {
        shared.dateComponents([.day], from: day(a), to: day(b)).day ?? 0
    }

    /// Monday 00:00 ... next Monday 00:00 (exclusive) of the week containing `d`.
    public static func week(containing d: Date) -> (start: Date, end: Date) {
        let start = shared.dateInterval(of: .weekOfYear, for: d)?.start ?? day(d)
        return (start, add(days: 7, to: start))
    }

    public static func weekNumber(_ d: Date) -> Int { shared.component(.weekOfYear, from: d) }

    public static func isWeekend(_ d: Date) -> Bool { shared.isDateInWeekend(d) }
}

// MARK: - Holidays

public enum GermanState: String, Codable, CaseIterable, Identifiable, Sendable {
    case bw, by, be, bb, hb, hh, he, mv, ni, nw, rp, sl, sn, st, sh, th
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .bw: "Baden-Württemberg"; case .by: "Bayern"; case .be: "Berlin"; case .bb: "Brandenburg"; case .hb: "Bremen"
        case .hh: "Hamburg"; case .he: "Hessen"; case .mv: "Mecklenburg-Vorpommern"; case .ni: "Niedersachsen"
        case .nw: "Nordrhein-Westfalen"; case .rp: "Rheinland-Pfalz"; case .sl: "Saarland"; case .sn: "Sachsen"
        case .st: "Sachsen-Anhalt"; case .sh: "Schleswig-Holstein"; case .th: "Thüringen"
        }
    }
}


public enum Holidays {
    /// Gregorian Easter Sunday (anonymous algorithm).
    public static func easter(_ year: Int) -> Date {
        let a = year % 19, b = year / 100, c = year % 100
        let d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = ((h + l - 7 * m + 114) % 31) + 1
        return Cal.shared.date(from: DateComponents(year: year, month: month, day: day))!
    }

    public static func badenWuerttemberg(year: Int) -> [Date: String] { days(year: year, state: .bw) }

    /// Holidays that apply in the whole state (not only in some towns).
    public static func days(year: Int, state: GermanState) -> [Date: String] {
        func d(_ m: Int, _ day: Int) -> Date { Cal.shared.date(from: DateComponents(year: year, month: m, day: day))! }
        let e = easter(year)
        var out: [Date: String] = [
            d(1, 1): "Neujahr",
            Cal.add(days: -2, to: e): "Karfreitag",
            Cal.add(days: 1, to: e): "Ostermontag",
            d(5, 1): "Tag der Arbeit",
            Cal.add(days: 39, to: e): "Christi Himmelfahrt",
            Cal.add(days: 50, to: e): "Pfingstmontag",
            d(10, 3): "Tag der Deutschen Einheit",
            d(12, 25): "1. Weihnachtstag",
            d(12, 26): "2. Weihnachtstag",
        ]
        if [.bw, .by, .st].contains(state) { out[d(1, 6)] = "Heilige Drei Könige" }
        if state == .be || (state == .mv && year >= 2023) { out[d(3, 8)] = "Internationaler Frauentag" }
        if state == .bb { out[e] = "Ostersonntag"; out[Cal.add(days: 49, to: e)] = "Pfingstsonntag" }
        if [.bw, .by, .he, .nw, .rp, .sl].contains(state) { out[Cal.add(days: 60, to: e)] = "Fronleichnam" }
        if state == .sl { out[d(8, 15)] = "Mariä Himmelfahrt" }
        if state == .th, year >= 2019 { out[d(9, 20)] = "Weltkindertag" }
        if [.bb, .hb, .hh, .mv, .ni, .sn, .st, .sh, .th].contains(state) { out[d(10, 31)] = "Reformationstag" }
        if [.bw, .by, .nw, .rp, .sl].contains(state) { out[d(11, 1)] = "Allerheiligen" }
        if state == .sn { // Wednesday before 23 November
            var day = d(11, 22)
            while Cal.shared.component(.weekday, from: day) != 4 { day = Cal.add(days: -1, to: day) }
            out[day] = "Buß- und Bettag"
        }
        return out
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [Int: [Date: String]] = [:]
    nonisolated(unsafe) private static var state: GermanState = .bw

    /// Which state's holidays `name(for:)` knows (set from the settings).
    public static func use(_ s: GermanState) {
        lock.lock(); defer { lock.unlock() }
        guard s != state else { return }
        state = s; cache = [:]
    }

    public static func name(for date: Date) -> String? {
        let year = Cal.shared.component(.year, from: date)
        lock.lock(); defer { lock.unlock() }
        if cache[year] == nil { cache[year] = days(year: year, state: state) }
        return cache[year]?[Cal.day(date)]
    }
}

// MARK: - Planning queries

/// Fast lookups over an `AppData` snapshot. Build once per render pass.
/// Answers that need sorting or date arithmetic (focus, this week, conflicts …) are worked out on first use and
/// kept: a snapshot never changes, and the views ask for them many times per frame.
public struct Planner {
    /// Copies of a planner share it. Like the planner itself it stays on one thread.
    private final class Memo {
        var scores: [UUID: Double] = [:]
        var focus: TaskItem??
        var thisWeek: [TaskItem]?
        var upcoming: [TaskItem]?
        var conflicts: [UUID: [Conflict]] = [:]
        var allConflicts: [Conflict]?
        var openCount: Int?
        var runningToday: [TaskItem]?
    }
    private let memo = Memo()
    public let data: AppData
    public let byID: [UUID: TaskItem]
    public let children: [UUID: [TaskItem]]
    public let roots: [TaskItem]
    public let blockers: [UUID: [UUID]]   // task -> tasks it waits for
    public let dependents: [UUID: [UUID]] // task -> tasks waiting for it
    public let now: Date

    public init(_ data: AppData, now: Date = Date()) {
        self.data = data
        self.now = now
        var byID: [UUID: TaskItem] = [:]
        for t in data.tasks { byID[t.id] = t }
        self.byID = byID

        var children: [UUID: [TaskItem]] = [:]
        var roots: [TaskItem] = []
        for t in data.tasks {
            if let p = t.parentID, byID[p] != nil {
                children[p, default: []].append(t)
            } else {
                roots.append(t)
            }
        }
        let order: (TaskItem, TaskItem) -> Bool = { a, b in
            let da = a.interval?.start ?? .distantFuture, db = b.interval?.start ?? .distantFuture
            if da != db { return da < db }
            if a.sortIndex != b.sortIndex { return a.sortIndex < b.sortIndex }
            return a.createdAt < b.createdAt
        }
        for k in children.keys { children[k]?.sort(by: order) }
        self.children = children
        self.roots = roots.sorted(by: order)

        var blockers: [UUID: [UUID]] = [:], dependents: [UUID: [UUID]] = [:]
        for d in data.dependencies where byID[d.from] != nil && byID[d.to] != nil {
            blockers[d.to, default: []].append(d.from)
            dependents[d.from, default: []].append(d.to)
        }
        self.blockers = blockers
        self.dependents = dependents
    }

    public func kids(_ id: UUID) -> [TaskItem] { children[id] ?? [] }

    public func depth(of id: UUID) -> Int {
        var depth = 0
        var cur = byID[id]?.parentID
        var guardCount = 0
        while let c = cur, let t = byID[c], guardCount < 64 {
            depth += 1
            cur = t.parentID
            guardCount += 1
        }
        return depth
    }

    /// All descendants (depth-first).
    public func descendants(of id: UUID) -> [TaskItem] {
        var out: [TaskItem] = []
        var stack = kids(id).reversed() as [TaskItem]
        var seen: Set<UUID> = [id]
        while let t = stack.popLast() {
            guard seen.insert(t.id).inserted else { continue }
            out.append(t)
            stack.append(contentsOf: kids(t.id).reversed())
        }
        return out
    }

    /// Is `candidate` the task itself or one of its descendants? (prevents cycles when re-parenting)
    public func isSelfOrDescendant(_ candidate: UUID, of id: UUID) -> Bool {
        candidate == id || descendants(of: id).contains { $0.id == candidate }
    }

    /// Done / total over direct and nested subtasks.
    public func progress(of id: UUID) -> (done: Int, total: Int) {
        let d = descendants(of: id)
        return (d.filter(\.isDone).count, d.count)
    }

    /// Unfinished tasks this one waits for (including those of its ancestors).
    public func openBlockers(of id: UUID) -> [TaskItem] {
        var ids: [UUID] = blockers[id] ?? []
        var cur = byID[id]?.parentID
        var guardCount = 0
        while let c = cur, guardCount < 64 {
            ids += blockers[c] ?? []
            cur = byID[c]?.parentID
            guardCount += 1
        }
        return ids.compactMap { byID[$0] }.filter { !$0.isDone }
    }

    public func isBlocked(_ id: UUID) -> Bool { !openBlockers(of: id).isEmpty }

    /// Would adding from -> to create a cycle?
    public func wouldCycle(from: UUID, to: UUID) -> Bool {
        if from == to { return true }
        var stack = [to]
        var seen: Set<UUID> = []
        while let n = stack.popLast() {
            if n == from { return true }
            guard seen.insert(n).inserted else { continue }
            stack.append(contentsOf: dependents[n] ?? [])
        }
        return false
    }

    /// Effective time span including subtasks (for parent bars).
    public func span(of id: UUID) -> (start: Date, end: Date)? {
        var lo: Date?, hi: Date?
        for t in [byID[id]].compactMap({ $0 }) + descendants(of: id) {
            guard let i = t.interval else { continue }
            lo = min(lo ?? i.start, i.start)
            hi = max(hi ?? i.end, i.end)
        }
        if let lo, let hi { return (lo, hi) }
        return nil
    }

    // MARK: Focus & week

    /// Higher = more important right now.
    public func score(_ t: TaskItem) -> Double {
        if t.isDone { return -.infinity }
        // Only for tasks as they are in the snapshot (callers may pass a changed copy).
        guard let known = byID[t.id], known == t else { return freshScore(t) }
        if let s = memo.scores[t.id] { return s }
        let s = freshScore(t)
        memo.scores[t.id] = s
        return s
    }

    private func freshScore(_ t: TaskItem) -> Double {
        var s: Double
        switch t.priority {
        case .low: s = 10
        case .normal: s = 30
        case .high: s = 60
        case .urgent: s = 100
        }
        if t.status == .doing { s += 40 }
        let today = Cal.day(now)
        if let i = t.interval {
            let daysLeft = Cal.days(from: today, to: i.end)
            // Overdue; among otherwise equal tasks the one that is late the longest comes first.
            if daysLeft < 0 { s += 80 + Double(min(-daysLeft, 90)) * 0.01 }
            else if daysLeft <= 7 { s += Double(7 - daysLeft) * 8 }
            if i.start <= today && today <= i.end { s += 25 } // currently scheduled
            if Cal.days(from: today, to: i.start) > 14 { s -= 30 } // far future
        }
        if isBlocked(t.id) { s -= 200 }
        if t.kind == .phase || t.kind == .appointment { s -= 50 }
        return s
    }

    public var actionable: [TaskItem] {
        data.tasks.filter { !$0.isDone && $0.isSomeday != true && $0.kind != .phase && $0.kind != .appointment }
    }

    /// Pinned focus task, otherwise the most important actionable task.
    /// A parent with open subtasks yields its most important subtask only when it is not pinned.
    public var focus: TaskItem? {
        if let f = memo.focus { return f }
        let f = data.tasks.first(where: { $0.isFocus && !$0.isDone })
            ?? actionable.map { ($0, score($0)) }.max { $0.1 < $1.1 }?.0
        memo.focus = .some(f)
        return f
    }

    /// Open tasks whose timebox overlaps the current week, most important first.
    public var thisWeek: [TaskItem] {
        if let t = memo.thisWeek { return t }
        let w = Cal.week(containing: now)
        let lastDay = Cal.add(days: -1, to: w.end)
        let out = data.tasks
            .filter { t in
                guard t.kind != .phase, let i = t.interval else { return false }
                if t.isDone, let c = t.completedAt, c < w.start { return false }
                return i.start <= lastDay && i.end >= w.start
            }
            .map { (task: $0, score: score($0)) }
            .sorted { a, b in
                if a.task.isDone != b.task.isDone { return !a.task.isDone }
                return a.score > b.score
            }
            .map(\.task)
        memo.thisWeek = out
        return out
    }

    public var overdue: [TaskItem] {
        let today = Cal.day(now)
        return actionable.filter { ($0.interval?.end).map { $0 < today } ?? false }
    }

    public func events(on day: Date) -> [CalendarEvent] {
        let start = Cal.day(day), end = Cal.add(days: 1, to: start)
        return data.events
            .filter { !$0.isFromOrgize && $0.start < end && $0.end > start }
            .sorted { $0.start < $1.start }
    }

    public func person(_ id: UUID) -> Person? { data.people.first { $0.id == id } }
}

// MARK: - Formatting

public enum Fmt {
    public static let dayMonth: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "d. MMM"; return f
    }()
    public static let weekdayDay: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EE d.M."; return f
    }()
    public static let time: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "HH:mm"; return f
    }()
    public static let monthYear: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "MMMM yyyy"; return f
    }()

    public static func range(_ i: (start: Date, end: Date)) -> String {
        if Cal.shared.isDate(i.start, inSameDayAs: i.end) { return dayMonth.string(from: i.start) }
        return "\(dayMonth.string(from: i.start)) – \(dayMonth.string(from: i.end))"
    }

    /// "2 W", "3 T", "1 M"
    public static func duration(_ i: (start: Date, end: Date)) -> String {
        let days = Cal.days(from: i.start, to: i.end) + 1
        if days % 7 == 0 { return "\(days / 7) W" }
        return "\(days) T"
    }

    /// "heute", "morgen", "in 3 Tagen", "seit 2 Tagen überfällig"
    /// How long something is overdue: "seit gestern", "seit 11 Tagen".
    public static func delay(_ end: Date, now: Date = Date()) -> String {
        let n = Cal.days(from: end, to: now)
        return n <= 1 ? "seit gestern" : "seit \(n) Tagen"
    }
    public static func due(_ end: Date, now: Date = Date()) -> String {
        let n = Cal.days(from: now, to: end)
        switch n {
        case ..<(-1): return "\(-n) Tage überfällig"
        case -1: return "seit gestern fällig"
        case 0: return "heute fällig"
        case 1: return "morgen fällig"
        default: return "in \(n) Tagen"
        }
    }
}

// MARK: - Schedule conflicts

public struct Conflict: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// Subtask ends after its parent's deadline.
        case endsAfterParent
        /// Subtask starts before its parent starts.
        case startsBeforeParent
        /// Task starts before a task it depends on is finished.
        case startsBeforeDependency
        /// Seen from the parent: one of its subtasks ends later than the parent.
        case childEndsLater
    }
    public var id: String { "\(kind)-\(taskID)-\(otherID)" }
    public let kind: Kind
    public let taskID: UUID
    public let otherID: UUID
    public let message: String
    /// How many days the two time spans clash (≥ 1).
    public var days: Int = 1

    /// Short label for edges: "Zeitlicher Konflikt · −2 Tage".
    public var shortLabel: String {
        "Zeitlicher Konflikt · −\(days) \(days == 1 ? "Tag" : "Tage")"
    }
}

public extension Planner {
    func conflicts(of id: UUID) -> [Conflict] {
        if let c = memo.conflicts[id] { return c }
        let c = findConflicts(of: id)
        memo.conflicts[id] = c
        return c
    }

    private func findConflicts(of id: UUID) -> [Conflict] {
        guard let t = byID[id], !t.isDone, let i = t.interval else { return [] }
        var out: [Conflict] = []
        if let pid = t.parentID, let p = byID[pid], let pi = p.interval {
            let pname = p.title.isEmpty ? "Überaufgabe" : "„\(p.title)“"
            if i.end > pi.end {
                out.append(Conflict(kind: .endsAfterParent, taskID: id, otherID: pid,
                                    message: "Endet \(Fmt.dayMonth.string(from: i.end)), nach \(pname) (\(Fmt.dayMonth.string(from: pi.end)))",
                                    days: max(1, Cal.days(from: pi.end, to: i.end))))
            }
            if i.start < pi.start {
                out.append(Conflict(kind: .startsBeforeParent, taskID: id, otherID: pid,
                                    message: "Beginnt vor \(pname) (\(Fmt.dayMonth.string(from: pi.start)))",
                                    days: max(1, Cal.days(from: i.start, to: pi.start))))
            }
        }
        for b in blockers[id] ?? [] {
            guard let bt = byID[b], let bi = bt.interval else { continue }
            if i.start <= bi.end && !bt.isDone {
                out.append(Conflict(kind: .startsBeforeDependency, taskID: id, otherID: b,
                                    message: "Beginnt, bevor „\(bt.title)“ fertig ist (\(Fmt.dayMonth.string(from: bi.end)))",
                                    days: max(1, Cal.days(from: i.start, to: bi.end) + 1)))
            }
        }
        for c in kids(id) where !c.isDone {
            if let ci = c.interval, ci.end > i.end {
                out.append(Conflict(kind: .childEndsLater, taskID: id, otherID: c.id,
                                    message: "Subtask „\(c.title)“ endet später (\(Fmt.dayMonth.string(from: ci.end)))",
                                    days: max(1, Cal.days(from: i.end, to: ci.end))))
            }
        }
        return out
    }

    /// Every conflict, reported once (on the later/child side).
    var allConflicts: [Conflict] {
        if let c = memo.allConflicts { return c }
        let c = data.tasks.flatMap { conflicts(of: $0.id) }.filter { $0.kind != .childEndsLater }
        memo.allConflicts = c
        return c
    }

    /// Open tasks of this week plus overdue ones (shown on the collapsed island).
    var openCount: Int {
        if let n = memo.openCount { return n }
        let n = Set((thisWeek + overdue).filter { !$0.isDone }.map(\.id)).count
        memo.openCount = n
        return n
    }

    /// Open tasks whose time span includes today (what runs in parallel right now).
    var runningToday: [TaskItem] {
        if let t = memo.runningToday { return t }
        let today = Cal.day(now)
        let out = data.tasks.filter { t in
            guard !t.isDone, let i = t.interval ?? (kids(t.id).isEmpty ? nil : span(of: t.id)) else { return false }
            return i.start <= today && today <= i.end
        }
        memo.runningToday = out
        return out
    }

    /// Open tasks coming up next (overdue first, the longest overdue leading, then by start/due date). Used by the island.
    func upcoming(limit: Int = 6) -> [TaskItem] {
        if let all = memo.upcoming { return Array(all.prefix(limit)) }
        let today = Cal.day(now)
        let all = actionable
            .compactMap { t in t.interval.map { (task: t, start: max($0.start, today), end: $0.end, score: score(t)) } }
            .sorted { a, b in
                let ao = a.end < today, bo = b.end < today
                if ao != bo { return ao }
                // The longest overdue leads, so the days late shown in the notch keep counting up instead of
                // falling back to 1 when another task becomes overdue.
                if ao, a.end != b.end { return a.end < b.end }
                if a.start != b.start { return a.start < b.start }
                return a.score > b.score
            }
            .map(\.task)
        memo.upcoming = all
        return Array(all.prefix(limit))
    }
}
