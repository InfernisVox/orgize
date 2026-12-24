import Foundation

/// A labelled frame around several nodes on the board.
public struct TaskGroup: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public init(id: UUID = UUID(), name: String) { self.id = id; self.name = name }
}

/// A reusable chain of tasks ("Fotos bearbeiten": aussortieren 1 Tag, bearbeiten 2–3 Tage, versenden ½ Tag)
/// that can be dropped onto the board as a whole, inside a labelled frame.
public struct TaskPreset: Codable, Identifiable, Hashable, Sendable {
    public struct Step: Codable, Identifiable, Hashable, Sendable {
        public var id = UUID()
        public var title: String
        public var notes: String = ""
        /// Usual duration in days (0.5 = half a day); `daysMax` is the upper end of "2 to 3 days".
        public var days: Double
        public var daysMax: Double?
        /// Position relative to the block's top left corner.
        public var x: Double = 0
        public var y: Double = 0
        /// Index of the step this one is a subtask of.
        public var parent: Int?
        public var summary: String? = nil
        public var links: [TaskLink]? = nil

        public init(title: String, notes: String = "", days: Double, daysMax: Double? = nil,
                    x: Double = 0, y: Double = 0, parent: Int? = nil) {
            self.title = title; self.notes = notes; self.days = days; self.daysMax = daysMax
            self.x = x; self.y = y; self.parent = parent
        }

        /// Whole days the step takes on the calendar (at least one; the upper end if there is one).
        public var calendarDays: Int { max(1, Int((daysMax ?? days).rounded(.up))) }

        public var durationText: String { TaskPreset.durationText(days, daysMax) }
    }
    public struct Link: Codable, Hashable, Sendable {
        public var from: Int
        public var to: Int
        public init(from: Int, to: Int) { self.from = from; self.to = to }
    }

    public var id: UUID
    public var name: String
    public var steps: [Step]
    public var links: [Link]

    public init(id: UUID = UUID(), name: String, steps: [Step], links: [Link]? = nil) {
        self.id = id
        self.name = name
        self.steps = steps
        // Without explicit links the steps follow each other.
        self.links = links ?? (steps.count > 1 ? (1..<steps.count).map { Link(from: $0 - 1, to: $0) } : [])
    }

    /// "1 Tag", "½ Tag", "2–3 Tage".
    public static func durationText(_ days: Double, _ max: Double?) -> String {
        func n(_ d: Double) -> String {
            if d == 0.5 { return "½" }
            return d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d).replacingOccurrences(of: ".", with: ",")
        }
        if let max, max > days { return "\(n(days))–\(n(max)) Tage" }
        return days == 1 ? "1 Tag" : "\(n(days)) \(days < 1 ? "Tag" : "Tage")"
    }

    /// Day offset of every step when started at day 0: after all of its predecessors, otherwise at the start.
    public func startOffsets() -> [Int] {
        var start = Array(repeating: 0, count: steps.count)
        // Steps are few; relax until nothing changes (links never form a cycle, but stay safe).
        for _ in 0..<max(steps.count, 1) {
            var changed = false
            for l in links where steps.indices.contains(l.from) && steps.indices.contains(l.to) {
                let s = start[l.from] + steps[l.from].calendarDays
                if s > start[l.to] { start[l.to] = s; changed = true }
            }
            if !changed { break }
        }
        return start
    }

    /// Total length in days.
    public var totalDays: Int {
        let st = startOffsets()
        return zip(st, steps).map { $0 + $1.calendarDays }.max() ?? 0
    }

    /// Builds a block from existing tasks (their layout, dependencies and timeboxes).
    public static func make(name: String, from tasks: [TaskItem], dependencies: [Dependency]) -> TaskPreset {
        let sorted = tasks.sorted { ($0.position.x, $0.position.y) < ($1.position.x, $1.position.y) }
        let minX = sorted.map(\.position.x).min() ?? 0, minY = sorted.map(\.position.y).min() ?? 0
        let index = Dictionary(uniqueKeysWithValues: sorted.enumerated().map { ($1.id, $0) })
        let steps = sorted.map { t -> Step in
            var days = 1.0
            if let s = t.start, let e = t.end {
                days = Double(max(1, Cal.days(from: s, to: e) + 1))
            } else if let h = t.estimateHours, h > 0 {
                days = max(0.5, (h / 8 * 2).rounded() / 2)
            }
            var step = Step(title: t.title, notes: t.notes, days: days, x: t.position.x - minX, y: t.position.y - minY,
                            parent: t.parentID.flatMap { index[$0] })
            step.summary = t.summary; step.links = t.links
            return step
        }
        let links = dependencies.compactMap { d -> Link? in
            guard let a = index[d.from], let b = index[d.to] else { return nil }
            return Link(from: a, to: b)
        }
        return TaskPreset(name: name, steps: steps, links: links)
    }

    /// The example from the wish list, added once.
    public static var photoExample: TaskPreset {
        TaskPreset(name: "Fotos bearbeiten", steps: [
            Step(title: "Aussortieren", days: 1, x: 0, y: 0),
            Step(title: "Bearbeitung", days: 2, daysMax: 3, x: 324, y: 0),
            Step(title: "Versand an Kunden", days: 0.5, x: 648, y: 0),
        ])
    }
}
