import SwiftUI
import AppKit
import OrguysCore

/// "Einstellungen" as a page in the app (⌘,): Google Kalender, Island/Siri/Spotlight/Widgets,
/// general options, people, privacy and shortcuts. The side panel picks the tab.
struct SettingsPage: View {
    @Environment(AppStore.self) private var store
    var scrolls = true

    var body: some View {
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xl) {
                PageHeader(title: store.settingsTab.label, subtitle: subtitle)
                Group {
                    switch store.settingsTab {
                    case .calendar: GoogleCalendarSettings()
                    case .phone: PhoneSettings()
                    case .share: CookShareSettings()
                    case .everywhere: EverywhereSettings()
                    case .general: GeneralSettings()
                    case .people: PeopleSettings()
                    case .privacy: PrivacySettings()
                    case .power: PowerSettings()
                    case .shortcuts: ShortcutSettings()
                    }
                }
                .id(store.settingsTab)
                .transition(.opacity.combined(with: .offset(y: 6)))
            }
            .padding(Theme.page)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(Theme.snappy, value: store.settingsTab)
    }

    private var subtitle: String {
        switch store.settingsTab {
        case .calendar: "Termine sehen, als Aufgaben übernehmen und Aufgaben in deinen Kalender schreiben."
        case .phone: "Vom iPhone aus Aufgaben und Einkäufe hinzufügen, über die Erinnerungen-App und iCloud."
        case .share: "Rezepte per Link teilen: Freunde kochen im Browser mit und haken Schritte live ab."
        case .everywhere: "orguys außerhalb des Fensters: Notch, Siri, Spotlight und Schreibtisch."
        case .general: "Autostart, Mitteilungen, Menüleiste, Backups und Daten."
        case .people: "Personen, die du Aufgaben zuweist."
        case .privacy: "Was orguys speichert und wohin es sich verbindet."
        case .power: "Was orguys an Strom zieht, vor allem im Hintergrund."
        case .shortcuts: "Tastenkürzel für alles Wichtige."
        }
    }
}

struct SettingsPanel: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        PanelHeader(title: "Einstellungen") { EmptyView() }
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsTab.allCases) { tab in
                PanelRow(title: tab.label, selected: store.settingsTab == tab) {
                    Image(systemName: tab.symbol).font(.system(size: 13)).foregroundStyle(Theme.mutedText)
                } action: { withAnimation(Theme.snappy) { store.settingsTab = tab } }
            }
        }
        .padding(.horizontal, Theme.m)
        .padding(.top, Theme.m)
    }
}

// MARK: - Google Kalender

