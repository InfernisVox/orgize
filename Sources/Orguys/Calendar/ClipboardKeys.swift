import AppKit
import SwiftUI
import OrguysCore

/// orguys' own clipboard: what ⌘C picks up in the app (nodes, calendar events) stays in the app. It lives on a
/// separate named pasteboard, so it never replaces what you copied elsewhere, clipboard managers don't see it,
/// and ⌘V on the board never turns text from other apps into tasks.
@MainActor
enum AppClipboard {
    static let pasteboard = NSPasteboard(name: NSPasteboard.Name("de.orgize.clipboard"))
    static let tasksType = NSPasteboard.PasteboardType(TaskClip.pasteboardType)
    static let eventsType = NSPasteboard.PasteboardType(EventClip.pasteboardType)

    static var hasContent: Bool { pasteboard.availableType(from: [tasksType, eventsType]) != nil }

    static func put(_ data: Data, as type: NSPasteboard.PasteboardType) {
        pasteboard.clearContents()
        pasteboard.setData(data, forType: type)
    }

    /// Nothing copied in one run is kept for the next.
    static func clear() { pasteboard.clearContents() }
}

/// ⌘C / ⌘X / ⌘V and ⌫ for nodes on the board, ⌘C for calendar events. Handled before the Edit menu, but only
/// when no text field is being edited, so normal copy/paste in text keeps working everywhere.
/// A *local* monitor: macOS only hands it key presses meant for orguys's own windows, never those typed
/// into other apps. It also only acts while orguys is active and the key window is ours.
@MainActor
enum ClipboardKeys {
    private static var monitor: Any?

    static func install(store: AppStore) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event, store: store) ? nil : event }
        }
    }

    static func handle(_ event: NSEvent, store: AppStore, testing: Bool = false) -> Bool {
        guard let window = event.window, testing || (NSApp.isActive && window.isKeyWindow),
              window.identifier?.rawValue.hasPrefix("main") == true || window.title == "orguys.", window.attachedSheet == nil,
              !(window.firstResponder is NSText) else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if flags.isEmpty, event.keyCode == 51 || event.keyCode == 117 {
            guard store.section == .projects, store.editingTitleID == nil else { return false }
            return withAnimation(Theme.snappy) { store.deleteSelection() }
        }
        guard flags == .command, let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        switch key {
        case "c" where store.section == .projects && store.selection != nil:
            return store.copySelection()
        case "x" where store.section == .projects && store.selection != nil:
            return store.copySelection() && store.deleteSelection()
        case "c" where store.section == .calendar && !store.selectedEventIDs.isEmpty:
            store.copyEvents(store.selectedEventIDs)
            NotificationCenter.default.post(name: .orgizeEventsCopied, object: nil)
            return true
        case "v" where store.section == .projects && store.currentProjectID != nil:
            guard AppClipboard.hasContent else { return false }
            NotificationCenter.default.post(name: .orgizePasteOnBoard, object: nil)
            return true
        default:
            return false
        }
    }
}

extension Notification.Name {
    static let orgizeEventsCopied = Notification.Name("orgize.eventsCopied")
    static let orgizePasteOnBoard = Notification.Name("orgize.pasteOnBoard")
}
