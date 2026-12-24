import Foundation
import Testing
@testable import OrguysCore

private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date { Cal.shared.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

@Suite struct RecurrenceTests {
    let now = day(2026, 12, 21, 10) // Monday

    @Test func parsesPhrases() {
        #expect(Recurrence.parse("Müll jeden Montag")?.rule == Recurrence(unit: .week, weekdays: [2]))
        #expect(Recurrence.parse("Sport jeden Montag und Donnerstag")?.rule == Recurrence(unit: .week, weekdays: [2, 5]))
        #expect(Recurrence.parse("Bad putzen alle 2 Wochen")?.rule == Recurrence(unit: .week, every: 2))
        #expect(Recurrence.parse("Filter wechseln 3 Monate nach Erledigung")?.rule == Recurrence(unit: .month, every: 3, afterCompletion: true))
        #expect(Recurrence.parse("Standup werktags")?.rule.weekdays == [2, 3, 4, 5, 6])
        #expect(Recurrence.parse("Miete monatlich")?.rule == Recurrence(unit: .month))
        #expect(Recurrence.parse("Bericht bis Montag") == nil)
        #expect(Recurrence.parse("Tagesschau ansehen") == nil)
    }
    @Test func nextSkipsMissedOnes() {
        #expect(Recurrence(unit: .week, weekdays: [2]).next(after: day(2026, 11, 30), completed: now) == day(2026, 12, 28))
        #expect(Recurrence(unit: .week, weekdays: [2, 5]).next(after: day(2026, 12, 21), completed: now) == day(2026, 12, 24))
        #expect(Recurrence(unit: .day, every: 3, afterCompletion: true).next(after: day(2026, 12, 1), completed: now) == day(2026, 12, 24))
        // The 31st comes back after February.
        let r = Recurrence(unit: .month, monthDay: 31)
        #expect(r.next(after: day(2027, 1, 31), completed: day(2027, 1, 31)) == day(2027, 2, 28))
        #expect(r.next(after: day(2027, 2, 28), completed: day(2027, 2, 28)) == day(2027, 3, 31))
    }
    @Test func doneTaskComesBackWithSubtasks() throws {
        var d = AppData()
        var t = TaskItem(title: "Bad putzen", status: .done, start: day(2026, 12, 20), end: day(2026, 12, 21))
        t.recurrence = Recurrence(unit: .week)
        t.checklist = [ChecklistItem(title: "Spiegel", done: true)]
        t.googleEventID = "x"
        let sub = TaskItem(title: "Boden", status: .done, parentID: t.id, start: day(2026, 12, 21), end: day(2026, 12, 21))
        d.tasks = [t, sub]
        d.dependencies = []
        let spawned = d.spawnNextOccurrence(of: t.id, now: now)
        let id = try #require(spawned)
        let n = try #require(d.tasks.first { $0.id == id })
        #expect(n.start == day(2026, 12, 27) && n.end == day(2026, 12, 28) && n.status == .todo)
        #expect(n.checklist?.first?.done == false && n.googleEventID == nil && n.recurrence != nil)
        #expect(d.tasks.first { $0.id == t.id }?.archivedAt != nil && d.tasks.first { $0.id == t.id }?.recurrence == nil)
        let kid = try #require(d.tasks.first { $0.parentID == id })
        #expect(kid.end == day(2026, 12, 28) && !kid.isDone)
        #expect(d.tasks.count == 4)
    }
    @Test func typedTaskCarriesRuleAndTime() {
        let v = TypedTaskParser.parse("Müll rausbringen jeden Dienstag um 19 Uhr", now: now)
        #expect(v.title == "Müll rausbringen")
        #expect(v.recurrence == Recurrence(unit: .week, weekdays: [3]))
        #expect(v.due == day(2026, 12, 22) && v.clock == 19 * 60)
        let s = TypedTaskParser.parse("Gitarre lernen irgendwann", now: now)
        #expect(s.someday == true && s.due == nil)
    }
}

@Suite struct BackupTests {
    func root() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("orguys-test-\(UUID())")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    @Test func unreadableFileIsKeptAndBackupUsed() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        let file = r.appendingPathComponent("data.json")
        try Data("{kaputt".utf8).write(to: file)
        var good = AppData(); good.projects = [Project(name: "Echt", colorIndex: 0)]
        try DataFile.save(good, to: r.appendingPathComponent("data.backup.json"))
        guard case .recovered(let d, let source, let kept) = DataFile.loadSafely(in: r) else { Issue.record("not recovered"); return }
        #expect(d?.projects.first?.name == "Echt" && source != nil)
        #expect(try String(contentsOf: #require(kept), encoding: .utf8) == "{kaputt")
        // Without the launch backup a dated one is used.
        try FileManager.default.removeItem(at: r.appendingPathComponent("data.backup.json"))
        try Backups.make(good, keep: 3, in: r)
        guard case .recovered(let e, _, _) = DataFile.loadSafely(in: r) else { Issue.record("not recovered"); return }
        #expect(e?.projects.count == 1)
    }
    @Test func missingFileIsAFirstStart() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        guard case .missing = DataFile.loadSafely(in: r) else { Issue.record("expected missing"); return }
    }
    @Test func keepsOnlyTheNewest() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        for i in 0..<5 { try Backups.make(AppData(), keep: 3, in: r, now: day(2026, 1, 1 + i)) }
        #expect(Backups.list(in: r).map(\.date) == [day(2026, 1, 5), day(2026, 1, 4), day(2026, 1, 3)])
    }
    @Test func intervalDecidesWhenDue() {
        var s = BackupSettings()
        #expect(!Backups.isDue(s, last: nil))
        s.interval = .daily
        #expect(Backups.isDue(s, last: nil))
        #expect(!Backups.isDue(s, last: day(2026, 1, 1), now: day(2026, 1, 1, 20)))
        #expect(Backups.isDue(s, last: day(2026, 1, 1), now: day(2026, 1, 2)))
    }
    @Test func oldFilesGetDefaults() throws {
        let d = try JSONDecoder().decode(AppData.self, from: Data("{}".utf8))
        #expect(d.backup.interval == .off && d.holidayState == .bw && !d.notifications.enabled && d.pantry.isEmpty)
    }
}

