import Foundation
import Testing
@testable import OrguysCore

@Suite struct BulkEditTests {
    let d1 = Cal.day(Date(timeIntervalSince1970: 1_800_000_000))
    var d5: Date { Cal.add(days: 4, to: d1) }

    @Test func setsBothOrOneSide() {
        var t = TaskItem(title: "A", position: Point(x: 0, y: 0))
        BulkEdit.dates(start: d1, end: d5).apply(to: &t)
        #expect(t.start == d1 && t.end == d5)
        // Only the end, before the start: the start moves along.
        BulkEdit.dates(start: nil, end: Cal.add(days: -2, to: d1)).apply(to: &t)
        #expect(t.start == t.end && t.end == Cal.add(days: -2, to: d1))
        // Only the start on a task without dates: one day.
        var u = TaskItem(title: "B", position: Point(x: 0, y: 0))
        BulkEdit.dates(start: d5, end: nil).apply(to: &u)
        #expect(u.start == d5 && u.end == d5)
    }

    @Test func markersShiftAndClear() {
        var m = TaskItem(title: "M", kind: .milestone, position: Point(x: 0, y: 0))
        BulkEdit.dates(start: d1, end: d5).apply(to: &m)
        #expect(m.start == d5 && m.end == d5)
        BulkEdit.shiftDays(7).apply(to: &m)
        #expect(m.start == Cal.add(days: 11, to: d1))
        var none = TaskItem(title: "N", position: Point(x: 0, y: 0))
        BulkEdit.shiftDays(3).apply(to: &none)
        #expect(none.start == nil && none.end == nil)
        BulkEdit.clearDates.apply(to: &m)
        #expect(m.start == nil && m.end == nil)
    }

    @Test func peopleStatusPriority() {
        let p = UUID()
        var t = TaskItem(title: "A", position: Point(x: 0, y: 0))
        BulkEdit.addPerson(p).apply(to: &t); BulkEdit.addPerson(p).apply(to: &t)
        #expect(t.people == [p])
        BulkEdit.removePerson(p).apply(to: &t)
        #expect(t.people.isEmpty)
        BulkEdit.status(.doing).apply(to: &t); BulkEdit.priority(.urgent).apply(to: &t)
        #expect(t.status == .doing && t.priority == .urgent)
    }
}
