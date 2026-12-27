import Foundation

// Glücksrad: lists, the questions before a spin, which fields go on the wheel, and how it turns.
// Pure logic; the screens only draw it.

// MARK: - Lists

/// Rough price for two people.
public enum WheelCost: Int, Codable, CaseIterable, Comparable, Sendable {
    case free, low, medium, high, trip
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    public var label: String {
        switch self { case .free: "Kostenlos"; case .low: "Bis 20 €"; case .medium: "20–50 €"; case .high: "50–200 €"; case .trip: "Ab 200 €" }
    }
}

/// Rough time frame.
public enum WheelTime: Int, Codable, CaseIterable, Sendable {
    case short, evening, halfDay, day, days
    public var label: String {
        switch self { case .short: "Bis 1 Std."; case .evening: "2–3 Std."; case .halfDay: "Halber Tag"; case .day: "Ganzer Tag"; case .days: "Mehrere Tage" }
    }
    public var minutes: Int {
        switch self { case .short: 60; case .evening: 180; case .halfDay: 300; case .day: 600; case .days: 2880 }
    }
}

public struct WheelItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var detail: String?
    public var emoji: String?
    public var category: String?
    public var cost: WheelCost?
    public var time: WheelTime?
    /// Ticked off: stays in the list but off the wheel until it is brought back.
    public var doneAt: Date?

    public init(id: UUID = UUID(), title: String, detail: String? = nil, emoji: String? = nil, category: String? = nil,
                cost: WheelCost? = nil, time: WheelTime? = nil, doneAt: Date? = nil) {
        self.id = id; self.title = title; self.detail = detail; self.emoji = emoji; self.category = category
        self.cost = cost; self.time = time; self.doneAt = doneAt
    }

    /// One item per non-empty line; bullets and numbers in front are dropped ("- Kino", "2. Zoo").
    public static func lines(_ text: String) -> [WheelItem] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let t = line.replacingOccurrences(of: #"^\s*([-*•–]|\d+[.)])\s+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? nil : WheelItem(title: String(t.prefix(120)))
        }
    }
}

public struct WheelList: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var emoji: String
    public var items: [WheelItem]

    public init(id: UUID = UUID(), name: String, emoji: String = "🎯", items: [WheelItem] = []) {
        self.id = id; self.name = name; self.emoji = emoji; self.items = items
    }
    public var open: [WheelItem] { items.filter { $0.doneAt == nil } }
    /// Categories in the order they first appear.
    public var categories: [String] {
        var seen = Set<String>()
        return items.compactMap(\.category).filter { seen.insert($0).inserted }
    }
}

/// What a wheel is filled with.
public enum WheelSource: Hashable, Sendable {
    case recipes, tasks, movies, free, list(UUID)
    public var key: String {
        switch self { case .recipes: "recipes"; case .tasks: "tasks"; case .movies: "movies"; case .free: "free"; case .list(let id): id.uuidString }
    }
}

public struct WheelState: Codable, Equatable, Sendable {
    public var lists: [WheelList] = []
    /// Entries of the free wheel.
    public var free: [WheelItem] = []
    /// Last results per source (`WheelSource.key`), newest last.
    public var recent: [String: [UUID]] = [:]
    /// The Date Night list was added once; deleting it is final.
    public var seeded = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lists = try c.decodeIfPresent([WheelList].self, forKey: .lists) ?? []
        free = try c.decodeIfPresent([WheelItem].self, forKey: .free) ?? []
        recent = try c.decodeIfPresent([String: [UUID]].self, forKey: .recent) ?? [:]
        seeded = try c.decodeIfPresent(Bool.self, forKey: .seeded) ?? false
    }

    public mutating func seed() {
        guard !seeded else { return }
        seeded = true
        lists.insert(DateIdeas.list(), at: 0)
    }

    public mutating func drew(_ id: UUID, from source: WheelSource) {
        var r = recent[source.key] ?? []
        r.removeAll { $0 == id }
        r.append(id)
        recent[source.key] = Array(r.suffix(WheelDraw.maxPause))
    }
}

