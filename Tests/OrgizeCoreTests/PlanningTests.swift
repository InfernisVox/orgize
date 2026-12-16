import Foundation
import Testing
@testable import OrgizeCore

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
