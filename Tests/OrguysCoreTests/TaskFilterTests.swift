import Foundation
import Testing
@testable import OrguysCore

struct TaskFilterTests {
    let now = Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))! // Mittwoch

    @Test func filtersByTextStatusPeopleAndDue() {
        let anna = UUID()
        var a = TaskItem(title: "Regal bauen", status: .doing, priority: .high, people: [anna])
        a.end = Cal.add(days: -2, to: Cal.day(now))
        let b = TaskItem(title: "Holz kaufen", notes: "Baumarkt")
        var f = TaskFilter()
        #expect(!f.isActive && f.matches(a, now: now))
        f.text = "baumarkt"
        #expect(f.matches(b, now: now) && !f.matches(a, now: now))
        f = TaskFilter(); f.statuses = [.doing]; f.people = [anna]
        #expect(f.matches(a, now: now) && !f.matches(b, now: now))
        f = TaskFilter(); f.due = .overdue
        #expect(f.matches(a, now: now) && !f.matches(b, now: now))
        f.due = .noDate
        #expect(f.matches(b, now: now))
        #expect(f.activeCount == 1)
    }

    @Test func parentsOfHitsStayAsContext() {
        let parent = TaskItem(title: "Werkstatt")
        var child = TaskItem(title: "Säge schärfen"); child.parentID = parent.id
        var f = TaskFilter(); f.text = "säge"
        let v = f.visibleIDs(in: [parent, child], now: now)
        #expect(v.matches == [child.id] && v.context == [parent.id])
    }

    @Test func duplicatePeopleAreMerged() {
        var d = AppData()
        let a = Person(name: "Kili", colorIndex: 0), b = Person(name: " kili ", colorIndex: 1)
        d.people = [a, b, Person(name: "Donna", colorIndex: 2)]
        d.tasks = [TaskItem(title: "x", people: [a.id, b.id]), TaskItem(title: "y", people: [b.id])]
        #expect(d.personNameTaken("KILI"))
        #expect(d.personNameTaken("Kili", except: a.id))
        #expect(d.mergeDuplicatePeople() == 1)
        #expect(d.people.map(\.name) == ["Kili", "Donna"])
        #expect(d.tasks[0].people == [a.id] && d.tasks[1].people == [a.id])
        #expect(!d.personNameTaken("Neu"))
    }
}

struct SlotSuggesterTests {
    let cal = Cal.shared
    func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))! }

    func data(_ tasks: [TaskItem], events: [CalendarEvent] = []) -> (AppData, UUID) {
        var d = AppData()
        let p = Project(name: "DIY", colorIndex: 0)
        d.projects = [p, Project(name: "Master", colorIndex: 1)]
        d.tasks = tasks.map { var t = $0; if t.projectID == nil { t.projectID = p.id }; return t }
        d.events = events
        return (d, p.id)
    }

    @Test func eveningsOnWorkdaysAndAppointmentsAreSkipped() {
        // Mittwoch 16.12., 14 Uhr. Termin am Abend 18:00–19:30 → Block erst ab 19:45 passt nicht (2 h bis 21 Uhr) → Do 18:00.
        var t = TaskItem(title: "Regal bauen"); t.estimateHours = 2
        let ev = CalendarEvent(id: "e", calendarID: "c", title: "Sport", start: at(16, 18), end: at(16, 19, 30),
                               isAllDay: false, colorHex: nil, isFromOrgize: false)
        let (d, pid) = data([t], events: [ev])
        let tasks = SlotSuggester.candidates(in: d, projectIDs: [pid], now: at(16, 14))
        let s = SlotSuggester().suggest(for: tasks, data: d, now: at(16, 14))[t.id]
        #expect(s?.start == at(17, 18) && s?.minutes == 120)
    }

    @Test func oneTaskPerEveningAndWeekendDaytime() {
        var a = TaskItem(title: "A"); a.priority = .high; a.estimateHours = 1
        var b = TaskItem(title: "B"); b.estimateHours = 1
        var c = TaskItem(title: "C"); c.estimateHours = 3
        let (d, pid) = data([a, b, c])
        let now = at(17, 20) // Donnerstag 20 Uhr: heute Abend ist nur noch 1 h frei
        let s = SlotSuggester().suggest(for: SlotSuggester.candidates(in: d, projectIDs: [pid], now: now), data: d, now: now)
        #expect(s[a.id]?.start == at(17, 20))
        #expect(s[b.id]?.start == at(18, 18))       // Freitagabend
        #expect(s[c.id]?.start == at(19, 10))       // Samstag tagsüber, 3 h
        #expect(Set(s.values.map { cal.startOfDay(for: $0.start) }).count == 3)
    }

    @Test func plannedSlotsAndOtherProjectsAreLeftAlone() {
        var done = TaskItem(title: "fertig"); done.status = .done
        var planned = TaskItem(title: "geplant"); planned.slot = TimeSlot(start: at(17, 18), minutes: 120)
        let other = TaskItem(title: "Masterarbeit")
        var (d, pid) = data([done, planned])
        var o = other; o.projectID = d.projects[1].id; d.tasks.append(o)
        #expect(SlotSuggester.candidates(in: d, projectIDs: [pid], now: at(16, 12)).isEmpty)
        var t = TaskItem(title: "neu"); t.projectID = pid; t.estimateHours = 2; d.tasks.append(t)
        let s = SlotSuggester().suggest(for: [t], data: d, now: at(17, 12))[t.id]
        #expect(s?.start == at(18, 18), "Donnerstagabend ist schon belegt")
        #expect(SlotSuggester.isHobbyProject(d.projects[0]) && !SlotSuggester.isHobbyProject(d.projects[1]))
    }
}