private struct GoogleCalendarSettings: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @ViewState private var clientID = ""
    @ViewState private var clientSecret = ""
    @ViewState private var showSetup = false

    var body: some View {
        let s = store.data.calendar
        VStack(alignment: .leading, spacing: Theme.gutter) {
            if case .error(let msg) = sync.status {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.ui(13)).foregroundStyle(Theme.red)
                    .padding(Theme.m).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.red.opacity(0.08)))
            }
            MacCalendarCard()
            if s.isConnected { connected(s) } else { signIn(s) }
            SettingsCard(title: "Namen der Farben",
                         subtitle: "Google gibt die Farbnamen, die du im Google Kalender vergeben hast, nicht an andere Apps heraus. Trag sie hier einmal genauso ein, dann zeigt orguys sie überall in der Farbauswahl.") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.l), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                    ForEach(GoogleEventColor.all) { c in
                        HStack(spacing: 8) {
                            Circle().fill(Color(hex: c.hex)).frame(width: 12, height: 12)
                            TextField(c.name, text: Binding(get: { store.data.colorNames[c.id] ?? "" },
                                                            set: { store.setColorName(c.id, $0) }))
                                .textFieldStyle(.roundedBorder).font(.ui(13))
                        }
                    }
                }
                .padding(.vertical, Theme.m)
            }
            SettingsCard(title: "Projekte und Kalenderfarben",
                         subtitle: "Ordne jedem Projekt eine Google-Farbe zu. Termine in dieser Farbe erscheinen im Zeitplan des Projekts, exportierte Aufgaben bekommen sie, und das Projekt übernimmt sie im Board, im Zeitplan und im Cluster.") {
                ForEach(store.data.projects) { p in
                    SettingRow(title: p.name, detail: p.googleColorID.map { "Google: \(store.data.colorName($0))" } ?? "Keine Google-Farbe") {
                        ColorDots(selected: p.googleColorID) { store.setProjectGoogleColor(p.id, $0) }
                    }
                }
            }
        }
        .onAppear { clientID = s.clientID; showSetup = s.clientID.isEmpty }
    }

    @ViewBuilder
    private func signIn(_ s: OrguysCore.CalendarSettings) -> some View {
        let ready = !clientID.trimmingCharacters(in: .whitespaces).isEmpty
            && (!clientSecret.isEmpty || sync.auth.clientSecret != nil)
        SettingsCard(title: "Mit Google anmelden",
                     subtitle: "Die Anmeldung läuft in deinem Browser direkt bei Google. orguys sieht dein Passwort nie und bekommt nur das Recht, Kalender aufzulisten und Termine zu lesen und zu schreiben.") {
            HStack(spacing: Theme.m) {
                if sync.status == .connecting {
                    LoadingSpinner(size: 16)
                    Text("Warte auf die Anmeldung im Browser …").font(.ui(13)).foregroundStyle(Theme.mutedText)
                    Spacer()
                    Button("Abbrechen") { sync.cancelConnect() }.buttonStyle(OutlineButtonStyle())
                } else {
                    Button {
                        Task { await sync.connect(clientID: clientID, clientSecret: clientSecret); clientSecret = "" }
                    } label: { Label("Mit Google anmelden", systemImage: "person.crop.circle.badge.checkmark") }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!ready)
                    if !ready {
                        Text("Zuerst unten den Google-Zugang einrichten.").font(.ui(13)).foregroundStyle(Theme.mutedText)
                    }
                    Spacer()
                }
            }
            .padding(.vertical, Theme.m)
        }
        SettingsCard(title: "Google-Zugang einrichten (einmalig, ca. 5 Minuten)", faq: true,
                     subtitle: "Google lässt private Apps nur mit einem eigenen, kostenlosen Zugang zu. Er gehört dir, keine Daten laufen über fremde Server.") {
            VStack(alignment: .leading, spacing: Theme.m) {
                Button { withAnimation(Theme.snappy) { showSetup.toggle() } } label: {
                    HStack {
                        Text(showSetup ? "Anleitung ausblenden" : "Anleitung zeigen").font(.ui(13, .medium))
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(showSetup ? 180 : 0))
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showSetup {
                    VStack(alignment: .leading, spacing: 8) {
                        step(1, "In der Google Cloud Console ein Projekt anlegen und „Google Calendar API“ aktivieren.")
                        step(2, "„OAuth-Zustimmungsbildschirm“: Typ Extern, dich selbst als Testnutzer eintragen.")
                        step(3, "„Anmeldedaten“ → „OAuth-Client-ID erstellen“ → Anwendungstyp „Desktop-App“.")
                        step(4, "Client-ID und Client-Secret hier einfügen, dann oben „Mit Google anmelden“.")
                        Button {
                            NSWorkspace.shared.open(URL(string: "https://console.cloud.google.com/apis/credentials")!)
                        } label: { Label("Google Cloud Console öffnen", systemImage: "arrow.up.right") }
                            .buttonStyle(OutlineButtonStyle())
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
                TextField("Client-ID (….apps.googleusercontent.com)", text: $clientID).fieldBox()
                SecureField(sync.auth.clientSecret == nil ? "Client-Secret" : "Client-Secret (im Schlüsselbund gespeichert)",
                            text: $clientSecret).fieldBox()
                Text("Das Secret liegt nur im macOS-Schlüsselbund dieses Macs, nie in der Datendatei.")
                    .font(.ui(12)).foregroundStyle(Theme.mutedText)
            }
            .padding(.vertical, Theme.m)
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.s) {
            Text("\(n)").font(.ui(12, .semibold)).monospacedDigit()
                .frame(width: 20, height: 20).background(Circle().fill(Theme.muted))
            Text(text).font(.ui(13)).foregroundStyle(Theme.foreground.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func connected(_ s: OrguysCore.CalendarSettings) -> some View {
        SettingsCard(title: "Konto") {
            SettingRow(title: "Verbunden", detail: s.accountHint.isEmpty ? "Google" : s.accountHint) {
                Badge(text: "Aktiv", style: .soft(Theme.green))
            }
            SettingRow(title: "Letzte Synchronisierung",
                       detail: s.lastSync.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "noch nie") {
                HStack(spacing: Theme.s) {
                    if sync.isBusy { LoadingSpinner(size: 16) }
                    Button("Jetzt synchronisieren") { Task { await sync.sync() } }
                        .buttonStyle(OutlineButtonStyle()).disabled(sync.isBusy)
                }
            }
            SettingRow(title: "Abmelden", detail: "Widerruft den Zugang bei Google und löscht das Token aus dem Schlüsselbund.") {
                Button("Trennen") { Task { await sync.disconnect() } }.buttonStyle(OutlineButtonStyle())
                    .foregroundStyle(Theme.red)
            }
        }
        SettingsCard(title: "Kalender anzeigen", subtitle: "Diese Kalender erscheinen unter „Kalender“, im Zeitplan und auf der Startseite.") {
            ForEach(s.calendars) { c in
                Toggle(isOn: Binding(
                    get: { s.readCalendarIDs.contains(c.id) },
                    set: { on in
                        store.updateCalendar { st in
                            st.readCalendarIDs.removeAll { $0 == c.id }
                            if on { st.readCalendarIDs.append(c.id) }
                        }
                        Task { await sync.sync() }
                    })) {
                    HStack(spacing: Theme.s) {
                        Circle().fill(Color(hex: c.colorHex ?? "#888888")).frame(width: 10, height: 10)
                        Text(c.name).font(.ui(14))
                    }
                }
                .toggleStyle(ShadSwitch())
                .padding(.vertical, Theme.m)
            }
        }
        SettingsCard(title: "Aufgaben in Google eintragen",
                     subtitle: "Aufgaben mit „In Google Kalender eintragen“ werden als ganztägige Termine angelegt und bei Änderungen aktualisiert.") {
            SettingRow(title: "Kalender") {
                Picker("", selection: Binding(get: { s.exportCalendarID }, set: { v in store.updateCalendar { $0.exportCalendarID = v } })) {
                    ForEach(s.calendars.filter(\.canWrite)) { Text($0.name).tag($0.id) }
                }
                .labelsHidden().fixedSize()
            }
            SettingRow(title: "Standardfarbe", detail: "Für Projekte ohne eigene Google-Farbe.") {
                ColorDots(selected: s.exportColorID, allowNone: false) { id in
                    store.updateCalendar { $0.exportColorID = id ?? "5" }
                    sync.scheduleExport()
                }
            }
            Toggle(isOn: Binding(get: { s.autoExport }, set: { v in store.updateCalendar { $0.autoExport = v } })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Änderungen automatisch übertragen").font(.ui(14, .medium))
                    Text("Sonst nur beim Synchronisieren.").font(.ui(13)).foregroundStyle(Theme.mutedText)
                }
            }
            .toggleStyle(ShadSwitch()).padding(.vertical, Theme.m)
            SettingRow(title: "Alles mit Zeitraum exportieren") {
                Button("Exportieren") { Task { await sync.exportAllTimeboxed() } }.buttonStyle(OutlineButtonStyle())
            }
        }
    }
}

/// Eleven Google event colours as small dots (+ "none").
struct ColorDots: View {
    @Environment(AppStore.self) private var store
    let selected: String?
    var allowNone = true
    let pick: (String?) -> Void
    var body: some View {
        HStack(spacing: 5) {
            if allowNone {
                Button { pick(nil) } label: {
                    Image(systemName: "nosign").font(.system(size: 11)).foregroundStyle(Theme.mutedText)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(Theme.foreground, lineWidth: selected == nil ? 1.5 : 0).padding(-3))
                }
                .buttonStyle(.plain).help("Keine")
            }
            // Named colours first, a thin line, then the rest.
            let named = store.data.namedColors
            ForEach(named + store.data.otherColors) { c in
                if c.id == store.data.otherColors.first?.id, !named.isEmpty {
                    Rectangle().fill(Theme.border).frame(width: 1, height: 14).padding(.horizontal, 2)
                }
                Button { pick(c.id) } label: {
                    Circle().fill(Color(hex: c.hex)).frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(Theme.foreground, lineWidth: selected == c.id ? 1.5 : 0).padding(-3))
                        .scaleEffect(selected == c.id ? 1.1 : 1)
                }
                .buttonStyle(.plain).help(store.data.colorName(c.id))
            }
        }
        .animation(Theme.quick, value: selected)
    }
}

// MARK: - iPhone (Reminders list)

private struct PhoneSettings: View {
    @Environment(AppStore.self) private var store
    @Environment(RemindersInbox.self) private var inbox

    var body: some View {
        let s = store.data.reminders
        VStack(alignment: .leading, spacing: Theme.gutter) {
            if case .error(let msg) = inbox.status {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.ui(13)).foregroundStyle(Theme.red)
                    .padding(Theme.m).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.red.opacity(0.08)))
            }
            SettingsCard(title: "Erinnerungen-Liste „\(s.listName)“",
                         subtitle: "Was du auf dem iPhone in diese Liste schreibst, landet in orguys. Danach wird der Eintrag in Erinnerungen abgehakt.") {
                Toggle(isOn: Binding(get: { s.enabled }, set: { on in Task { await inbox.setEnabled(on) } })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Mit Erinnerungen verbinden").font(.ui(14, .medium))
                        Text("Legt die Liste an, falls es sie noch nicht gibt. macOS fragt einmal nach dem Zugriff.")
                            .font(.ui(13)).foregroundStyle(Theme.mutedText)
                    }
                }
                .toggleStyle(ShadSwitch()).padding(.vertical, Theme.m)
                if inbox.status == .denied || inbox.status == .needsAccess {
                    SettingRow(title: "Kein Zugriff auf Erinnerungen",
                               detail: "In den Systemeinstellungen unter Datenschutz → Erinnerungen „orguys“ einschalten.") {
                        Button("Öffnen") { inbox.openPrivacySettings() }.buttonStyle(OutlineButtonStyle())
                    }
                }
                if s.enabled && inbox.status != .denied {
                    SettingRow(title: "Konto", detail: inbox.accountSyncs
                               ? "\(inbox.accountName.isEmpty ? "iCloud" : inbox.accountName) · erscheint auf allen deinen Geräten"
                               : "Nur auf diesem Mac: In den iCloud-Einstellungen „Erinnerungen“ einschalten, damit das iPhone die Liste sieht.") {
                        Badge(text: inbox.accountSyncs ? "Synchron" : "Lokal", style: .soft(inbox.accountSyncs ? Theme.green : Theme.accent))
                    }
                    SettingRow(title: "Ohne Projekt in", detail: "Nennst du kein Projekt („… für Masterarbeit“), landet die Aufgabe hier.") {
                        Picker("", selection: Binding(get: { s.targetProjectID ?? store.data.projects.first?.id },
                                                      set: { v in store.updateReminders { $0.targetProjectID = v } })) {
                            ForEach(store.data.projects) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .labelsHidden().fixedSize()
                    }
                    SettingRow(title: "Zuletzt abgeholt",
                               detail: [s.lastImport.map { $0.formatted(.relative(presentation: .named)) } ?? "noch nichts",
                                        s.importedCount > 0 ? "\(s.importedCount) insgesamt übernommen" : nil]
                                   .compactMap { $0 }.joined(separator: " · ")) {
                        HStack(spacing: Theme.s) {
                            if inbox.status == .working { LoadingSpinner(size: 16) }
                            Button("Jetzt abholen") { inbox.importNow() }.buttonStyle(OutlineButtonStyle())
                        }
                    }
                }
            }
            SettingsCard(title: "So geht's auf dem iPhone", faq: true) {
                example("„Hey Siri, erinnere mich in \(s.listName) an Folien vorbereiten bis Freitag“",
                        "Aufgabe „Folien vorbereiten“, fällig Freitag.")
                example("„Hey Siri, füge Milch und Eier zu \(s.listName) hinzu“ oder Eintrag „Einkauf: Milch, Eier“",
                        "Milch und Eier landen auf der Einkaufsliste. Auch „… kaufen“ am Ende funktioniert.")
                example("Eintrag mit Datum, Uhrzeit, Priorität (!!!) oder Notizen",
                        "Datum wird zum Zeitraum, !!! zu „dringend“, die Notizen werden Stichpunkte der Aufgabe.")
                example("Projekt nennen: „… für Masterarbeit“",
                        "Die Aufgabe landet im genannten Projekt, sonst in „Ohne Projekt in“.")
            }
            SettingsCard(title: "Datenschutz", faq: true) {
                point("icloud", "Kein orguys-Server",
                      "Die Liste gleicht Apple über iCloud ab, verschlüsselt übertragen und gespeichert. Mit „Erweiterter Datenschutz für iCloud“ ist sie Ende-zu-Ende-verschlüsselt.")
                point("eye", "Nur diese eine Liste",
                      "macOS erlaubt nur den Zugriff auf alle Erinnerungen. orguys liest trotzdem ausschließlich die Liste „\(s.listName)“ und ändert dort nur den Haken.")
                point("wifi.slash", "Keine eigene Verbindung",
                      "orguys selbst baut dafür keine Internetverbindung auf. Ausschalten trennt sofort, die Liste bleibt in Erinnerungen bestehen.")
            }
        }
    }

    private func example(_ said: String, _ result: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(said).font(.ui(14, .medium)).fixedSize(horizontal: false, vertical: true)
            Text(result).font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.m)
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.m) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Theme.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.ui(14, .medium))
                Text(text).font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.m)
    }
}

