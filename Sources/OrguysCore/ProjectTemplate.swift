import Foundation

/// A whole project to start again: tasks, subtasks, dependencies, frames and dates counted from its first day.
/// (`TaskPreset` is the small sibling: a few steps dropped into an existing board.)
public struct ProjectTemplate: Codable, Identifiable, Hashable, Sendable {
    public struct Item: Codable, Hashable, Sendable {
        /// The task as it will be created. Dates, links to other tasks and everything that belongs to the old run are
        /// taken out; the fields below replace them.
        public var task: TaskItem
        /// First and last day, counted from the first day of the project.
        public var startDay: Int?
        public var endDay: Int?
        /// Planned time: day, minutes after midnight, length.
        public var slotDay: Int?
        public var slotMinute: Int?
        public var slotLength: Int?
        public var parent: Int?
        public var group: Int?
    }
    public struct Link: Codable, Hashable, Sendable { public var from: Int; public var to: Int }

    public var id: UUID
    public var name: String
    public var colorIndex: Int
    public var googleColorID: String?
    public var reviewDays: Int?
    public var items: [Item]
    public var links: [Link]
    public var groups: [String]
    public var createdAt: Date

    /// Days from the first to the last date, nil when nothing is dated.
    public var totalDays: Int? {
        items.compactMap { [$0.startDay, $0.endDay].compactMap { $0 }.max() }.max().map { $0 + 1 }
    }

    /// `people`: keep who is assigned. Files are not copied: a file belongs to one task.
    public init(name: String, from project: Project, in d: AppData, people: Bool = true, now: Date = Date()) {
        // Finished rounds of a repeating task ("Wochenbericht" from the last ten weeks) are not part of the plan.
        let repeating = Set(d.tasks.filter { $0.projectID == project.id && $0.recurrence != nil }.map(\.title))
        var old = Set(d.tasks.filter { $0.projectID == project.id && $0.isDone && $0.archivedAt != nil && $0.recurrence == nil && repeating.contains($0.title) }.map(\.id))
        while true {
            let more = d.tasks.filter { t in !old.contains(t.id) && t.parentID.map(old.contains) == true }.map(\.id)
            if more.isEmpty { break }
            old.formUnion(more)
        }
        let tasks = d.tasks.filter { $0.projectID == project.id && !old.contains($0.id) }.sorted { ($0.sortIndex, $0.createdAt) < ($1.sortIndex, $1.createdAt) }
        let index = Dictionary(tasks.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let first = tasks.compactMap { [$0.interval?.start, $0.slot.map { Cal.day($0.start) }].compactMap { $0 }.min() }.min()
        let frames = d.groups.filter { g in tasks.contains { $0.groupID == g.id } }
        func day(_ x: Date?) -> Int? { x.flatMap { x in first.map { Cal.days(from: $0, to: x) } } }
        id = UUID(); self.name = name
        colorIndex = project.colorIndex; googleColorID = project.googleColorID; reviewDays = project.reviewDays
        createdAt = now
        groups = frames.map(\.name)
        links = d.dependencies.compactMap { x in index[x.from].flatMap { f in index[x.to].map { Link(from: f, to: $0) } } }
        items = tasks.map { old in
            var t = TaskItem(title: old.title, notes: old.notes, kind: old.kind, priority: old.priority, position: old.position,
                             estimateHours: old.estimateHours, people: people ? old.people : [], exportToCalendar: old.exportToCalendar,
                             createdAt: now, sortIndex: old.sortIndex)
            t.summary = old.summary; t.links = old.links; t.googleColorID = old.googleColorID
            t.recurrence = old.recurrence; t.isSomeday = old.isSomeday
            t.checklist = old.checklist?.map { ChecklistItem(title: $0.title) }
            let i = old.interval
            return Item(task: t, startDay: day(i?.start), endDay: day(i?.end),
                        slotDay: day(old.slot.map { Cal.day($0.start) }),
                        slotMinute: old.slot.map { Cal.shared.component(.hour, from: $0.start) * 60 + Cal.shared.component(.minute, from: $0.start) },
                        slotLength: old.slot?.minutes,
                        parent: old.parentID.flatMap { index[$0] },
                        group: old.groupID.flatMap { g in frames.firstIndex { $0.id == g } })
        }
    }

    public struct Copy: Sendable {
        public var project: Project
        public var tasks: [TaskItem]
        public var dependencies: [Dependency]
        public var groups: [TaskGroup]
    }

    /// A fresh project. `start` = its first day (nil: without dates). People no longer in the list are left out.
    public func make(name: String, start: Date?, colorIndex: Int? = nil, sortIndex: Int = 0, people: Set<UUID>? = nil, now: Date = Date()) -> Copy {
        var p = Project(name: name, colorIndex: colorIndex ?? self.colorIndex, createdAt: now)
        p.reviewDays = reviewDays
        let frames = groups.map { TaskGroup(name: $0) }
        let ids = items.map { _ in UUID() }
        let first = start.map { Cal.day($0) }
        func date(_ n: Int?) -> Date? { n.flatMap { n in first.map { Cal.add(days: n, to: $0) } } }
        let tasks = items.enumerated().map { i, item -> TaskItem in
            var t = item.task
            t.id = ids[i]
            t.projectID = p.id
            t.createdAt = now
            t.sortIndex = sortIndex + i
            t.parentID = item.parent.flatMap { ids.indices.contains($0) && $0 != i ? ids[$0] : nil }
            t.groupID = item.group.flatMap { frames.indices.contains($0) ? frames[$0].id : nil }
            t.start = date(item.startDay); t.end = date(item.endDay)
            if let day = date(item.slotDay), let m = item.slotMinute, let n = item.slotLength,
               let at = Cal.shared.date(bySettingHour: min(max(m, 0), 1439) / 60, minute: min(max(m, 0), 1439) % 60, second: 0, of: day) {
                t.slot = TimeSlot(start: at, minutes: n)
            }
            if let people { t.people = t.people.filter(people.contains) }
            return t
        }
        let deps = links.compactMap { l in
            ids.indices.contains(l.from) && ids.indices.contains(l.to) && l.from != l.to ? Dependency(from: ids[l.from], to: ids[l.to]) : nil
        }
        return Copy(project: p, tasks: tasks, dependencies: deps, groups: frames)
    }
}
