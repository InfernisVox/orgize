import AppKit
import SwiftUI
import OrguysCore

/// Knows which appointment is about to start. It sleeps until something would look different: hours when nothing is
/// ahead, a minute while the countdown runs. Nothing here polls.
@MainActor @Observable
final class EventClock {
    static let shared = EventClock()
    private(set) var event: CalendarEvent?
    /// "12 Min.", "jetzt"
    private(set) var text = ""
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// When the clock looks next (for the tests in the running app).
    var nextLook: Date? { timer?.fireDate }

    func start(store: AppStore) {
        self.store = store
        if observers.isEmpty {
            // Timers stand still while the Mac sleeps, and somebody may change the clock or the time zone.
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { EventClock.shared.refresh() }
            })
            observers.append(NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { EventClock.shared.refresh() }
            })
        }
        refresh()
    }
    func stop() {
        timer?.invalidate(); timer = nil
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) }
        observers = []; store = nil
        if event != nil { event = nil; text = "" }
    }

    func refresh(now: Date = Date()) {
        guard let store else { return }
        timer?.invalidate(); timer = nil
        let events = store.data.events, lead = store.data.island.eventLead
        let e = UpcomingEvent.current(in: events, lead: lead, now: now), t = e.map { UpcomingEvent.countdown($0, now: now) } ?? ""
        if e != event { event = e }
        if t != text { text = t }
        guard let at = UpcomingEvent.nextChange(in: events, lead: lead, now: now) else { return }
        // A hair later, so the minute has really passed when it looks.
        let next = Timer(fire: at.addingTimeInterval(0.2), interval: 0, repeats: false) { _ in MainActor.assumeIsolated { EventClock.shared.refresh() } }
        next.tolerance = e == nil ? 5 : 1
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }
}

/// In the closed island, in place of the right wing: "12 Min."
struct EventWing: View {
    let event: CalendarEvent
    static let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
    var body: some View {
        Text(EventClock.shared.text).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize()
            .foregroundStyle(Theme.lime)
            .help("\(event.title), \(Fmt.time.string(from: event.start))")
            .accessibilityLabel("\(event.title) \(EventClock.shared.text == "jetzt" ? "jetzt" : "in \(EventClock.shared.text)")")
    }
}

/// In the open island: title, time and place, with "Beitreten" for video calls.
struct EventStrip: View {
    let event: CalendarEvent
    let open: () -> Void
    var body: some View {
        let clock = EventClock.shared, url = event.meetingURL
        let place = url == nil ? event.location.flatMap { $0.isEmpty ? nil : $0 } : nil
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2).fill(Color(hex: event.colorHex ?? "#3B82F6")).frame(width: 3, height: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event.title.isEmpty ? "Termin" : event.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                        Text([clock.text == "jetzt" ? "Beginnt jetzt" : "in \(clock.text)", "\(Fmt.time.string(from: event.start))–\(Fmt.time.string(from: event.end))", place]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Theme.beige.opacity(0.6)).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Im Kalender zeigen")
            if let url {
                Button { NSWorkspace.shared.open(url) } label: {
                    Label("Beitreten", systemImage: "video.fill").font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10).frame(height: 26)
                        .foregroundStyle(Color.black).background(Capsule().fill(Theme.lime))
                }
                .buttonStyle(.plain).help(url.host ?? "")
            }
        }
        .padding(6).padding(.leading, 2)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.beige.opacity(0.06)))
    }
}
