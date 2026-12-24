import Foundation

/// "jeden Montag", "alle 2 Wochen", "3 Tage nach Erledigung".
public struct Recurrence: Codable, Hashable, Sendable {
    public enum Unit: String, Codable, CaseIterable, Identifiable, Sendable {
        case day, week, month, year
        public var id: String { rawValue }
        public func label(_ n: Int) -> String {
            switch self {
            case .day: n == 1 ? "Tag" : "Tage"
            case .week: n == 1 ? "Woche" : "Wochen"
            case .month: n == 1 ? "Monat" : "Monate"
            case .year: n == 1 ? "Jahr" : "Jahre"
            }
        }
    }
    public var unit: Unit
    public var every: Int
    /// Calendar weekdays (1 = Sunday … 7 = Saturday); only with `unit == .week`, empty = same weekday.
    public var weekdays: [Int]
    /// Counts from the day it was ticked off instead of from the due date.
    public var afterCompletion: Bool
    /// Day of the month it belongs to, so the 31st comes back after a short month.
    public var monthDay: Int?

    public init(unit: Unit, every: Int = 1, weekdays: [Int] = [], afterCompletion: Bool = false, monthDay: Int? = nil) {
        self.unit = unit; self.every = max(1, every); self.weekdays = weekdays
        self.afterCompletion = afterCompletion; self.monthDay = monthDay
    }

    static let dayNames = [2: "Mo", 3: "Di", 4: "Mi", 5: "Do", 6: "Fr", 7: "Sa", 1: "So"]
    static let longNames = [2: "Montag", 3: "Dienstag", 4: "Mittwoch", 5: "Donnerstag", 6: "Freitag", 7: "Samstag", 1: "Sonntag"]
    public static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]
    public static func shortName(_ w: Int) -> String { dayNames[w] ?? "" }

    public var label: String {
        if afterCompletion { return "\(every) \(unit.label(every)) nach Erledigung" }
        let days = Self.weekdayOrder.filter(weekdays.contains)
        if unit == .week, !days.isEmpty {
            let prefix = every == 1 ? "" : "alle \(every) Wochen "
            if days == [2, 3, 4, 5, 6] { return prefix + "werktags" }
            if days.count == 1, every == 1 { return "jeden " + (Self.longNames[days[0]] ?? "") }
            return prefix + days.map(Self.shortName).joined(separator: ", ")
        }
        if every == 1 {
            switch unit { case .day: return "täglich"; case .week: return "wöchentlich"; case .month: return "monatlich"; case .year: return "jährlich" }
        }
        return "alle \(every) \(unit.label(every))"
    }

    /// Next due day after `due` (and after `today`: missed occurrences are skipped, not piled up).
    public func next(after due: Date, completed: Date) -> Date {
        let done = Cal.day(completed)
        if afterCompletion { return max(step(done), Cal.add(days: 1, to: done)) }
        var d = Cal.day(due)
        for _ in 0..<4000 {
            d = step(d)
            if d > done { return d }
        }
        return Cal.add(days: 1, to: done)
    }

    private func step(_ d: Date) -> Date {
        let c = Cal.shared
        switch unit {
        case .day: return Cal.add(days: every, to: d)
        case .week:
            guard !weekdays.isEmpty, !afterCompletion else { return Cal.add(days: 7 * every, to: d) }
            let monday = Cal.week(containing: d).start
            let offset = Cal.days(from: monday, to: d)
            let offsets = weekdays.map { ($0 + 5) % 7 }.sorted() // Monday = 0
            if let n = offsets.first(where: { $0 > offset }) { return Cal.add(days: n, to: monday) }
            return Cal.add(days: 7 * every + (offsets.first ?? 0), to: monday)
        case .month, .year:
            let months = unit == .month ? every : 12 * every
            var comp = c.dateComponents([.year, .month], from: d); comp.day = 1
            guard let first = c.date(from: comp), let target = c.date(byAdding: .month, value: months, to: first) else { return Cal.add(days: 30, to: d) }
            let len = c.range(of: .day, in: .month, for: target)?.count ?? 28
            return Cal.add(days: min(monthDay ?? c.component(.day, from: d), len) - 1, to: Cal.day(target))
        }
    }

    /// First due day for a new task without a date.
    public func first(from today: Date) -> Date {
        let t = Cal.day(today)
        guard unit == .week, !weekdays.isEmpty else { return t }
        return (0..<7).map { Cal.add(days: $0, to: t) }.first { weekdays.contains(Cal.shared.component(.weekday, from: $0)) } ?? t
    }

    /// Finds a repetition in typed text and returns it with the text left over.
    public static func parse(_ text: String) -> (rule: Recurrence, rest: String)? {
        var s = text
        func take(_ p: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: "(?<![\\p{L}\\d])(?:" + p + ")(?![\\p{L}\\d])", options: .caseInsensitive),
                  let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) else { return nil }
            let g = (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
            s.replaceSubrange(r, with: " ")
            return g
        }
        func unit(_ w: String) -> Unit {
            let l = w.lowercased()
            return l.hasPrefix("tag") ? .day : l.hasPrefix("woche") ? .week : l.hasPrefix("monat") ? .month : .year
        }
        let units = "tage?n?|wochen?|monate?n?|jahre?n?"
        let days = longNames.mapValues { $0.lowercased() }
        let dayAlt = days.values.joined(separator: "|")
        if let g = take("(?:immer\\s+)?(\\d{1,3})\\s+(\(units))\\s+nach\\s+(?:der\\s+)?erledigung"), let n = Int(g[1]), n > 0 {
            return (Recurrence(unit: unit(g[2]), every: n, afterCompletion: true), s)
        }
        if take("werktags|jeden\\s+(?:werktag|arbeitstag)") != nil { return (Recurrence(unit: .week, weekdays: [2, 3, 4, 5, 6]), s) }
        if let g = take("(?:jeden|immer)\\s+(?:am\\s+)?((?:\(dayAlt))s?(?:\\s*(?:,|und)\\s*(?:jeden\\s+)?(?:\(dayAlt))s?)*)") {
            let l = g[1].lowercased()
            return (Recurrence(unit: .week, weekdays: weekdayOrder.filter { l.contains(days[$0]!) }), s)
        }
        if let g = take("(\(dayAlt))s"), let w = days.first(where: { $0.value == g[1].lowercased() })?.key { return (Recurrence(unit: .week, weekdays: [w]), s) }
        if let g = take("alle\\s+(\\d{1,3}|zwei|drei|vier|sechs)\\s+(\(units))") {
            let n = Int(g[1]) ?? ["zwei": 2, "drei": 3, "vier": 4, "sechs": 6][g[1].lowercased()] ?? 1
            return n > 0 ? (Recurrence(unit: unit(g[2]), every: n), s) : nil
        }
        if take("täglich|jeden\\s+tag") != nil { return (Recurrence(unit: .day), s) }
        if take("wöchentlich|jede\\s+woche") != nil { return (Recurrence(unit: .week), s) }
        if take("monatlich|jeden\\s+monat") != nil { return (Recurrence(unit: .month), s) }
        if take("jährlich|jedes\\s+jahr") != nil { return (Recurrence(unit: .year), s) }
        return nil
    }
}