// MARK: - Island, Siri, Spotlight, Widgets

private struct EverywhereSettings: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gutter) {
            SettingsCard(title: "Island an der Notch") {
                Toggle(isOn: Binding(get: { store.data.islandEnabled }, set: { store.setIslandEnabled($0) })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Island anzeigen").font(.ui(14, .medium))
                        Text("Beim Überfahren der Notch: nächste Aufgaben zum Abhaken und vier Schnellnotizen.")
                            .font(.ui(13)).foregroundStyle(Theme.mutedText)
                    }
                }
                .toggleStyle(ShadSwitch()).padding(.vertical, Theme.m)
            }
            IslandSettingsCards()
            SettingsCard(title: "Siri und Kurzbefehle", faq: true) {
                SettingRow(title: "„Hey Siri, neue Aufgabe in orguys“",
                           detail: "Frei sprechen, auch länger. orguys nimmt Titel, Termin, Priorität, Personen, Projekt und Teilschritte heraus.") {
                    Image(systemName: "waveform").foregroundStyle(Theme.mutedText)
                }
                SettingRow(title: "Kurzbefehle-App öffnen", detail: "Dort findest du „Aufgabe“, „Aufgabe diktieren“ und „Zu orguys hinzufügen“. Für einen eigenen Kurzbefehl: „Text erfragen“ → „URL öffnen“ mit orgize://aufgabe?text=[Eingabe]. orguys zeigt die Aufgabe dann zum Bestätigen mit ↩.") {
                    Button("Öffnen") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app")) }
                        .buttonStyle(OutlineButtonStyle())
                }
            }
            SettingsCard(title: "Spotlight", faq: true) {
                SettingRow(title: "⌘ Leertaste → „orguys“ → Tab → „Aufgabe“ → Tab → Text → ↩",
                           detail: "Zum Beispiel „Folien machen bis Fr !! mit Anna #Uni“: Termin, Wichtigkeit (!, !!, wichtig, dringend), Personen (@Name, „mit Anna“) und Projekt (#Name) werden herausgelesen. In den Spotlight-Einstellungen kannst du der Aktion „Aufgabe“ das Kürzel „org“ geben.") {
                    Image(systemName: "bolt").foregroundStyle(Theme.mutedText)
                }
                SettingRow(title: "⌘ Leertaste → „Zu orguys hinzufügen“",
                           detail: "Text eingeben: Er landet in der Notiz „Eingang“, Aufgaben darin werden als Knoten vorgeschlagen.") {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.mutedText)
                }
            }
            SettingsCard(title: "Widgets", faq: true, subtitle: "Rechtsklick auf den Schreibtisch → „Widgets bearbeiten …“ → „orguys“ suchen und ziehen.") {
                VStack(alignment: .leading, spacing: Theme.m) {
                    HStack(alignment: .top, spacing: 10) {
                        WidgetThumb { FocusWidgetContent(family: .small, date: Date(), data: store.data) }
                        WidgetThumb { WeekWidgetContent(family: .small, date: Date(), data: store.data) }
                        WidgetThumb { ShoppingWidgetContent(family: .small, data: store.data) }
                    }
                    HStack {
                        Button("Schreibtisch zeigen") { NSApp.hide(nil); NSWorkspace.shared.hideOtherApplications() }
                            .buttonStyle(PrimaryButtonStyle())
                        Button("Widget-Einstellungen") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")!)
                        }
                        .buttonStyle(OutlineButtonStyle())
                    }
                }
                .padding(.vertical, Theme.m)
            }
        }
    }
}

