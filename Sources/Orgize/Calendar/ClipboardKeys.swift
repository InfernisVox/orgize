import AppKit
import OrgizeCore

/// ⌘C on selected calendar events and ⌘V on the board. Handled before the Edit menu, but only when no
/// text field is being edited, so normal copy/paste in text keeps working everywhere.
/// A *local* monitor: macOS only hands it key presses meant for Orgize's own windows, never those typed
/// into other apps. It also only acts while Orgize is active and the key window is ours.
@MainActor
enum ClipboardKeys {
    private static var monitor: Any?

    static func install(store: AppStore) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event, store: store) ? nil : event }
        }
    }

    private static func handle(_ event: NSEvent, store: AppStore) -> Bool {
        guard NSApp.isActive, event.window?.isKeyWindow == true,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key = event.charactersIgnoringModifiers?.lowercased(),
              let window = event.window, !(window.firstResponder is NSText) else { return false }
        switch key {
        case "c" where store.section == .calendar && !store.selectedEventIDs.isEmpty:
            store.copyEvents(store.selectedEventIDs)
            NotificationCenter.default.post(name: .orgizeEventsCopied, object: nil)
            return true
        case "v" where store.section == .projects && store.currentProjectID != nil:
            let pb = NSPasteboard.general
            let hasClip = pb.data(forType: NSPasteboard.PasteboardType(EventClip.pasteboardType)) != nil
            guard hasClip || pb.string(forType: .string)?.isEmpty == false else { return false }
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