// MARK: - Entries and questions

/// One thing that can be drawn, whatever it comes from.
public struct WheelEntry: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var detail: String = ""
    public var emoji: String = ""
    /// Category, project or genre it is listed under.
    public var group: String? { didSet { groups = group.map { [$0] } ?? [] } }
    /// Everything it counts as: a film has several genres.
    public private(set) var groups: [String] = []
    public var minutes: Int?
    public var timeLabel: String?
    public var cost: WheelCost?
    /// Recipes: without a known duration they do not count as quick.
    var strictTime = false

    public init(id: UUID = UUID(), title: String) { self.id = id; self.title = title }

    public static func entries(_ source: WheelSource, in d: AppData) -> [WheelEntry] {
        switch source {
        case .list(let id): return (d.wheel.lists.first { $0.id == id }?.open ?? []).map(WheelEntry.init(item:))
        case .free: return d.wheel.free.map(WheelEntry.init(item:))
        case .movies:
            return MovieShelves.sorted(d.movies.filter { !$0.isWatched }, by: .added).map { m in
                var e = WheelEntry(id: m.id, title: m.title)
                e.detail = m.plot ?? ""
                e.emoji = "🎬"
                e.group = m.genres.first
                e.groups = m.tags + m.genres
                e.minutes = m.minutes
                e.timeLabel = m.lengthText
                e.strictTime = true
                return e
            }
        case .recipes:
            return d.recipes.map { r in
                var e = WheelEntry(id: r.id, title: r.title)
                e.detail = r.ingredients.prefix(5).map(\.name).joined(separator: ", ")
                e.emoji = r.category?.emoji ?? "🍽️"
                e.group = r.category.map { "\($0.emoji) \($0.label)" }
                e.minutes = r.minutes
                e.timeLabel = r.minutes.map { "\($0) Min." }
                e.strictTime = true
                return e
            }
        case .tasks:
            // Only what can be started now: nothing waiting for another task, no containers of open subtasks.
            let openIDs = Set(d.tasks.filter { !$0.isDone && $0.archivedAt == nil }.map(\.id))
            let parents = Set(d.tasks.filter { openIDs.contains($0.id) }.compactMap(\.parentID))
            let waiting = Set(d.dependencies.filter { openIDs.contains($0.from) }.map(\.to))
            let parentOf = Dictionary(d.tasks.map { ($0.id, $0.parentID) }, uniquingKeysWith: { a, _ in a })
            /// Itself or one of the tasks around it waits for something.
            func isWaiting(_ id: UUID) -> Bool {
                var cur: UUID? = id, hops = 0
                while let c = cur, hops < 64 { if waiting.contains(c) { return true }; cur = parentOf[c] ?? nil; hops += 1 }
                return false
            }
            let projects = Dictionary(d.projects.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            return d.tasks.filter { t in
                openIDs.contains(t.id) && !parents.contains(t.id) && !isWaiting(t.id) && t.kind == .task
                    && t.isSomeday != true && t.sourceEventID == nil && !t.title.trimmingCharacters(in: .whitespaces).isEmpty
            }.map { t in
                var e = WheelEntry(id: t.id, title: t.title)
                e.detail = t.summary ?? ""
                e.group = t.projectID.flatMap { projects[$0] }
                e.minutes = t.estimateHours.map { Int(($0 * 60).rounded()) }
                e.timeLabel = t.estimateHours.map { $0 < 1 ? "\(Int(($0 * 60).rounded())) Min." : "\($0.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "de_DE")))) Std." }
                return e
            }
        }
    }

    init(item i: WheelItem) {
        self.init(id: i.id, title: i.title)
        detail = i.detail ?? ""; emoji = i.emoji ?? ""; group = i.category; groups = i.category.map { [$0] } ?? []
        minutes = i.time?.minutes; timeLabel = i.time?.label; cost = i.cost
    }
}