private struct WidgetThumb<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .padding(Theme.m)
            .frame(width: 152, height: 152, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.background))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.border))
            .allowsHitTesting(false)
    }
}

// MARK: - Allgemein

private struct GeneralSettings: View {
    @Environment(AppStore.self) private var store
    @AppStorage("menuBarItem") private var showMenuBarItem = true
    var body: some View {
        StartupCard()
        NotificationCard()
        SettingsCard(title: "Allgemein") {
            SettingRow(title: "Rezepte auf Deutsch übersetzen",
                       detail: "Englische und andere Rezepte übersetzt macOS direkt auf diesem Mac. Beim ersten Mal lädt macOS die Sprache einmal herunter.") {
                Toggle("", isOn: Binding(get: { store.data.translateRecipes }, set: { store.setTranslateRecipes($0) }))
                    .toggleStyle(ShadSwitch()).labelsHidden()
            }
            Toggle(isOn: $showMenuBarItem) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("orguys-Symbol in der Menüleiste").font(.ui(14, .medium))
                    Text("Schaltest du es aus, verschwindet das Symbol oben rechts ganz. Einschalten kannst du es hier wieder.")
                        .font(.ui(13)).foregroundStyle(Theme.mutedText)
                }
            }
            .toggleStyle(ShadSwitch()).padding(.vertical, Theme.m)
            Toggle(isOn: Binding(get: { store.data.showFocusInMenuBar }, set: { store.setShowFocusInMenuBar($0) })) {
                Text("Fokus-Aufgabe in der Menüleiste anzeigen").font(.ui(14, .medium))
            }
            .toggleStyle(ShadSwitch()).padding(.vertical, Theme.m)
            Toggle(isOn: Binding(get: { store.data.useAppleIntelligence }, set: { store.setUseAppleIntelligence($0) })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Apple Intelligence verwenden").font(.ui(14, .medium))
                    Text(NoteAI.isAvailable
                         ? "Fasst Siri-Diktate zusammen, verfeinert Notiz-Vorschläge und kürzt Rezeptschritte. Läuft auf dem Mac, ohne Internet."
                         : NoteAI.unavailableReason)
                        .font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(ShadSwitch()).padding(.vertical, Theme.m)
            .disabled(!NoteAI.isAvailable)
            SettingRow(title: "Lokales Sprachmodell (Qwen3.5 4B)",
                       detail: LocalLLM.isInstalled
                       ? "Schätzt beim Ersetzen von Zutaten ein, was die Zutat im Gericht macht. Läuft nur auf diesem Mac, ohne Internet (ca. 3 GB, im Speicher nur während der Nutzung)."
                       : "Nicht installiert. Lege „\(LocalLLM.modelFileName)“ in den Ordner Models, dann nutzt orguys es beim Ersetzen von Zutaten.") {
                Button("Ordner zeigen") {
                    let dir = LocalLLM.modelURL.deletingLastPathComponent()
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([LocalLLM.isInstalled ? LocalLLM.modelURL : dir])
                }
                .buttonStyle(OutlineButtonStyle())
            }
            SettingRow(title: "Daten", detail: DataFile.url.path) {
                Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([DataFile.url]) }
                    .buttonStyle(OutlineButtonStyle())
            }
        }
        BackupCard()
        LockCard()
    }
}

