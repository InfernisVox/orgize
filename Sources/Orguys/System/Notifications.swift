import AppKit
import UserNotifications
import OrguysCore

/// Hands the reminders planned by `ReminderPlan` to macOS and reacts to „Erledigt“ and „Später“.
@MainActor @Observable
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    enum Access { case unknown, granted, denied }
    private(set) var access: Access = .unknown

    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private var last: [PlannedNotice] = []
    @ObservationIgnored private var timer: Timer?

    /// The notification centre only exists for a real app bundle (not for `swift run` or previews).
    static var isAvailable: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    private var center: UNUserNotificationCenter? { Self.isAvailable ? .current() : nil }

    func start(store: AppStore) {
        self.store = store
        guard let center else { return }
        center.delegate = self
        let done = UNNotificationAction(identifier: "done", title: "Erledigt")
        let hour = UNNotificationAction(identifier: "hour", title: "In 1 Stunde")
        let tomorrow = UNNotificationAction(identifier: "tomorrow", title: "Morgen früh")
        let join = UNNotificationAction(identifier: "join", title: "Beitreten", options: .foreground)
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "task", actions: [done, hour, tomorrow], intentIdentifiers: []),
            UNNotificationCategory(identifier: "call", actions: [join], intentIdentifiers: []),
        ])
        // The plan only reaches as far as macOS keeps pending requests, so it is topped up now and then.
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated { NotificationService.shared.refresh() }
        }
        timer?.tolerance = 600
        Task { await updateAccess(); refresh() }
    }

    func updateAccess() async {
        guard let center else { return }
        let status = await center.notificationSettings().authorizationStatus
        access = status == .authorized || status == .provisional ? .granted : status == .denied ? .denied : .unknown
    }

    func setEnabled(_ on: Bool) async {
        if on, let center {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            await updateAccess()
        }
        store?.mutate { $0.notifications.enabled = on }
        refresh()
    }

    func refresh() {
        guard let store, let center else { return }
        let plan = ReminderPlan.notices(store.data)
        guard plan != last else { return }
        last = plan
        center.getPendingNotificationRequests { pending in
            let ours = pending.map(\.identifier).filter { $0.hasPrefix("task-") || $0.hasPrefix("event-") }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            for n in plan {
                let c = UNMutableNotificationContent()
                c.title = n.title; c.body = n.body; c.sound = .default
                c.categoryIdentifier = n.taskID != nil ? "task" : n.link != nil ? "call" : ""
                c.userInfo = ["task": n.taskID?.uuidString ?? "", "link": n.link?.absoluteString ?? ""]
                let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: n.date)
                center.add(UNNotificationRequest(identifier: n.id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
            }
        }
    }

    /// For timers (cooking, focus): shown now, plus a sound that also works without permission.
    func alert(_ title: String, _ body: String) {
        NSSound(named: "Glass")?.play()
        guard let center, access == .granted else { NSApp.requestUserAttention(.criticalRequest); return }
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        center.add(UNNotificationRequest(identifier: "timer-\(UUID())", content: c, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let info = r.notification.request.content.userInfo
        let task = UUID(uuidString: info["task"] as? String ?? ""), link = URL(string: info["link"] as? String ?? "")
        await handle(r.actionIdentifier, task: task, link: link)
    }

    private func handle(_ action: String, task: UUID?, link: URL?) {
        guard let store else { return }
        if let link, action == "join", MeetingLink.accepts(link) { NSWorkspace.shared.open(link); return }
        guard let task, let t = store.task(task) else { NSApp.activate(); return }
        switch action {
        case "done": if !t.isDone { store.toggleDone(task) }
        case "hour": store.update(task) { $0.snoozedUntil = Date().addingTimeInterval(3600) }
        case "tomorrow":
            let hour = store.data.notifications.hour
            store.update(task) { $0.snoozedUntil = Cal.shared.date(bySettingHour: hour, minute: 0, second: 0, of: Cal.add(days: 1, to: Date())) }
        default:
            NSApp.activate()
            store.selection = task
            store.goToBoard(task)
        }
    }
}
