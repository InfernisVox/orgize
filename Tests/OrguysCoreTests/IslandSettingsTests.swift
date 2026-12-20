import Foundation
import Testing
@testable import OrguysCore

struct IslandSettingsTests {
    @Test func defaultsAndOldFiles() throws {
        let old = try JSONDecoder().decode(AppData.self, from: Data(#"{"version":1}"#.utf8))
        #expect(old.island == IslandSettings())
        #expect(old.island.centred)
        let partial = try JSONDecoder().decode(IslandSettings.self, from: Data(#"{"width":700,"placement":"weird","look":"glass"}"#.utf8))
        #expect(partial.width == 700)
        #expect(partial.placement == .top)
        #expect(partial.look == .glass)
    }

    @Test func clampsAndRoundTrips() throws {
        var s = IslandSettings()
        s.width = 5000; s.height = 10; s.topOffset = -3; s.taskCount = 99; s.showTasks = false; s.showNotes = false
        let c = s.clamped
        #expect(c.width == IslandSettings.widthRange.upperBound)
        #expect(c.height == IslandSettings.heightRange.lowerBound)
        #expect(c.topOffset == -1)
        #expect(c.taskCount == 10)
        #expect(c.showTasks, "at least one section stays visible")
        let back = try JSONDecoder().decode(IslandSettings.self, from: JSONEncoder().encode(c))
        #expect(back == c)
    }

    @Test func resetLayoutKeepsContent() {
        var s = IslandSettings()
        s.placement = .floating; s.width = 800; s.leftWing = .nextDue; s.trigger = .click
        s.resetLayout()
        #expect(s.placement == .top && s.width == 640)
        #expect(s.leftWing == .nextDue && s.trigger == .click)
    }
}
