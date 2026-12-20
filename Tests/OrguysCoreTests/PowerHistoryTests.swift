import Foundation
import Testing
@testable import OrguysCore

@Suite struct PowerHistoryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func sample(_ minutesAgo: Double, _ mJ: Double, background: Bool = true, seconds: Double = 60) -> PowerSample {
        PowerSample(end: now.addingTimeInterval(-minutesAgo * 60), seconds: seconds, millijoules: mJ, cpuSeconds: 0.6, memoryMB: 100, background: background)
    }

    @Test func slotsAverageOnlyCoveredTime() {
        var h = PowerHistory()
        h.add(sample(1, 600)); h.add(sample(0, 1200, background: false))
        let s = h.slots(range: 600, count: 2, now: now) // two slots of five minutes
        #expect(s[0].covered == 0 && s[0].totalMW == 0)
        #expect(abs(s[1].backgroundMW - 5) < 0.001 && abs(s[1].activeMW - 10) < 0.001) // 600 mJ / 120 s, 1200 mJ / 120 s
        #expect(abs(s[1].cpuPercent - 1) < 0.001)
    }

    @Test func longSampleIsSpreadOverSlots() {
        var h = PowerHistory()
        h.add(sample(0, 6000, seconds: 600))
        let s = h.slots(range: 600, count: 2, now: now)
        #expect(abs(s[0].backgroundMW - 10) < 0.01 && abs(s[1].backgroundMW - 10) < 0.01)
    }

    @Test func dropsOldAndSeparatesModes() {
        var h = PowerHistory()
        h.add(sample(25 * 60, 600)); h.add(sample(0, 60))
        #expect(h.samples.count == 1)
        #expect(h.average(background: true, since: now.addingTimeInterval(-3600))?.milliwatts == 1)
        #expect(h.average(background: false, since: now.addingTimeInterval(-3600)) == nil)
    }
}
