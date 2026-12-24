import Foundation

/// Nodes copied on the board with ⌘C, with the connections between them.
public struct TaskClip: Codable, Sendable {
    public static let pasteboardType = "de.orgize.tasks"
    public var tasks: [TaskItem]
    public var dependencies: [Dependency]

    /// nil when none of the ids is a task.
    public init?(ids: Set<UUID>, in data: AppData) {
        tasks = data.tasks.filter { ids.contains($0.id) }
        dependencies = data.dependencies.filter { ids.contains($0.from) && ids.contains($0.to) }
        if tasks.isEmpty { return nil }
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
    /// Other apps can put anything on the pasteboard under this type: size and count are limited.
    public static func decode(_ d: Data) -> TaskClip? {
        guard d.count <= 4 * 1024 * 1024, let c = try? JSONDecoder().decode(TaskClip.self, from: d), c.tasks.count <= 1000 else { return nil }
        return c
    }

    /// Fresh copies with the same arrangement, the top left one at `origin`. Parents and dependencies inside the
    /// clip are kept; links to anything outside it (Google event, note, frame, focus) are not.
    public func pasted(at origin: Point, projectID: UUID?, sortIndex: Int, people: Set<UUID>) -> ([TaskItem], [Dependency]) {
        let map = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, UUID()) })
        let x0 = tasks.map(\.position.x).min() ?? 0, y0 = tasks.map(\.position.y).min() ?? 0
        let copies = tasks.enumerated().map { i, old -> TaskItem in
            var t = old
            t.id = map[old.id]!
            t.parentID = old.parentID.flatMap { map[$0] }
            t.position = Point(x: origin.x + old.position.x - x0, y: origin.y + old.position.y - y0)
            t.projectID = projectID
            t.sortIndex = sortIndex + i
            t.people = old.people.filter(people.contains)
            t.createdAt = Date()
            t.googleEventID = nil; t.exportedFingerprint = nil; t.sourceEventID = nil
            t.noteID = nil; t.groupID = nil; t.isFocus = false
            t.archivedAt = nil; t.unarchivedAt = nil
            return t
        }
        let deps = dependencies.compactMap { d in
            map[d.from].flatMap { f in map[d.to].map { Dependency(from: f, to: $0) } }
        }
        return (copies, deps)
    }
}