// MARK: - Personen

private struct PeopleSettings: View {
    @Environment(AppStore.self) private var store
    @ViewState private var newName = ""
    var body: some View {
        SettingsCard(title: "Personen") {
            ForEach(store.data.people) { p in
                HStack(spacing: Theme.m) {
                    Button { store.recolorPerson(p.id) } label: { MonogramAvatar(p, size: 28) }
                        .buttonStyle(.plain).help("Farbe wechseln")
                    PersonNameField(person: p)
                    Spacer()
                    let count = store.data.tasks.filter { $0.people.contains(p.id) }.count
                    Text("\(count) Aufgaben").font(.ui(12)).foregroundStyle(Theme.mutedText)
                    Button { store.removePerson(p.id) } label: { Image(systemName: "trash") }
                        .buttonStyle(GhostButtonStyle(padding: 6)).foregroundStyle(Theme.mutedText)
                }
                .padding(.vertical, Theme.s)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: Theme.s) {
                    TextField("Neue Person", text: $newName).fieldBox().onSubmit(add)
                    Button("Hinzufügen", action: add).buttonStyle(OutlineButtonStyle())
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty || newTaken)
                }
                if newTaken {
                    Text("„\(newName.trimmingCharacters(in: .whitespaces))“ gibt es schon.")
                        .font(.ui(12)).foregroundStyle(.red)
                }
            }
            .padding(.vertical, Theme.m)
        }
    }
    private var newTaken: Bool { store.data.personNameTaken(newName) }

    private func add() {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty, !newTaken else { return }
        store.person(named: newName)
        newName = ""
    }
}

