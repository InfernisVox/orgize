import Foundation

/// A task distilled from free speech (Siri dictation): short title, the important details
/// as bullet points, dates, priority, people, project and optional subtasks.
public struct VoiceTask: Codable, Hashable, Sendable {
    public var title: String
    public var notes: [String]
    public var start: Date?
    public var due: Date?
    public var priority: Priority?
    public var people: [String]
    public var projectName: String?
    public var subtasks: [String]
    /// Meilenstein, Termin … ("#meilenstein"); nil = normal task.
    public var kind: TaskKind? = nil
    public var recurrence: Recurrence? = nil
    /// "irgendwann": no date, kept out of the way.
    public var someday: Bool? = nil
    /// Time of day in minutes ("um 15 Uhr" = 900). The same time also stands in `notes` as `clockNote`.
    public var clock: Int? = nil
    public static func clockNote(_ m: Int) -> String { String(format: "um %02d:%02d Uhr", m / 60, m % 60) }

    public init(title: String, notes: [String] = [], start: Date? = nil, due: Date? = nil, priority: Priority? = nil,
                people: [String] = [], projectName: String? = nil, subtasks: [String] = []) {
        self.title = title; self.notes = notes; self.start = start; self.due = due; self.priority = priority
        self.people = people; self.projectName = projectName; self.subtasks = subtasks
    }
}

/// Rule-based extraction (always available, runs offline). The on-device model can refine it.
public enum VoiceTaskParser {
    /// Spoken filler that carries no information.
    static let fillers = [
        "äh", "ähm", "öhm", "hm", "hmm", "also", "halt", "irgendwie", "quasi", "sozusagen", "eigentlich", "genau", "ja",
        "okay", "ok", "naja", "na ja", "bitte", "mal", "einfach", "eben",
    ]
    /// Phrases that introduce the task ("Ich muss …", "Erinnere mich daran, …").
    static let leadIns = [
        "erinnere mich daran, dass ich", "erinnere mich daran", "erinnere mich", "neue aufgabe", "neue task", "aufgabe",
        "ich muss noch", "ich muss", "ich sollte noch", "ich sollte", "ich will noch", "ich will", "ich möchte", "ich wollte",
        "wir müssen", "wir sollten", "es geht darum, dass", "es geht darum", "und zwar", "trag ein, dass", "trag ein",
        "schreib auf, dass", "schreib auf", "notiere", "denk daran", "nicht vergessen",
    ]
    static let subtaskMarkers = ["erstens", "zweitens", "drittens", "viertens", "zuerst", "danach", "dann noch", "außerdem muss",
                                 "und dann", "als nächstes", "schließlich"]

