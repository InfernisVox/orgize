import Foundation

/// Today's appointments in reading order: all-day first, then by time, each with its state at `now`.
public enum DayAgenda {
    public enum State: Equatable { case allDay, past, now, next, later }
    public struct Row: Identifiable, Equatable {
        public let event: CalendarEvent
        public let state: State
        /// "ganztägig", "09:00" or, for one that began the day before, "bis 00:55".
        public let time: String
        public var id: String { event.id }
    }

    public static func rows(_ events: [CalendarEvent], on day: Date, now: Date = Date()) -> [Row] {
        let start = Cal.day(day), end = Cal.add(days: 1, to: start)
        let shown = events.filter { !$0.isFromOrgize && $0.start < end && $0.end > start }
        func whole(_ e: CalendarEvent) -> Bool { e.isAllDay || (e.start <= start && e.end >= end) }
        let timed = shown.filter { !whole($0) }.sorted { (max($0.start, start), $0.end, $0.title) < (max($1.start, start), $1.end, $1.title) }
        let next = timed.first { $0.start > now }?.start
        return shown.filter(whole).sorted { $0.title < $1.title }.map { Row(event: $0, state: .allDay, time: "ganztägig") }
            + timed.map { e in
                let state: State = e.end <= now ? .past : e.start <= now ? .now : e.start == next ? .next : .later
                return Row(event: e, state: state, time: e.start < start ? "bis \(clock(e.end))" : clock(e.start))
            }
    }

    /// The moments today at which a row changes its state, so the view needs no minute timer.
    public static func changes(_ events: [CalendarEvent], on day: Date, now: Date = Date()) -> [Date] {
        let start = Cal.day(day), end = Cal.add(days: 1, to: start)
        return Set(events.filter { !$0.isAllDay && !$0.isFromOrgize }.flatMap { [$0.start, $0.end] }).filter { $0 > now && $0 < end }.sorted()
    }

    private static func clock(_ d: Date) -> String {
        let c = Cal.shared.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