@Suite struct ShoppingAmountTests {
    @Test func splitsAmountAndProduct() {
        #expect(Quantity.split("2 l Milch") == (Quantity(2, "l"), "Milch"))
        #expect(Quantity.split("500g Mehl") == (Quantity(500, "g"), "Mehl"))
        #expect(Quantity.split("1,5 kg Kartoffeln") == (Quantity(1.5, "kg"), "Kartoffeln"))
        #expect(Quantity.split("3 Zitronen") == (Quantity(3), "Zitronen"))
        #expect(Quantity.split("Milch").0 == nil)
        #expect(Quantity.split("3-Korn-Brot").1 == "3-Korn-Brot")
    }
    @Test func addsUp() {
        let a = Quantity.adding(Quantity(1, "kg"), to: Quantity.adding(Quantity(400, "g"), to: []))
        #expect(Quantity.label(a) == "1,4 kg")
        #expect(Quantity.label(Quantity.adding(Quantity(2, "EL"), to: a)) == "1,4 kg + 2 EL")
    }
    @Test func pantryMatchesSingularAndPlural() {
        #expect(PantryItem(name: "Tomaten", emoji: "").covers("Tomate"))
        #expect(!PantryItem(name: "Salz", emoji: "").covers("Salzstangen"))
    }
}

