import Foundation

/// Names heard in a dictation, compared with the people list before anything is saved.
public enum PeopleMatch {
    public enum Result: Equatable, Sendable {
        /// Same name (ignoring case), or the first name of a known full name.
        case known(UUID)
        /// Not in the list; `similar` is a known person whose name is close (speech often mishears names).
        case unknown(similar: UUID?)
    }

    public static func match(_ name: String, in people: [Person]) -> Result {
        let n = normalized(name)
        guard !n.isEmpty else { return .unknown(similar: nil) }
        if let p = people.first(where: { normalized($0.name) == n }) { return .known(p.id) }
        // "Anna" for "Anna Weber" — only when exactly one person has that first name.
        let byFirst = people.filter { normalized($0.name).split(separator: " ").first.map(String.init) == n }
        if byFirst.count == 1 { return .known(byFirst[0].id) }
        // Close names: "Kilian" ↔ "Kili", "Dominic" ↔ "Dominik". The closest one is offered, never taken silently.
        let scored = people.compactMap { p -> (Person, Int)? in
            let full = normalized(p.name)
            let first = full.split(separator: " ").first.map(String.init) ?? full
            let d = min(distance(n, full), distance(n, first))
            let prefix = min(n.count, first.count) >= 3 && (n.hasPrefix(first) || first.hasPrefix(n))
            let limit = max(1, min(n.count, first.count) / 4)
            return (d <= limit || prefix) ? (p, prefix ? 0 : d) : nil
        }
        return .unknown(similar: scored.min { $0.1 < $1.1 }?.0.id)
    }

    /// Names (as spelled in the dictation) that are not in the list, each once, in order.
    public static func unknownNames(_ names: [String], in people: [Person]) -> [String] {
        var seen: Set<String> = []
        return names.filter { n in
            guard case .unknown = match(n, in: people) else { return false }
            return seen.insert(normalized(n)).inserted
        }
    }

    public static func normalized(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Levenshtein distance (names are short).
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count), cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }
}

/// What the user decided for a name that is not in the people list.
public enum NameChoice: Hashable, Sendable {
    /// It is this person (e.g. a misheard "Kili").
    case person(UUID)
    /// Add it to the people list.
    case create
    /// Don't add it; the name is kept in the task's notes.
    case skip
}

public extension AppData {
    /// Turns names into people. Known names are matched; unknown ones follow `choices` and,
    /// without a choice, are returned as `pending` — nobody is ever added without being asked.
    mutating func resolvePeople(_ names: [String], choices: [String: NameChoice] = [:])
        -> (ids: [UUID], pending: [String], skipped: [String]) {
        var ids: [UUID] = [], pending: [String] = [], skipped: [String] = []
        for raw in names {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let id: UUID?
            if case .known(let k) = PeopleMatch.match(name, in: people) {
                id = k
            } else {
                switch choices[PeopleMatch.normalized(name)] {
                case .person(let p) where people.contains(where: { $0.id == p }): id = p
                case .create: id = addPerson(named: name)
                case .skip: id = nil; if !skipped.contains(name) { skipped.append(name) }
                default: id = nil; if !pending.contains(where: { PeopleMatch.normalized($0) == PeopleMatch.normalized(name) }) { pending.append(name) }
                }
            }
            if let id, !ids.contains(id) { ids.append(id) }
        }
        return (ids, pending, skipped)
    }

    /// Adds a person, or returns the one that already has this name (names are unique). Nil for an empty name.
    @discardableResult
    mutating func addPerson(named raw: String) -> UUID? {
        let name = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Person.maxNameLength))
        guard !name.isEmpty else { return nil }
        if let p = people.first(where: { PeopleMatch.normalized($0.name) == PeopleMatch.normalized(name) }) { return p.id }
        let used = Set(people.map(\.colorIndex))
        let p = Person(name: name, colorIndex: (0...people.count).first { !used.contains($0) } ?? people.count)
        people.append(p)
        return p.id
    }

    /// The user answered for a pending name: every task waiting on that name gets the same answer.
    mutating func answerPendingName(_ name: String, _ choice: NameChoice) {
        let key = PeopleMatch.normalized(name)
        // The spelling as it was heard, not as the caller passed it.
        let spelled = tasks.lazy.compactMap { $0.pendingPeople?.first { PeopleMatch.normalized($0) == key } }.first ?? name
        let target: UUID?
        switch choice {
        case .create: target = addPerson(named: spelled)
        case .person(let p): target = people.contains { $0.id == p } ? p : nil
        case .skip: target = nil
        }
        for i in tasks.indices {
            guard let list = tasks[i].pendingPeople, list.contains(where: { PeopleMatch.normalized($0) == key }) else { continue }
            let rest = list.filter { PeopleMatch.normalized($0) != key }
            tasks[i].pendingPeople = rest.isEmpty ? nil : rest
            if let target {
                if !tasks[i].people.contains(target) { tasks[i].people.append(target) }
            } else {
                tasks[i].notes = TaskItem.noteNamed(name, to: tasks[i].notes)
            }
        }
    }
}

public extension Person {
    /// Longest name kept (dictation can produce run-on text).
    static let maxNameLength = 60
}

public extension TaskItem {
    /// Keeps a name that was not added as a person in the notes, so it isn't lost.
    static func noteNamed(_ name: String, to notes: String) -> String {
        let line = "– Genannt: \(name)"
        guard !notes.contains(line) else { return notes }
        return notes.isEmpty ? line : notes + "\n" + line
    }
}
