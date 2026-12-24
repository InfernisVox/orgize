import Foundation
import Testing
@testable import OrguysCore

@Suite struct VoiceTaskTests {
    // Wednesday, 16 Dec 2026
    let now = Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!

    @Test func longDictationBecomesShortTask() {
        let speech = """
        Ähm also ich muss bis Freitag unbedingt noch die Folien für die Präsentation vorbereiten, weil Anna die am Montag \
        dem Kunden zeigen will. Das ist echt wichtig. Die Folien sollen die neuen Farb-Tokens zeigen und die Ergebnisse \
        aus dem User Research. Erstens die Gliederung machen. Zweitens die Screenshots aus Figma exportieren. \
        Drittens alles mit Tim abstimmen. Das gehört zum Website Relaunch.
        """
        let v = VoiceTaskParser.parse(speech, now: now, knownPeople: ["Anna Weber", "Tim Kraus"],
                                      projects: ["Website Relaunch", "Umzug"])
        #expect(v.title == "Folien für die Präsentation vorbereiten")
        #expect(v.due == Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 18)))
        #expect(v.priority == .high)
        #expect(Set(v.people) == ["Anna Weber", "Tim Kraus"])
        #expect(v.projectName == "Website Relaunch")
        #expect(v.subtasks.count == 3)
        #expect(v.subtasks.first == "Gliederung machen")
        #expect(v.notes.contains { $0.contains("Farb-Tokens") })
        #expect(!v.notes.joined().lowercased().contains("ähm"))
    }

    @Test func shortCommand() {
        let v = VoiceTaskParser.parse("Erinnere mich daran, morgen Mama anzurufen", now: now)
        #expect(v.title == "Mama anzurufen")
        #expect(v.due == Cal.add(days: 1, to: Cal.day(now)))
        #expect(v.subtasks.isEmpty)
    }

    @Test func insertCreatesTaskWithSubtasksInProject() {
        var d = AppData()
        let p = Project(name: "Umzug", colorIndex: 1)
        d.projects = [Project(name: "A", colorIndex: 0), p]
        let v = VoiceTask(title: "Kartons", notes: ["Im Baumarkt"], priority: .high, people: ["Lea"], projectName: "umzug",
                          subtasks: ["Kaufen", "Packen"])
        let id = d.insert(v, projectID: nil, at: Point(x: 0, y: 0))
        #expect(d.tasks.count == 3)
        #expect(d.tasks.allSatisfy { $0.projectID == p.id })
        #expect(d.tasks.filter { $0.parentID == id }.count == 2)
        // Unknown names are never added silently; the task waits for the answer.
        #expect(d.people.isEmpty)
        #expect(d.tasks.first { $0.id == id }?.pendingPeople == ["Lea"])
    }
}