@Suite struct LinkAndSearchTests {
    @Test func onlyKnownMeetingHosts() {
        #expect(MeetingLink.find(in: ["Join: https://us02web.zoom.us/j/123?pwd=a."])?.host == "us02web.zoom.us")
        #expect(MeetingLink.find(in: [nil, "https://evilzoom.us.example.com/j/1"]) == nil)
        #expect(MeetingLink.find(in: ["https://zoom.us@evil.com/j/1", "http://meet.google.com/abc"]) == nil)
        #expect(MeetingLink.find(in: ["<a href=\"https://teams.microsoft.com/l/x?a=1&amp;b=2\">"])?.query == "a=1&b=2")
    }
    @Test func backlinksAndRenaming() {
        let a = Note(body: "Reise\nText"), b = Note(body: "Plan\nSiehe [[reise]] und [[Reise]]")
        #expect(NoteLinks.backlinks(to: a, in: [a, b]).map(\.id) == [b.id])
        #expect(NoteLinks.renaming("Reise", to: "Urlaub", in: b.body) == "Plan\nSiehe [[Urlaub]] und [[Urlaub]]")
    }
    @Test func searchFindsAcrossKinds() {
        var d = AppData()
        d.tasks = [TaskItem(title: "Müsli kaufen"), TaskItem(title: "Anruf", notes: "wegen muesli und Müsli")]
        d.notes = [Note(body: "Müsli Rezept")]
        let hits = GlobalSearch.run("musli", in: d)
        #expect(hits.count == 3)
        #expect(hits.last?.title == "Anruf")
        #expect(GlobalSearch.run("musli xyz", in: d).isEmpty)
    }
    @Test func holidaysDependOnState() {
        #expect(Holidays.days(year: 2026, state: .be)[day(2026, 3, 8)] != nil)
        #expect(Holidays.days(year: 2026, state: .be)[day(2026, 11, 1)] == nil)
        #expect(Holidays.days(year: 2026, state: .sn)[day(2026, 11, 18)] == "Buß- und Bettag")
    }
}

@Suite struct ReminderPlanTests {
    let now = day(2026, 12, 21, 10)
    @Test func plansDueSlotSnoozeAndEvents() {
        var d = AppData()
        let due = TaskItem(title: "Fällig", end: day(2026, 12, 22))
        var slot = TaskItem(title: "Slot", end: day(2026, 12, 21)); slot.slot = TimeSlot(start: day(2026, 12, 21, 15), minutes: 60)
        var snoozed = TaskItem(title: "Später", end: day(2026, 12, 1)); snoozed.snoozedUntil = day(2026, 12, 21, 11)
        let old = TaskItem(title: "Vorbei", end: day(2026, 12, 1))
        d.tasks = [due, slot, snoozed, old]
        d.events = [CalendarEvent(id: "e", calendarID: "c", title: "Call", start: day(2026, 12, 21, 12), end: day(2026, 12, 21, 13), isAllDay: false, colorHex: nil, isFromOrgize: false, location: "https://meet.google.com/abc")]
        #expect(ReminderPlan.notices(d, now: now).isEmpty)
        d.notifications.enabled = true
        let n = ReminderPlan.notices(d, now: now)
        #expect(n.map(\.title) == ["Später", "Call", "Slot", "Fällig"])
        #expect(n[1].link != nil && n[1].body == "Beginnt um 12:00")
        #expect(n[3].date == day(2026, 12, 22, 9))
    }
    @Test func bookedTimeCountsOverlapsOnce() {
        var d = AppData()
        var a = TaskItem(title: "A"); a.slot = TimeSlot(start: day(2026, 12, 21, 9), minutes: 120)
        var b = TaskItem(title: "B"); b.slot = TimeSlot(start: day(2026, 12, 21, 10), minutes: 120)
        d.tasks = [a, b]
        #expect(DayPlan.bookedMinutes(d, on: now) == 180)
    }
    @Test func criticalPathFollowsTheLatestPredecessor() {
        var d = AppData()
        let a = TaskItem(title: "A", start: day(2026, 12, 14), end: day(2026, 12, 15))
        let b = TaskItem(title: "B", start: day(2026, 12, 18), end: day(2026, 12, 22))
        let short = TaskItem(title: "Kurz", start: day(2026, 12, 7), end: day(2026, 12, 8))
        d.tasks = [a, b, short]
        d.dependencies = [Dependency(from: a.id, to: b.id), Dependency(from: short.id, to: b.id)]
        #expect(CriticalPath.compute(d) == [a.id, b.id])
    }
}

