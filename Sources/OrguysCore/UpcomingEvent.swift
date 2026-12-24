import Foundation

/// The appointment the island counts down to. `nextChange` tells when to look again, so nothing has to poll.
public enum UpcomingEvent {
    /// How long after the start it stays, for joining late.
    public static let grace: TimeInterval = 5 * 60

    static func candidates(_ events: [CalendarEvent]) -> [CalendarEvent] { events.filter { !$0.isAllDay && !$0.isFromOrgize } }

    /// The next one that starts within `lead` minutes, or began up to five minutes ago (unless the next one is already close).
    public static func current(in events: [CalendarEvent], lead: Int, now: Date = Date()) -> CalendarEvent? {
        let shown = candidates(events).filter { e in
            e.start.timeIntervalSince(now) <= Double(lead) * 60 && now < min(e.start.addingTimeInterval(grace), e.end)
        }
        .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
        return shown.first { $0.start > now } ?? shown.last
    }

    /// Whole minutes until the start, rounded up; 0 = has begun.
    public static func minutes(to e: CalendarEvent, now: Date = Date()) -> Int {
        max(0, Int((e.start.timeIntervalSince(now) / 60).rounded(.up)))
    }
    public static func countdown(_ e: CalendarEvent, now: Date = Date()) -> String {
        let m = minutes(to: e, now: now)
        return m == 0 ? "jetzt" : m < 60 ? "\(m) Min." : m % 60 == 0 ? "\(m / 60) Std." : "\(m / 60):\(m % 60 < 10 ? "0" : "")\(m % 60) Std."
    }

    /// The next moment the island would look different: the next minute while something counts down, otherwise the
    /// moment the next event comes within `lead`. nil = nothing ahead.
    public static func nextChange(in events: [CalendarEvent], lead: Int, now: Date = Date()) -> Date? {
        var at: [Date] = []
        if let e = current(in: events, lead: lead, now: now) {
            if e.start > now {
                let left = e.start.timeIntervalSince(now), step = left.truncatingRemainder(dividingBy: 60)
                at.append(now.addingTimeInterval(step < 0.05 ? min(60, left) : step))
            } else { at.append(min(e.start.addingTimeInterval(grace), e.end)) }
        }
        if let next = candidates(events).map({ $0.start.addingTimeInterval(-Double(lead) * 60) }).filter({ $0 > now }).min() { at.append(next) }
        return at.min()
    }
}
