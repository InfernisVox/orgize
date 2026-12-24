import Foundation
import Testing
@testable import OrguysCore

private func day(_ n: Int, from d: Date = Cal.day(Date())) -> Date { Cal.add(days: n, to: d) }

@Suite struct TaskLinkTests {
    @Test func completesAddresses() {
        #expect(TaskLink.make("figma.com/file/1")?.url == "https://figma.com/file/1")
        #expect(TaskLink.make(" https://example.org/a?b=c ")?.url == "https://example.org/a?b=c")
        #expect(TaskLink.make("anna@uni-ulm.de")?.url == "mailto:anna@uni-ulm.de")
        #expect(TaskLink.make("firma.de:8080/x")?.url == "https://firma.de:8080/x")
        #expect(TaskLink.make("localhost:3000")?.url == "https://localhost:3000")
        #expect(TaskLink.make("http://www.uni-ulm.de/x")?.label == "uni-ulm.de")
        #expect(TaskLink.make("https://a.de", title: "Ticket")?.label == "Ticket")
        #expect(TaskLink.make("mailto:a@b.de?subject=x")?.label == "a@b.de")
    }
    @Test func refusesEverythingElse() {
        for s in ["", "nur Text", "Wort", "file:///etc/passwd", "javascript:alert(1)", "shortcuts://run", "x-apple.systempreferences:x", "https://", "smb://nas/x", "z.B."] {
            #expect(TaskLink.make(s) == nil, "\(s)")
        }
        #expect(TaskLink(url: "file:///Applications/Mail.app").target == nil)
    }
    @Test func oldTasksKeepTheirFingerprintAndLoad() throws {
        var t = TaskItem(title: "A", notes: "Notiz")
        let old = t.exportFingerprint
        #expect(old.hasPrefix("A|Notiz|"))
        t.summary = "Kurz"; t.links = [TaskLink.make("a.de")!]
        #expect(t.exportFingerprint != old && t.exportText == "Kurz\n\nNotiz\n\nhttps://a.de")
        let json = Data(#"{"id":"6F1B0E64-0000-4000-8000-000000000001","title":"x","notes":"","kind":"task","status":"todo","priority":1,"position":{"x":0,"y":0},"people":[],"isFocus":false,"exportToCalendar":false,"createdAt":0,"sortIndex":0}"#.utf8)
        #expect(try JSONDecoder().decode(TaskItem.self, from: json).links == nil)
        #expect(try JSONDecoder().decode(TaskItem.self, from: JSONEncoder().encode(t)) == t)
    }
    @Test func searchFindsSummaryAndLinks() {
        var d = AppData(); var t = TaskItem(title: "Logo"); t.summary = "Entwurf fürs Plakat"; t.links = [TaskLink.make("figma.com/abc")!]; d.tasks = [t]
        #expect(GlobalSearch.run("plakat", in: d).count == 1 && GlobalSearch.run("figma", in: d).count == 1)
    }
}

@Suite struct LockSearchTests {
    @Test func lockedContentStaysHidden() {
        var d = AppData(); var n = Note(body: "Tagebuch\nGeheimnis"); n.isLocked = true; d.notes = [n]
        d.receipts = [Receipt(id: UUID(), file: "a.pdf", merchant: "Apotheke")]; d.receiptsLocked = true
        #expect(GlobalSearch.run("geheimnis", in: d, hideLocked: true).isEmpty)
        #expect(GlobalSearch.run("tagebuch", in: d, hideLocked: true).first?.detail == "Gesperrte Notiz")
        #expect(GlobalSearch.run("apotheke", in: d, hideLocked: true).isEmpty)
        #expect(GlobalSearch.run("geheimnis", in: d).count == 1 && GlobalSearch.run("apotheke", in: d).count == 1)
    }
}

@Suite struct ProjectReviewTests {
    @Test func dueAfterTheInterval() {
        var p = Project(name: "A", colorIndex: 0, createdAt: day(-20)), d = AppData()
        var t = TaskItem(title: "x"); t.projectID = p.id
        d.projects = [p]
        #expect(ProjectReview.due(in: d).isEmpty, "empty projects are never due")
        d.tasks = [t]
        #expect(ProjectReview.due(in: d).count == 1)
        p.reviewedAt = day(-6); d.projects = [p]; #expect(ProjectReview.due(in: d).isEmpty)
        p.reviewedAt = day(-7); d.projects = [p]; #expect(ProjectReview.due(in: d).count == 1)
        p.reviewDays = 14; d.projects = [p]; #expect(ProjectReview.due(in: d).isEmpty)
        p.reviewDays = 0; p.reviewedAt = nil; d.projects = [p]; #expect(ProjectReview.due(in: d).isEmpty)
    }
    @Test func sortsTasksIntoGroups() {
        var p = Project(name: "A", colorIndex: 0, createdAt: day(-20)); p.reviewedAt = day(-8)
        func t(_ s: String, _ end: Int? = nil, done: Int? = nil) -> TaskItem {
            var t = TaskItem(title: s, end: end.map { day($0) }); t.projectID = p.id
            if let done { t.status = .done; t.completedAt = day(done) }
            return t
        }
        var d = AppData(); d.projects = [p]
        var some = t("irgendwann"); some.isSomeday = true
        let a = t("ohne"), b = t("wartet")
        d.tasks = [t("alt", -2), t("bald", 3), t("später", 30), a, b, some, t("fertig", done: -1), t("längst fertig", done: -12)]
        d.dependencies = [Dependency(from: a.id, to: b.id)]
        let r = ProjectReview(p, planner: Planner(d))
        #expect(r.overdue.map(\.title) == ["alt"] && r.next.map(\.title) == ["bald"] && r.undated.map(\.title) == ["ohne"])
        #expect(r.waiting.map(\.title) == ["wartet"] && r.someday.count == 1 && r.done.map(\.title) == ["fertig"])
        #expect(r.openCount == 6 && !r.isStalled)
        d.tasks.removeAll { ["bald", "später"].contains($0.title) }
        #expect(ProjectReview(p, planner: Planner(d)).isStalled)
    }
}

@Suite struct ProjectTemplateTests {
    @Test func skipsFinishedRounds() {
        var d = AppData(); let p = Project(name: "Verein", colorIndex: 0); d.projects = [p]
        var t = TaskItem(title: "Bericht", start: day(0), end: day(0)); t.projectID = p.id; t.recurrence = Recurrence(unit: .week)
        var k = TaskItem(title: "Zahlen", parentID: t.id); k.projectID = p.id; d.tasks = [t, k]
        for _ in 0..<3 {
            let i = d.tasks.firstIndex { $0.recurrence != nil }!; d.tasks[i].status = .done
            #expect(d.spawnNextOccurrence(of: d.tasks[i].id) != nil)
        }
        #expect(d.tasks.count == 8 && ProjectTemplate(name: "x", from: p, in: d).items.map(\.task.title).sorted() == ["Bericht", "Zahlen"])
    }
    @Test func roundTrip() throws {
        var d = AppData(); let p = Project(name: "Messe 2026", colorIndex: 2); d.projects = [p]
        let who = UUID(), g = TaskGroup(name: "Stand"); d.groups = [g]
        var a = TaskItem(title: "Planen", start: day(10), end: day(12), people: [who], sortIndex: 1), b = TaskItem(title: "Bauen", start: day(13), end: day(13), sortIndex: 2)
        var c = TaskItem(title: "Teil", parentID: a.id, sortIndex: 3); let other = TaskItem(title: "fremd")
        a.projectID = p.id; b.projectID = p.id; c.projectID = p.id; a.groupID = g.id
        a.status = .done; a.completedAt = Date(); a.googleEventID = "ev"; a.trackedMinutes = 30; a.summary = "kurz"; a.links = [TaskLink.make("a.de")!]
        a.checklist = [ChecklistItem(title: "x", done: true)]; a.attachments = [Attachment(file: "f.pdf", name: "f.pdf")]
        b.slot = TimeSlot(start: Cal.shared.date(bySettingHour: 9, minute: 30, second: 0, of: day(13))!, minutes: 90)
        d.tasks = [a, b, c, other]; d.dependencies = [Dependency(from: a.id, to: b.id), Dependency(from: b.id, to: other.id)]
        let tpl = try JSONDecoder().decode(ProjectTemplate.self, from: JSONEncoder().encode(ProjectTemplate(name: "Messe", from: p, in: d)))
        #expect(tpl.items.count == 3 && tpl.links.count == 1 && tpl.totalDays == 4)

        let new = tpl.make(name: "Messe 2027", start: day(100), sortIndex: 50, people: [])
        let A = new.tasks[0], B = new.tasks[1], C = new.tasks[2]
        #expect(A.start == day(100) && A.end == day(102) && B.start == day(103) && C.start == nil)
        #expect(!A.isDone && A.completedAt == nil && A.googleEventID == nil && A.trackedMinutes == nil && A.attachments == nil && A.people.isEmpty)
        #expect(A.summary == "kurz" && A.links?.count == 1 && A.checklist?.first?.done == false)
        #expect(C.parentID == A.id && new.dependencies.first?.from == A.id && new.dependencies.first?.to == B.id && A.groupID == new.groups[0].id)
        #expect(B.slot.map { Cal.shared.component(.hour, from: $0.start) } == 9 && B.slot.map { Cal.day($0.start) } == day(103))
        #expect(Set(new.tasks.map(\.id)).isDisjoint(with: d.tasks.map(\.id)) && new.tasks.allSatisfy { $0.projectID == new.project.id })
        #expect(tpl.make(name: "x", start: nil).tasks.allSatisfy { $0.start == nil && $0.end == nil && $0.slot == nil })
    }
}

@Suite struct PantryMatchTests {
    func recipe(_ t: String, _ i: [String]) -> Recipe { Recipe(title: t, ingredients: i.map(RecipeParser.parseIngredient)) }
    @Test func ranksByPantryAndExpiry() {
        let r = [recipe("Pfannkuchen", ["250 g Mehl", "500 ml Milch", "3 Eier", "1 Prise Salz"]),
                 recipe("Tomatensuppe", ["1 kg reife Tomaten", "200 ml Sahne", "1 Zwiebel"]),
                 recipe("Steak", ["2 Steaks"])]
        func p(_ n: String, _ days: Int? = nil) -> PantryItem { PantryItem(name: n, emoji: "", expires: days.map { day($0) }) }
        let full = PantryMatch.rank(r, pantry: [p("Mehl"), p("Milch"), p("Eier")])
        #expect(full.map(\.recipe.title) == ["Pfannkuchen"] && full[0].isComplete && full[0].seasoning == ["Salz"])
        let soon = PantryMatch.rank(r, pantry: [p("Mehl"), p("Tomaten", 1), p("Sahne", 2), p("Milch")])
        #expect(soon.first?.recipe.title == "Tomatensuppe" && soon.first?.expiring.map(\.name) == ["Tomaten", "Sahne"] && soon.first?.missing == ["Zwiebel"])
        #expect(PantryMatch.rank(r, pantry: [p("Mehl", -1)]).isEmpty, "expired food does not count")
        #expect(PantryMatch.rank(r, pantry: []).isEmpty)
    }
    @Test func doesNotMixUpProducts() {
        #expect(!PantryMatch.covers(PantryItem(name: "Getrocknete Tomaten", emoji: ""), "Tomaten"))
        #expect(!PantryMatch.covers(PantryItem(name: "Kokosmilch", emoji: ""), "Milch"))
        #expect(PantryMatch.covers(PantryItem(name: "Zwiebeln", emoji: ""), "rote Zwiebel"))
    }
}

@Suite struct UpcomingEventTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func e(_ id: String, _ minutes: Double, length: Double = 30) -> CalendarEvent {
        CalendarEvent(id: id, calendarID: "c", title: id, start: now.addingTimeInterval(minutes * 60), end: now.addingTimeInterval((minutes + length) * 60),
                      isAllDay: false, colorHex: nil, isFromOrgize: false)
    }
    @Test func picksAndSchedules() {
        let list = [e("b", 12.5), e("a", 60)]
        #expect(UpcomingEvent.current(in: list, lead: 15, now: now)?.id == "b")
        #expect(UpcomingEvent.countdown(list[0], now: now) == "13 Min.")
        #expect(UpcomingEvent.nextChange(in: list, lead: 15, now: now) == now.addingTimeInterval(30), "the next full minute")
        #expect(UpcomingEvent.current(in: [e("a", 60)], lead: 15, now: now) == nil)
        #expect(UpcomingEvent.nextChange(in: [e("a", 60)], lead: 15, now: now) == now.addingTimeInterval(45 * 60), "sleeps until then")
        #expect(UpcomingEvent.nextChange(in: [e("a", -60)], lead: 15, now: now) == nil)
    }
    @Test func staysForLateJoiners() {
        #expect(UpcomingEvent.current(in: [e("a", -3)], lead: 15, now: now)?.id == "a")
        #expect(UpcomingEvent.countdown(e("a", -3), now: now) == "jetzt")
        #expect(UpcomingEvent.current(in: [e("a", -6)], lead: 15, now: now) == nil)
        #expect(UpcomingEvent.current(in: [e("a", -3), e("b", 4)], lead: 15, now: now)?.id == "b")
    }
    @Test func neverStandsStill() {
        // Following nextChange always moves forward and ends.
        var t = now, steps = 0
        let list = [e("a", 20), e("b", 20.01), e("c", 47)]
        while let n = UpcomingEvent.nextChange(in: list, lead: 15, now: t) { #expect(n > t); t = n; steps += 1; if steps > 200 { break } }
        #expect(steps < 60)
    }
}

@Suite struct BackupCryptoTests {
    func folder() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("orguys-test-\(UUID())"); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }
    @Test func roundTripAndTampering() throws {
        let dir = try folder(), fm = FileManager.default; defer { try? fm.removeItem(at: dir) }
        let key = try BackupKey(password: "Grüße an Ulm", rounds: 100_000)
        for size in [0, 5, BackupFile.piece, BackupFile.piece + 7] {
            let plain = dir.appendingPathComponent("p"), enc = dir.appendingPathComponent("e"), back = dir.appendingPathComponent("b")
            let d = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31) }); try d.write(to: plain)
            try BackupFile.encrypt(plain, to: enc, kind: .archive, key: key)
            // The password alone is enough on another Mac, also with the umlaut typed as two characters.
            let typed = try BackupFile.key(for: enc, password: "Gru\u{0308}ße an Ulm")
            #expect(try BackupFile.decrypt(enc, to: back, key: typed) == .archive)
            #expect(try Data(contentsOf: back) == d)
            #expect(try fm.attributesOfItem(atPath: enc.path)[.posixPermissions] as? Int == 0o600)
            let wrong = try BackupFile.key(for: enc, password: "falsch")
            #expect(throws: BackupFile.Failure.wrongPassword) { try BackupFile.decrypt(enc, to: back, key: wrong) }
            #expect(!fm.fileExists(atPath: back.path), "nothing half-read stays behind")
            // Shortened and changed files are noticed.
            var bytes = try Data(contentsOf: enc)
            if size > BackupFile.piece {
                try bytes.prefix(BackupFile.headerSize + 4 + BackupFile.piece + 16).write(to: enc)
                #expect(throws: BackupFile.Failure.self) { try BackupFile.decrypt(enc, to: back, key: key) }
            }
            for at in [8, bytes.count - 1] {
                bytes[at] ^= 3; try bytes.write(to: enc); bytes[at] ^= 3
                #expect(throws: BackupFile.Failure.self) { try BackupFile.decrypt(enc, to: back, key: key) }
            }
        }
    }
    @Test func backupsInTheFolder() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        var d = AppData(); d.notes = [Note(body: "Streng geheim")]
        let key = try BackupKey(password: "zwölf Boxen", rounds: 100_000), t = Date(timeIntervalSince1970: 1_800_000_000)
        try Backups.make(d, keep: 0, in: root, now: t)
        let url = try Backups.make(d, keep: 0, key: key, in: root, now: t.addingTimeInterval(60))
        let stored = try Data(contentsOf: url)
        #expect(url.pathExtension == "orguysbackup" && stored.range(of: Data("geheim".utf8)) == nil)
        #expect(Backups.list(in: root).map(\.isEncrypted) == [true, false])
        let converted = try Backups.encrypted(Backups.list(in: root)[1], key: key), back = root.appendingPathComponent("b.json")
        try BackupFile.decrypt(converted, to: back, key: key)
        #expect(DataFile.load(from: back)?.notes.first?.body == "Streng geheim")
        try Backups.make(d, keep: 2, key: key, in: root, now: t.addingTimeInterval(120))
        #expect(Backups.list(in: root).count == 2)
        #expect(DataFile.load(from: url) == nil)
    }
    @Test func keyForTheKeychain() throws {
        let k = try BackupKey(password: "abc", rounds: 100_000)
        #expect(BackupKey(encoded: k.encoded!) == k && BackupKey(encoded: "Unsinn") == nil)
        #expect(Data(base64Encoded: k.encoded!)!.range(of: Data("\"abc\"".utf8)) == nil)
        #expect(throws: (any Error).self) { try BackupKey(password: "x", rounds: 10) }
        #expect(throws: (any Error).self) { try BackupKey(password: "") }
    }
}

