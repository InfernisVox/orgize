import AppKit
import SwiftUI
import UniformTypeIdentifiers
import OrguysCore

/// Start at login, system-wide quick entry, Dock number, holidays.
struct StartupCard: View {
    @Environment(AppStore.self) private var store
    @AppStorage("hotkey.quickAdd") private var hotkey = true
    @AppStorage("dock.badge") private var badge = false
    @AppStorage("menuBar.nextEvent") private var nextEvent = false
    @ViewState private var hotkeyFailed = false
    private var login: LoginItem { .shared }

    var body: some View {
        SettingsCard(title: "Start und System") {
            SettingRow(title: "Beim Anmelden starten", detail: loginDetail) {
                HStack(spacing: Theme.s) {
                    if login.needsApproval { Button("Erlauben …") { SMSettings.open() }.buttonStyle(OutlineButtonStyle()) }
                    Toggle("", isOn: Binding(get: { login.isOn }, set: { login.set($0) })).toggleStyle(ShadSwitch()).labelsHidden().accessibilityLabel("Beim Anmelden starten")
                }
            }
            SettingRow(title: "Schnelleingabe in jeder App",
                       detail: hotkeyFailed ? "⌥ Leertaste ist schon von einer anderen App belegt." : "⌥ Leertaste öffnet das Eingabefeld, auch wenn orguys im Hintergrund ist.") {
                Toggle("", isOn: $hotkey).toggleStyle(ShadSwitch()).labelsHidden().accessibilityLabel("Schnelleingabe in jeder App")
            }
            SettingRow(title: "Zahl am Dock-Symbol", detail: "Heute fällige und überfällige Aufgaben.") {
                Toggle("", isOn: $badge).toggleStyle(ShadSwitch()).labelsHidden().accessibilityLabel("Zahl am Dock-Symbol")
            }
            SettingRow(title: "Nächster Termin in der Menüleiste", detail: "Ab zwei Stunden vorher, statt der Fokus-Aufgabe.") {
                Toggle("", isOn: $nextEvent).toggleStyle(ShadSwitch()).labelsHidden().accessibilityLabel("Nächster Termin in der Menüleiste")
            }
            SettingRow(title: "Feiertage", detail: "Gelten im Zeitplan und bei Zeitvorschlägen.") {
                Picker("Feiertage", selection: Binding(get: { store.data.holidayState }, set: { v in store.mutate { $0.holidayState = v } })) {
                    ForEach(GermanState.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
        }
        .onAppear { login.refresh(); hotkeyFailed = GlobalHotKey.shared.failed }
        .onChange(of: hotkey) { GlobalHotKey.shared.apply(); hotkeyFailed = GlobalHotKey.shared.failed }
        .onChange(of: badge) { DockBadge.update(store) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in login.refresh() }
    }
    private var loginDetail: String {
        if let p = login.problem { return "Ging nicht: \(p)" }
        return login.needsApproval ? "macOS wartet auf deine Erlaubnis unter Systemeinstellungen → Anmeldeobjekte." : "orguys öffnet sich, sobald du dich am Mac anmeldest."
    }
}

enum SMSettings {
    static func open() { if let u = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") { NSWorkspace.shared.open(u) } }
}

struct NotificationCard: View {
    @Environment(AppStore.self) private var store
    private var service: NotificationService { .shared }

    var body: some View {
        let s = store.data.notifications
        SettingsCard(title: "Mitteilungen", subtitle: "Erinnert an Fristen, geplante Zeiten und Termine. „Erledigt“ und „Später“ gehen direkt in der Mitteilung.") {
            SettingRow(title: "Mitteilungen anzeigen", detail: s.enabled && service.access == .denied ? "In macOS ausgeschaltet: Systemeinstellungen → Mitteilungen → orguys." : nil) {
                Toggle("", isOn: Binding(get: { s.enabled }, set: { on in Task { await service.setEnabled(on) } })).toggleStyle(ShadSwitch()).labelsHidden().accessibilityLabel("Mitteilungen anzeigen")
            }
            if s.enabled {
                SettingRow(title: "Aufgaben", detail: "Ohne Uhrzeit am Tag der Frist, mit Uhrzeit kurz vorher.") {
                    Toggle("", isOn: bind(\.tasks)).toggleStyle(ShadSwitch()).labelsHidden().accessibilityLabel("Aufgaben")
                }
                if s.tasks {
                    SettingRow(title: "Uhrzeit für fällige Aufgaben") {
                        Picker("Uhrzeit", selection: bind(\.hour)) { ForEach(5..<23) { Text("\($0):00").tag($0) } }.labelsHidden().fixedSize()
                    }
                    SettingRow(title: "Vor geplanten Zeiten") { lead(bind(\.slotLead)) }
                }
                SettingRow(title: "Kalendertermine", detail: "Mit „Beitreten“ bei Videokonferenzen.") {
                    Toggle("", isOn: bind(\.events)).toggleStyle(ShadSwitch()).labelsHidden().accessibilityLabel("Kalendertermine")
                }
                if s.events { SettingRow(title: "Vor Terminen") { lead(bind(\.eventLead)) } }
            }
        }
        .task { await service.updateAccess() }
    }
    private func lead(_ b: Binding<Int>) -> some View {
        Picker("Vorlauf", selection: b) { ForEach([0, 5, 10, 15, 30, 60], id: \.self) { Text($0 == 0 ? "Zum Beginn" : "\($0) Min. vorher").tag($0) } }.labelsHidden().fixedSize()
    }
    private func bind<V>(_ k: WritableKeyPath<NotificationSettings, V>) -> Binding<V> {
        Binding(get: { store.data.notifications[keyPath: k] }, set: { v in
            store.mutate { $0.notifications[keyPath: k] = v }
            service.refresh()
        })
    }
}

extension AppStore {
    /// Another state of the data (backup, import). Settings that belong to this Mac's Google login stay.
    func replaceAll(with d: AppData) {
        mutate(tasks: true) { cur in
            let calendar = cur.calendar, network = cur.network, share = cur.share, encrypted = cur.backup.encrypted
            cur = d
            cur.calendar = calendar; cur.network = network; cur.share = share
            // An older state must not quietly switch off the encryption of the backups.
            cur.backup.encrypted = encrypted
        }
        undoManager.removeAllActions()
        selection = nil; selectedIDs = []; openRecipeID = nil; currentProjectID = nil
        openNoteID = data.notes.first?.id
        saveNow()
    }
}
