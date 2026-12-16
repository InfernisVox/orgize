import AppIntents
import OrgizeCore

/// Spotlight / Shortcuts action: ⌘Space → "Zu Orgize hinzufügen" → text lands in the "Eingang" note.
struct AddToOrgizeIntent: AppIntent {
    static let title: LocalizedStringResource = "Zu Orgize hinzufügen"
    static let description = IntentDescription("Legt Text als Notiz im Orgize-Eingang ab. Aufgaben darin werden als Knoten vorgeschlagen.")
    static let openAppWhenRun = false

    @Parameter(title: "Text")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let store = AppDelegate.store {
            store.capture(text)
        } else {
            // App not fully up yet: write straight to the data file.
            var data = DataFile.load() ?? AppData()
            var note = Note(body: "Eingang\n- " + text)
            note.isPinned = true
            data.notes.insert(note, at: 0)
            try? DataFile.save(data)
        }
        return .result(dialog: "In Orgize gespeichert")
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
            shortTitle: "Zu Orgize hinzufügen",
            systemImageName: "tray.and.arrow.down"
        )
    }
    static let shortcutTileColor: ShortcutTileColor = .orange
}
