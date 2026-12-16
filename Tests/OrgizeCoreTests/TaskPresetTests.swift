import Foundation
import Testing
@testable import OrgizeCore

struct TaskPresetTests {
    @Test func photoBlockRunsInSequence() {
        let p = TaskPreset.photoExample
        #expect(p.startOffsets() == [0, 1, 4])
        #expect(p.totalDays == 5)
        #expect(p.steps.map(\.durationText) == ["1 Tag", "2–3 Tage", "½ Tag"])
    }

    @Test func parallelStepsStartTogether() {
        let p = TaskPreset(name: "x", steps: [.init(title: "a", days: 2), .init(title: "b", days: 1), .init(title: "c", days: 1)],
                           links: [.init(from: 0, to: 2), .init(from: 1, to: 2)])
        #expect(p.startOffsets() == [0, 0, 2])
    }

    @Test func blockFromTasksKeepsLayoutAndLinks() {
        let a = TaskItem(title: "A", position: Point(x: 100, y: 50))
        var b = TaskItem(title: "B", position: Point(x: 400, y: 50))
        b.estimateHours = 16
        let p = TaskPreset.make(name: "T", from: [b, a], dependencies: [Dependency(from: a.id, to: b.id)])
        #expect(p.steps.map(\.title) == ["A", "B"])
        #expect(p.steps[1].x == 300 && p.steps[0].x == 0)
        #expect(p.steps[1].days == 2)
        #expect(p.links == [.init(from: 0, to: 1)])
    }

    @Test func oldDataWithoutBlocksStillLoads() throws {
        let d = try JSONDecoder().decode(AppData.self, from: Data("{}".utf8))
        #expect(d.groups.isEmpty && d.presets.isEmpty)
        var e = AppData(); e.presets = [TaskPreset.photoExample]
        let back = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(e))
        #expect(back.presets.first?.steps.count == 3)
    }
}