public extension AppData {
    /// Creates the next occurrence of a repeating task that was just ticked off. The finished one moves to the
    /// archive, the new one (with its reopened subtasks) takes its place. Returns the new task's id.
    @discardableResult
    mutating func spawnNextOccurrence(of id: UUID, now: Date = Date()) -> UUID? {
        guard let i = tasks.firstIndex(where: { $0.id == id }), var rule = tasks[i].recurrence, tasks[i].isDone else { return nil }
        let old = tasks[i]
        let oldEnd = old.interval?.end ?? Cal.day(now)
        if rule.unit == .month || rule.unit == .year, rule.monthDay == nil { rule.monthDay = Cal.shared.component(.day, from: oldEnd) }
        let end = rule.next(after: oldEnd, completed: now)
        let shift = Cal.days(from: oldEnd, to: end)

        var tree = [id], queue = [id]
        while let p = queue.popLast() {
            for t in tasks where t.parentID == p && !tree.contains(t.id) { tree.append(t.id); queue.append(t.id) }
        }
        let map = Dictionary(uniqueKeysWithValues: tree.map { ($0, UUID()) })
        var copies: [TaskItem] = []
        for t in tasks where map[t.id] != nil {
            var n = t
            n.id = map[t.id]!
            if t.id == id {
                n.recurrence = rule
                if t.interval == nil { n.start = end; n.end = end }
            } else {
                n.parentID = t.parentID.flatMap { map[$0] }
            }
            n.start = n.id == map[id] && t.interval == nil ? end : t.start.map { Cal.add(days: shift, to: $0) }
            n.end = n.id == map[id] && t.interval == nil ? end : t.end.map { Cal.add(days: shift, to: $0) }
            n.slot = t.slot.map { TimeSlot(start: Cal.add(days: shift, to: $0.start), minutes: $0.minutes) }
            n.status = .todo; n.completedAt = nil; n.createdAt = now
            n.archivedAt = nil; n.unarchivedAt = nil; n.snoozedUntil = nil
            n.googleEventID = nil; n.exportedFingerprint = nil; n.sourceEventID = nil
            n.baselineStart = nil; n.baselineEnd = nil; n.trackedMinutes = nil
            n.checklist = t.checklist?.map { ChecklistItem(title: $0.title) }
            copies.append(n)
        }
        for j in tasks.indices where map[tasks[j].id] != nil {
            tasks[j].recurrence = nil
            tasks[j].isFocus = false
            tasks[j].archivedAt = now
        }
        tasks += copies
        let inner = dependencies.compactMap { d -> Dependency? in
            guard let a = map[d.from], let b = map[d.to] else { return nil }
            return Dependency(from: a, to: b)
        }
        dependencies += inner
        return map[id]
    }
}
