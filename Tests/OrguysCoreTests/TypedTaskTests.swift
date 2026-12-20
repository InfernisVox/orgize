import Foundation
import Testing
@testable import OrguysCore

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

struct TypedTaskSpokenTests {
    let now = Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10))!
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { Cal.day(Cal.shared.date(from: DateComponents(year: y, month: m, day: d))!) }
    private func p(_ s: String) -> VoiceTask { TypedTaskParser.parse(s, now: now, knownPeople: ["Dominik"]) }

    @Test func holidayInTheMiddle() {
        let v = p("Kekse vor Weihnachten einpacken")
        #expect(v.title == "Kekse einpacken" && v.due == day(2026, 12, 23))
    }

    @Test func leadInsAndNamesThatStay() {
        let a = p("Ich muss noch Dominik anrufen morgen früh")
        #expect(a.title == "Dominik anrufen" && a.people == ["Dominik"] && a.due == day(2026, 12, 17))
        let b = p("Erinnere mich daran, Oma am 24. Dezember zu besuchen")
        #expect(b.title == "Oma besuchen" && b.people == ["Oma"] && b.due == day(2026, 12, 24))
        let c = p("todo: Bericht schreiben bis Freitag wichtig")
        #expect(c.title == "Bericht schreiben" && c.priority == .high && c.due == day(2026, 12, 18))
    }

    @Test func spokenNumbersMonthsAndWeekends() {
        #expect(p("In zwei Wochen Steuer abgeben").due == day(2026, 12, 30))
        #expect(p("Fahrrad reparieren am Wochenende").due == day(2026, 12, 19))
        #expect(p("Abgabe vor dem 10.1.").due == day(2027, 1, 9))
        #expect(p("Bewerbung abschicken bis 5. Januar 2027").due == day(2027, 1, 5))
        #expect(p("Präsentation vorbereiten bis 8.1").due == day(2027, 1, 8))
        #expect(p("Plätzchen backen am 3. Advent").due == day(2027, 12, 12))
    }

    @Test func timesKindsAndPlaces() {
        let t = p("Termin beim Arzt machen um 15 Uhr übermorgen")
        #expect(t.title == "Termin beim Arzt machen" && t.notes == ["um 15:00 Uhr"] && t.due == day(2026, 12, 18))
        let q = p("UI Design !! 2w @Anna #meilenstein")
        #expect(q.title == "UI Design" && q.kind == .milestone && q.priority == .high && q.due == day(2026, 12, 29))
        #expect(p("Bei Aldi einkaufen heute").people.isEmpty)
        let l = p("Rückmeldung an Lisa geben bis Montag")
        #expect(l.people == ["Lisa"] && l.title == "Rückmeldung geben")
    }
}

struct ShareAvatarTests {
    @Test func randomNamesCarryTheirAnimal() {
        for _ in 0..<50 {
            let n = ShareAvatar.randomName()
            let animal = String(n.split(separator: " ").last ?? "")
            let e = ShareAvatar.creatures.first { $0.0 == animal }?.1
            #expect(e != nil && ShareAvatar.emoji(for: n) == e)
        }
        #expect(ShareAvatar.emoji(for: "Gemütliches Faultier") == "🦥")
        #expect(ShareAvatar.emoji(for: "Hungrige Maus") == "🐭")
        // Plain names keep the hash animal (must match the web page).
        #expect(ShareAvatar.emoji(for: "Lena") == ShareAvatar.emoji(for: "lena"))
    }
}