@Suite struct ShoppingShareTests {
    let milk = ShoppingItem(name: "Milch", emoji: "🥛", categoryID: "sonstiges")
    let bread = ShoppingItem(name: "Brot", emoji: "🍞", categoryID: "sonstiges")

    @Test func remoteTicksRemovalsAndNewItems() {
        var m = ShoppingMerge()
        m.take(.list([SharedItem(milk), SharedItem(bread)], by: "a"))
        #expect(m.apply(to: [milk, bread]) == [milk, bread])
        #expect(m.changes(in: [milk, bread], by: "a").isEmpty)
        var ticked = SharedItem(milk); ticked.done = true
        m.take(.item(ticked, by: "b"))
        m.take(.remove(id: bread.id.uuidString, by: "b"))
        var new = SharedItem(milk); new.id = UUID().uuidString; new.name = "Bananen"; new.emoji = ""; new.cat = ""
        m.take(.item(new, by: "b"))
        let list = m.apply(to: [milk, bread])
        #expect(list.map(\.name) == ["Milch", "Bananen"] && list[0].done)
        // orguys fills in emoji and category and passes that on, once.
        #expect(m.changes(in: list, by: "a").count == 1)
        #expect(m.changes(in: list, by: "a").isEmpty)
    }
    @Test func amountsFromTheBrowserAddUp() {
        #expect(Quantity.list(from: "3×") == [Quantity(3)])
        #expect(Quantity.list(from: "500 g + 2 l")?.count == 2)
        #expect(Quantity.list(from: "die reifen") == nil)
        var m = ShoppingMerge(), s = SharedItem(milk)
        s.note = "2 l"; m.take(.item(s, by: "b"))
        #expect(m.apply(to: [milk]).first.flatMap { $0.quantities }.map { Quantity.label(Quantity.adding(Quantity(1, "l"), to: $0)) } == "3 l")
    }
    @Test func localChangesBecomeEvents() {
        var m = ShoppingMerge()
        m.take(.list([SharedItem(milk)], by: "a"))
        #expect(m.changes(in: [bread], by: "a").count == 2)
        #expect(m.known.keys.contains(bread.id) && m.removed.contains(milk.id))
    }
    @Test func eventsSurviveEncryptionAndRejectJunk() throws {
        let key = try CookShareCrypto.key(CookShareCrypto.newKey())
        let e = ShoppingEvent.item(SharedItem(milk), by: "a")
        #expect(try CookShareCrypto.openValue(ShoppingEvent.self, CookShareCrypto.sealValue(e, key: key), key: key) == e)
        var m = ShoppingMerge()
        var bad = SharedItem(milk); bad.id = "keine-uuid"
        m.take(.item(bad, by: "x"))
        #expect(m.known.isEmpty)
    }
}

@Suite struct NoteToolTests {
    @Test func headingsWithOffsets() {
        let body = "# Eins 🥛\nText\n```\n# kein Titel\n```\n## Zwei"
        let h = NoteOutline.headings(body)
        #expect(h.map(\.title) == ["Eins 🥛", "Zwei"] && h.map(\.level) == [1, 2])
        #expect((body as NSString).substring(from: h[1].offset) == "## Zwei")
        #expect(NoteOutline.words("Zwei Wörter, hier: vier") == 4)
    }
    @Test func tablesAlign() {
        let t = MarkdownTable.align(["|a|länger|", "|---|:-:|", "| x\\|y |"])
        #expect(t == ["| a    | länger |", "| ---- | :----: |", "| x\\|y |        |"])
        #expect(MarkdownTable.align(t) == t)
        #expect(!MarkdownTable.isRow("| nur ein Strich"))
    }
    @Test func islandShelfSettingSurvives() throws {
        var s = IslandSettings(); s.showShelf = false
        #expect(try JSONDecoder().decode(IslandSettings.self, from: JSONEncoder().encode(s)).showShelf == false)
        #expect(try JSONDecoder().decode(IslandSettings.self, from: Data("{}".utf8)).showShelf)
    }
}