/// Name of a person: changes only take effect when no one else has that name (checked on Enter or leaving the field).
private struct PersonNameField: View {
    @Environment(AppStore.self) private var store
    let person: Person
    @ViewState private var draft: String?
    @FocusState private var focused: Bool

    var body: some View {
        let text = draft ?? person.name
        let taken = store.data.personNameTaken(text, except: person.id)
        let empty = text.trimmingCharacters(in: .whitespaces).isEmpty
        VStack(alignment: .leading, spacing: 2) {
            TextField("Name", text: Binding(get: { text }, set: { draft = $0 }))
                .textFieldStyle(.plain).font(.ui(14))
                .foregroundStyle(taken ? Color.red : Color.primary)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, f in if !f { commit() } }
                .onExitCommand { draft = nil }
            if taken {
                Text("Diesen Namen hat schon jemand.").font(.ui(11)).foregroundStyle(.red)
            } else if empty && draft != nil {
                Text("Name darf nicht leer sein.").font(.ui(11)).foregroundStyle(.red)
            }
        }
    }

    private func commit() {
        guard let d = draft else { return }
        if d.trimmingCharacters(in: .whitespaces) == person.name || store.renamePerson(person.id, to: d) { draft = nil }
        // Refused: the field keeps the text in red until it is changed or Esc restores the old name.
    }
}

