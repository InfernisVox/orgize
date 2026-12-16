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

struct TypedTaskHolidayTests {
    let now = Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10))!
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { Cal.day(Cal.shared.date(from: DateComponents(year: y, month: m, day: d))!) }

    @Test func cookiesForDominikByChristmas() {
        let v = TypedTaskParser.parse("Kekse einpacken für Dominik bis Weihnachten", now: now)
        #expect(v.title == "Kekse einpacken")
        #expect(v.people == ["Dominik"])
        #expect(v.due == day(2026, 12, 24))
        let w = TypedTaskParser.parse("Kekse einpacken bis Weihnachten", now: now)
        #expect(w.title == "Kekse einpacken" && w.due == day(2026, 12, 24) && w.people.isEmpty)
    }

    @Test func holidaysAreTheNextOne() {
        #expect(TypedTaskParser.parse("Urlaub buchen bis Ostern", now: now).due == day(2027, 3, 28))
        #expect(TypedTaskParser.parse("Feuerwerk kaufen vor Silvester", now: now).due == day(2026, 12, 30))
        #expect(TypedTaskParser.parse("Blumen bis Valentinstag", now: now).due == day(2027, 2, 14))
        #expect(TypedTaskParser.parse("Geschenk für Muttertag", now: now).due == day(2027, 5, 9))
        let a = TypedTaskParser.parse("Zu Hause sein über Weihnachten", now: now)
        #expect(a.start == day(2026, 12, 24) && a.due == day(2026, 12, 26))
    }

    @Test func monthsAndPeopleWords() {
        let v = TypedTaskParser.parse("Steuer machen bis Ende März für Mama", now: now)
        #expect(v.title == "Steuer machen" && v.people == ["Mama"] && v.due == day(2027, 3, 31))
        let n = TypedTaskParser.parse("Folien für Präsentation machen", now: now)
        #expect(n.people.isEmpty && n.title == "Folien für Präsentation machen")
        let two = TypedTaskParser.parse("Kekse backen für Anna und Ben morgen", now: now)
        #expect(two.people == ["Anna", "Ben"] && two.title == "Kekse backen")
    }

    @Test func everydayPhrases() {
        let g = TypedTaskParser.parse("Geschenke für Weihnachten kaufen", now: now)
        #expect(g.title == "Geschenke kaufen" && g.due == day(2026, 12, 24) && g.people.isEmpty)
        let t = TypedTaskParser.parse("Rechnung schicken für Kunde Müller bis Freitag", now: now)
        #expect(t.people.contains("Kunde") && t.due == day(2026, 12, 18))
        let u = TypedTaskParser.parse("Lernen für Klausur im Januar", now: now)
        #expect(u.people.isEmpty && u.start == day(2027, 1, 1) && u.due == day(2027, 1, 31))
    }
}
