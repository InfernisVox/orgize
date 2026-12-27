import SwiftUI
import OrguysCore

@main
struct OrguysApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ViewState private var store: AppStore
    /// Plain defaults, not the data store: a binding into the observable store made the scene body invalidate itself endlessly.
    @AppStorage("menuBarItem") private var showMenuBarItem = true
    @ViewState private var calendar: CalendarSync
    @ViewState private var reminders: RemindersInbox
    @ViewState private var macCalendars: MacCalendarSync
    @ViewState private var cookShare: CookShareSession

    init() {
        PreviewRenderer.runIfRequested()
        LLMSelfTest.runIfRequested()
        SplitSelfTest.runIfRequested()
        EditorSelfTest.runIfRequested()
        ArchiveSelfTest.runIfRequested()
        DictationSelfTest.runIfRequested()
        #if DEBUG
        ShareSelfTest.runIfRequested()
        #endif
        let store = AppStore()
        _store = State(initialValue: store)
        _calendar = State(initialValue: CalendarSync(store: store))
        let reminders = RemindersInbox(store: store)
        _reminders = State(initialValue: reminders)
        let macCalendars = MacCalendarSync(store: store)
        _macCalendars = State(initialValue: macCalendars)
        AppDelegate.macCalendars = macCalendars
        let cookShare = CookShareSession(store: store)
        _cookShare = State(initialValue: cookShare)
        AppDelegate.cookShare = cookShare
        AppDelegate.store = store
        AppDelegate.reminders = reminders
        // Metric units and step links for all recipes right at launch, not only when the recipe page opens.
        if !CommandLine.arguments.contains("--render-previews") && !CommandLine.arguments.contains("--llm-test") && !CommandLine.arguments.contains("--split-test") && !CommandLine.arguments.contains("--dictation-test") {
            store.structureRecipes()
            store.seedColorNames()
            store.seedPresets()
        }
    }

    var body: some Scene {
        Window("orguys.", id: "main") {
            ContentView()
                .environment(store)
                .environment(calendar)
                .environment(reminders)
                .environment(macCalendars)
                .environment(cookShare)
                .frame(minWidth: 980, minHeight: 620)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1320, height: 840)
        .windowStyle(.hiddenTitleBar)
        .commands { commands }

        MenuBarExtra(isInserted: $showMenuBarItem) {
            MenuBarView()
                .environment(store)
                .environment(calendar)
        } label: {
            MenuBarLabel().environment(store)
        }
        .menuBarExtraStyle(.window)
    }

    @CommandsBuilder
    private var commands: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Einstellungen …") { openSettings(.general) }
                .keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {
            Button("Neue Aufgabe") { post(.orgizeNewNode, false) }
                .keyboardShortcut("n")
            Button("Neuer Subtask der Auswahl") { post(.orgizeNewNode, true) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Suchen und Befehle …") { store.showPalette.toggle() }
                .keyboardShortcut("k")
            Button("Schnell hinzufügen …") { store.showQuickAdd.toggle() }
                .keyboardShortcut(.space, modifiers: .option)
            Button("Aufgaben diktieren …") { store.showQuickAdd = false; store.voiceTasks = VoiceTasksRequest() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Button("Neue Notiz") { store.newNote(); store.section = .notes }
                .keyboardShortcut("n", modifiers: [.command, .option])
        }
        // ⌘Z in a text field undoes typing; everywhere else it undoes the last change to tasks, notes …
        CommandGroup(replacing: .undoRedo) {
            Button("Rückgängig") { Self.undo(store, redo: false) }.keyboardShortcut("z")
            Button("Wiederholen") { Self.undo(store, redo: true) }.keyboardShortcut("z", modifiers: [.command, .shift])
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
            Button("Löschen") { store.deleteSelection() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(store.selection == nil)
        }
        CommandGroup(after: .toolbar) {
            SectionMenuItems(store: store)
            Divider()
            Button("Zeitplan ein-/ausblenden") { NotificationCenter.default.post(name: .orgizeToggleTimeline, object: nil) }
                .keyboardShortcut("j")
            Button("Seitenleiste ein-/ausblenden") { NotificationCenter.default.post(name: .orgizeTogglePanel, object: nil) }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Divider()
        }
    }

    static func undo(_ store: AppStore, redo: Bool) {
        if let text = NSApp.keyWindow?.firstResponder as? NSText, let m = text.undoManager {
            if redo { if m.canRedo { m.redo(); return } } else if m.canUndo { m.undo(); return }
        }
        withAnimation(Theme.snappy) { if redo { store.redo() } else { store.undo() } }
    }

    private func openSettings(_ tab: SettingsTab?) {
        if store.section != .settings, let tab { store.settingsTab = tab }
        store.section = .settings
        NSApp.activate()
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true || $0.title == "orguys." }?.makeKeyAndOrderFront(nil)
    }

    private func post(_ name: Notification.Name, _ object: Any) {
        NotificationCenter.default.post(name: name, object: object)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static var store: AppStore?
    @MainActor static var reminders: RemindersInbox?
    @MainActor static var macCalendars: MacCalendarSync?
    @MainActor static var cookShare: CookShareSession?

    /// orguys is dark-only: every window, the menu bar window and popovers use the dark appearance.
    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { NSApp.appearance = NSAppearance(named: .darkAqua) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            if let store = AppDelegate.store {
                if FeatureSelfTest.runIfRequested(store: store) {
                    return
                } else if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT"] != nil {
                    WindowSnapshot.runIfRequested(store: store)
                } else {
                    EnergyMonitor.shared.start()
                    NotificationService.shared.start(store: store)
                    BackupService.shared.start(store: store)
                    GlobalHotKey.shared.apply()
                    store.purgeTrash()
                    store.onChanged = { [weak store] in
                        guard let store else { return }
                        NotificationService.shared.refresh()
                        DockBadge.update(store)
                        ShoppingShareSession.shared.syncLocal()
                    }
                    ShoppingShareSession.shared.resume(store: store)
                    DockBadge.update(store)
                    // The dictation puts "REC" there; afterwards the number comes back.
                    NotificationCenter.default.addObserver(forName: .orguysDockBadge, object: nil, queue: .main) { [weak store] _ in
                        MainActor.assumeIsolated { if let store { DockBadge.update(store) } }
                    }
                    IslandController.shared.start(store: store)
                    AppDelegate.reminders?.start()
                    AppDelegate.macCalendars?.start()
                }
                ClipboardKeys.install(store: store)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        let running = MainActor.assumeIsolated {
            AppDelegate.store?.saveNow()
            EnergyMonitor.shared.sample(); EnergyMonitor.shared.save()
            AppDelegate.store?.trashDeletedReceiptFiles()
            if let d = AppDelegate.store?.data { AttachmentFiles.trashUnused(d) }
            return AppDelegate.cookShare?.runningSession
        }
        if let running { CookShareSession.endOnQuit(server: running.server, id: running.id) }
    }
}

/// ⌘1 … ⌘9 by position: the first icon of the rail is always ⌘1.
private struct SectionMenuItems: View {
    let store: AppStore
    var body: some View {
        ForEach(Array(store.rail.enumerated()), id: \.offset) { i, s in
            // Looked up when chosen, in case the menu is still the one from before the icons were moved.
            Button(s.label) { if store.rail.indices.contains(i) { store.section = store.rail[i] } }
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
        }
    }
}
