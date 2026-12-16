import SwiftUI
import OrgizeCore

struct SettingsView: View {
    var body: some View {
        TabView {
            CalendarSettingsView()
                .tabItem { Label("Google Kalender", systemImage: "calendar") }
            PeopleSettingsView()
                .tabItem { Label("Personen", systemImage: "person.2") }
            GeneralSettingsView()
                .tabItem { Label("Allgemein", systemImage: "gearshape") }
        }
        .frame(width: 560, height: 520)
    }
}

struct GeneralSettingsView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Form {
            Toggle("Fokus-Aufgabe in der Menüleiste anzeigen", isOn: Binding(
                get: { store.data.showFocusInMenuBar }, set: { store.setShowFocusInMenuBar($0) }))
            Toggle("Island an der Notch", isOn: Binding(
                get: { store.data.islandEnabled }, set: { store.setIslandEnabled($0) }))
            VStack(alignment: .leading, spacing: 3) {
                Toggle("Notizen mit Apple Intelligence verfeinern", isOn: Binding(
                    get: { store.data.useAppleIntelligence }, set: { store.setUseAppleIntelligence($0) }))
                    .disabled(!NoteAI.isAvailable)
                Text(NoteAI.isAvailable
                     ? "Läuft auf dem Gerät, ohne Internet. Kostet etwas Rechenleistung, darum standardmäßig aus."
                     : NoteAI.unavailableReason)
                    .font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("Daten") {
                Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([DataFile.url]) }
            }
            Text("Alle Daten liegen lokal in \(DataFile.url.path). Orgize stellt keine Internetverbindung her – außer zu Google, wenn du den Kalender verbindest.")
                .font(.caption).foregroundStyle(.secondary)
            Section("Tastenkürzel") {
                shortcut("Neue Aufgabe", "⌘N  oder Doppelklick aufs Board")
                shortcut("Subtask der Auswahl", "⇧⌘N")
                shortcut("Schnell hinzufügen", "⌥ Leertaste")
                shortcut("Neue Notiz", "⌥⌘N")
                shortcut("Start / Board / Zeitplan / Notizen / Einkauf", "⌘1 … ⌘5")
                shortcut("In Orgize notieren (systemweit)", "⌘ Leertaste → „Zu Orgize hinzufügen“")
                shortcut("Erledigt umschalten", "⌘↩")
                shortcut("Board / Zeitplan", "⌘1 / ⌘2")
                shortcut("Subtree verschieben", "⌥ + Knoten ziehen")
                Text("⌘ Leertaste ist systemweit für Spotlight reserviert, deshalb ⌥ Leertaste.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func shortcut(_ name: String, _ keys: String) -> some View {
        LabeledContent(name) { Text(keys).foregroundStyle(.secondary).monospaced() }
    }
}

struct PeopleSettingsView: View {
    @Environment(AppStore.self) private var store
    @ViewState private var newName = ""
    var body: some View {
        Form {
            Section("Kolleg:innen & Beteiligte") {
                ForEach(store.data.people) { p in
                    HStack {
                        Button { store.recolorPerson(p.id) } label: { MonogramAvatar(p, size: 26) }
                            .buttonStyle(.plain).help("Farbe wechseln")
                        TextField("Name", text: Binding(get: { p.name }, set: { store.renamePerson(p.id, to: $0) }))
                            .textFieldStyle(.plain)
                        Spacer()
                        let count = store.data.tasks.filter { $0.people.contains(p.id) }.count
                        Text("\(count) Aufgaben").foregroundStyle(.secondary).font(.caption)
                        Button(role: .destructive) { store.removePerson(p.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField("Neue Person", text: $newName).onSubmit(add)
                    Button("Hinzufügen", action: add).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .formStyle(.grouped)
    }
    private func add() {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        store.person(named: newName)
        newName = ""
    }
}

struct CalendarSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @ViewState private var clientID = ""
    @ViewState private var clientSecret = ""

    var body: some View {
        let s = store.data.calendar
        Form {
            if !s.isConnected {
                Section {
                    Text("Orgize spricht direkt mit der Google Calendar API. Dafür brauchst du einen eigenen OAuth-Client (einmalig, kostenlos):")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("1. console.cloud.google.com → neues Projekt → „Google Calendar API“ aktivieren")
                        Text("2. OAuth-Zustimmungsbildschirm: Extern, dich selbst als Testnutzer eintragen")
                        Text("3. Anmeldedaten → OAuth-Client-ID → Anwendungstyp „Desktop-App“")
                        Text("4. Client-ID und Client-Secret hier eintragen und verbinden")
                    }
                    .font(.callout).foregroundStyle(.secondary)
                    TextField("Client-ID", text: $clientID)
                    SecureField("Client-Secret", text: $clientSecret)
                    HStack {
                        if sync.status == .connecting {
                            ProgressView().controlSize(.small)
                            Text("Warte auf Anmeldung im Browser …").foregroundStyle(.secondary)
                            Spacer()
                            Button("Abbrechen") { sync.cancelConnect() }
                        } else {
                            Spacer()
                            Button("Mit Google verbinden") {
                                Task { await sync.connect(clientID: clientID, clientSecret: clientSecret) }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(clientID.isEmpty || (clientSecret.isEmpty && sync.auth.clientSecret == nil))
                        }
                    }
                } header: { Text("Verbinden") }
            } else {
                Section("Konto") {
                    LabeledContent("Verbunden", value: s.accountHint.isEmpty ? "Google" : s.accountHint)
                    LabeledContent("Letzte Synchronisierung") {
                        Text(s.lastSync.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "–")
                    }
                    HStack {
                        Button("Jetzt synchronisieren") { Task { await sync.sync() } }.disabled(sync.isBusy)
                        if sync.isBusy { ProgressView().controlSize(.small) }
                        Spacer()
                        Button("Trennen", role: .destructive) { Task { await sync.disconnect() } }
                    }
                }
                Section("Lesen") {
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
                            HStack {
                                Circle().fill(Color(hex: c.colorHex ?? "#888888")).frame(width: 10, height: 10)
                                Text(c.name)
                            }
                        }
                    }
                }
                Section("Exportieren") {
                    Picker("Kalender", selection: Binding(
                        get: { s.exportCalendarID }, set: { v in store.updateCalendar { $0.exportCalendarID = v } })) {
                        ForEach(s.calendars.filter(\.canWrite)) { Text($0.name).tag($0.id) }
                    }
                    LabeledContent("Farbe") {
                        HStack(spacing: 6) {
                            ForEach(GoogleEventColor.all) { c in
                                Button { store.updateCalendar { $0.exportColorID = c.id }; sync.scheduleExport() } label: {
                                    Circle().fill(Color(hex: c.hex))
                                        .frame(width: 18, height: 18)
                                        .overlay(Circle().strokeBorder(.primary, lineWidth: s.exportColorID == c.id ? 2 : 0).padding(-3))
                                }
                                .buttonStyle(.plain)
                                .help(c.name)
                            }
                        }
                    }
                    Toggle("Änderungen automatisch übertragen", isOn: Binding(
                        get: { s.autoExport }, set: { v in store.updateCalendar { $0.autoExport = v } }))
                    Text("Aufgaben mit „In Google Kalender eintragen“ werden als ganztägige Termine in \(GoogleEventColor.byID(s.exportColorID).name) angelegt und bei Änderungen aktualisiert.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Alle Aufgaben mit Zeitraum exportieren") { Task { await sync.exportAllTimeboxed() } }
                }
            }
            if case .error(let msg) = sync.status {
                Section { Label(msg, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .onAppear { clientID = store.data.calendar.clientID }
    }
}
