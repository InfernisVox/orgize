import SwiftUI
import OrguysCore

/// Apple Kalender and every account macOS knows (iCloud, Outlook/Exchange, Google, CalDAV), read locally.
struct MacCalendarCard: View {
    @Environment(AppStore.self) private var store
    @Environment(MacCalendarSync.self) private var mac

    var body: some View {
        let s = store.data.macCalendars
        SettingsCard(title: "Apple Kalender, Outlook, iCloud …",
                     subtitle: "Alles, was in der Kalender-App deines Macs steckt. orguys liest es nur lokal, ohne eigene Internetverbindung, und schreibt nichts hinein.") {
            Toggle(isOn: Binding(get: { s.enabled }, set: { on in Task { await mac.setEnabled(on) } })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Kalender vom Mac anzeigen").font(.ui(14, .medium))
                    Text(statusText).font(.ui(13)).foregroundStyle(mac.status == .denied ? Theme.red : Theme.mutedText)
                }
            }
            .toggleStyle(ShadSwitch()).padding(.vertical, Theme.m)
            if mac.status == .denied {
                SettingRow(title: "Zugriff erlauben", detail: "Systemeinstellungen → Datenschutz → Kalender → orguys einschalten.") {
                    Button("Öffnen") { mac.openPrivacySettings() }.buttonStyle(OutlineButtonStyle())
                }
            }
            if mac.status == .ready {
                ForEach(mac.sources) { src in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(src.title).font(.ui(12, .semibold)).foregroundStyle(Theme.mutedText)
                        ForEach(src.calendars) { c in
                            Toggle(isOn: Binding(get: { s.readCalendarIDs.contains(c.id) }, set: { mac.setRead(c.id, $0) })) {
                                HStack(spacing: 8) {
                                    Circle().fill(Color(hex: c.colorHex)).frame(width: 9, height: 9)
                                    Text(c.title).font(.ui(13.5))
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                    .padding(.vertical, Theme.s)
                }
                SettingRow(title: "Weiteres Konto (z. B. Microsoft/Outlook)",
                           detail: "In den Systemeinstellungen unter Internetaccounts hinzufügen, dann erscheint es hier.") {
                    Button("Internetaccounts") { mac.openInternetAccounts() }.buttonStyle(OutlineButtonStyle())
                }
            }
        }
    }

    private var statusText: String {
        switch mac.status {
        case .off, .needsAccess: "Beim Einschalten fragt macOS einmal nach dem Zugriff."
        case .denied: "Kein Zugriff auf Kalender."
        case .ready: "Wähle unten, welche Kalender orguys zeigt. Termine bleiben schreibgeschützt."
        }
    }
}
