import AppKit
import SwiftUI
import OrgizeCore

/// `ORGIZE_SNAPSHOT=<dir>` (debug only, together with ORGIZE_DATA_DIR pointing at a copy):
/// drives the real window through a few states and writes what the window itself draws to PNGs, then quits.
@MainActor
enum WindowSnapshot {
    static func click(x: CGFloat, yFromTop: CGFloat) {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 }), let v = w.contentView else { return }
        let p = NSPoint(x: x, y: v.bounds.height - yFromTop)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                w.sendEvent(e)
            }
        }
        print("clicked", p, "hit:", v.hitTest(p).map { String(describing: type(of: $0)) } ?? "nil")
    }

    /// Sends a ⌘-key through the app like a real key press (menu key equivalents first, then the window).
    static func command(_ key: String) {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 }) else { return }
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                       characters: key, charactersIgnoringModifiers: key, isARepeat: false,
                                       keyCode: key == "c" ? 8 : 9) else { return }
        NSApp.postEvent(e, atStart: false) // through the event queue, like a real key press
        print("⌘\(key) posted")
    }

    static func runIfRequested(store: AppStore) {
        // Keep whatever the user had on the clipboard.
        let savedClipboard: [[NSPasteboard.PasteboardType: Data]] = (NSPasteboard.general.pasteboardItems ?? []).map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { t in item.data(forType: t).map { (t, $0) } })
        }
        let week = Cal.week(containing: Date()).start
        let start = Cal.shared.date(byAdding: .hour, value: 34, to: week)!
        var taskCount = 0
        var ourChange = -1
        let eventID = "snap-" + UUID().uuidString.prefix(6)
        guard let dir = ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT"] else { return }
        func editor() -> MarkdownTextView? {
            func find(_ v: NSView) -> MarkdownTextView? {
                if let m = v as? MarkdownTextView { return m }
                for s in v.subviews { if let f = find(s) { return f } }
                return nil
            }
            return NSApp.windows.lazy.compactMap { $0.contentView.flatMap(find) }.first
        }
        let notesSteps: [(String, () -> Void)] = [
            ("notes-md", {
                let id = store.newNote(body: "# Projektplan\nEin Absatz mit **fett** und *kursiv* und `code`.\n## Aufgaben\n- [ ] Folien bauen\n- [x] Raum buchen\n- Erster Punkt\n- Zweiter Punkt\n\t- Eingerückt\n1. Eins\n2. Zwei\n▾ Details zum Ablauf\n\tVersteckter Inhalt\n▸ Eingeklappt\n\tDas sieht man nicht\n> Ein Zitat\n💡 Hinweis-Kasten\n---\n```\nlet x = 1\n```\nEnde")
                store.openNoteID = id
                store.section = .notes
            }),
            ("notes-slash", {
                guard let tv = editor() else { print("no editor"); return }
                tv.window?.makeFirstResponder(tv)
                tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
                tv.insertText("\n/to", replacementRange: tv.selectedRange())
            }),
            ("notes-slash-applied", {
                guard let tv = editor(), let m = tv.menuState, let c = m.items.first else { print("no menu"); return }
                m.choose(c)
                tv.insertText("Neue Aufgabe", replacementRange: tv.selectedRange())
                print("text tail:", tv.string.suffix(40))
            }),
        ]
        let steps: [(String, () -> Void)] = ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "notes" ? notesSteps : [
            ("recipes-grid", { store.section = .recipes; store.openRecipeID = nil }),
            ("recipes-click-kochen", { click(x: 432, yFromTop: 534) }),
            ("recipes-reset", { store.openRecipeID = nil }),
            ("recipes-click-image", { click(x: 470, yFromTop: 260) }),
            ("recipes-reset2", { store.openRecipeID = nil }),
            ("recipes-click-title", { click(x: 420, yFromTop: 345) }),
            ("settings-privacy", { store.settingsTab = .privacy; store.section = .settings }),
            ("calendar", {
                store.setEvents([CalendarEvent(id: eventID, calendarID: "primary", title: "Snapshot-Termin", start: start,
                                               end: start.addingTimeInterval(5400), isAllDay: false, colorHex: "#3F51B5",
                                               isFromOrgize: false, colorID: "9", location: "Raum 1", details: "Test")])
                store.calendarWeek = week
                store.section = .calendar
            }),
            ("calendar-selected", { store.selectedEventIDs = [eventID] }),
            ("calendar-copied", { command("c") }),
            ("calendar-copied-check", {
                let ours = NSPasteboard.general.data(forType: NSPasteboard.PasteboardType(EventClip.pasteboardType)) != nil
                if ours { ourChange = NSPasteboard.general.changeCount }
                print("copied event clip:", ours)
            }),
            ("board-before-paste", {
                print("clipboard:", NSPasteboard.general.types?.map(\.rawValue) ?? [])
                taskCount = store.data.tasks.count
                store.openProject(store.data.projects.first?.id)
                store.section = .projects
            }),
            ("board-pasted", {
                command("v")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    let t = store.data.tasks.first { $0.sourceEventID == eventID }
                    print("tasks", taskCount, "→", store.data.tasks.count, "linked:", t?.title ?? "none", t?.start as Any, t?.notes ?? "")
                    // Restore only if nothing else wrote to the clipboard since our copy.
                    guard ourChange >= 0, NSPasteboard.general.changeCount == ourChange else {
                        print("clipboard left untouched"); return
                    }
                    NSPasteboard.general.clearContents()
                    let items = savedClipboard.map { entries -> NSPasteboardItem in
                        let item = NSPasteboardItem()
                        for (t, d) in entries { item.setData(d, forType: t) }
                        return item
                    }
                    if !items.isEmpty { NSPasteboard.general.writeObjects(items) }
                }
            }),
        ] as [(String, () -> Void)]
        var i = 0
        func next() {
            guard i < steps.count else { NSApp.terminate(nil); return }
            let (name, action) = steps[i]; i += 1
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.frame.width > 600 }),
                   let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
                    print("snap", name, store.section, store.openRecipeID as Any)
                } else {
                    print("no window for", name, NSApp.windows.map { "\($0.title) \($0.frame)" })
                }
                next()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { next() }
    }
}