/// Answers to the questions before a spin; nil = "ist egal".
public struct WheelAnswers: Equatable, Sendable {
    public var maxMinutes: Int?
    public var maxCost: WheelCost?
    public var group: String?
    public init() {}

    public var isEmpty: Bool { self == WheelAnswers() }

    public func fits(_ e: WheelEntry) -> Bool {
        if let limit = maxMinutes { if let m = e.minutes { if m > limit { return false } } else if e.strictTime { return false } }
        if let limit = maxCost, let c = e.cost, c > limit { return false }
        if let group, !e.groups.contains(group) { return false }
        return true
    }
}

public struct WheelQuestion: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case time, cost, group }
    public enum Answer: Hashable, Sendable { case minutes(Int), cost(WheelCost), group(String), any }
    public struct Option: Identifiable, Equatable, Sendable {
        public let label: String
        public let answer: Answer
        public var id: Answer { answer }
    }
    public let kind: Kind
    public let title: String
    public let options: [Option]
    public var id: Kind { kind }

    /// Only questions whose answers make a difference for these entries.
    public static func all(for source: WheelSource, _ entries: [WheelEntry]) -> [WheelQuestion] {
        guard source != .free else { return [] }
        /// Limits that keep something and leave something out.
        func useful(_ a: WheelAnswers) -> Bool { let n = entries.filter(a.fits).count; return n > 0 && n < entries.count }
        var out: [WheelQuestion] = []

        let limits: [(Int, String)] = switch source {
        case .recipes: [(30, "Bis 30 Min."), (60, "Bis 1 Stunde")]
        case .tasks: [(30, "Bis 30 Min."), (120, "Bis 2 Stunden")]
        case .movies: [(90, "Bis 1½ Stunden"), (120, "Bis 2 Stunden"), (150, "Bis 2½ Stunden")]
        default: [(60, "Bis 1 Stunde"), (180, "Ein Abend"), (300, "Ein halber Tag"), (600, "Ein ganzer Tag")]
        }
        let times = limits.filter { l in var a = WheelAnswers(); a.maxMinutes = l.0; return useful(a) }
            .map { Option(label: $0.1, answer: .minutes($0.0)) }
        if !times.isEmpty {
            out.append(.init(kind: .time, title: "Wie viel Zeit hast du heute?", options: times + [Option(label: "Ist egal", answer: .any)]))
        }

        let costs = WheelCost.allCases.filter { c in var a = WheelAnswers(); a.maxCost = c; return useful(a) }
            .map { Option(label: $0 == .free ? "Nichts" : $0 == .medium ? "Bis 50 €" : $0 == .high ? "Bis 200 €" : $0.label, answer: .cost($0)) }
        if !costs.isEmpty {
            out.append(.init(kind: .cost, title: "Was darf es kosten?", options: costs + [Option(label: "Ist egal", answer: .any)]))
        }

        var seen = Set<String>()
        let groups = entries.flatMap(\.groups).filter { seen.insert($0).inserted }
        if groups.count > 1 {
            out.append(.init(kind: .group, title: source == .tasks ? "Welches Projekt ist dran?" : "Worauf hast du grob Lust?",
                             options: groups.map { Option(label: $0, answer: .group($0)) } + [Option(label: "Überrasch mich", answer: .any)]))
        }
        return out
    }

    public func apply(_ answer: Answer, to a: WheelAnswers) -> WheelAnswers {
        var a = a
        switch kind {
        case .time: if case .minutes(let m) = answer { a.maxMinutes = m } else { a.maxMinutes = nil }
        case .cost: if case .cost(let c) = answer { a.maxCost = c } else { a.maxCost = nil }
        case .group: if case .group(let g) = answer { a.group = g } else { a.group = nil }
        }
        return a
    }

    /// The option chosen in `a`, unless it is "egal".
    public func chosen(in a: WheelAnswers) -> Option? {
        options.first { o in
            switch o.answer {
            case .minutes(let m): kind == .time && a.maxMinutes == m
            case .cost(let c): kind == .cost && a.maxCost == c
            case .group(let g): kind == .group && a.group == g
            case .any: false
            }
        }
    }
}

