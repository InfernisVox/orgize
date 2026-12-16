import Foundation
import Testing
@testable import OrgizeCore

@Suite struct CalendarLinkTests {
    func day(_ d: Int, _ h: Int = 0, _ m: Int = 0) -> Date {
        Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
    }

    @Test func pastedEventBecomesTaskInColourProject() {
        var data = AppData()
        let master = Project(name: "Master", colorIndex: 4, googleColorID: "3")
        data.projects = [Project(name: "A", colorIndex: 0), master]
        let e = CalendarEvent(id: "ev1", calendarID: "c", title: "Gespräch Betreuerin", start: day(18, 10), end: day(18, 11, 30),
                              isAllDay: false, colorHex: nil, isFromOrgize: false, colorID: "3", location: "Raum 4.12")
        let id = data.addTask(from: e, projectID: data.projects[0].id, at: Point(x: 0, y: 0))
        let t = data.tasks.first { $0.id == id }!
        #expect(t.projectID == master.id)
        #expect(t.start == day(18) && t.end == day(18))
        #expect(t.notes.contains("10:00–11:30"))
        #expect(t.notes.contains("Raum 4.12"))
        // Same event again: no duplicate.
        #expect(data.addTask(from: e, projectID: nil, at: Point(x: 0, y: 0)) == id)
        #expect(data.tasks.count == 1)
        // Project colour follows Google.
        #expect(master.colorHex == GoogleEventColor.byID("3").hex)
    }

    @Test func linkedTaskFollowsMovedEvent() {
        var data = AppData()
        let e = CalendarEvent(id: "ev2", calendarID: "c", title: "Abgabe", start: day(20), end: day(22),
                              isAllDay: true, colorHex: nil, isFromOrgize: false)
        data.addTask(from: e, projectID: nil, at: Point(x: 0, y: 0))
        #expect(data.tasks[0].end == day(21)) // all-day end is exclusive
        var moved = e
        moved.start = day(27); moved.end = day(28)
        data.events = [moved]
        let first = data.followLinkedEvents()
        #expect(first)
        #expect(data.tasks[0].start == day(27) && data.tasks[0].end == day(27))
        let second = data.followLinkedEvents()
        #expect(!second)
    }

    @Test func clipRoundTrip() {
        let e = CalendarEvent(id: "x", calendarID: "c", title: "T", start: day(1, 9), end: day(1, 10),
                              isAllDay: false, colorHex: "#fff", isFromOrgize: false)
        let back = EventClip.decode(EventClip(events: [e]).encoded()!)
        #expect(back?.events.first == e)
    }

    @Test func recipeCategories() {
        #expect(RecipeCategory.guess(title: "Bratapfel-Likör - Rezept mit Apfelsaft") == .drink)
        #expect(RecipeCategory.guess(title: "Erdbeermarmelade") == .preserves)
        #expect(RecipeCategory.guess(title: "Spaghetti Carbonara") == .main)
        #expect(RecipeCategory.guess(title: "Omas Apfelkuchen") == .baking)
        #expect(RecipeCategory.guess(title: "Irgendwas", siteCategory: "Dessert") == .dessert)
        #expect(RecipeCategory.guess(title: "Xyz") == nil)
    }
}
