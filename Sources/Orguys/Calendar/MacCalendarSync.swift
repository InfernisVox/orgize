import AppKit
import EventKit
import OrguysCore

/// Reads events from the calendars macOS knows (Apple Kalender with iCloud, Outlook/Exchange, Google, CalDAV …).
/// Read-only and local: EventKit hands over what macOS already synced; orguys itself goes online for none of it.
@MainActor
@Observable
final class MacCalendarSync {
    enum Status: Equatable { case off, needsAccess, denied, ready }

    struct Source: Identifiable {
        let id: String
        let title: String
        let calendars: [Info]
    }
    struct Info: Identifiable, Hashable {
        let id: String
        let title: String
        let colorHex: String
    }

    private(set) var status: Status = .off
    private(set) var sources: [Source] = []

    @ObservationIgnored private let store: AppStore
    @ObservationIgnored private let ek = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var pending: DispatchWorkItem?

    init(store: AppStore) { self.store = store }

    var settings: MacCalendarSettings { store.data.macCalendars }

    func start() {
        guard settings.enabled else { status = .off; return }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: attach()
        case .notDetermined: status = .needsAccess
        default: status = .denied
        }
    }

    func setEnabled(_ on: Bool) async {
        guard on else {
            detach()
            store.updateMacCalendars { $0.enabled = false }
            store.setEvents([], fromMac: true)
            status = .off
            return
        }
        let granted = (try? await ek.requestFullAccessToEvents()) ?? false
        guard granted else { status = .denied; return }
        store.updateMacCalendars { $0.enabled = true }
        attach()
    }

    func setRead(_ id: String, _ on: Bool) {
        store.updateMacCalendars { s in
            s.readCalendarIDs.removeAll { $0 == id }
            if on { s.readCalendarIDs.append(id) }
        }
        reload()
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }

    func openInternetAccounts() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!)
    }

    private func attach() {
        status = .ready
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: ek, queue: .main) { _ in
                MainActor.assumeIsolated { self.scheduleReload() }
            }
        }
        reload()
    }

    private func detach() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    private func scheduleReload() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reload() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func reload() {
        guard status == .ready else { return }
        let calendars = ek.calendars(for: .event)
        sources = Dictionary(grouping: calendars) { $0.source.sourceIdentifier }
            .map { _, cals in
                Source(id: cals[0].source.sourceIdentifier, title: cals[0].source.title,
                       calendars: cals.map { Info(id: $0.calendarIdentifier, title: $0.title, colorHex: Self.hex($0.color)) }
                           .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending })
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        // Once: read all calendars (not only the subscribed one chosen before); birthdays stay out.
        if !UserDefaults.standard.bool(forKey: "maccalendars.readAll.v1") {
            UserDefaults.standard.set(true, forKey: "maccalendars.readAll.v1")
            let add = calendars.filter { $0.type != .birthday }.map(\.calendarIdentifier)
            store.updateMacCalendars { s in s.readCalendarIDs = Array(Set(s.readCalendarIDs + add)) }
        }
        let wanted = Set(settings.readCalendarIDs)
        let chosen = calendars.filter { wanted.contains($0.calendarIdentifier) }
        guard !chosen.isEmpty else { store.setEvents([], fromMac: true); return }
        let now = Date()
        let from = Cal.add(days: -30, to: Cal.day(now)), to = Cal.add(days: 180, to: Cal.day(now))
        let events = ek.events(matching: ek.predicateForEvents(withStart: from, end: to, calendars: chosen)).map { e in
            CalendarEvent(id: MacCalendarSettings.idPrefix + (e.calendarItemIdentifier) + "@" + String(Int(e.startDate.timeIntervalSince1970)),
                          calendarID: MacCalendarSettings.idPrefix + e.calendar.calendarIdentifier,
                          title: e.title ?? "Termin", start: e.startDate,
                          end: e.isAllDay ? Cal.add(days: 1, to: Cal.day(e.endDate)) : e.endDate,
                          isAllDay: e.isAllDay, colorHex: Self.hex(e.calendar.color), isFromOrgize: false,
                          location: e.location.map { String($0.prefix(300)) }, details: e.notes.map { String($0.prefix(2000)) })
        }
        store.setEvents(events, fromMac: true)
    }

    private static func hex(_ c: NSColor?) -> String {
        guard let c = c?.usingColorSpace(.sRGB) else { return "#3B82F6" }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
