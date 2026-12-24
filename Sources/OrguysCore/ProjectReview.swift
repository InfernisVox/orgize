import Foundation

/// "Rückblick": every project is looked through at a fixed interval, so nothing in it is forgotten.
public extension Project {
    static let defaultReviewDays = 7
    /// Day of the next review; nil = this project is never reviewed.
    var nextReview: Date? {
        let days = reviewDays ?? Self.defaultReviewDays
        return days > 0 ? Cal.add(days: days, to: Cal.day(reviewedAt ?? createdAt)) : nil
    }
}

public struct ProjectReview: Sendable {
    /// Since the last review (or the project's start).
    public var done: [TaskItem] = []
    public var overdue: [TaskItem] = []
    /// Due until the next review.
    public var next: [TaskItem] = []
    /// Open without a date, neither waiting nor "Irgendwann".
    public var undated: [TaskItem] = []
    public var waiting: [TaskItem] = []
    public var someday: [TaskItem] = []
    public var openCount = 0
    /// Nothing dated from today on: the project has come to a standstill (or is finished).
    public var isStalled: Bool { openCount > 0 && next.isEmpty && !hasLater }
    var hasLater = false

    /// Projects whose review is due, the longest waiting first. Projects without a single open task only count while
    /// something was finished since the last look; empty ones never do.
    public static func due(in d: AppData, now: Date = Date()) -> [Project] {
        let today = Cal.day(now)
        let byProject = Dictionary(grouping: d.tasks.filter { $0.archivedAt == nil }, by: \.projectID)
        return d.projects.filter { p in
            guard let next = p.nextReview, next <= today, let tasks = byProject[p.id] else { return false }
            return tasks.contains { !$0.isDone || ($0.completedAt ?? .distantPast) > (p.reviewedAt ?? p.createdAt) }
        }
        .sorted { ($0.nextReview!, $0.name) < ($1.nextReview!, $1.name) }
    }

    public init(_ p: Project, planner: Planner, now: Date = Date()) {
        let today = Cal.day(now), since = p.reviewedAt ?? p.createdAt
        let horizon = Cal.add(days: max(p.reviewDays ?? Project.defaultReviewDays, 1), to: today)
        for t in planner.data.tasks where t.projectID == p.id && t.kind != .phase {
            if t.isDone {
                if let c = t.completedAt, c > since { done.append(t) }
                continue
            }
            guard t.archivedAt == nil else { continue }
            openCount += 1
            if t.isSomeday == true { someday.append(t); continue }
            if let end = t.interval?.end {
                if end < today { overdue.append(t) } else if end <= horizon { next.append(t) } else { hasLater = true }
            } else if planner.isBlocked(t.id) { waiting.append(t) }
            // A task with dated subtasks is planned through them.
            else if !planner.descendants(of: t.id).contains(where: { !$0.isDone && $0.interval != nil }) { undated.append(t) }
        }
        done.sort { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        let byEnd: (TaskItem, TaskItem) -> Bool = { ($0.interval?.end ?? .distantFuture, $0.sortIndex) < ($1.interval?.end ?? .distantFuture, $1.sortIndex) }
        overdue.sort(by: byEnd); next.sort(by: byEnd)
        undated.sort { ($1.priority, $0.sortIndex) < ($0.priority, $1.sortIndex) }
    }
}
