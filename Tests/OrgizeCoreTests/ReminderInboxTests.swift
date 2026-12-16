import Foundation
import Testing
@testable import OrgizeCore

struct ReminderInboxTests {
    let now = Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!

    @Test func shoppingRemindersGoToTheList() {
        #expect(ReminderInbox.interpret(title: "Einkauf: Milch, Eier und Butter", notes: nil, due: nil, dueHasTime: false,
                                        priority: 0, now: now) == .shopping(["Milch", "Eier", "Butter"]))
        #expect(ReminderInbox.interpret(title: "Holzschrauben und Dübel kaufen", notes: nil, due: nil, dueHasTime: false,
                                        priority: 0, now: now) == .shopping(["Holzschrauben", "Dübel"]))
        #expect(ReminderInbox.interpret(title: "milch zu kaufen", notes: nil, due: nil, dueHasTime: false,
                                        priority: 0, now: now) == .shopping(["Milch"]))
        // Siri: „Füge Milch und Eier zu Orgize hinzu“ → title "Milch und Eier".
        #expect(ReminderInbox.interpret(title: "Milch und Eier", notes: nil, due: nil, dueHasTime: false,
                                        priority: 0, now: now) == .shopping(["Milch", "Eier"]))
        // A real task stays a task.
        if case .shopping = ReminderInbox.interpret(title: "Mama anrufen", notes: nil, due: nil, dueHasTime: false, priority: 0, now: now) {
            Issue.record("task became shopping")
        }
    }

    @Test func taskTakesDateTimePriorityAndNotes() throws {
        let due = Cal.shared.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 14, minute: 30))!
        guard case .task(let v) = ReminderInbox.interpret(
            title: "Folien für die Masterarbeit vorbereiten", notes: "Kapitel 2\n- Abbildungen prüfen",
            due: due, dueHasTime: true, priority: 1, now: now, projects: ["Masterarbeit"]) else {
            Issue.record("expected a task"); return
        }
        #expect(!v.title.isEmpty)
        #expect(v.due == due)
        #expect(v.priority == .urgent)
        #expect(v.notes.contains("um 14:30 Uhr"))
        #expect(v.notes.contains("Abbildungen prüfen"))
        #expect(v.notes.last == "Vom iPhone (Erinnerungen)")
    }

    @Test func emptyTitleIsIgnoredAndSettingsDecodeFromOldFiles() throws {
        #expect(ReminderInbox.interpret(title: "  ", notes: nil, due: nil, dueHasTime: false, priority: 0) == nil)
        let old = try JSONDecoder().decode(AppData.self, from: Data("{}".utf8))
        #expect(old.reminders.enabled == false)
        #expect(old.reminders.listName == "Orgize")
    }
}