// MARK: - Drawing

public enum WheelDraw {
    /// Everything goes on the wheel; only beyond this the fields get too thin and a random part has to do.
    public static let maxFields = 72
    public static let maxPause = 5

    /// Entries that may be drawn now: the last results sit out for a few rounds, at least two always remain.
    public static func ready(_ entries: [WheelEntry], recent: [UUID]) -> [WheelEntry] {
        guard entries.count > 2 else { return entries }
        let ids = Set(entries.map(\.id))
        let paused = Set(recent.filter(ids.contains).suffix(min(maxPause, entries.count / 2, entries.count - 2)))
        return entries.filter { !paused.contains($0.id) }
    }

    /// What may be drawn when `picked` was chosen in the list; nothing chosen = everything.
    /// A choice counts in full: only what was drawn since then (`drawn`) sits out, not results of earlier evenings.
    public static func pool(_ entries: [WheelEntry], picked: Set<UUID>, recent: [UUID], drawn: [UUID]) -> [WheelEntry] {
        let chosen = entries.filter { picked.contains($0.id) }
        return chosen.isEmpty ? ready(entries, recent: recent) : ready(chosen, recent: drawn)
    }

    /// Fields for the next spin. Those of `current` that are still allowed keep their place, gaps are filled at random.
    public static func fields(_ ready: [WheelEntry], keeping current: [WheelEntry] = [],
                              using g: inout some RandomNumberGenerator) -> [WheelEntry] {
        let byID = Dictionary(ready.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let kept = Set(current.map(\.id))
        var fresh = ready.filter { !kept.contains($0.id) }.shuffled(using: &g)
        var out: [WheelEntry] = current.compactMap { c in byID[c.id] ?? fresh.popLast() }
        while out.count < maxFields, let next = fresh.popLast() { out.append(next) }
        return Array(out.prefix(maxFields))
    }
}

/// One turn of the wheel: a short wind-up, a fast start and a long run-out onto the winning field.
/// Angles in degrees, clockwise. Field 0 starts at the top at rotation 0; the pointer is at the top.
public struct WheelSpin: Equatable, Sendable {
    public let start: Double
    public let end: Double
    public let duration: Double
    public let count: Int
    public let winner: Int
    let windUp: Double
    private var direction: Double { end >= start ? 1 : -1 }

    /// `offset`: where in the field the pointer stops (0…1), kept away from the edges so the result is never in doubt.
    public init(from start: Double, to winner: Int, of count: Int, offset: Double, turns: Int = 6,
                clockwise: Bool = true, duration: Double = 5.2, windUp: Double = 0.35) {
        let n = max(count, 1), size = 360 / Double(n)
        let target = -(Double(winner) + min(max(offset, 0.15), 0.85)) * size
        var rest = (target - start).truncatingRemainder(dividingBy: 360)
        if clockwise, rest < 0 { rest += 360 }
        if !clockwise, rest > 0 { rest -= 360 }
        self.start = start
        self.end = start + rest + Double(turns) * (clockwise ? 360 : -360)
        self.duration = duration; self.count = n; self.winner = winner; self.windUp = windUp
    }

    public func angle(at t: Double) -> Double {
        if t <= 0 { return start }
        if t >= duration { return end }
        let back = windUp > 0 ? 9.0 * direction : 0
        if t < windUp { return start - back * sin(t / windUp * .pi / 2) }
        // Speed rises evenly for the first 12 %, then falls off with a long tail.
        let q = (t - windUp) / (duration - windUp), r = 0.12, k = 3.2
        let total = r / 2 + (1 - r) / k
        let way = q < r ? q * q / (2 * r) : r / 2 + (1 - r) / k * (1 - pow(1 - (q - r) / (1 - r), k))
        let from = start - back
        return from + (end - from) * way / total
    }