// MARK: - Datenschutz

private struct PrivacySettings: View {
    @Environment(AppStore.self) private var store
    @Environment(CookShareSession.self) private var share

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gutter) {
            SettingsCard(title: "Internetzugriff") {
                Text("orguys geht nur für das ins Internet, was du hier erlaubst. Alles andere läuft auf diesem Mac.")
                    .font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, Theme.s)
                ForEach(NetworkFeature.allCases) { f in
                    Toggle(isOn: Binding(get: { store.data.network[f] }, set: { on in allow(f, on) })) {
                        HStack(alignment: .top, spacing: Theme.m) {
                            Image(systemName: f.symbol).font(.system(size: 14)).foregroundStyle(Theme.accent).frame(width: 22)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(f.label).font(.ui(14, .medium))
                                Text(f.detail).font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .toggleStyle(ShadSwitch()).padding(.vertical, Theme.m)
                }
            }
            SettingsCard(title: "Mikrofon und Tastatur", faq: true) {
                point("mic", "Mikrofon nur beim Diktieren und nur, solange orguys vorne ist",
                      "Wechselst du in eine andere App, sperrst den Mac oder er schläft ein, stoppt die Aufnahme sofort. Erkannt wird auf diesem Mac.")
                point("keyboard", "Keine Tastatur-Überwachung",
                      "orguys sieht nur Tasten, die du in orguys drückst. Es gibt keinen systemweiten Tastatur-Mitschnitt und keine Bedienungshilfen-Rechte.")
            }
            SettingsCard(title: "Wohin sich orguys verbindet", faq: true) {
                point("network", "Zu Google nur, wenn der Kalender verbunden und erlaubt ist",
                      "oauth2.googleapis.com und www.googleapis.com. Jede Anfrage wird gegen diese Liste geprüft, andere Ziele sind gesperrt.")
                point("link", "Rezept-Links nur auf deinen Klick und wenn erlaubt",
                      "Die eingefügte Seite und ihr Foto, sonst nichts. Adressen im lokalen Netz werden nicht geladen.")
                point("film", "Filmsuche nur, wenn du suchst und es erlaubst",
                      "Der gesuchte Titel und die IMDb-Nummern der Filme gehen an den offenen Katalog Cinemeta (strem.io), Cover kommen von metahub.space. Was du schon gesehen hast, bleibt auf diesem Mac.")
                point("iphone", "iPhone über Erinnerungen, ohne eigene Verbindung",
                      "Die Liste „\(store.data.reminders.listName)“ gleicht Apple per iCloud ab. orguys liest sie lokal und baut dafür keine Verbindung auf.")
                point("person.2.wave.2", "Gemeinsam kochen nur über deinen eigenen Dienst",
                      "Nur während einer Koch-Sitzung, nur zur Adresse deines Vercel-Projekts. Rezept und Haken sind Ende-zu-Ende verschlüsselt, der Server sieht keine Inhalte.")
                point("waveform", "Siri und Apple Intelligence bleiben auf dem Mac",
                      "Die Zusammenfassung läuft mit dem On-Device-Modell, nicht in der Cloud.")
            }
            SettingsCard(title: "Wie die Verbindungen geschützt sind", faq: true) {
                point("lock", "Nur HTTPS mit TLS 1.2 oder neuer",
                      "Zertifikate werden von macOS geprüft. Unverschlüsselte Verbindungen und Weiterleitungen zu anderen Servern werden abgelehnt.")
                point("key", "Google-Anmeldung mit PKCE",
                      "Anmeldung im Browser direkt bei Google, Rückleitung nur an 127.0.0.1 auf diesem Mac, mit Einmal-Code und Zufallsprüfung gegen Abfangen.")
                point("person.badge.key", "Minimale Rechte",
                      "Kalenderliste lesen, Termine lesen und schreiben. Kein Zugriff auf Gmail, Drive, Kontakte oder Kalender-Freigaben.")
                point("lock.shield", "Token im Schlüsselbund",
                      "Im Anmelde-Schlüsselbund dieses Macs, nur für orguys lesbar. Kein Abgleich über iCloud. „Trennen“ widerruft den Zugang bei Google.")
                point("eye.slash", "Keine Cookies, kein Cache, keine Tracker",
                      "Jede Verbindung ist flüchtig und hinterlässt nichts auf der Platte.")
            }
            SettingsCard(title: "Wo deine Daten liegen", faq: true) {
                point("doc.viewfinder", "Belege und Messwerte bleiben hier",
                      "Kassenzettel liegen als Dateien im selben Ordner, gelesen werden sie von macOS auf diesem Mac. Kochbuchfotos ebenso, sie werden danach nicht aufbewahrt. Auch die Werte unter „Leistung“ verlassen ihn nicht.")
                point("internaldrive", "Lokal in einer Datei",
                      "\(DataFile.url.path), nur für deinen Benutzer lesbar. Beim Start wird daneben eine Sicherung angelegt.")
                point("lock.shield", "Was verschlüsselt ist",
                      "Zusätzliche Backups und Exporte, wenn du es unter „Allgemein“ einschaltest. Die Arbeitsdatei und die Kopie vom letzten Start nicht: sie schützt FileVault, sofern es auf deinem Mac eingeschaltet ist.")
                point("photo", "Rezeptfotos werden neu kodiert",
                      "Verkleinert als JPEG gespeichert. Metadaten des Originals bleiben nicht erhalten.")
            }
        }
    }

    private func allow(_ f: NetworkFeature, _ on: Bool) {
        if !on, f == .cookShare, share.isRunning {
            // End the running session first (this needs the connection once more), then lock.
            Task { await share.end(); store.setNetwork(f, false) }
            return
        }
        store.setNetwork(f, on)
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.m) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Theme.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.ui(14, .medium))
                Text(text).font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.m)
    }
}

