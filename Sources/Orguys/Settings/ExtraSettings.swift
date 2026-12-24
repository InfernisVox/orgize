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

struct BackupCard: View {
    @Environment(AppStore.self) private var store
    @ViewState private var entries: [Backups.Entry] = []
    @ViewState private var message: String?
    @ViewState private var restoring: (label: String, data: AppData)?

    var body: some View {
        SettingsCard(title: "Backups", subtitle: "Eine Kopie vom letzten Start gibt es immer. Zusätzliche Stände legt orguys im gewählten Abstand an.") {
            SettingRow(title: "Automatisch sichern", detail: entries.first.map { "Letztes Backup: \($0.date.formatted(date: .abbreviated, time: .shortened))" } ?? "Noch kein Backup.") {
                Picker("Abstand", selection: Binding(get: { store.data.backup.interval }, set: { v in store.mutate { $0.backup.interval = v }; BackupService.shared.check(store); reload(after: 1) })) {
                    ForEach(BackupInterval.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            if store.data.backup.interval != .off {
                SettingRow(title: "Aufheben", detail: "Ältere Stände werden gelöscht.") {
                    Picker("Anzahl", selection: Binding(get: { store.data.backup.keep }, set: { v in store.mutate { $0.backup.keep = v } })) {
                        ForEach([5, 14, 30, 60], id: \.self) { Text("\($0) Stände").tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
            SettingRow(title: "Backups", detail: "Aufgaben, Notizen, Rezepte und Einstellungen, ohne Fotos und Belege.") {
                HStack(spacing: Theme.s) {
                    Menu("Wiederherstellen") {
                        ForEach(entries.prefix(30)) { e in
                            Button(e.date.formatted(date: .abbreviated, time: .shortened)) { ask(e.url, e.date.formatted(date: .abbreviated, time: .shortened)) }
                        }
                    }
                    .menuStyle(.button).buttonStyle(OutlineButtonStyle()).fixedSize().disabled(entries.isEmpty)
                    Button("Jetzt sichern") {
                        do { try Backups.make(store.data, keep: 0); message = "Gesichert." } catch { message = error.localizedDescription }
                        reload()
                    }
                    .buttonStyle(OutlineButtonStyle())
                }
            }
            SettingRow(title: "Alles exportieren", detail: message ?? "Eine .zip-Datei mit Daten, Rezeptfotos, Belegen und Anhängen, zum Beispiel für einen neuen Mac.") {
                HStack(spacing: Theme.s) {
                    Button("Exportieren …") { export() }.buttonStyle(OutlineButtonStyle())
                    Button("Importieren …") { importFile() }.buttonStyle(OutlineButtonStyle())
                }
            }
        }
        .onAppear { reload() }
        .alert("Daten ersetzen?", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } })) {
            Button("Ersetzen", role: .destructive) {
                guard let r = restoring else { return }
                do {
                    try Backups.make(store.data, keep: 0)
                    store.replaceAll(with: r.data)
                    message = "Geladen: \(r.label). Der Stand davor liegt unter Backups."
                } catch { message = "Nicht geladen, weil der jetzige Stand nicht gesichert werden konnte: \(error.localizedDescription)" }
                restoring = nil; reload()
            }
            Button("Abbrechen", role: .cancel) { restoring = nil }
        } message: { Text("Alles in orguys wird durch „\(restoring?.label ?? "")“ ersetzt. Der jetzige Stand wird vorher gesichert.") }
    }

    private func reload(after s: Double = 0) { DispatchQueue.main.asyncAfter(deadline: .now() + s) { entries = Backups.list() } }
    private func ask(_ url: URL, _ label: String) {
        do { restoring = (label, try DataArchive.read(url)) } catch { message = error.localizedDescription }
    }
    private func export() {
        let p = NSSavePanel()
        p.allowedContentTypes = [.zip]
        p.nameFieldStringValue = "orguys \(Date().formatted(.iso8601.year().month().day())).zip"
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try DataArchive.export(store.data, to: u); message = "Exportiert: \(u.lastPathComponent)" } catch { message = error.localizedDescription }
    }
    private func importFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.zip, .json]
        if p.runModal() == .OK, let u = p.url { ask(u, u.lastPathComponent) }
    }
}

extension AppStore {
    /// Another state of the data (backup, import). Settings that belong to this Mac's Google login stay.
    func replaceAll(with d: AppData) {
        mutate(tasks: true) { cur in
            let calendar = cur.calendar, network = cur.network, share = cur.share
            cur = d
            cur.calendar = calendar; cur.network = network; cur.share = share
        }
        undoManager.removeAllActions()
        selection = nil; selectedIDs = []; openRecipeID = nil; currentProjectID = nil
        openNoteID = data.notes.first?.id
        saveNow()
    }
}
