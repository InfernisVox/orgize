import SwiftUI
import OrgizeCore

@main
struct OrgizeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ViewState private var store: AppStore
    @ViewState private var calendar: CalendarSync

    init() {
        PreviewRenderer.runIfRequested()
        let store = AppStore()
        _store = State(initialValue: store)
        _calendar = State(initialValue: CalendarSync(store: store))
        AppDelegate.store = store
    }

    var body: some Scene {
        Window("Orgize", id: "main") {
            ContentView()
                .environment(store)
                .environment(calendar)
                .frame(minWidth: 900, minHeight: 560)
        }
        .defaultSize(width: 1320, height: 820)
        .windowToolbarStyle(.unified)
        .commands { commands }

        MenuBarExtra {
            MenuBarView()
                .environment(store)
                .environment(calendar)
        } label: {
            MenuBarLabel().environment(store)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(store)
                .environment(calendar)
        }
    }

    @CommandsBuilder
    private var commands: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neue Aufgabe") { post(.orgizeNewNode, false) }
                .keyboardShortcut("n")
            Button("Neuer Subtask der Auswahl") { post(.orgizeNewNode, true) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Schnell hinzufügen …") { store.showQuickAdd.toggle() }
                .keyboardShortcut(.space, modifiers: .option)
        }
        CommandMenu("Aufgabe") {
            Button("Erledigt umschalten") { if let s = store.selection { store.toggleDone(s) } }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(store.selection == nil)
            Button("Als Fokus setzen") {
                if let s = store.selection { store.setFocus(store.task(s)?.isFocus == true ? nil : s) }
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(store.selection == nil)
            Button("Duplizieren") { if let s = store.selection { store.duplicate(s) } }
                .keyboardShortcut("d")
                .disabled(store.selection == nil)
            Divider()
            Button("Löschen") { if let s = store.selection { store.delete(s) } }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(store.selection == nil)
        }
        CommandGroup(after: .toolbar) {
            Button("Board") { post(.orgizeSetMode, MainMode.board) }.keyboardShortcut("1")
            Button("Zeitplan") { post(.orgizeSetMode, MainMode.timeline) }.keyboardShortcut("2")
            Divider()
        }
    }

    private func post(_ name: Notification.Name, _ object: Any) {
        NotificationCenter.default.post(name: name, object: object)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static var store: AppStore?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppDelegate.store?.saveNow() }
    }
}
