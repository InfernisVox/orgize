import AppKit
import OrguysCore

/// `orguys --feature-test <folder>` (only with ORGIZE_DATA_DIR): reads a drawn cookbook page, writes and opens encrypted
/// files, and tries the lock and the island's countdown. Prints the results and exits.
@MainActor
enum FeatureSelfTest {
    private static var failed = 0
    static func check(_ what: String, _ ok: Bool, _ more: String = "") {
        if !ok { failed += 1 }
        print("CHECK \(ok ? "ok" : "FEHLER") \(what)\(more.isEmpty ? "" : ": \(more)")"); fflush(stdout)
    }

    /// A cookbook page: heading, ingredients in a narrow column, steps beside them.
    static func samplePage(to url: URL) {
        let size = NSSize(width: 1500, height: 1050)
        let img = NSImage(size: size, flipped: true) { r in
            NSColor(white: 0.97, alpha: 1).setFill(); r.fill()
            func put(_ s: String, _ rect: NSRect, _ size: CGFloat, bold: Bool = false) {
                let p = NSMutableParagraphStyle(); p.lineSpacing = 8
                (s as NSString).draw(in: rect, withAttributes: [.font: bold ? NSFont.boldSystemFont(ofSize: size) : NSFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size),
                                                               .foregroundColor: NSColor.black, .paragraphStyle: p])
            }
            put("Linsensuppe mit Speck", NSRect(x: 90, y: 70, width: 1200, height: 80), 54, bold: true)
            put("Für 4 Portionen · Zubereitungszeit 45 Minuten", NSRect(x: 90, y: 160, width: 1200, height: 50), 26)
            put("Zutaten", NSRect(x: 90, y: 260, width: 400, height: 50), 32, bold: true)
            put("250 g Tellerlinsen\n150 g Speck\n2 Möhren\n1 Zwiebel\n1 l Gemüsebrühe\n2 EL Essig\nSalz und Pfeffer", NSRect(x: 90, y: 320, width: 420, height: 600), 26)
            put("Zubereitung", NSRect(x: 620, y: 260, width: 700, height: 50), 32, bold: true)
            put("1. Zwiebel und Möhren schälen und in kleine Würfel schneiden.\n2. Speck in einem großen Topf knusprig braten, dann das Gemüse zugeben und fünf Minuten andünsten.\n3. Linsen und Brühe zugeben und 30 Minuten köcheln lassen. Mit Essig, Salz und Pfeffer abschmecken.",
                NSRect(x: 620, y: 320, width: 780, height: 600), 26)
            return true
        }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 2100, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    static func runIfRequested(store: AppStore) -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--feature-test"), args.count > i + 1, ProcessInfo.processInfo.environment["ORGIZE_DATA_DIR"] != nil else { return false }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        Task {
            await vault(store, dir)
            await lock(store)
            await clock(store)
            await photo(dir)
            print(failed == 0 ? "CHECK alles ok" : "CHECK \(failed) Fehler"); fflush(stdout)
            exit(failed == 0 ? 0 : 1)
        }
        return true
    }

    private static func photo(_ dir: URL) async {
        let page = dir.appendingPathComponent("seite.png"), start = Date()
        samplePage(to: page)
        let r = await RecipePhoto.read([page])
        print("---\n\(r.text)\n---")
        let recipe = RecipeParser.parse(text: r.text)
        check("Foto gelesen", !r.text.isEmpty, String(format: "%.1f s", Date().timeIntervalSince(start)))
        check("Titel", recipe.title == "Linsensuppe mit Speck", recipe.title)
        check("Portionen und Zeit", recipe.servings == 4 && recipe.minutes == 45, "\(recipe.servings), \(recipe.minutes ?? -1)")
        check("Zutaten", (7...8).contains(recipe.ingredients.count) && recipe.ingredients.contains { $0.unit == "l" }, recipe.ingredients.map { "\($0.amount.map { "\($0)" } ?? "-") \($0.unit) \($0.name)" }.joined(separator: " | "))
        check("Schritte", (3...4).contains(recipe.steps.count), recipe.steps.map(\.text).joined(separator: " | "))
        check("Kleines Bild zum Vergleichen", r.thumbs.count == 1)
    }

    private static func vault(_ store: AppStore, _ dir: URL) async {
        do {
            store.mutate { $0.backup.encrypted = true }
            let before = Backups.list().count
            do { try await BackupService.shared.make(store, keep: 0); check("Ohne Schlüssel kein Backup", false) }
            catch { check("Ohne Schlüssel kein Backup, auch kein offenes", Backups.list().count == before, error.localizedDescription) }
            let key = try BackupKey(password: "Kürbissuppe 42")
            try BackupVault.save(key)
            try await BackupService.shared.make(store, keep: 0)
            guard let e = Backups.list().first else { check("Backup angelegt", false); return }
            let raw = try Data(contentsOf: e.url)
            check("Backup ist verschlüsselt", e.isEncrypted && raw.range(of: Data("\"tasks\"".utf8)) == nil)
            check("Meldung ist wieder weg", BackupService.shared.problem == nil)
            if case .data(let d) = try await BackupVault.open(e.url) { check("Öffnet sich mit dem Schlüssel des Macs", d.tasks == store.data.tasks && d.notes == store.data.notes) } else { check("Öffnet sich", false) }
            let file = dir.appendingPathComponent("export.\(BackupFile.fileExtension)")
            try await BackupVault.export(store.data, to: file, key: key)
            try BackupVault.save(try BackupKey(password: "ein ganz anderes"))
            if case .needsPassword = try await BackupVault.open(file) { check("Anderer Mac: fragt nach dem Passwort", true) } else { check("Anderer Mac: fragt nach dem Passwort", false) }
            do { _ = try await BackupVault.open(file, password: "falsch falsch"); check("Falsches Passwort", false) } catch { check("Falsches Passwort abgelehnt", true, error.localizedDescription) }
            if case .data(let d) = try await BackupVault.open(file, password: "Kürbissuppe 42") { check("Export mit Passwort geöffnet", d.recipes == store.data.recipes) } else { check("Export mit Passwort geöffnet", false) }
            var old = store.data; old.backup.encrypted = false
            store.replaceAll(with: old)
            check("Älterer Stand schaltet die Verschlüsselung nicht aus", store.data.backup.encrypted)
            func decrypted(_ n: String) -> Bool { n.hasPrefix("orguys-") && UUID(uuidString: String(n.dropFirst(7))) != nil }
            let left = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []
            check("Keine entschlüsselten Reste", !left.contains(where: decrypted), left.filter(decrypted).joined(separator: ", "))
        } catch { check("Backups", false, error.localizedDescription) }
    }

    private static func lock(_ store: AppStore) async {
        let l = AppLock.shared
        var answer = AppLock.Answer.cancelled, asked = 0
        l.authenticate = { _ in asked += 1; return answer }
        l.isPossible = { false }
        let id = store.newNote(body: "# Tagebuch\nZebrastreifen"); let n = { store.note(id) ?? Note() }
        store.setNoteLocked(id, true)
        check("Ohne Mac-Passwort keine Sperre", n().isLocked != true)
        l.isPossible = { true }
        store.setNoteLocked(id, true); try? await Task.sleep(for: .milliseconds(100))
        check("Notiz gesperrt", l.hides(n()) && asked == 0)
        store.notesSearch = "zebra"; check("Suche findet den Inhalt nicht", store.sortedNotes.isEmpty)
        store.notesSearch = "tageb"; check("Suche findet den Titel", store.sortedNotes.count == 1); store.notesSearch = ""
        check("⌘K verrät nichts", GlobalSearch.run("zebrastreifen", in: store.data, hideLocked: true).isEmpty)
        store.setNoteLocked(id, false); try? await Task.sleep(for: .milliseconds(100))
        check("Abgebrochen: Sperre bleibt", n().isLocked == true && l.hides(n()) && asked == 1)
        answer = .yes
        check("Entsperrt", await l.unlock("x") && !l.hides(n()))
        l.left(Date().addingTimeInterval(-60)); l.cameBack(); check("Nach einer Minute noch offen", l.isOpen)
        l.left(Date().addingTimeInterval(-301)); l.cameBack(); check("Nach fünf Minuten zu", !l.isOpen && l.hides(n()))
        _ = await l.unlock("x"); NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        check("Bildschirm aus: zu", !l.isOpen)
        store.setReceiptsLocked(true); try? await Task.sleep(for: .milliseconds(100)); check("Belege gesperrt", l.hidesReceipts(store.data))
        store.deleteNote(id)
    }

    private static func clock(_ store: AppStore) async {
        let now = Date(), c = EventClock.shared
        store.updateIsland { $0.showEvent = true; $0.eventLead = 15 }
        func event(_ start: Double) -> CalendarEvent {
            CalendarEvent(id: "t", calendarID: "c", title: "Jour fixe", start: now.addingTimeInterval(start), end: now.addingTimeInterval(start + 1800), isAllDay: false, colorHex: nil, isFromOrgize: false)
        }
        store.mutate { $0.events = [] }
        c.start(store: store); check("Ohne Termin läuft kein Zeitgeber", c.event == nil && c.nextLook == nil)
        store.mutate { $0.events = [event(7200)] }
        c.refresh(); check("Termin in zwei Stunden: ein Blick, 15 Minuten vorher", c.event == nil && abs((c.nextLook?.timeIntervalSince(now) ?? 0) - 6300) < 65, "\(Int(c.nextLook?.timeIntervalSince(now) ?? -1)) s")
        store.mutate { $0.events = [event(62)] }
        c.refresh(); let first = c.text
        try? await Task.sleep(for: .seconds(4))
        check("Zählt von selbst herunter", first == "2 Min." && c.text == "1 Min.", "\(first) → \(c.text)")
        c.stop(); check("Ausgeschaltet", c.event == nil && c.nextLook == nil)
    }
}
