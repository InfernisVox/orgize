import Foundation
import Testing
@testable import OrguysCore

@Suite struct PeopleMatchTests {
    let kili = Person(name: "Kili", colorIndex: 0)
    let dominik = Person(name: "Dominik", colorIndex: 1)
    let anna = Person(name: "Anna Weber", colorIndex: 2)
    var people: [Person] { [kili, dominik, anna] }

    @Test func knownNamesMatchIgnoringCaseAndFirstName() {
        #expect(PeopleMatch.match("kili", in: people) == .known(kili.id))
        #expect(PeopleMatch.match("  Dominik ", in: people) == .known(dominik.id))
        #expect(PeopleMatch.match("Anna", in: people) == .known(anna.id))
    }

    @Test func unknownNamesOfferCloseOnes() {
        #expect(PeopleMatch.match("Kilian", in: people) == .unknown(similar: kili.id))
        #expect(PeopleMatch.match("Dominic", in: people) == .unknown(similar: dominik.id))
        #expect(PeopleMatch.match("Leonie", in: people) == .unknown(similar: nil))
        #expect(PeopleMatch.match("", in: people) == .unknown(similar: nil))
        #expect(PeopleMatch.unknownNames(["Leonie", "kili", "leonie", "Ben"], in: people) == ["Leonie", "Ben"])
    }

    @Test func nobodyIsAddedWithoutAnAnswer() {
        var d = AppData()
        d.people = people
        let r = d.resolvePeople(["Kili", "Leonie", "Ben", "Tom"],
                                choices: ["ben": .create, "tom": .skip])
        #expect(d.people.count == 4)                       // only Ben was added
        #expect(d.people.contains { $0.name == "Ben" })
        #expect(r.ids.count == 2)                          // Kili + Ben
        #expect(r.pending == ["Leonie"])
        #expect(r.skipped == ["Tom"])
        // A choice that points at a person who no longer exists is not taken.
        let gone = d.resolvePeople(["Leonie"], choices: ["leonie": .person(UUID())])
        #expect(gone.ids.isEmpty && gone.pending == ["Leonie"])
    }

    @Test func addPersonKeepsNamesUnique() {
        var d = AppData()
        d.people = people
        #expect(d.addPerson(named: "KILI") == kili.id)
        #expect(d.addPerson(named: "   ") == nil)
        let long = String(repeating: "x", count: 500)
        let id = d.addPerson(named: long)
        #expect(d.people.first { $0.id == id }?.name.count == Person.maxNameLength)
        #expect(d.people.count == 4)
    }

    @Test func siriTasksWaitForTheAnswer() throws {
        var d = AppData()
        d.people = people
        var v = TypedTaskParser.parse("Leonie anrufen für Leonie", knownPeople: d.people.map(\.name), projects: [])
        if v.people.isEmpty { v.people = ["Leonie"] }
        let id = d.insert(v, projectID: nil, at: Point(x: 0, y: 0))
        #expect(d.people.count == 3)
        let t = try #require(d.tasks.first { $0.id == id })
        #expect(t.pendingPeople == ["Leonie"])
        #expect(t.people.isEmpty)

        var yes = d
        yes.answerPendingName("leonie", .create)
        let added = try #require(yes.people.first { $0.name == "Leonie" })
        #expect(yes.tasks.first { $0.id == id }?.people == [added.id])
        #expect(yes.tasks.first { $0.id == id }?.pendingPeople == nil)

        var no = d
        no.answerPendingName("Leonie", .skip)
        #expect(no.people.count == 3)
        #expect(no.tasks.first { $0.id == id }?.notes.contains("Genannt: Leonie") == true)
        #expect(no.tasks.first { $0.id == id }?.pendingPeople == nil)
    }
}
