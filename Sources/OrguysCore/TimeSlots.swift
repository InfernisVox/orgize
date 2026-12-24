import Foundation

/// A planned block of time on one day ("Sa 10:00–12:00").
public struct TimeSlot: Codable, Hashable, Sendable {
    public var start: Date
    public var minutes: Int
    public init(start: Date, minutes: Int) { self.start = start; self.minutes = minutes }
    public var end: Date { start.addingTimeInterval(Double(minutes) * 60) }

    /// "Sa 27.12. · 10:00–12:00"
    public var label: String {
        "\(Fmt.weekdayDay.string(from: start)) · \(Fmt.time.string(from: start))–\(Fmt.time.string(from: end))"
    }
}

/// Free time for hobby projects (DIY): evenings on workdays, daytime on weekends and holidays,
/// minus calendar appointments and slots already taken. Suggests one block per task.
public struct SlotSuggester: Sendable {
    /// Hours (24 h) in which a block may lie.
    public var workdayWindow: (from: Int, to: Int) = (18, 21)
    public var freeDayWindow: (from: Int, to: Int) = (10, 18)
    /// Days ahead that are searched.
    public var days = 14
    /// Kept free before and after an appointment.
    public var bufferMinutes = 15
    /// Without an estimate a task gets this long.
    public var defaultMinutes = 120
    /// At most this many hobby blocks on a workday evening.
    public var perWorkday = 1

    public init() {}

    /// Is this a project for hobby work (name contains "DIY", "Heimwerk", "Basteln" …)?
    public static func isHobbyProject(_ p: Project) -> Bool {
        let n = p.name.lowercased()
        return ["diy", "heimwerk", "basteln", "werkstatt", "garten", "renovier"].contains { n.contains($0) }
    }

    /// Tasks that should get a block: open, real work, no own subtasks (those are planned instead),
    /// not archived, and without a slot that still lies ahead.
    public static func candidates(in data: AppData, projectIDs: Set<UUID>, now: Date = Date()) -> [TaskItem] {
        let parents = Set(data.tasks.compactMap { t in t.isDone ? nil : t.parentID })
        return data.tasks.filter { t in
            guard let pid = t.projectID, projectIDs.contains(pid), !t.isDone, t.archivedAt == nil else { return false }
            guard t.kind == .task || t.kind == .review else { return false }
            if parents.contains(t.id) { return false }
            if let s = t.slot, s.end > now { return false }
            return true
        }
    }

    /// Suggestions for `tasks`, most urgent first. Busy are timed calendar events and all slots already planned.
    public func suggest(for tasks: [TaskItem], data: AppData, now: Date = Date()) -> [UUID: TimeSlot] {
        let planner = Planner(data, now: now)
        var busy: [(Date, Date)] = data.events
            .filter { !$0.isAllDay && !$0.isFromOrgize && $0.end > now }
            .map { ($0.start.addingTimeInterval(-Double(bufferMinutes) * 60), $0.end.addingTimeInterval(Double(bufferMinutes) * 60)) }
        busy += data.tasks.compactMap { $0.slot }.filter { $0.end > now }.map { ($0.start, $0.end) }

        // Blockers first, then by score (priority, due date).
        let ids = Set(tasks.map(\.id))
        let ordered = tasks.sorted { a, b in
            let ab = planner.blockers[b.id]?.contains(a.id) ?? false, ba = planner.blockers[a.id]?.contains(b.id) ?? false
            if ab != ba { return ab }
            let sa = planner.score(a), sb = planner.score(b)
            if sa != sb { return sa > sb }
            return (a.interval?.end ?? .distantFuture) < (b.interval?.end ?? .distantFuture)
        }
        var result: [UUID: TimeSlot] = [:]
        var perDay: [Date: Int] = [:]
        let cal = Cal.shared
        let firstStart = Self.roundUp(now)
        for t in ordered {
            let want = max(30, Int(((t.estimateHours.map { $0 * 60 }) ?? Double(defaultMinutes)).rounded()))
            // Not before the task's own start, nor before blockers planned here.
            var earliest = firstStart
            if let s = t.interval?.start, s > earliest { earliest = s }
            for b in planner.blockers[t.id] ?? [] where ids.contains(b) {
                if let bs = result[b] { earliest = max(earliest, bs.end) }
            }
            search: for offset in 0..<days {
                let day = Cal.add(days: offset, to: Cal.day(now))
                let free = cal.isDateInWeekend(day) || Holidays.name(for: day) != nil
                let w = free ? freeDayWindow : workdayWindow
                if !free && perDay[day, default: 0] >= perWorkday { continue }
                guard let wStart = cal.date(bySettingHour: w.from, minute: 0, second: 0, of: day),
                      let wEnd = cal.date(bySettingHour: w.to, minute: 0, second: 0, of: day) else { continue }
                let length = min(want, Int(wEnd.timeIntervalSince(wStart) / 60))
                var cursor = max(wStart, earliest)
                cursor = Self.roundUp(cursor)
                while cursor.addingTimeInterval(Double(length) * 60) <= wEnd {
                    let end = cursor.addingTimeInterval(Double(length) * 60)
                    if let clash = busy.filter({ $0.0 < end && $0.1 > cursor }).map(\.1).max() {
                        cursor = Self.roundUp(clash)
                        continue
                    }
                    let slot = TimeSlot(start: cursor, minutes: length)
                    result[t.id] = slot
                    busy.append((cursor, end.addingTimeInterval(Double(bufferMinutes) * 60)))
                    perDay[day, default: 0] += 1
                    break search
                }
            }
        }
        return result
    }

    /// Next full half hour.
    static func roundUp(_ d: Date) -> Date {
        let c = Cal.shared.dateComponents([.minute, .second], from: d)
        let m = (c.minute ?? 0), s = (c.second ?? 0)
        if m % 30 == 0 && s == 0 { return d }
        return d.addingTimeInterval(Double((30 - m % 30) * 60 - s))
    }
}