// MARK: - Tastenkürzel

private struct ShortcutSettings: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        SettingsCard(title: "Tastenkürzel") {
            row(store.rail.map(\.label).joined(separator: " · "), "⌘1 … ⌘9")
            row("Einstellungen", "⌘,")
            row("Neue Aufgabe", "⌘N  oder Doppelklick aufs Board")
            row("Subtask der Auswahl", "⇧⌘N")
            row("Suchen und Befehle", "⌘K")
            row("Schnell hinzufügen, auch aus anderen Apps", "⌥ Leertaste")
            row("Neue Notiz", "⌥⌘N")
            row("In einer Notiz suchen / ersetzen", "⌘F / ⌥⌘F")
            row("Notiz verlinken · nächste Tabellenzelle", "[[ · ⇥")
            row("Erledigt umschalten", "⌘↩")
            row("Auswahl im Board löschen", "⌫")
            row("Rückgängig / Wiederholen", "⌘Z / ⇧⌘Z")
            row("Aufgaben im Board kopieren, ausschneiden, einfügen", "⌘C / ⌘X / ⌘V")
            row("Termin kopieren / im Board als Aufgabe einfügen", "⌘C / ⌘V")
            row("Zeitplan ein-/ausblenden", "⌘J")
            row("Seitenleiste", "⌃⌘S")
            row("Subtree verschieben", "⌥ + Knoten ziehen")
            row("Cluster verschieben", "⌥ + ziehen")
        }
    }
    private func row(_ name: String, _ keys: String) -> some View {
        HStack {
            Text(name).font(.ui(14))
            Spacer()
            Text(keys).font(.ui(13, .medium)).monospaced().foregroundStyle(Theme.mutedText)
                .padding(.horizontal, 8).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.muted))
        }
        .padding(.vertical, Theme.s)
    }
}