    /// Degrees per second.
    public func speed(at t: Double) -> Double { (angle(at: t + 0.005) - angle(at: t - 0.005)) / 0.01 }

    /// Tilt of the pointer: every peg between two fields pushes it aside, then it springs back.
    public func pointer(at t: Double) -> Double {
        let v = speed(at: t)
        guard abs(v) > 1, count > 1 else { return 0 }
        let size = 360 / Double(count), a = Self.mod(-angle(at: t), 360).truncatingRemainder(dividingBy: size)
        let past = v > 0 ? size - a : a
        let grip = min(5, size * 0.3)
        let push = past < grip ? past / grip : max(0, 1 - (past - grip) / (grip * 0.8))
        return push * 24 * min(1, abs(v) / 40 + 0.35) * (v > 0 ? 1 : -1)
    }

    /// Field under the pointer.
    public static func field(at angle: Double, of count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(Int(mod(-angle, 360) / (360 / Double(count))), count - 1)
    }

    static func mod(_ a: Double, _ b: Double) -> Double { let r = a.truncatingRemainder(dividingBy: b); return r < 0 ? r + b : r }
}

/// Turning the wheel by hand. Points are relative to its middle, y down; angles in degrees, clockwise.
public enum WheelPush {
    /// Angle between two positions of the hand, the short way round.
    public static func turned(from a: CGVector, to b: CGVector) -> Double {
        atan2(a.dx * b.dy - a.dy * b.dx, a.dx * b.dx + a.dy * b.dy) * 180 / .pi
    }
    /// Which way it spins when let go (true = clockwise); nil = it was only nudged and stays.
    public static func direction(at p: CGVector, velocity v: CGSize, moved: Double) -> Bool? {
        let speed = (p.dx * v.height - p.dy * v.width) / max(p.dx * p.dx + p.dy * p.dy, 400) * 180 / .pi
        if abs(speed) > 90 { return speed > 0 }
        return abs(moved) > 40 ? moved > 0 : nil
    }
}

/// A highlight that runs over a grid, very fast at first, then step by step slower until it stops on the winner.
public struct WheelRun: Equatable, Sendable {
    public let count: Int
    public let winner: Int
    let first: Int
    /// When each step begins; the last one is the winner.
    let onsets: [Double]
    public let duration: Double

    /// The last steps take longer and longer, up to this many seconds.
    static let slowSteps = 14, slowest = 0.42

    public init(to winner: Int, of count: Int, from first: Int = 0) {
        let n = max(count, 1), base = max(2 * n, 48)
        self.count = n; self.winner = min(max(winner, 0), n - 1); self.first = first
        let steps = base + ((self.winner - first - base) % n + n) % n
        let quick = steps - Self.slowSteps, fast = min(0.06, 2.0 / Double(quick))
        var t = 0.0, at = [0.0]
        for _ in 0..<quick { t += fast; at.append(t) }
        let grow = pow(Self.slowest / max(fast, 0.03), 1 / Double(Self.slowSteps))
        var gap = max(fast, 0.03)
        for _ in 0..<Self.slowSteps { gap *= grow; t += gap; at.append(t) }
        onsets = at
        duration = t + 0.55
    }

    private func step(at t: Double) -> Int {
        var lo = 0, hi = onsets.count - 1
        while lo < hi { let m = (lo + hi + 1) / 2; if onsets[m] <= t { lo = m } else { hi = m - 1 } }
        return lo
    }
    /// The one lit now.
    public func index(at t: Double) -> Int { (first + step(at: t)) % count }

    /// How dark `i` is, 0 = lit … 1: it fades after the highlight has moved on.
    public func shade(_ i: Int, at t: Double) -> Double {
        let now = step(at: t), back = ((first + now - i) % count + count) % count
        let start = min(1, max(0, t / 0.25))
        if back == 0 { return 0 }
        guard now - back >= 0 else { return start }
        return min(start, max(0, (t - onsets[now - back + 1]) / 0.2))
    }
}
