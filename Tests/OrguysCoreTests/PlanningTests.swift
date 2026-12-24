import Foundation
import Testing
@testable import OrguysCore

@Suite struct PlanningTests {
    @Test func easterAndHolidays() {
        let c = Cal.shared.dateComponents([.month, .day], from: Holidays.easter(2027))
        #expect(c.month == 3 && c.day == 28)
        #expect(Holidays.badenWuerttemberg(year: 2027).count == 12)
        let fronleichnam = Cal.shared.date(from: DateComponents(year: 2027, month: 5, day: 27))!
        #expect(Holidays.name(for: fronleichnam) == "Fronleichnam")
    }

    @Test func blockedTaskIsNotFocusAndCyclesAreDetected() {
        var d = AppData()
        let research = TaskItem(title: "User Research", priority: .normal)
        var ui = TaskItem(title: "UI bauen", priority: .urgent)
        ui.start = Cal.day(Date()); ui.end = Cal.add(days: 13, to: ui.start!)
        d.tasks = [research, ui]
        d.dependencies = [Dependency(from: research.id, to: ui.id)]
        let p = Planner(d)
        #expect(p.isBlocked(ui.id))
        #expect(p.focus?.id == research.id)
        #expect(p.wouldCycle(from: ui.id, to: research.id))
        #expect(p.thisWeek.map(\.id) == [ui.id])
    }

    @Test func subtaskProgressAndInheritedBlocking() {
        var d = AppData()
        let blocker = TaskItem(title: "Research")
        let parent = TaskItem(title: "UI")
        var a = TaskItem(title: "WCAG", parentID: parent.id); a.status = .done
        let b = TaskItem(title: "Tokens", parentID: parent.id)
        d.tasks = [blocker, parent, a, b]
        d.dependencies = [Dependency(from: blocker.id, to: parent.id)]
        let p = Planner(d)
        #expect(p.progress(of: parent.id) == (1, 2))
        #expect(p.isBlocked(b.id), "subtasks inherit the parent's blockers")
        #expect(p.isSelfOrDescendant(b.id, of: parent.id))
        #expect(p.depth(of: b.id) == 1)
    }

    @Test func pinnedFocusWins() {
        var d = AppData()
        let urgent = TaskItem(title: "Dringend", priority: .urgent)
        let pinned = TaskItem(title: "Gepinnt", priority: .low, isFocus: true)
        d.tasks = [urgent, pinned]
        #expect(Planner(d).focus?.id == pinned.id)
    }

    @Test func roundTripAndTolerantDecoding() throws {
        var d = AppData()
        d.tasks = [TaskItem(title: "A")]
        let data = try DataFile.encode(d)
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        #expect(try dec.decode(AppData.self, from: data).tasks.first?.title == "A")
        #expect(try dec.decode(AppData.self, from: Data("{}".utf8)).tasks.isEmpty)
    }

    @Test func quickAddParsing() {
        let r = QuickAdd.parse("UI Design !! 2w @Anna_Weber #meilenstein")
        #expect(r.title == "UI Design")
        #expect(r.priority == .urgent)
        #expect(r.durationDays == 14)
        #expect(r.people == ["Anna Weber"])
        #expect(r.kind == .milestone)
        #expect(QuickAdd.parse("Mail schreiben !").priority == .high)
        #expect(QuickAdd.parse("Version 2 testen").title == "Version 2 testen")
    }

    @Test func monogram() {
        #expect(Person(name: "Anna Schmidt", colorIndex: 0).monogram == "AS")
        #expect(Person(name: "max", colorIndex: 0).monogram == "MA")
    }
}

