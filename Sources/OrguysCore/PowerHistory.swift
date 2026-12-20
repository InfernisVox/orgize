import Foundation

/// One stretch of time (usually a minute) of orguys' own consumption, as counted by macOS for this process.
public struct PowerSample: Codable, Hashable, Sendable {
    public var end: Date
    public var seconds: Double
    /// Energy used in this stretch, in millijoules (CPU incl. memory traffic). 0 on Macs that do not count it.
    public var millijoules: Double
    public var cpuSeconds: Double
    public var memoryMB: Double
    /// orguys was not the app in front.
    public var background: Bool

    public init(end: Date, seconds: Double, millijoules: Double, cpuSeconds: Double, memoryMB: Double, background: Bool) {
        self.end = end; self.seconds = seconds; self.millijoules = millijoules
        self.cpuSeconds = cpuSeconds; self.memoryMB = memoryMB; self.background = background
    }
    public var start: Date { end.addingTimeInterval(-seconds) }
}

public struct PowerHistory: Codable, Sendable {
    public private(set) var samples: [PowerSample] = []
    public static let keep: TimeInterval = 24 * 3600
    public init() {}

    public mutating func add(_ s: PowerSample) {
        guard s.seconds > 0.5 else { return }
        samples.append(s)
        samples.removeAll { $0.end < s.end.addingTimeInterval(-Self.keep) }
    }

    /// One column of the chart: average power over the part of the slot in which orguys ran.
    public struct Slot: Hashable, Sendable, Identifiable {
        public var start: Date
        public var length: TimeInterval
        public var backgroundMW: Double
        public var activeMW: Double
        /// Share of the slot in which orguys was running, in seconds. 0 = no data (not „no consumption“).
        public var covered: Double
        public var cpuPercent: Double
        public var id: Date { start }
        public var totalMW: Double { backgroundMW + activeMW }
        public var end: Date { start.addingTimeInterval(length) }
    }

    /// `count` equal slots that end at `now`. A sample counts into each slot it overlaps, by its share.
    public func slots(range: TimeInterval, count: Int, now: Date) -> [Slot] {
        let length = range / Double(count)
        let first = now.addingTimeInterval(-range)
        var background = [Double](repeating: 0, count: count), active = background, cpu = background, covered = background
        for s in samples where s.end > first && s.start < now && s.seconds > 0 {
            let a = max(0, Int(s.start.timeIntervalSince(first) / length))
            let b = min(count - 1, Int(s.end.timeIntervalSince(first) / length))
            guard a <= b else { continue }
            for i in a...b {
                let from = max(s.start, first.addingTimeInterval(Double(i) * length))
                let to = min(s.end, first.addingTimeInterval(Double(i + 1) * length))
                let part = to.timeIntervalSince(from)
                guard part > 0 else { continue }
                covered[i] += part
                cpu[i] += s.cpuSeconds * part / s.seconds
                if s.background { background[i] += s.millijoules * part / s.seconds } else { active[i] += s.millijoules * part / s.seconds }
            }
        }
        return (0..<count).map { i in
            let c = max(covered[i], 0.001)
            return Slot(start: first.addingTimeInterval(Double(i) * length), length: length,
                        backgroundMW: background[i] / c, activeMW: active[i] / c, covered: covered[i],
                        cpuPercent: cpu[i] / c * 100)
        }
    }

    public struct Average: Equatable, Sendable { public var milliwatts: Double; public var cpuPercent: Double; public var seconds: Double }

    /// Time-weighted average, or nil without any sample of that kind.
    public func average(background: Bool, since: Date) -> Average? {
        let xs = samples.filter { $0.background == background && $0.end > since }
        let t = xs.map(\.seconds).reduce(0, +)
        guard t > 0 else { return nil }
        return Average(milliwatts: xs.map(\.millijoules).reduce(0, +) / t, cpuPercent: xs.map(\.cpuSeconds).reduce(0, +) / t * 100, seconds: t)
    }
}