struct TaskSplitterTests {
    // Thursday, 17 Dec 2026
    let now = Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 9))!

    @Test func readsModelLines() {
        let a = "- Müll rausbringen morgen | -\n2. Hausarbeit abgeben bis Freitag | uni\n• Milch kaufen\n- Milch kaufen | Haushalt"
        let items = TaskSplitter.parse(a, categories: ["Uni", "Haushalt"])
        #expect(items.map(\.text) == ["Müll rausbringen morgen", "Hausarbeit abgeben bis Freitag", "Milch kaufen"])
        #expect(items.map(\.category) == [nil, "Uni", nil])
    }

    @Test func ruleSplitCutsAtSpokenJoints() {
        let t = "Also ich muss morgen den Müll rausbringen und dann noch bis Freitag die Hausarbeit abgeben. Ach und Milch kaufen"
        #expect(TaskSplitter.ruleSplit(t).map(\.text) == ["Morgen den Müll rausbringen", "Bis Freitag die Hausarbeit abgeben", "Milch kaufen"])
    }

    @Test func dictatedPhrasesParseCleanly() {
        let a = TypedTaskParser.parse("Hausarbeit für Statistik abgeben bis Freitag", now: now)
        #expect(a.people.isEmpty && a.title == "Hausarbeit für Statistik abgeben")
        let b = TypedTaskParser.parse("Rechnung von der Werkstatt bezahlen", now: now)
        #expect(b.people.isEmpty)
        let c = TypedTaskParser.parse("Zahnarzt um 10 Uhr nächste Woche Montag", now: now)
        #expect(c.due == Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 21)).map(Cal.day))
        let d = TypedTaskParser.parse("Präsentation vorbereiten Mittwoch nächste Woche mit Anna", now: now)
        #expect(d.due == Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 23)).map(Cal.day) && d.people == ["Anna"])
    }
}

struct TaskSplitterSubtaskTests {
    @Test func readsSubtaskLines() {
        let a = """
        - Umzug vorbereiten bis Ende des Monats | Haushalt
        -- Kartons besorgen
          - Transporter mieten
        - Oma anrufen | -
        -- Geschenk aussuchen
        """
        let i = TaskSplitter.parse(a, categories: ["Haushalt"])
        #expect(i.map(\.text) == ["Umzug vorbereiten bis Ende des Monats", "Kartons besorgen", "Transporter mieten", "Oma anrufen", "Geschenk aussuchen"])
        #expect(i.map(\.parent) == [nil, 0, 0, nil, 3])
        #expect(i[0].category == "Haushalt" && i[1].category == nil)
        // A subtask line before any task stays a task.
        #expect(TaskSplitter.parse("-- Kartons besorgen", categories: []).first?.parent == nil)
    }

    @Test func ruleSplitFindsListsAfterAColon() {
        let i = TaskSplitter.ruleSplit("Umzug vorbereiten: Kartons besorgen, Transporter mieten und Nachsendeantrag stellen. Oma anrufen")
        #expect(i.map(\.text) == ["Umzug vorbereiten", "Kartons besorgen", "Transporter mieten", "Nachsendeantrag stellen", "Oma anrufen"])
        #expect(i.map(\.parent) == [nil, 0, 0, 0, nil])
    }
}

@Suite struct TaskArchiveTests {
    let now = Cal.day(Date()).addingTimeInterval(12 * 3600)
    func days(_ n: Int) -> Date { Cal.add(days: n, to: Cal.day(Date())) }

    @Test func onlyDoneTasksAreOld() {
        var done = TaskItem(title: "a"); done.status = .done; done.completedAt = now
        let pastButOpen = TaskItem(title: "b", start: days(-30), end: days(-20))
        let open = TaskItem(title: "d")
        #expect(TaskArchive.isOld(done, now: now))
        #expect(!TaskArchive.isOld(pastButOpen, now: now))
        #expect(!TaskArchive.isOld(open, now: now))
        var data = AppData(); data.tasks = [pastButOpen]
        #expect(TaskArchive.due(data, now: now).isEmpty)
    }

    @Test func archivesAfterTenDaysWithWholeSubtree() {
        var parent = TaskItem(title: "p"); parent.status = .done; parent.completedAt = days(-12)
        var kid = TaskItem(title: "k", parentID: parent.id); kid.status = .done; kid.completedAt = days(-11)
        var fresh = TaskItem(title: "f"); fresh.status = .done; fresh.completedAt = days(-3)
        var data = AppData(); data.tasks = [parent, kid, fresh]
        #expect(TaskArchive.due(data, now: now) == [parent.id, kid.id])
        // An open subtask keeps its parent on the board.
        let openKid = TaskItem(title: "o", parentID: parent.id)
        data.tasks.append(openKid)
        #expect(TaskArchive.due(data, now: now) == [kid.id])
    }

    @Test func restoredTasksWaitTenDaysAgain() {
        var t = TaskItem(title: "t"); t.status = .done; t.completedAt = days(-30); t.unarchivedAt = days(-2)
        var data = AppData(); data.tasks = [t]
        #expect(TaskArchive.due(data, now: now).isEmpty)
        data.tasks[0].unarchivedAt = days(-10)
        #expect(TaskArchive.due(data, now: now) == [t.id])
    }
}
