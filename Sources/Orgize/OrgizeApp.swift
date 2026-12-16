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
                .frame(minWidth: 980, minHeight: 620)
        }
        .defaultSize(width: 1320, height: 840)
        .windowStyle(.hiddenTitleBar)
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
            Button("Neue Notiz") { store.newNote(); store.section = .notes }
                .keyboardShortcut("n", modifiers: [.command, .option])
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
            ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { i, s in
                Button(s.label) { store.section = s }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
            Divider()
            Button("Zeitplan ein-/ausblenden") { NotificationCenter.default.post(name: .orgizeToggleTimeline, object: nil) }
                .keyboardShortcut("j")
            Button("Seitenleiste ein-/ausblenden") { NotificationCenter.default.post(name: .orgizeTogglePanel, object: nil) }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Divider()
        }
    }

    private func post(_ name: Notification.Name, _ object: Any) {
        NotificationCenter.default.post(name: name, object: object)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static var store: AppStore?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            if let store = AppDelegate.store { IslandController.shared.start(store: store) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppDelegate.store?.saveNow() }
    }
}
