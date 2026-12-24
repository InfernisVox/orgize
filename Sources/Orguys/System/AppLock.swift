import AppKit
import LocalAuthentication
import SwiftUI
import OrguysCore

/// Hides locked notes and the receipts until Touch ID or the Mac's password opens them. One unlock counts for all of
/// them, until the screen locks, the Mac sleeps, orguys was in the background for a while, or "Jetzt sperren".
/// It covers the view only: the data file on disk is not encrypted by this.
@MainActor @Observable
final class AppLock {
    static let shared = AppLock()
    static let awayMinutes = 5
    private(set) var isOpen = false
    private(set) var asking = false
    private(set) var problem: String?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var leftAt: Date?

    enum Answer { case yes, cancelled, no(String) }
    /// Asks macOS. Replaced in the self tests, which cannot put a finger on the sensor.
    @ObservationIgnored var authenticate: (String) async -> Answer = { reason in
        let c = LAContext()
        c.localizedCancelTitle = "Abbrechen"
        do { return try await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) ? .yes : .cancelled }
        catch let e as LAError where [.userCancel, .appCancel, .systemCancel].contains(e.code) { return .cancelled }
        catch { return .no(error.localizedDescription) }
    }
    /// Without a password on the Mac nothing could be opened again.
    @ObservationIgnored var isPossible: () -> Bool = { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func unlock(_ reason: String) async -> Bool {
        if isOpen { return true }
        guard !asking else { return false }
        asking = true; problem = nil
        defer { asking = false }
        switch await authenticate(reason) {
        case .yes: watch(); withAnimation(Theme.snappy) { isOpen = true }; return true
        case .cancelled: return false
        case .no(let why): problem = why; return false
        }
    }
    func lock() {
        timer?.invalidate(); timer = nil; leftAt = nil; problem = nil
        if isOpen { isOpen = false }
    }

    func hides(_ n: Note) -> Bool { n.isLocked == true && !isOpen }
    func hidesReceipts(_ d: AppData) -> Bool { d.receiptsLocked && !isOpen }
    static func isUsed(_ d: AppData) -> Bool { d.receiptsLocked || d.notes.contains { $0.isLocked == true } }

    /// Set up with the first unlock, so nothing runs for people who lock nothing.
    private func watch() {
        guard observers.isEmpty else { return }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { AppLock.shared.lock() } })
        }
        observers.append(DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.lock() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.left() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.cameBack() }
        })
    }
    func left(_ now: Date = Date()) {
        guard isOpen else { return }
        leftAt = now
        timer?.invalidate()
        let t = Timer(timeInterval: Double(Self.awayMinutes) * 60, repeats: false) { _ in MainActor.assumeIsolated { AppLock.shared.lock() } }
        t.tolerance = 20
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func cameBack(_ now: Date = Date()) {
        // The timer may be late when macOS slows down background apps.
        if let l = leftAt, now.timeIntervalSince(l) >= Double(Self.awayMinutes) * 60 { lock() }
        timer?.invalidate(); timer = nil; leftAt = nil
    }
}

extension AppStore {
    private static let noPassword = "Dafür braucht dein Mac ein Anmeldepasswort. Ohne ließe sich nichts wieder öffnen."

    /// Setting a lock is free, taking it away needs Touch ID or the password.
    func setNoteLocked(_ id: UUID, _ on: Bool) {
        guard let n = note(id), (n.isLocked == true) != on else { return }
        if on, !AppLock.shared.isPossible() { toast = Toast(text: Self.noPassword); return }
        Task {
            if !on { guard await AppLock.shared.unlock("die Sperre der Notiz „\(n.title)“ aufzuheben") else { return } }
            mutate(tasks: false) { d in if let i = d.notes.firstIndex(where: { $0.id == id }) { d.notes[i].isLocked = on ? true : nil } }
        }
    }
    func setReceiptsLocked(_ on: Bool) {
        guard data.receiptsLocked != on else { return }
        if on, !AppLock.shared.isPossible() { toast = Toast(text: Self.noPassword); return }
        Task {
            if !on { guard await AppLock.shared.unlock("die Sperre der Belege aufzuheben") else { return } }
            mutate(tasks: false) { $0.receiptsLocked = on }
        }
    }
    /// Runs `action` right away, or after unlocking when the note is hidden.
    func withNote(_ n: Note, _ reason: String, _ action: @escaping @MainActor (Note) -> Void) {
        guard AppLock.shared.hides(n) else { action(n); return }
        Task { if await AppLock.shared.unlock(reason) { action(n) } }
    }
}

/// In place of what is locked.
struct LockedView: View {
    let title: String
    let reason: String
    private var lock: AppLock { .shared }
    var body: some View {
        EmptyState(symbol: "lock", title: title, text: lock.problem ?? "Öffnet sich mit Touch ID oder dem Passwort deines Macs.") {
            Button(lock.asking ? "Warte auf dich …" : "Entsperren") { Task { await lock.unlock(reason) } }
                .buttonStyle(PrimaryButtonStyle()).disabled(lock.asking).keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Settings: what is locked, and what the lock does not do.
struct LockCard: View {
    @Environment(AppStore.self) private var store
    private var lock: AppLock { .shared }
    var body: some View {
        let notes = store.data.notes.filter { $0.isLocked == true }.count
        SettingsCard(title: "Sperre", subtitle: "Öffnet sich mit Touch ID oder dem Passwort deines Macs und schließt sich, wenn der Bildschirm sperrt oder orguys \(AppLock.awayMinutes) Minuten im Hintergrund war.") {
            SettingRow(title: "Belege sperren", detail: "Beträge und Bilder sind erst nach dem Entsperren zu sehen.") {
                Toggle("", isOn: Binding(get: { store.data.receiptsLocked }, set: { store.setReceiptsLocked($0) })).toggleStyle(ShadSwitch()).labelsHidden().accessibilityLabel("Belege sperren")
            }
            SettingRow(title: "Notizen", detail: "\(notes == 0 ? "Keine" : "\(notes)") gesperrt. Rechtsklick auf eine Notiz, dann „Sperren“. Der Titel bleibt sichtbar.") {
                if AppLock.isUsed(store.data) {
                    Button(lock.isOpen ? "Jetzt sperren" : "Entsperren") { if lock.isOpen { lock.lock() } else { Task { await lock.unlock("gesperrte Notizen und Belege zu zeigen") } } }
                        .buttonStyle(OutlineButtonStyle())
                }
            }
            SettingRow(title: "Was die Sperre nicht kann", detail: "Sie verdeckt Inhalte in orguys. Die Datei auf der Festplatte verschlüsselt sie nicht, das macht FileVault (Systemeinstellungen → Datenschutz & Sicherheit).") { EmptyView() }
        }
    }
}