@Suite struct NotesAndConflictsTests {
    let now = Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 16))! // Wednesday

    @Test func subtaskAfterParentDeadlineIsAConflict() {
        var d = AppData()
        var parent = TaskItem(title: "UI Design")
        parent.start = now; parent.end = Cal.add(days: 5, to: now)
        var child = TaskItem(title: "WCAG", parentID: parent.id)
        child.start = Cal.add(days: 3, to: now); child.end = Cal.add(days: 9, to: now)
        var next = TaskItem(title: "Review")
        next.start = Cal.add(days: 2, to: now); next.end = Cal.add(days: 3, to: now)
        d.tasks = [parent, child, next]
        d.dependencies = [Dependency(from: parent.id, to: next.id)]
        let p = Planner(d, now: now)
        #expect(p.conflicts(of: child.id).map(\.kind) == [.endsAfterParent])
        #expect(p.conflicts(of: parent.id).map(\.kind) == [.childEndsLater])
        #expect(p.conflicts(of: next.id).map(\.kind) == [.startsBeforeDependency])
        #expect(p.allConflicts.count == 2)
    }

    @Test func recognisesTasksAndProducts() {
        let text = """
        Wochenplanung
        - Präsentation vorbereiten bis Freitag !
        Mama anrufen
        Ideen zur Startseite
        Milch, Eier und Holzschrauben kaufen
        Notiz ohne Aufgabe.
        """
        let a = NoteAnalyzer.analyze(text, now: now)
        #expect(a.tasks.map(\.title) == ["Präsentation vorbereiten", "Mama anrufen"])
        let pres = a.tasks[0]
        #expect(pres.priority == .high)
        #expect(Cal.shared.component(.weekday, from: pres.due!) == 6)
        #expect(a.products.map(\.name) == ["Milch", "Eier", "Schrauben"])
        #expect(a.products[1].categories == ["milch", "vorrat"])
        #expect(a.products[2].categories == ["diy"])
    }

    @Test func germanDates() {
        #expect(NoteAnalyzer.parseDate("bis morgen", now: now)?.0 == Cal.add(days: 1, to: now))
        #expect(NoteAnalyzer.parseDate("am 3.1.", now: now)?.0 == Cal.shared.date(from: DateComponents(year: 2027, month: 1, day: 3)))
        #expect(NoteAnalyzer.parseDate("in 2 wochen", now: now)?.0 == Cal.add(days: 14, to: now))
        #expect(NoteAnalyzer.parseDate("kein datum", now: now) == nil)
    }

    @Test func bulletize() {
        let s = NoteAnalyzer.bulletize("farben klären. button größer\nanna fragen", title: "Idee")
        #expect(s == "Idee\n\n- Farben klären\n- Button größer\n- Anna fragen")
    }

    @Test func catalogGuess() {
        #expect(Catalog.guess("Vollmilch").categories == ["milch"])
        #expect(Catalog.guess("Ladekabel").categories == ["technik", "diy"])
        #expect(Catalog.guess("Geschenk").categories == ["sonstiges"])
    }
}

@Suite struct BoardLayoutTests {
    @Test func flowPutsDependenciesInColumnsAndSubtasksBelow() {
        var d = AppData()
        let a = TaskItem(title: "Research", position: Point(x: 500, y: 13))
        let b = TaskItem(title: "UI", position: Point(x: 3, y: 400))
        let c1 = TaskItem(title: "WCAG", parentID: b.id, position: Point(x: 0, y: 0))
        let c2 = TaskItem(title: "Tokens", parentID: b.id, position: Point(x: 0, y: 0))
        d.tasks = [b, c1, a, c2]
        d.dependencies = [Dependency(from: a.id, to: b.id)]
        let size = BoardLayout.Size(w: 260, h: 120)
        let pos = BoardLayout.flow(d, sizes: [:], defaultSize: size)
        #expect(pos[a.id]!.x < pos[b.id]!.x)            // research left of UI
        #expect(pos[c1.id]!.y > pos[b.id]!.y)           // subtasks below their parent
        #expect(pos[c1.id]!.y == pos[c2.id]!.y)         // side by side
        #expect(pos[c1.id]!.x != pos[c2.id]!.x)
        for p in pos.values { #expect(p.x.truncatingRemainder(dividingBy: 24) == 0 && p.y.truncatingRemainder(dividingBy: 24) == 0) }
    }

    /// The notch shows the first upcoming task: its days late must keep counting past a week, also when
    /// another task becomes overdue (which used to take the lead with "1 day late").
    @Test func longestOverdueStaysFirst() {
        let due = Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 13))!
        var late = TaskItem(title: "Pitch"); late.start = Cal.add(days: -6, to: due); late.end = due
        var newer = TaskItem(title: "Zahlen", priority: .urgent)
        newer.start = Cal.add(days: 5, to: due); newer.end = Cal.add(days: 7, to: due)
        var d = AppData(); d.tasks = [newer, late]
        for n in 1...40 {
            let now = Cal.add(days: n, to: due)
            let first = Planner(d, now: now).upcoming(limit: 1).first
            if n > 7 { #expect(first?.id == late.id) }
            #expect(Cal.days(from: late.end!, to: now) == n)
            #expect(Fmt.due(late.end!, now: now) == (n == 1 ? "seit gestern fällig" : "\(n) Tage überfällig"))
        }
        d.tasks[0].priority = late.priority
        #expect(Planner(d, now: Cal.add(days: 8, to: due)).focus?.id == late.id)
    }
}
