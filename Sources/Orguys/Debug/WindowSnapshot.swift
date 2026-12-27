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

    /// One mouse event at a time, for dragging and hovering.
    static func mouse(_ type: NSEvent.EventType, x: CGFloat, yFromTop: CGFloat) {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 }), let v = w.contentView,
              let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: v.bounds.height - yFromTop), modifierFlags: [],
                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                         eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) else { return }
        if type == .mouseMoved { v.mouseMoved(with: e) } else { w.sendEvent(e) }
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
        // Island: text in the wings, the position slider, and dragging the grip in the open island.
        func island() -> NSPanel? { NSApp.windows.first { $0 is IslandPanel } as? NSPanel }
        func shootIsland(_ name: String) {
            guard let p = island(), let v = p.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { print("CHECK no island"); return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
            print("CHECK", name, "frame", p.frame, "mid", p.frame.midX - (p.screen?.frame.midX ?? 0), "placement", store.data.island.placement, store.data.island.topOffset)
        }
        func dragGrip(fromX: CGFloat, by d: CGSize) {
            guard let p = island() else { return }
            let start = NSPoint(x: p.frame.midX + fromX, y: p.frame.maxY - 16)
            let n = 12
            for i in 0...n + 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.05) {
                    let f = CGFloat(min(i, n)) / CGFloat(n)
                    let at = NSPoint(x: start.x + d.width * f, y: start.y + d.height * f)
                    IslandController.testMouse = at
                    let type: NSEvent.EventType = i == 0 ? .leftMouseDown : (i > n ? .leftMouseUp : .leftMouseDragged)
                    if let e = NSEvent.mouseEvent(with: type, location: p.convertPoint(fromScreen: at), modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber,
                                                  context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { p.sendEvent(e) }
                }
            }
        }
        let islandSteps: [(String, () -> Void)] = [
            ("i-start", { store.setIslandEnabled(true); store.updateIsland { $0.placement = .top; $0.topOffset = 0 }; IslandController.shared.start(store: store) }),
            ("i-closed", { shootIsland("island-closed"); store.updateIsland { $0.topOffset = 0.5 } }),
            ("i-shifted", { shootIsland("island-shifted"); store.updateIsland { $0.topOffset = 0.12 } }),
            ("i-near", { shootIsland("island-near"); store.updateIsland { $0.topOffset = 0 }; IslandController.shared.peek() }),
            ("i-open", { shootIsland("island-opened"); dragGrip(fromX: -(NSScreen.main?.notchWidth ?? 200) / 2 - 26, by: CGSize(width: 260, height: 0)) }),
            ("i-dragged", { shootIsland("island-dragged") }),
            ("i-closing", {}),
            ("i-again", { IslandController.shared.peek(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dragGrip(fromX: 0, by: CGSize(width: -150, height: -200)) } }),
            ("i-wait", {}),
            ("i-floating", { shootIsland("island-floating") }),
        ]
        var other: UUID?
        let extraSteps: [(String, () -> Void)] = [
            ("x-notes", {
                other = store.newNote(body: "# Umzug\nKartons besorgen")
                let id = store.newNote(body: "# Plan\nSiehe [[Umzug]] und https://example.org/a.\n## Kosten\n|Posten|Euro|\n|---|---|\n|Transporter|120|\n|Kartons|35|\n## Termine\nEnde Januar")
                store.openNoteID = id; store.section = .notes
            }),
            ("x-table", {
                guard let tv = editor() else { print("CHECK no editor"); return }
                tv.window?.makeFirstResponder(tv)
                tv.setSelectedRange((tv.string as NSString).range(of: "Transporter"))
                print("CHECK tab", tv.handle(#selector(NSResponder.insertTab(_:))), (tv.string as NSString).substring(with: tv.selectedRange()))
                print(tv.string)
            }),
            ("x-link-menu", {
                guard let tv = editor() else { return }
                tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
                tv.insertText("\nund [[Um", replacementRange: tv.selectedRange())
                print("CHECK link menu", tv.menuState?.active ?? false, tv.menuState?.items.map(\.title) ?? [])
            }),
            ("x-link-chosen", {
                guard let m = editor()?.menuState, let c = m.items.first else { return }
                m.choose(c); print("CHECK tail", editor()?.string.suffix(22) ?? "-")
                if let n = store.note(store.openNoteID) {
                    let u = URL(fileURLWithPath: dir).appendingPathComponent("notiz.pdf")
                    print("CHECK pdf", NoteExport.writePDF(n, to: u))
                }
                store.openNoteID = other
            }),
            ("x-rename", { if let o = other { store.setNoteBody(o, "# Umzug nach Ulm\nKartons besorgen") } }),
            ("x-renamed", {}),
            ("x-renamed2", { print("CHECK links follow", store.data.notes.contains { $0.body.contains("[[Umzug nach Ulm]]") }, !store.data.notes.contains { $0.body.contains("[[Umzug]]") })
                editor()?.find(replace: true) }),
            ("x-trash", { if let o = other { store.deleteNote(o); print("CHECK trash", store.data.trashedNotes.count, store.toast?.text ?? "-") } }),
            ("x-restored", { if let o = other { store.restoreNote(o); print("CHECK restored", store.note(o) != nil, store.data.trashedNotes.isEmpty) } }),
            ("x-gantt", {
                UserDefaults.standard.set(true, forKey: "gantt.critical")
                store.currentProjectID = store.data.projects.first?.id
                store.saveBaseline(project: store.currentProjectID)
                if let t = store.data.tasks.first(where: { $0.interval != nil && !$0.isDone && $0.projectID == store.currentProjectID }) { store.reschedule([t.id], to: Cal.add(days: 4, to: Cal.day(Date()))) }
                store.taskView = .board; store.section = .projects
            }),
            ("x-kanban", { store.taskView = .kanban }),
            ("x-palette", { store.showPalette = true }),
            ("x-day", { store.showPalette = false; store.taskView = .board; store.section = .calendar; store.calendarMode = .day }),
            ("x-month", { store.calendarMode = .month }),
            ("x-meals", { store.calendarMode = .week; store.section = .recipes; store.openRecipeID = nil; store.showMealPlan = true }),
            ("x-recipe", { store.showMealPlan = false; store.openRecipeID = store.data.recipes.first?.id }),
            ("x-shopping", { store.addShoppingText("2 l Milch"); store.addShoppingText("1 l Milch"); print("CHECK amounts", store.data.shopping.filter { $0.name == "Milch" }.map { $0.quantities ?? [] }); store.section = .shopping }),
            ("x-pantry", { store.shoppingTab = .pantry }),
            ("x-settings", { store.shoppingTab = .list; store.settingsTab = .general; store.section = .settings }),
            ("island-shelf", {
                store.updateIsland { $0 = IslandSettings() }
                store.setIslandEnabled(true)
                IslandShelf.shared.add([URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")])
                if let t = store.data.tasks.first { FocusTimer.shared.start(t.id, store: store) }
                CookTimers.shared.start("Nudeln", minutes: 9)
                IslandController.shared.start(store: store); IslandController.shared.peek()
            }),
            ("x-end", { IslandShelf.shared.clear(); FocusTimer.shared.stopAll(); UserDefaults.standard.removeObject(forKey: "gantt.critical") }),
        ]
        var extra: NSWindow?
        func show<V: View>(_ v: V, _ size: NSSize) {
            extra?.close()
            let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: 200, y: 200), size: size), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: v.environment(store).preferredColorScheme(.dark).frame(width: size.width, height: size.height).background(Theme.surface))
            w.orderFront(nil); extra = w
        }
        func shootExtra(_ name: String) {
            guard let v = extra?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
        let busiest = store.data.projects.max { a, b in store.data.tasks.filter { $0.projectID == a.id }.count < store.data.tasks.filter { $0.projectID == b.id }.count }?.id
        let newSteps: [(String, () -> Void)] = [
            ("n-about", {
                store.currentProjectID = busiest; store.taskView = .board; store.section = .projects
                if let t = store.data.tasks.first(where: { $0.projectID == busiest && !$0.isDone && $0.archivedAt == nil }) {
                    store.edit(t.id, "Test") { $0.summary = "Kurz klären, wer den Raum aufschließt."; $0.links = [TaskLink.make("https://example.org/plan", title: "Plan"), TaskLink.make("mail@example.org", title: "")].compactMap { $0 } }
                    store.selection = t.id
                }
            }),
            ("n-list", { store.selection = nil; store.taskView = .list }),
            ("n-home", { store.section = .home }),
            ("n-review", { show(ReviewSheet(projects: (store.reviewsDue.isEmpty ? store.data.projects : store.reviewsDue).map(\.id), close: {}), NSSize(width: 640, height: 640)) }),
            ("n-review2", { shootExtra("review")
                if let b = store.data.projects.first(where: { $0.id == busiest }) { show(SaveTemplateSheet(project: b, close: {}), NSSize(width: 480, height: 380)) } }),
            ("n-template", { shootExtra("save-template")
                if let b = busiest { store.saveTemplate(name: "Workshop", from: b, people: true) }
                show(TemplatesSheet(close: {}), NSSize(width: 560, height: 480)) }),
            ("n-template2", { shootExtra("templates"); extra?.close()
                if let t = store.data.templates.first {
                    let n = store.data.tasks.count, id = store.addProject(from: t, name: "Workshop im Mai", start: Cal.add(days: 30, to: Cal.day(Date())))
                    print("CHECK template", store.data.tasks.count - n, "tasks, first", store.data.tasks.filter { $0.projectID == id }.compactMap(\.start).min() as Any)
                    store.currentProjectID = id; store.taskView = .board; store.section = .projects
                } }),
            ("n-pantry", {
                let names = store.data.recipes.prefix(2).flatMap(\.ingredients).map(\.name)
                store.mutate { d in d.pantry = names.enumerated().filter { $0.offset % 5 != 4 }.map { i, n in PantryItem(name: n, emoji: "🥕", expires: i < 3 ? Cal.add(days: i, to: Cal.day(Date())) : nil) }
                    + [PantryItem(name: "Joghurt", emoji: "🥛", expires: Cal.add(days: -2, to: Cal.day(Date())))] }
                store.openRecipeID = nil; store.recipeFilter = .pantry; store.section = .recipes
            }),
            ("n-pantry-empty", { store.mutate { $0.pantry = [] } }),
            ("n-photo", { store.recipeFilter = .all
                let page = URL(fileURLWithPath: dir).appendingPathComponent("seite.png"); FeatureSelfTest.samplePage(to: page)
                show(PhotoHarness(start: []).padding(24), NSSize(width: 540, height: 420)) }),
            ("n-photo-read", { shootExtra("photo-empty"); importing = true
                show(PhotoHarness(start: [URL(fileURLWithPath: dir).appendingPathComponent("seite.png")]) { importing = false }.padding(24), NSSize(width: 540, height: 420)) }),
            ("n-photo-done", { shootExtra("photo") }),
            ("n-lock-note", { shootExtra("photo2"); extra?.close()
                AppLock.shared.authenticate = { _ in .yes }; AppLock.shared.isPossible = { true }
                let id = store.newNote(body: "# Tagebuch\nGeheim"); store.setNoteLocked(id, true); store.openNoteID = id; store.section = .notes }),
            ("n-unlocked", { Task { _ = await AppLock.shared.unlock("x") } }),
            ("n-lock-receipts", { AppLock.shared.lock(); store.setReceiptsLocked(true); store.section = .receipts }),
            ("n-settings", { store.settingsTab = .general; store.section = .settings
                show(VStack(spacing: 20) { BackupCard(); LockCard() }.padding(24), NSSize(width: 820, height: 900)) }),
            ("n-settings2", { shootExtra("backup"); show(NewPasswordSheet(title: "Passwort für Backups", done: { _ in }, close: {}), NSSize(width: 440, height: 330)) }),
            ("n-event", { shootExtra("password"); extra?.close()
                store.updateIsland { $0 = IslandSettings() }
                let now = Date()
                var e = CalendarEvent(id: "t", calendarID: "c", title: "Jour fixe Gestaltung", start: now.addingTimeInterval(725), end: now.addingTimeInterval(2525), isAllDay: false, colorHex: "#E0A030", isFromOrgize: false)
                e.link = "https://meet.google.com/abc-defg-hij"
                store.mutate { $0.events = [e] }
                store.setIslandEnabled(true); IslandController.shared.start(store: store) }),
            ("n-event-closed", { shootIsland("event-closed"); IslandController.shared.peek() }),
            ("n-event-open", { shootIsland("event-open"); store.updateIsland { $0.wingWidth = 0 } }),
            ("n-event-wait", {}), ("n-event-wait2", {}),
            ("n-event-nowings", { shootIsland("event-nowings"); store.settingsTab = .everywhere }),
            ("n-end", {}),
        ]
        // Overview at several sizes: panels open, a tall timeline without the cluster, wide, smallest window, many projects.
        func overview(_ w: CGFloat, _ h: CGFloat, cluster: Bool, dock: Double?) {
            let u = UserDefaults.standard
            u.set(cluster, forKey: "cluster.sidebar"); u.set(dock != nil, forKey: "dock.visible"); if let dock { u.set(dock, forKey: "dock.height") }
            NSApp.windows.first { $0.isVisible && $0.frame.width > 600 }?.setContentSize(NSSize(width: w, height: h))
        }
        let overviewSteps: [(String, () -> Void)] = [
            ("ov-default", { store.currentProjectID = nil; store.taskView = .board; store.section = .projects; overview(1320, 840, cluster: true, dock: 300) }),
            ("ov-tall-dock", { overview(1320, 820, cluster: false, dock: 477) }), ("ov-tall-dock2", {}),
            ("ov-wide", { overview(1760, 1040, cluster: true, dock: nil) }),
            ("ov-min", { overview(980, 620, cluster: true, dock: 300) }),
            ("ov-many", { overview(1320, 840, cluster: true, dock: nil)
                for n in ["Umzug in die neue Wohnung organisieren", "Steuer", "Garten", "Portfolio", "Reise"] { _ = store.addProject(name: n) }; store.currentProjectID = nil }),
            ("ov-end", { for k in ["cluster.sidebar", "dock.visible", "dock.height"] { UserDefaults.standard.removeObject(forKey: k) } }),
        ]
        // Glücksrad: the hub is clicked like a user would; `hub` finds it from the window size.
        func hub() {
            guard let v = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 })?.contentView else { return }
            let left: CGFloat = 64 + 232, w = v.bounds.width - left, side: CGFloat = w < 860 ? 264 : 340, h = v.bounds.height - 76
            let size = max(240, min(w - side - 72, h - 170, 600))
            click(x: left + 24 + (w - 48 - side - 24) / 2, yFromTop: 76 + 24 + 34 + 16 + (h - 98) / 2 - (16 + 34 + 8 + 16) / 2)
            print("CHECK hub", size)
        }
        let date = store.data.wheel.lists.first?.id ?? UUID()
        func result() { print("CHECK drawn", store.data.wheel.recent.mapValues(\.count), store.data.wheel.recent[date.uuidString]?.last.map { id in store.wheelList(date)?.items.first { $0.id == id }?.title ?? "?" } ?? "-") }
        let wheelSteps: [(String, () -> Void)] = [
            ("w-all", { NSApp.windows.first { $0.isVisible && $0.frame.width > 600 }?.setContentSize(NSSize(width: 1320, height: 840)); store.section = .wheel }),
            ("w-date", { store.wheelRoute = .wheel(.list(date)) }),
            ("w-spin1", { hub() }), ("w-spin2", {}), ("w-spin3", {}), ("w-landed", { result() }), ("w-result", { result() }), ("w-calm", {}),
            ("w-again", { hub() }), ("w-again2", {}), ("w-again3", {}), ("w-again4", {}), ("w-again5", { result() }),
            ("w-leave", { store.wheelRoute = .all }),
            ("w-ask", { store.wheelRoute = .wheel(.list(date)) }),
            ("w-edit", { if let i = store.wheelList(date)?.items.first?.id { store.setWheelItemsDone([i], in: date, true) }; store.wheelRoute = .edit(date) }),
            ("w-recipes", { store.wheelRoute = .wheel(.recipes) }),
            ("w-tasks", { store.wheelRoute = .wheel(.tasks) }),
            ("w-free", { store.wheelRoute = .wheel(.free) }),
            ("w-free2", { store.addFreeWheelItems("Kino\nSofa\nBar\nSpazieren\nFreunde anrufen") }),
            ("w-small", { store.wheelRoute = .wheel(.recipes)
                NSApp.windows.first { $0.isVisible && $0.frame.width > 600 }?.setContentSize(NSSize(width: 980, height: 620)) }),
            ("w-small2", { store.wheelRoute = .wheel(.list(date)) }),
            ("w-small-spin", { hub() }), ("w-s2", {}), ("w-s3", {}), ("w-s4", {}), ("w-small-result", { result() }),
        ]
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "wheel" { run(wheelSteps); return }
        // The icon rail by mouse: names while hovering, dragging an icon, clicking it afterwards.
        func railState(_ s: String) {
            func items() -> [NSMenuItem] { NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items) ?? [] }
            let names = Set(AppSection.standardRail.map(\.label))
            func line() -> String { items().filter { names.contains($0.title) && !$0.keyEquivalent.isEmpty }.map { "\($0.keyEquivalent)=\($0.title)" }.joined(separator: " ") }
            print("CHECK menu", line())
            // What AppKit does before it opens a menu.
            NSApp.mainMenu?.items.compactMap(\.submenu).forEach { $0.delegate?.menuNeedsUpdate?($0) }
            print("CHECK menu opened", line())
            print("CHECK rail", s, store.section, store.rail.map(\.rawValue).joined(separator: " "), "| saved:", AppStore.loadRail() == store.rail) }
        let railSteps: [(String, () -> Void)] = [
            ("r-start", { UserDefaults.standard.removeObject(forKey: "rail.order"); store.rail = AppStore.loadRail(); UserDefaults.standard.set(true, forKey: "shell.panel")
                NSApp.windows.first { $0.isVisible && $0.frame.width > 600 }?.setContentSize(NSSize(width: 1320, height: 840)); store.section = .wheel }),
            ("r-hover", { mouse(.mouseMoved, x: 32, yFromTop: 478) }), ("r-hover-badge", { mouse(.mouseMoved, x: 32, yFromTop: 190) }),
            ("r-hover-add", { mouse(.mouseMoved, x: 32, yFromTop: 722) }), ("r-leave", { mouse(.mouseMoved, x: 700, yFromTop: 400) }),
            ("r-drag", { railState("before"); mouse(.leftMouseDown, x: 32, yFromTop: 478) }),
            ("fast-d1", { mouse(.leftMouseDragged, x: 32, yFromTop: 460) }), ("fast-d2", { mouse(.leftMouseDragged, x: 33, yFromTop: 380) }),
            ("fast-d3", { mouse(.leftMouseDragged, x: 34, yFromTop: 250) }), ("r-held", { mouse(.leftMouseDragged, x: 34, yFromTop: 200) }),
            ("fast-drop", { mouse(.leftMouseUp, x: 34, yFromTop: 200) }), ("r-dropped", { railState("dropped") }),
            ("r-click", { click(x: 32, yFromTop: 142) }), ("r-clicked", { railState("clicked first") }),
            ("r-key", { key("2", code: 19, flags: .command) }), ("r-key2", { railState("⌘2") }),
            ("r-small", { NSApp.windows.first { $0.isVisible && $0.frame.width > 600 }?.setContentSize(NSSize(width: 980, height: 620)) }), ("r-small-hover", { mouse(.mouseMoved, x: 32, yFromTop: 300) }),
            ("r-reset", { store.rail = AppSection.standardRail }), ("r-end", { railState("reset") }),
        ]
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "rail" { run(railSteps); return }
        // The whole way by mouse in a 1320 × 840 window: list, choice, questions, spin, tick off, undo.
        func size(_ w: CGFloat, _ h: CGFloat) { NSApp.windows.first { $0.isVisible && $0.frame.width > 600 }?.setContentSize(NSSize(width: w, height: h)) }
        /// The two floating buttons below the list: 0 = help, 1 = spin.
        func bottom(_ i: Int) {
            guard let b = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 })?.contentView?.bounds else { return }
            let left = 64 + CGFloat(UserDefaults.standard.bool(forKey: "shell.panel") ? 232 : 0), mid = left + (b.width - left) / 2
            click(x: mid + (i == 0 ? -150 : 150), yFromTop: b.height - 50)
        }
        func state(_ s: WheelSource) { print("CHECK picks", store.wheelPicks[s.key]?.count ?? 0, "sounds", WheelAudio.shared.played.map { "\($0.key) \($0.value)" }.sorted()); result() }
        let flowSteps: [(String, () -> Void)] = [
            ("f-start", { UserDefaults.standard.set(true, forKey: "shell.panel"); size(1320, 840); store.section = .wheel }),
            ("f-list", { store.wheelRoute = .wheel(.list(date)) }),
            ("f-pick1", { click(x: 700, yFromTop: 310) }), ("f-pick2", { click(x: 700, yFromTop: 392); click(x: 700, yFromTop: 465); state(.list(date)) }),
            ("f-spin", { bottom(1) }), ("f-spin1", {}), ("f-spin2", {}), ("f-spin3", {}), ("f-spin4", {}), ("f-few", { state(.list(date)) }),
            ("f-back", { click(x: 337, yFromTop: 148) }), ("f-back2", { state(.list(date)); store.wheelPicks = [:] }),
            ("f-ask1", { bottom(0) }), ("f-ask2", { click(x: 800, yFromTop: 470) }), ("f-ask3", { click(x: 800, yFromTop: 470) }), ("f-helped", { click(x: 650, yFromTop: 470) }),
            ("f-helped2", { state(.list(date)); store.wheelPicks = [:] }),
            ("f-all", { bottom(1) }), ("f-all1", {}), ("f-all2", {}), ("f-all3", {}), ("f-all4", {}), ("f-all5", { state(.list(date)) }),
            ("f-done", { if let id = store.data.wheel.recent[date.uuidString]?.last { store.finishWheelResult(id, from: .list(date)) } }),
            ("f-undo", { print("CHECK done", store.wheelList(date)?.items.filter { $0.doneAt != nil }.count ?? -1); store.undo(); print("CHECK undone", store.wheelList(date)?.items.filter { $0.doneAt != nil }.count ?? -1) }),
        ]
        let smallSteps: [(String, () -> Void)] = [
            ("f-free0", { UserDefaults.standard.set(true, forKey: "shell.panel"); size(1320, 840); store.section = .wheel }),
            ("f-free", { store.wheelRoute = .wheel(.free) }), ("f-free2", { store.addFreeWheelItems("Kino\nSofa\nBar\nSpazieren") }),
            ("f-small", { size(980, 620); store.wheelRoute = .wheel(.list(date)) }), ("f-small-spin", { bottom(1) }), ("f-small1", {}), ("f-small2", {}), ("f-small3", {}), ("f-small4", {}), ("f-small5", {}),
        ]
        func shootSheet(_ name: String) {
            guard let v = NSApp.windows.compactMap(\.attachedSheet).first?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { print("CHECK no sheet", name); return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
        // Films with real covers from the catalogue (needs the internet).
        let filmSteps: [(String, () -> Void)] = [
            ("m-empty", { UserDefaults.standard.set(true, forKey: "shell.panel"); size(1320, 840); store.section = .movies }),
            ("m-permission", { store.sheet = .addMovie }), ("m-off", { shootSheet("m-sheet-permission"); store.sheet = nil; store.setNetwork(.movies, true)
                Task {
                    let ids = ["tt0795421", "tt15445056", "tt6902676", "tt0111161", "tt0405094", "tt1675434", "tt0133093", "tt0245429", "tt1375666", "tt0110912", "tt0816692", "tt0211915",
                               "tt2582802", "tt0088763", "tt0109830", "tt5311514", "tt1160419", "tt3783958", "tt0118799", "tt6751668"]
                    await withTaskGroup(of: Void.self) { g in
                        for id in ids { g.addTask { if let m = try? await MovieService.details(id) { let p = await MovieService.poster(id); _ = await store.addMovie(m, poster: p) } } }
                    }
                    print("CHECK films", store.data.movies.count, "covers", store.data.movies.filter { $0.posterFile != nil }.count)
                } }), ("m-load", {}), ("m-load2", {}), ("m-load3", {}), ("m-load4", {}),
            ("m-start", { print("CHECK wide", store.data.movies.filter { $0.backdropFile != nil }.count) }),
            ("m-genre", { store.movieRoute = .genre("Drama") }), ("m-all", { store.movieRoute = .all }),
            ("m-seen", { if let m = store.data.movies.first { store.setMovieSeen(m.id, true) }; store.movieRoute = .start }),
            ("m-detail", { store.sheet = store.data.movies.last.map { .movie($0.id) } }), ("m-detail2", { shootSheet("m-sheet-detail"); store.sheet = nil }),
            ("m-list", { store.openWheel(.movies) }), ("m-run", { bottom(1) }),
        ] + (0..<14).map { ("fast-\($0)", {}) } + [("m-landed", { state(.movies) }), ("m-landed2", {}),
            ("m-small", { size(980, 620) }), ("m-small-start", { store.section = .movies }),
            ("m-delete", { let n = store.data.movies.count; store.deleteMovie(store.data.movies[0].id); let k = store.data.movies.count; store.undo(); print("CHECK delete", n, k, store.data.movies.count) }),
        ]
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "films" { run(filmSteps); return }
        // Tags; starts with films that are already in the data folder.
        func tags() { print("CHECK tags", store.data.movies.map { "\($0.title): \($0.tags)" }) }
        let tagSteps: [(String, () -> Void)] = [
            ("t-start", { UserDefaults.standard.set(true, forKey: "shell.panel"); size(1320, 840); tags(); store.section = .movies }),
            ("t-tag", { store.movieRoute = .tag("Zu zweit") }),
            ("t-sheet", { store.sheet = store.data.movies.first.map { .movie($0.id) } }),
            ("t-add", { shootSheet("t-sheet-open"); if let m = store.data.movies.first { store.addMovieTag(m.id, "Winterabend"); store.addMovieTag(m.id, "zu ZWEIT") } }),
            ("t-remove", { shootSheet("t-sheet-two"); tags(); if let m = store.data.movies.first { store.removeMovieTag(m.id, "Zu zweit") } }),
            ("t-undo", { shootSheet("t-sheet-removed"); tags(); store.undo(); store.undo() }),
            ("t-close", { tags(); store.sheet = nil; store.movieRoute = .start }), ("t-wheel", { store.openWheel(.movies) }), ("t-small", { size(980, 620); store.section = .movies }),
        ]
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "tags" { run(tagSteps); return }
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "wheelflow" { run(flowSteps); return }
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "wheelsmall" { run(smallSteps); return }
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "overview" { run(overviewSteps); return }
        // Home at several sizes, also scrolled down.
        func homeSize(_ w: CGFloat, _ h: CGFloat) { NSApp.windows.first { $0.isVisible && $0.frame.width > 600 }?.setContentSize(NSSize(width: w, height: h)) }
        func homeScroll(_ y: CGFloat) {
            func f(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? v.subviews.flatMap(f) }
            for sv in NSApp.windows.compactMap({ $0.contentView }).flatMap(f) { sv.contentView.scroll(to: NSPoint(x: 0, y: y)); sv.reflectScrolledClipView(sv.contentView) }
        }
        let homeSteps: [(String, () -> Void)] = [
            ("h-default", { store.section = .home; homeSize(1320, 820) }), ("h-scrolled", { homeScroll(620) }),
            ("h-tall", { homeScroll(0); homeSize(1320, 1700) }), ("h-wide", { homeSize(1760, 1040) }), ("h-min", { homeSize(980, 620) }), ("h-end", {}),
        ]
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "home" { run(homeSteps); return }
        // Several timers at once and a recipe with parts; ORGIZE_SNAPSHOT_SERVINGS sets the servings.
        let cook = store.data.recipes.first { !RecipeStructure.sections($0).isEmpty }
        let timerSteps: [(String, () -> Void)] = [
            ("c-recipe", { homeSize(1320, 1000); store.openRecipeID = cook?.id; store.section = .recipes }),
            ("c-timers", {
                if let t = store.data.tasks.first { FocusTimer.shared.start(t.id, store: store) }
                CookTimers.shared.start("Nudeln", minutes: 9); CookTimers.shared.start("Reis", minutes: 12)
                if let r = cook { CookTimers.shared.start(step: 1, of: r, minutes: 4) }
            }),
            ("c-narrow", { homeSize(980, 1500) }), ("c-form", { show(NewTimerForm(recipeID: cook?.id ?? UUID(), close: {}), NSSize(width: 300, height: 260)) }), ("c-list", { shootExtra("timer-form"); show(TimerList(), NSSize(width: 340, height: 300)) }),
            ("c-end", { shootExtra("timer-list"); for i in CookTimers.shared.items { CookTimers.shared.remove(i.id) }; FocusTimer.shared.stopAll() }),
        ]
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "timers" { run(timerSteps); return }
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "new" { run(newSteps); return }
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "extras" { run(extraSteps); return }
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "island" { run(islandSteps); return }
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "share" { run(shareSteps); return }
        let diy = store.data.projects.first { SlotSuggester.isHobbyProject($0) }?.id
        let taskSteps: [(String, () -> Void)] = [
            ("t-list", { store.taskFilter = TaskFilter(); store.taskViewIsList = true; store.currentProjectID = diy; store.section = .projects
                for s in store.slotSuggestions() { print("CHECK slot", s.task.title, s.slot.label) } }),
            ("t-list-all", { store.currentProjectID = nil }),
            ("t-filter", { store.currentProjectID = store.data.projects.first { !SlotSuggester.isHobbyProject($0) }?.id
                store.taskFilter.statuses = [.todo, .doing]; store.taskFilter.due = .next14 }),
            ("t-board-filtered", { store.taskViewIsList = false }),
            ("t-accept", { store.taskFilter = TaskFilter(); store.currentProjectID = diy
                if let s = store.slotSuggestions().first { store.setSlot(s.slot, for: s.task.id); print("CHECK accepted", s.task.title, store.task(s.task.id)?.slot?.label ?? "-") } }),
            ("t-multi", { store.taskFilter = TaskFilter(); store.taskViewIsList = false; store.currentProjectID = diy; store.section = .projects
                let ids = store.data.tasks.filter { $0.projectID == diy && $0.parentID != nil && !$0.isDone }.prefix(3).map(\.id)
                store.selectedIDs = Set(ids); store.selection = ids.first
                let d = Cal.add(days: 3, to: Cal.day(Date()))
                store.editMany(Set(ids), .dates(start: d, end: d))
                print("CHECK multi dates", ids.compactMap { store.task($0)?.end == d ? "ok" : "falsch" }) }),
            ("t-people", { let names = store.data.people.map(\.name)
                if names.count > 1 { print("CHECK rename to duplicate refused:", !store.renamePerson(store.data.people[1].id, to: names[0].uppercased()), store.data.people.map(\.name) == names) }
                store.person(named: names.first ?? "X"); print("CHECK still", store.data.people.count, "people")
                store.section = .settings }),
        ]
        if ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_STEPS"] == "tasks" { run(taskSteps); return }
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
            if importing, i < steps.count, steps[i].0.hasSuffix("-done") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { next() }; return
            }
            guard i < steps.count else { NSApp.terminate(nil); return }
            let (name, action) = steps[i]; i += 1
            action()
            print("clipboard count", name, NSPasteboard.general.changeCount, NSPasteboard.general.types?.prefix(3).map(\.rawValue) ?? [])
            DispatchQueue.main.asyncAfter(deadline: .now() + (name.hasPrefix("fast") ? 0.3 : 1.5)) {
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

private struct PhotoHarness: View {
    let start: [URL]
    var done: () -> Void = {}
    @ViewState private var text = ""
    @ViewState private var error: String?
    @ViewState private var reading = false
    var body: some View {
        RecipePhotoField(text: $text, error: $error, reading: $reading, start: start).onChange(of: reading) { _, r in if !r { done() } }
    }
}

private extension NSScreen {
    var notchWidth: CGFloat? {
        guard let l = auxiliaryTopLeftArea, let r = auxiliaryTopRightArea, safeAreaInsets.top > 0 else { return nil }
        return frame.width - l.width - r.width
    }
}
