import AppKit
import SwiftUI
import OrguysCore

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

    /// Sends a key through the app's event queue like a real key press.
    static func key(_ chars: String, code: UInt16, flags: NSEvent.ModifierFlags = []) {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 900 }),
              let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                       characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { return }
        // Started from a terminal the app may not come to the front; then the event is handed over directly.
        guard !NSApp.isActive, let store = AppDelegate.store else { NSApp.postEvent(e, atStart: false); return }
        if !ClipboardKeys.handle(e, store: store, testing: true) {
            print("CHECK menu took \(chars):", NSApp.mainMenu?.performKeyEquivalent(with: e) ?? false)
        }
    }

    /// A made-up receipt as an image, for the text recognition.
    static func sampleReceipt(_ rows: [(String, String)], to url: URL) {
        let size = NSSize(width: 420, height: 60 + rows.count * 30)
        let img = NSImage(size: size, flipped: true) { r in
            NSColor.white.setFill(); r.fill()
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 17, weight: .regular), .foregroundColor: NSColor.black]
            for (i, row) in rows.enumerated() {
                let y = CGFloat(30 + i * 30)
                (row.0 as NSString).draw(at: NSPoint(x: 24, y: y), withAttributes: a)
                let w = (row.1 as NSString).size(withAttributes: a).width
                (row.1 as NSString).draw(at: NSPoint(x: size.width - 24 - w, y: y), withAttributes: a)
            }
            return true
        }
        if let t = img.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: url) }
    }

    static func runIfRequested(store: AppStore) {
        guard let dir = ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT"] else { return }
        var tasks: [TaskItem] = []
        var general = 0
        var importing = false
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
        let shareSteps: [(String, () -> Void)] = [
            ("power-start", { EnergyMonitor.shared.start() }),
            ("power-read", { EnergyMonitor.shared.sample(); print("CHECK power", EnergyMonitor.shared.history.samples.suffix(2)) }),
            ("share-shopping", { store.addShopping("Milch"); store.section = .shopping }),
            ("share-click", {
                let before = Set(NSApp.windows.map(ObjectIdentifier.init))
                print("CHECK before:", NSApp.isActive, NSApp.windows.map { "\(type(of: $0)) \($0.isVisible) \($0.isKeyWindow)" })
                for s in [0.3, 0.8, 1.5] {
                    let probe = Timer(timeInterval: s, repeats: false) { _ in
                        print("CHECK after \(s):", NSApp.isActive, NSApp.windows.filter { $0.isVisible }.map { "\(type(of: $0))" })
                    }
                    RunLoop.main.add(probe, forMode: .common)
                }
                // The menu runs its own event loop: look at it from a timer, then leave.
                let t = Timer(timeInterval: 2.5, repeats: false) { _ in
                    let new = NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) && $0.isVisible }
                    print("CHECK share menu:", new.map { "\(type(of: $0)) \($0.frame)" }); fflush(stdout)
                    exit(0)
                }
                RunLoop.main.add(t, forMode: .common)
                click(x: 992, yFromTop: 144)
            }),
            ("share-wait", {}), ("share-wait2", {}), ("share-wait3", {}),
        ]
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "share" { run(shareSteps); return }
        let steps: [(String, () -> Void)] = ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "notes" ? notesSteps : [
            ("board", {
                NSApp.activate(ignoringOtherApps: true)
                general = NSPasteboard.general.changeCount
                store.openProject(store.data.projects.max { a, b in store.data.tasks.filter { $0.projectID == a.id }.count < store.data.tasks.filter { $0.projectID == b.id }.count }?.id)
                store.section = .projects
            }),
            ("board-selected", {
                store.selection = store.data.tasks.first { $0.projectID == store.currentProjectID && $0.archivedAt == nil && $0.parentID == nil }?.id
                tasks = store.data.tasks; print("CHECK start", tasks.count)
            }),
            ("board-copy", { key("c", code: 8, flags: .command) }),
            ("board-paste", { print("CHECK own clipboard", AppClipboard.hasContent); key("v", code: 9, flags: .command) }),
            ("board-undo-paste", { print("CHECK pasted", store.data.tasks.count); key("z", code: 6, flags: .command) }),
            ("board-delete", {
                print("CHECK undone", store.data.tasks == tasks)
                store.selection = tasks.first { $0.projectID == store.currentProjectID && $0.archivedAt == nil && $0.parentID == nil }?.id
                key("\u{7F}", code: 51)
            }),
            ("board-undo-delete", { print("CHECK deleted", store.data.tasks.count); key("z", code: 6, flags: .command) }),
            ("board-redo", { print("CHECK restored", store.data.tasks == tasks); key("z", code: 6, flags: [.command, .shift]) }),
            ("board-undo-again", { print("CHECK redone", store.data.tasks.count); key("z", code: 6, flags: .command) }),
            ("notes", {
                print("CHECK restored", store.data.tasks == tasks, "system clipboard untouched:", NSPasteboard.general.changeCount == general)
                let n = store.newNote(body: "Regal fürs Arbeitszimmer\nMaße nehmen, Holz aussuchen", tags: ["DIY", "Langzeitprojekt"])
                _ = store.newNote(body: "Geschenkideen\nBuch, Kalender", tags: ["Privat"])
                store.openNoteID = n; store.section = .notes
            }),
            ("notes-filter", { store.notesTag = "diy" }),
            ("shopping", {
                store.notesTag = nil
                store.addShopping("Milch"); store.addShopping("Brot"); store.section = .shopping
            }),
            ("receipts-empty", { store.section = .receipts }),
            ("receipts", {
                let d = URL(fileURLWithPath: dir)
                sampleReceipt([("MediaMarkt", ""), ("Musterstr. 1", ""), ("10115 Berlin", ""), ("USB-C HUB", "49,99"), ("KABEL", "12,00"), ("Zwischensumme", "61,99"),
                               ("SUMME EUR", "61,99"), ("MwSt 19,00 %", "9,90"), ("Datum 03.11.2026", "14:20")], to: d.appendingPathComponent("a.png"))
                sampleReceipt([("Stadt-Apotheke", ""), ("IBUPROFEN 400", "8,49"), ("Gesamt", "8,49"), ("Bar", "20,00"), ("Rückgeld", "11,51"), ("12.10.2026", "09:12")], to: d.appendingPathComponent("b.png"))
                sampleReceipt([("Schreibwaren Huber", ""), ("HEFT A4", "2,50"), ("TOTAL", "2,50"), ("08.11.2026", "")], to: d.appendingPathComponent("c.png"))
                importing = true
                Task {
                    let p = await store.importReceipts(["a", "b", "c"].map { d.appendingPathComponent($0 + ".png") })
                    for r in store.data.receipts { print("CHECK receipt", r.merchant, r.cents ?? -1, r.date, r.category?.label ?? "offen") }
                    print("CHECK import problem:", p ?? "none"); importing = false
                    if let u = try? AppStore.exportReceipts(store.data.receipts, year: 2026, to: d) {
                        print("CHECK export", (FileManager.default.subpaths(atPath: u.path) ?? []).sorted())
                    }
                }
            }),
            ("receipts-done", {}),
            ("recipe", { store.openRecipeID = store.data.recipes.first?.id; store.section = .recipes }),
            ("power", {
                var h = PowerHistory()
                for i in 0..<1300 {
                    let front = (300..<380).contains(i) || (900..<1010).contains(i)
                    h.add(PowerSample(end: Date().addingTimeInterval(Double(i - 1300) * 60), seconds: 60,
                                      millijoules: 60 * (front ? 180 + Double(i % 7) * 12 : 4 + Double(i % 11)), cpuSeconds: front ? 2.4 : 0.06, memoryMB: 140, background: !front))
                }
                EnergyMonitor.shared.previewSet(h, memoryMB: 142)
                store.settingsTab = .power; store.section = .settings
            }),
            ("island-open", {
                store.updateIsland { $0 = IslandSettings() }
                store.setIslandEnabled(true)
                UserDefaults.standard.set(0, forKey: "islandQuickNote")
                IslandController.shared.start(store: store)
                IslandController.shared.peek()
            }),
            ("island-pick", {
                guard let p = NSApp.windows.first(where: { $0 is IslandPanel }), let v = p.contentView else { print("CHECK no island"); return }
                // The cart pill: 532 pt from the island's left edge, 46 pt below its top (640 pt wide).
                let at = NSPoint(x: v.bounds.midX - 320 + 532, y: v.bounds.height - 46)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: p.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { p.sendEvent(e) }
                }
            }),
            ("island-send", {
                let i = UserDefaults.standard.integer(forKey: "islandQuickNote")
                print("CHECK category after click:", store.data.quickNotes[i].label)
                store.setQuickNote(i, text: "Schrauben")
                let n = store.note(store.convertQuickNote(i))
                print("CHECK quick note:", n?.title ?? "-", n?.tags ?? [])
            }),
        ] as [(String, () -> Void)]
        run(steps)
        func run(_ steps: [(String, () -> Void)]) {
        var i = 0
        func next() {
            // Text recognition can take minutes the first time.
            if importing, i < steps.count, steps[i].0 == "receipts-done" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { next() }; return
            }
            guard i < steps.count else { NSApp.terminate(nil); return }
            let (name, action) = steps[i]; i += 1
            action()
            print("clipboard count", name, NSPasteboard.general.changeCount, NSPasteboard.general.types?.prefix(3).map(\.rawValue) ?? [])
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
                if name.hasPrefix("island"), let v = NSApp.windows.first(where: { $0 is IslandPanel })?.contentView,
                   let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + "-panel.png"))
                }
                next()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { next() }
        }
    }
}
