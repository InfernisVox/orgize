import Foundation
import Testing
@testable import OrguysCore

@Suite struct SafeFileTests {
    @Test func namesNeverLeaveTheirFolder() {
        for bad in ["", ".", "..", "../data.json", "a/b.pdf", "/etc/passwd", ".hidden", "a\0.pdf", String(repeating: "x", count: 300)] {
            #expect(SafeFile.name(bad) == nil, "\(bad.debugDescription)")
        }
        #expect(SafeFile.name("6F2A.pdf") == "6F2A.pdf")
        #expect(SafeFile.name("Beleg..2026.pdf") == "Beleg..2026.pdf")
    }

    @Test func programsAreNotOpened() {
        for bad in ["x.command", "x.APP", "x.terminal", "x.webloc", "x.mobileconfig", "ohneEndung", "foto.jpg.sh"] { #expect(!SafeFile.opensAsDocument(bad), "\(bad)") }
        for ok in ["a.pdf", "b.JPG", "c.docx", "d.txt"] { #expect(SafeFile.opensAsDocument(ok), "\(ok)") }
    }

    @Test func onlyWebPages() {
        for bad in [nil, "", "file:///Applications", "shortcuts://run", "javascript:alert(1)", "https://", "rezept"] { #expect(SafeFile.webURL(bad) == nil) }
        #expect(SafeFile.webURL("https://www.chefkoch.de/x")?.host == "www.chefkoch.de")
    }
}

@Suite struct PlannerMemoTests {
    /// Asking twice, in any order, and asking a fresh planner must give the same answers.
    @Test func keptAnswersStayRight() {
        let now = Date(), today = Cal.day(now)
        var d = AppData()
        let parent = TaskItem(title: "P", start: today, end: Cal.add(days: 2, to: today))
        d.tasks = [parent] + (0..<20).map { i in
            TaskItem(title: "T\(i)", status: i % 5 == 0 ? .done : .todo, priority: [.low, .normal, .high, .urgent][i % 4], parentID: i % 3 == 0 ? parent.id : nil,
                     start: Cal.add(days: i - 8, to: today), end: Cal.add(days: i - 6, to: today), sortIndex: i)
        }
        d.dependencies = [Dependency(from: d.tasks[3].id, to: d.tasks[9].id), Dependency(from: d.tasks[12].id, to: d.tasks[7].id)]
        let kept = Planner(d, now: now)
        _ = (kept.upcoming(limit: 3), kept.openCount, kept.allConflicts, kept.focus)
        let fresh = { Planner(d, now: now) }
        #expect(kept.focus == fresh().focus)
        #expect(kept.upcoming(limit: 50).map(\.id) == fresh().upcoming(limit: 50).map(\.id))
        #expect(kept.upcoming(limit: 3).count == 3)
        #expect(kept.thisWeek.map(\.id) == fresh().thisWeek.map(\.id))
        #expect(kept.openCount == Set((fresh().thisWeek + fresh().overdue).filter { !$0.isDone }.map(\.id)).count)
        #expect(kept.allConflicts.map(\.taskID) == fresh().allConflicts.map(\.taskID))
        #expect(kept.allConflicts.count > 0)
        // A changed copy is scored as it is now, not as it was.
        var copy = d.tasks[2]; let before = kept.score(copy); copy.status = .done
        #expect(before.isFinite && kept.score(copy) == -.infinity)
    }
}