    public static func parse(_ raw: String, now: Date = Date(), knownPeople: [String] = [], projects: [String] = []) -> VoiceTask {
        let text = clean(raw)
        let lower = text.lowercased()
        let sentences = splitSentences(text)
        // One short sentence ("Kekse vor Weihnachten einpacken"): the typed-task parser reads it best.
        if sentences.count <= 1 && text.count <= 160 {
            return TypedTaskParser.parse(text, now: now, knownPeople: knownPeople, projects: projects)
        }

        // Dates / priority / people from the whole utterance.
        var due: Date?, start: Date?
        if let (d, _) = NoteAnalyzer.parseDate(lower, now: now) { due = d }
        if let r = lower.range(of: #"ab (?:dem )?(\d{1,2}\.\d{1,2}\.|morgen|übermorgen|montag|dienstag|mittwoch|donnerstag|freitag)"#,
                               options: .regularExpression),
           let (d, _) = NoteAnalyzer.parseDate(String(lower[r]).replacingOccurrences(of: "ab ", with: ""), now: now) {
            start = d
            if due == d { due = nil }
            if let rest = NoteAnalyzer.parseDate(String(lower[r.upperBound...]), now: now)?.0, rest > d { due = rest }
        }
        var priority: Priority?
        for (w, p) in [("sehr dringend", Priority.urgent), ("dringend", .urgent), ("asap", .urgent), ("sofort", .urgent),
                       ("so schnell wie möglich", .urgent), ("eilt", .urgent), ("hohe priorität", .high), ("wichtig", .high),
                       ("unwichtig", .low), ("keine eile", .low), ("irgendwann", .low)] where lower.contains(w) {
            priority = priority.map { max($0, p) } ?? p
            if p == .low && w != "irgendwann" { priority = .low; break }
        }
        var people: [String] = []
        for name in knownPeople {
            let first = (name.split(separator: " ").first.map(String.init) ?? name).lowercased()
            if lower.range(of: "\\b\(NSRegularExpression.escapedPattern(for: first))\\b", options: .regularExpression) != nil {
                people.append(name)
            }
        }
        var project: String?
        for p in projects.sorted(by: { $0.count > $1.count }) where lower.contains(p.lowercased()) { project = p; break }

        // Subtasks: enumerations ("erstens …, zweitens …") or explicit lists.
        var subtasks: [String] = []
        for s in sentences {
            let l = s.lowercased()
            if let m = subtaskMarkers.first(where: { l.hasPrefix($0) }) {
                let body = String(s.dropFirst(m.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,:"))
                let t = shortTitle(body, maxWords: 7)
                if t.split(separator: " ").count >= 2 { subtasks.append(t) }
            }
        }

        // Title: the first sentence that says what to do, cut down to a few words.
        let titleSource = sentences.first { s in
            let l = s.lowercased()
            return !subtaskMarkers.contains { l.hasPrefix($0) } && s.split(separator: " ").count >= 2
        } ?? sentences.first ?? text
        let title = shortTitle(titleSource, maxWords: 8)

        // Notes: the remaining informative sentences, shortened, without dates already captured.
        var notes: [String] = []
        for s in sentences where s != titleSource {
            let l = s.lowercased()
            if subtaskMarkers.contains(where: { l.hasPrefix($0) }) { continue }
            var n = stripLeadIn(s)
            n = n.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
            guard n.split(separator: " ").count >= 3 else { continue }
            if n.count > 140 { n = String(n.prefix(137)).trimmingCharacters(in: .whitespaces) + "…" }
            if let f = n.first { n = f.uppercased() + n.dropFirst() }
            if !notes.contains(n) { notes.append(n) }
        }
        // Longer dictation: what the sentence rules missed (holidays, months, "für Dominik") comes from the typed parser.
        let typed = TypedTaskParser.parse(text, now: now, knownPeople: knownPeople, projects: projects)
        if due == nil && start == nil { due = typed.due; start = typed.start }
        for p in typed.people where !people.contains(p) { people.append(p) }
        return VoiceTask(title: title, notes: Array(notes.prefix(6)), start: start, due: due, priority: priority ?? typed.priority,
                         people: people, projectName: project ?? typed.projectName, subtasks: Array(subtasks.prefix(8)))
    }

    // MARK: Helpers

    static func clean(_ s: String) -> String {
        var t = " " + s.replacingOccurrences(of: "\n", with: ". ") + " "
        for f in fillers.sorted(by: { $0.count > $1.count }) {
            t = t.replacingOccurrences(of: "\\b\(NSRegularExpression.escapedPattern(for: f))\\b[,]?",
                                       with: "", options: [.regularExpression, .caseInsensitive])
        }
        return t.replacingOccurrences(of: #"\s+([,.!?])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"^[\s,.]+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static func splitSentences(_ t: String) -> [String] {
        var out: [String] = []
        for part in t.components(separatedBy: CharacterSet(charactersIn: ".!?;")) {
            // Long spoken run-ons: also split on ", und " / ", aber ".
            for sub in part.components(separatedBy: ", und dann ") + [] {
                let s = sub.trimmingCharacters(in: .whitespaces)
                if !s.isEmpty { out.append(s) }
            }
        }
        return out
    }

    static func stripLeadIn(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        var changed = true
        while changed {
            changed = false
            for l in leadIns.sorted(by: { $0.count > $1.count }) where t.lowercased().hasPrefix(l) {
                t = String(t.dropFirst(l.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,:"))
                changed = true
            }
        }
        return t
    }

    /// "Ich muss bis Freitag unbedingt noch die Folien für die Präsentation vorbereiten, weil …"
    /// → "Folien für die Präsentation vorbereiten".
    static func shortTitle(_ s: String, maxWords: Int) -> String {
        var t = stripLeadIn(s)
        // Drop reasons / side clauses.
        for sep in [", weil ", ", da ", ", damit ", ", dass ", ", sodass ", " weil ", ", aber ", ", denn "] {
            if let r = t.range(of: sep, options: .caseInsensitive) { t = String(t[..<r.lowerBound]) }
        }
        // Remove the date phrase and intensifiers.
        if let (_, phrase) = NoteAnalyzer.parseDate(t.lowercased(), now: Date()),
           let r = t.range(of: phrase, options: .caseInsensitive) { t.removeSubrange(r) }
        for w in ["unbedingt", "noch", "dringend", "sehr", "wichtig", "sofort", "auf jeden fall", "möglichst", "heute noch"] {
            t = t.replacingOccurrences(of: "\\b\(w)\\b", with: "", options: [.regularExpression, .caseInsensitive])
        }
        t = t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.:;-"))
        // "dass ich die Folien vorbereite" → keep as is; drop a leading "dass ich".
        for p in ["dass ich ", "dass wir ", "ich ", "wir "] where t.lowercased().hasPrefix(p) { t = String(t.dropFirst(p.count)) }
        var words = t.split(separator: " ").map(String.init)
        if words.count > 2, ["die", "der", "das", "den", "dem", "ein", "eine", "einen"].contains(words[0].lowercased()) {
            words.removeFirst()
        }
        if words.count > maxWords {
            // German verb-final: keep the last word (the verb) when cutting.
            let last = words.last!
            words = Array(words.prefix(maxWords - 1)) + [last]
        }
        var title = words.joined(separator: " ")
        if let f = title.first { title = f.uppercased() + title.dropFirst() }
        return title.isEmpty ? "Neue Aufgabe" : title
    }
}

public extension AppData {
    /// Adds a dictated task (plus subtasks) to a project. Returns the new task's id.
    @discardableResult
    mutating func insert(_ v: VoiceTask, projectID: UUID?, at position: Point) -> UUID {
        if projects.isEmpty { projects = [Project(name: "Mein Projekt", colorIndex: 0)] }
        let pid = projects.first { $0.name.caseInsensitiveCompare(v.projectName ?? "") == .orderedSame }?.id
            ?? projectID.flatMap { id in projects.contains { $0.id == id } ? id : nil } ?? projects[0].id
        // Known names only; unknown ones wait for the user's answer (Siri and the iPhone can't ask).
        let resolved = resolvePeople(v.people)
        let personIDs = resolved.ids
        let order = (tasks.map(\.sortIndex).max() ?? 0) + 1
        var t = TaskItem(title: v.title, notes: v.notes.map { "– " + $0 }.joined(separator: "\n"), kind: v.kind ?? .task,
                         priority: v.priority ?? .normal, position: BoardLayout.snap(position),
                         start: v.start ?? v.due.map { min(Cal.day(Date()), $0) }, end: v.due ?? v.start,
                         people: personIDs)
        t.sortIndex = order
        t.projectID = pid
        if !resolved.pending.isEmpty { t.pendingPeople = resolved.pending }
        tasks.append(t)
        for (i, s) in v.subtasks.enumerated() {
            var c = TaskItem(title: s, parentID: t.id,
                             position: BoardLayout.snap(Point(x: position.x + Double(i) * 288, y: position.y + 240)))
            c.projectID = pid
            c.sortIndex = order + i + 1
            tasks.append(c)
        }
        return t.id
    }
}
