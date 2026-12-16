import Foundation
import Testing
@testable import OrgizeCore

struct TypedTaskTests {
    // Wednesday, 16 Dec 2026
    let now = Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10))!

    @Test func everythingIsPulledOut() {
        let v = TypedTaskParser.parse("Folien fertig machen bis Fr !! mit Anna #Web", now: now,
                                      knownPeople: ["Anna Berg"], projects: ["Website", "Uni"])
        #expect(v.title == "Folien fertig machen")
        #expect(v.priority == .high)
        #expect(v.people == ["Anna Berg"])
        #expect(v.projectName == "Website")
        #expect(v.due == Cal.day(Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 18))!))
    }

    @Test func rangesAndWords() {
        let v = TypedTaskParser.parse("Umzug planen 3.1.–10.1. wichtig @Ben", now: now)
        #expect(v.title == "Umzug planen")
        #expect(v.priority == .high && v.people == ["Ben"])
        #expect(Cal.shared.component(.day, from: v.start!) == 3 && Cal.shared.component(.day, from: v.due!) == 10)
        #expect(Cal.shared.component(.year, from: v.due!) == 2027)
        let w = TypedTaskParser.parse("Angebot schreiben morgen dringend", now: now)
        #expect(w.title == "Angebot schreiben" && w.priority == .urgent)
        #expect(w.due == Cal.add(days: 1, to: Cal.day(now)))
        let x = TypedTaskParser.parse("Steuer machen nächste Woche", now: now)
        #expect(x.title == "Steuer machen" && x.start != nil && x.due != nil)
        let plain = TypedTaskParser.parse("Milch kaufen", now: now)
        #expect(plain.title == "Milch kaufen" && plain.due == nil && plain.priority == nil)
    }
}