@Suite struct RecipeScanTests {
    typealias P = RecipeScan.Piece
    @Test func twoColumnsWithAmountTable() {
        var p = [P("Kartoffelsuppe", x: 0.1, y: 0.05, width: 0.6, height: 0.05), P("mit Speck", x: 0.1, y: 0.105, width: 0.3, height: 0.048),
                 P("Zubereitungszeit: 1 Std. 10 Min.", x: 0.1, y: 0.17, width: 0.4, height: 0.02), P("87", x: 0.9, y: 0.96, width: 0.03, height: 0.02)]
        let left = [("", "Zutaten für 4 Personen"), ("800 g", "Kartoffeln"), ("1", "Zwiebel"), ("100 g", "Speck, in feine"), ("", "Würfel geschnitten"), ("1 l", "Gemüsebrühe"), ("", "Salz, Pfeffer")]
        for (i, l) in left.enumerated() {
            let y = 0.25 + Double(i) * 0.03
            if !l.0.isEmpty { p.append(P(l.0, x: 0.1, y: y, width: 0.06, height: 0.02)) }
            p.append(P(l.1, x: l.0.isEmpty && i != 4 ? 0.1 : 0.18, y: y, width: 0.18, height: 0.02))
        }
        let right = ["Zubereitung", "1. Die Kartoffeln schälen und in Wür-", "fel schneiden. Zwiebel hacken.", "2. Speck in einem Topf auslassen, Zwie-", "bel und Kartoffeln zugeben."]
        for (i, t) in right.enumerated() { p.append(P(t, x: 0.45, y: 0.25 + Double(i) * 0.03, width: 0.45, height: 0.02)) }
        let text = RecipeScan.text(pages: [p.shuffled()]), r = RecipeParser.parse(text: text)
        #expect(r.title == "Kartoffelsuppe mit Speck", "\(text)")
        #expect(r.servings == 4 && r.totalMinutes == 70)
        #expect(r.ingredients.map(\.name) == ["Kartoffeln", "Zwiebel", "Speck", "Gemüsebrühe", "Salz"], "\(text)")
        #expect(r.ingredients[0].amount == 800 && r.ingredients[3].unit == "l")
        #expect(text.contains("Die Kartoffeln schälen und in Würfel schneiden. Zwiebel hacken.") && text.contains("Zwiebel und Kartoffeln zugeben."), "\(text)")
        #expect(!text.contains("87"))
    }
    @Test func withoutHeadings() {
        let rows = ["Omas Waffeln", "250 g Mehl", "125 g Butter", "3 Eier", "Butter und Eier schaumig rühren, dann das Mehl", "unterheben. Portionsweise backen."]
        var y = 0.1
        let p = rows.enumerated().map { i, t -> P in y += i == 4 ? 0.09 : 0.035; return P(t, x: 0.1, y: y, width: 0.7, height: i == 0 ? 0.04 : 0.02) }
        // The gap before the instructions makes them their own block only when columns exist; prose is recognised anyway.
        let text = RecipeScan.text(pages: [p]), r = RecipeParser.parse(text: text)
        #expect(r.title == "Omas Waffeln" && r.ingredients.count >= 3, "\(text)")
        #expect(text.contains("Butter und Eier schaumig rühren, dann das Mehl unterheben."), "\(text)")
    }
    @Test func misreadLitres() {
        #expect(RecipeScan.litres("11 Gemüsebrühe") == "1 l Gemüsebrühe" && RecipeScan.litres("1 1 kaltes Wasser") == "1 l kaltes Wasser")
        #expect(RecipeScan.litres("½ 1 Milch") == "½ l Milch" && RecipeScan.litres("1,51 Fleischbrühe") == "1,5 l Fleischbrühe")
        for same in ["11 Eier", "100 ml Milch", "1 l Milch", "21 g Salz", "1 Milchbrötchen", "1 Weinblatt", "2 EL Öl", "11 Wasserkastanien"] { #expect(RecipeScan.litres(same) == same) }
    }
    @Test func portionsAndTimeOnOneLine() {
        let rows = ["Linsensuppe", "Für 4 Portionen · Zubereitungszeit 45 Minuten", "Zutaten", "250 g Linsen", "11 Brühe", "Zubereitung", "1. Alles kochen."]
        let r = RecipeParser.parse(text: RecipeScan.text(pages: [rows.enumerated().map { i, t in P(t, x: 0.1, y: 0.1 + Double(i) * 0.05, width: 0.7, height: i == 0 ? 0.04 : 0.02) }]))
        #expect(r.servings == 4 && r.totalMinutes == 45 && r.ingredients.count == 2 && r.ingredients.last?.unit == "l")
    }
    @Test func partsAndEmpty() {
        let r = RecipeParser.parse(text: "Kuchen\nBackzeit: 45 Minuten\nZutaten für 12 Stück\nFür den Teig:\n200 g Mehl\nFür den Guss:\n100 g Zucker\nZubereitung\nAlles mischen.")
        #expect(r.ingredients.map(\.note) == ["Teig", "Guss"] && r.servings == 12 && r.totalMinutes == 45)
        #expect(RecipeScan.text(pages: []) == "" && RecipeScan.text(pages: [[]]) == "")
    }
}

@Suite struct OverviewOrderTests {
    @Test func overdueProjectsComeFirst() {
        let a = Project(name: "A", colorIndex: 0), b = Project(name: "B", colorIndex: 0), c = Project(name: "C", colorIndex: 0), d = Project(name: "D", colorIndex: 0)
        func task(_ p: Project, _ days: Int) -> TaskItem {
            var t = TaskItem(title: "t"); t.projectID = p.id
            let day = Cal.add(days: days, to: Cal.day(Date())); t.start = day; t.end = day; return t
        }
        var data = AppData(); data.projects = [a, b, c, d]
        var finished = task(d, -30); finished.status = .done
        data.tasks = [task(a, 1), task(b, -2), task(b, 0), task(c, -11), finished]
        let late = Dictionary(grouping: DayPlan.overdue(data), by: { $0.projectID! })
        #expect(late[b.id]?.count == 1 && late[a.id] == nil && late[d.id] == nil)
        #expect(DayPlan.attentionFirst(data.projects, overdue: late).map(\.name) == ["C", "B", "A", "D"])
        #expect(DayPlan.attentionFirst(data.projects, overdue: [:]).map(\.name) == ["A", "B", "C", "D"])
    }
}

@Suite struct DayAgendaTests {
    let day = Cal.day(Date())
    func at(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
    func event(_ t: String, _ a: Double, _ b: Double, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(id: t, calendarID: "c", title: t, start: at(a), end: at(b), isAllDay: allDay, colorHex: nil, isFromOrgize: false)
    }

    @Test func allDayFirstThenByTimeWithState() {
        // Began yesterday at 19:00 and ended at 00:30: must not lead the day as "19:00".
        let events = [event("last night", -5, 0.5), event("late", 15.5, 19.5), event("morning", 9, 10), event("holiday", 0, 24, allDay: true),
                      event("lunch", 12, 13), event("yesterday", -5, 0), event("tomorrow", 24, 25)]
        let rows = DayAgenda.rows(events, on: day, now: at(12.5))
        #expect(rows.map(\.event.title) == ["holiday", "last night", "morning", "lunch", "late"])
        #expect(rows.map(\.state) == [.allDay, .past, .past, .now, .next])
        #expect(rows.map(\.time) == ["ganztägig", "bis 00:30", "09:00", "12:00", "15:30"])
        #expect(DayAgenda.changes(events, on: day, now: at(12.5)) == [at(13), at(15.5), at(19.5)])
    }

    @Test func timedOverSeveralDaysCountsAsAllDay() {
        let rows = DayAgenda.rows([event("trip", -30, 50), event("a", 8, 9), event("b", 10, 11)], on: day, now: at(1))
        #expect(rows.map(\.state) == [.allDay, .next, .later])
    }

    @Test func delayText() {
        #expect(Fmt.delay(at(-20), now: at(9)) == "seit gestern")
        #expect(Fmt.delay(Cal.add(days: -11, to: day), now: at(9)) == "seit 11 Tagen")
    }
}
