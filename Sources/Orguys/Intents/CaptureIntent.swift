import AppIntents
import OrguysCore

/// Spotlight / Shortcuts action: ⌘Space → "Zu orguys hinzufügen" → text lands in the "Eingang" note.
struct AddToOrgizeIntent: AppIntent {
    static let title: LocalizedStringResource = "Zu orguys hinzufügen"
    static let description = IntentDescription("Legt Text als Notiz im orguys-Eingang ab. Aufgaben darin werden als Knoten vorgeschlagen.")
    static let openAppWhenRun = true

    @Parameter(title: "Text")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let store = AppDelegate.store {
            store.capture(text)
        } else {
            // App not fully up yet: write straight to the data file.
            // An unreadable file must not be overwritten with a single note.
            guard let loaded = DataFile.load() ?? (FileManager.default.fileExists(atPath: DataFile.url.path) ? nil : AppData()) else {
                return .result(dialog: "Die Daten von orguys sind gerade nicht lesbar. Öffne die App und versuche es noch einmal.")
            }
            var data = loaded
            var note = Note(body: "Eingang\n- " + text)
            note.isPinned = true
            data.notes.insert(note, at: 0)
            try? DataFile.save(data)
        }
        return .result(dialog: "In orguys gespeichert")
    }
}

struct OrgizeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: QuickTaskIntent(),
            phrases: ["Aufgabe in \(.applicationName)", "\(.applicationName) Aufgabe", "org \(.applicationName)",
                      "Schnell Aufgabe in \(.applicationName)"],
            shortTitle: "Aufgabe",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: AddTaskIntent(),
            phrases: ["Neue Aufgabe in \(.applicationName)", "Aufgabe in \(.applicationName) diktieren",
                      "\(.applicationName) Aufgabe hinzufügen", "Task in \(.applicationName) hinzufügen"],
            shortTitle: "Aufgabe diktieren",
            systemImageName: "checklist"
        )
        AppShortcut(
            intent: AddToOrgizeIntent(),
            phrases: ["Zu \(.applicationName) hinzufügen", "In \(.applicationName) notieren"],
            shortTitle: "Zu orguys hinzufügen",
            systemImageName: "tray.and.arrow.down"
        )
    }
    static let shortcutTileColor: ShortcutTileColor = .orange
}
