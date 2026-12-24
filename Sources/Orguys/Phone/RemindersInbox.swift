import AppKit
import EventKit
import OrguysCore

/// iPhone → orguys without a server of our own: the Reminders list "orguys" (synced by iCloud) is an inbox.
/// New, open reminders there become tasks (or shopping items) and are then ticked off in Reminders.
/// orguys makes no network connection for this; macOS syncs the list.
@MainActor
@Observable
final class RemindersInbox {
    enum Status: Equatable {
        case off, needsAccess, denied, ready, working, error(String)
    }

    private(set) var status: Status = .off
    /// Account of the list, e.g. "iCloud" (only that one reaches the iPhone).
    private(set) var accountName = ""
    private(set) var accountSyncs = true
    private(set) var lastMessage = ""

    @ObservationIgnored private let store: AppStore
    @ObservationIgnored private let ek = EKEventStore()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pending: DispatchWorkItem?

    init(store: AppStore) {
        self.store = store
    }

    var settings: ReminderSettings { store.data.reminders }

    /// Called at launch: resumes when it was switched on before.
    func start() {
        guard settings.enabled else { status = .off; return }
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            attach()
        case .notDetermined:
            status = .needsAccess
        default:
            status = .denied
        }
    }

    /// Switch in Settings.
    func setEnabled(_ on: Bool) async {
        if !on {
            detach()
            store.updateReminders { $0.enabled = false }
            status = .off
            return
        }
        do {
            let granted = try await ek.requestFullAccessToReminders()
            guard granted else {
                status = .denied
                return
            }
        } catch {
            status = .error("Zugriff auf Erinnerungen nicht möglich: \(error.localizedDescription)")
            return
        }
        store.updateReminders { $0.enabled = true }
        attach()
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!)
    }

    // MARK: Wiring

    private func attach() {
        guard let list = ensureList() else { return }
        accountName = list.source.title
        accountSyncs = list.source.sourceType != .local
        status = .ready
        if observers.isEmpty {
            let nc = NotificationCenter.default
            // iCloud delivered something new (fires while orguys runs, also in the background).
            observers.append(nc.addObserver(forName: .EKEventStoreChanged, object: ek, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleImport() }
            })
            observers.append(nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleImport() }
            })
            // Only a safety net: the notification above arrives with every change.
            timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.importNow() }
            }
            timer?.tolerance = 5 * 60
        }
        importNow()
    }

    private func detach() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        timer?.invalidate(); timer = nil
        pending?.cancel(); pending = nil
    }

    /// The list "orguys": the saved one, one with that name, or a new one in the iCloud account.
    private func ensureList() -> EKCalendar? {
        let lists = ek.calendars(for: .reminder)
        if let id = settings.listID, let l = lists.first(where: { $0.calendarIdentifier == id }) { return l }
        if let l = lists.first(where: { $0.title.caseInsensitiveCompare(settings.listName) == .orderedSame }) {
            store.updateReminders { $0.listID = l.calendarIdentifier }
            return l
        }
        let sources = ek.sources
        let source = sources.first { $0.sourceType == .calDAV && $0.title.localizedCaseInsensitiveContains("icloud") }
            ?? ek.defaultCalendarForNewReminders()?.source
            ?? sources.first { $0.sourceType == .calDAV }
            ?? sources.first { $0.sourceType == .local }
        guard let source else {
            status = .error("Kein Erinnerungen-Konto gefunden. Ist iCloud für Erinnerungen eingeschaltet?")
            return nil
        }
        let list = EKCalendar(for: .reminder, eventStore: ek)
        list.title = settings.listName
        list.source = source
        list.cgColor = NSColor(Theme.lime).cgColor // orguys lime
        do {
            try ek.saveCalendar(list, commit: true)
        } catch {
            status = .error("Die Liste „\(settings.listName)“ konnte nicht angelegt werden: \(error.localizedDescription)")
            return nil
        }
        store.updateReminders { $0.listID = list.calendarIdentifier }
        return list
    }

    // MARK: Import

    private func scheduleImport() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.importNow() } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    /// Plain values read from one reminder (EKReminder itself must stay on its store's side).
    private struct Item: Sendable {
        let id: String
        let title: String
        let notes: String?
        let due: Date?
        let dueHasTime: Bool
        let priority: Int
    }

    func importNow() {
        guard settings.enabled, status != .working,
              EKEventStore.authorizationStatus(for: .reminder) == .fullAccess,
              let list = ensureList() else { return }
        status = .working
        let predicate = ek.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [list])
        ek.fetchReminders(matching: predicate) { [weak self] reminders in
            let items: [Item] = (reminders ?? []).map { r in
                let comps = r.dueDateComponents
                return Item(id: r.calendarItemIdentifier, title: r.title ?? "", notes: r.notes,
                            due: comps.flatMap { Calendar.current.date(from: $0) },
                            dueHasTime: comps?.hour != nil, priority: r.priority)
            }
            Task { @MainActor in self?.apply(items) }
        }
    }

    private func apply(_ items: [Item]) {
        guard !items.isEmpty else { status = .ready; return }
        let people = store.data.people.map(\.name)
        let projects = store.data.projects.map(\.name)
        let inbound = items.compactMap { i -> (id: String, inbound: ReminderInbound)? in
            ReminderInbox.interpret(title: i.title, notes: i.notes, due: i.due, dueHasTime: i.dueHasTime,
                                    priority: i.priority, knownPeople: people, projects: projects)
                .map { (i.id, $0) }
        }
        let n = store.importFromPhone(inbound)
        // Tick everything handled off in Reminders, so the list on the phone shows what is still new.
        var failed = 0
        for i in items {
            guard let r = ek.calendarItem(withIdentifier: i.id) as? EKReminder else { continue }
            r.isCompleted = true
            do { try ek.save(r, commit: false) } catch { failed += 1 }
        }
        try? ek.commit()
        if n > 0 { lastMessage = n == 1 ? "1 Eintrag übernommen" : "\(n) Einträge übernommen" }
        status = failed > 0 ? .error("\(failed) Einträge konnten in Erinnerungen nicht abgehakt werden.") : .ready
    }
}
