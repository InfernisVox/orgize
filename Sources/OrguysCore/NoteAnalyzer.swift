import Foundation

/// A line in a note that looks like something to do.
public struct TaskSuggestion: Identifiable, Hashable, Sendable {
    public var id: String { key }
    public let key: String
    public let line: String
    public var title: String
    public var start: Date?
    public var due: Date?
    public var priority: Priority?
    public var people: [String]
    public var kind: TaskKind?

    public init(key: String, line: String, title: String, start: Date? = nil, due: Date? = nil,
                priority: Priority? = nil, people: [String] = [], kind: TaskKind? = nil) {
        self.key = key; self.line = line; self.title = title; self.start = start; self.due = due
        self.priority = priority; self.people = people; self.kind = kind
    }
}

/// A product mentioned in a note, with one or two category proposals.
public struct ProductSuggestion: Identifiable, Hashable, Sendable {
    public var id: String { key }
    public let key: String
    public let name: String
    public let emoji: String
    public let categories: [String]

    public init(key: String, name: String, emoji: String, categories: [String]) {
        self.key = key; self.name = name; self.emoji = emoji; self.categories = categories
    }
}

public struct NoteAnalysis: Sendable {
    public var tasks: [TaskSuggestion] = []
    public var products: [ProductSuggestion] = []
    public init() {}
}

/// Fast, rule-based recognition (German). Runs on every edit; no network, no model.
public enum NoteAnalyzer {
    static let taskVerbs: Set<String> = [
        "muss", "müssen", "sollte", "sollten", "erledigen", "abgeben", "einreichen", "anrufen", "schreiben",
        "erstellen", "machen", "vorbereiten", "planen", "bauen", "senden", "schicken", "buchen", "kündigen",
        "bezahlen", "überweisen", "überarbeiten", "recherchieren", "testen", "fixen", "klären", "fragen",
        "melden", "beantworten", "organisieren", "reservieren", "abholen", "zurückgeben", "drucken",
        "aufräumen", "reparieren", "fertigstellen", "präsentieren", "designen", "entwerfen", "anpassen",
        "updaten", "aktualisieren", "prüfen", "checken", "lesen", "lernen", "üben", "deadline", "todo", "to-do",
    ]
    static let shoppingCues: [String] = ["kaufen", "einkaufen", "besorgen", "holen", "bestellen", "brauche", "brauchen", "fehlt", "fehlen", "nachkaufen", "einkauf"]
    static let notTaskWords: Set<String> = ["ideen", "notizen", "gedanken", "zusammenfassung", "protokoll", "agenda"]

    public static func analyze(_ text: String, now: Date = Date(), knownPeople: [String] = []) -> NoteAnalysis {
        var result = NoteAnalysis()
        let lines = text.components(separatedBy: .newlines)
        let titleLine = lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?.lowercased() ?? ""
        let shoppingNote = shoppingCues.contains { titleLine.contains($0) } || titleLine.contains("shopping")
        var seenTasks = Set<String>(), seenProducts = Set<String>()

        for (index, raw) in lines.enumerated() {
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            var explicitTask = false
            for prefix in ["- [ ]", "[ ]", "☐", "todo:", "to-do:", "aufgabe:", "task:"] where line.lowercased().hasPrefix(prefix) {
                line = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                explicitTask = true
            }
            if line.lowercased().hasPrefix("- [x]") { continue } // already done
            var bullet = false
            for b in ["- ", "• ", "* ", "– "] where line.hasPrefix(b) {
                line = String(line.dropFirst(b.count)).trimmingCharacters(in: .whitespaces)
                bullet = true
            }
            guard !line.isEmpty else { continue }
            let lower = line.lowercased()
            let words = Catalog.words(lower)
            let isTitle = index == lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })

            // Products
            let found = Catalog.products(in: line)
            let shoppingLine = shoppingCues.contains { lower.contains($0) }
            let productOnly = !found.isEmpty && words.count <= found.count * 2 + 1
            if !found.isEmpty && (shoppingLine || shoppingNote || productOnly) && !isTitle {
                for f in found {
                    let key = "p:" + f.product.name.lowercased()
                    guard seenProducts.insert(key).inserted else { continue }
                    result.products.append(ProductSuggestion(key: key, name: f.product.name, emoji: f.product.emoji,
                                                             categories: Array(f.product.categories.prefix(2))))
                }
                if !explicitTask { continue } // a shopping line is not also a task
            }

            // Tasks
            if isTitle && !explicitTask && lines.count > 1 { continue }
            guard words.count <= 16 else { continue }
            let last = words.last ?? ""
            let infinitiveEnd = words.count >= 2 && words.count <= 9 && (last.hasSuffix("en") || last.hasSuffix("ern") || last.hasSuffix("eln"))
                && line.last.map { $0.isLetter || $0 == "!" } == true
                && !(line.split(separator: " ").last?.first?.isUppercase ?? false)
            let verbCue = words.contains { taskVerbs.contains($0) } || lower.contains("nicht vergessen")
            let dateCue = parseDate(lower, now: now) != nil
            let looksLikeTask = explicitTask || verbCue || infinitiveEnd || (bullet && dateCue) || line.hasSuffix("!")
            guard looksLikeTask, !words.contains(where: { notTaskWords.contains($0) }) else { continue }

            var s = extract(line, now: now, knownPeople: knownPeople)
            guard s.title.count >= 3 else { continue }
            let key = "t:" + s.title.lowercased()
            guard seenTasks.insert(key).inserted else { continue }
            s = TaskSuggestion(key: key, line: raw, title: s.title, start: s.start, due: s.due,
                               priority: s.priority, people: s.people, kind: s.kind)
            result.tasks.append(s)
        }
        return result
    }

    /// Pulls date, priority, people and kind out of a task line and cleans the title.
    static func extract(_ line: String, now: Date, knownPeople: [String]) -> TaskSuggestion {
        var text = line
        let lower = line.lowercased()
        var due: Date?
        if let (date, phrase) = parseDate(lower, now: now) {
            due = date
            if let r = text.range(of: phrase, options: .caseInsensitive) { text.removeSubrange(r) }
        }
        var priority: Priority?
        for (word, p) in [("dringend", Priority.urgent), ("asap", .urgent), ("sofort", .urgent), ("wichtig", .high)] where lower.contains(word) {
            priority = max(priority ?? p, p)
            if let r = text.range(of: word, options: .caseInsensitive) { text.removeSubrange(r) }
        }
        // QuickAdd tokens: ! !! @Name 2w #meilenstein
        let q = QuickAdd.parse(text)
        if let p = q.priority { priority = max(priority ?? p, p) }
        var people = q.people
        for name in knownPeople {
            let first = name.split(separator: " ").first.map(String.init) ?? name
            if lower.range(of: "\\b\(NSRegularExpression.escapedPattern(for: first.lowercased()))\\b", options: .regularExpression) != nil,
               !people.contains(name) { people.append(name) }
        }
        var start: Date?
        if let d = q.durationDays {
            start = Cal.day(now)
            due = due ?? Cal.add(days: d - 1, to: start!)
        }
        var title = q.title
        for filler in ["nicht vergessen", "nicht vergessen:", "todo", "bis", "am", "spätestens"] {
            let t = title.trimmingCharacters(in: CharacterSet(charactersIn: " :,-–")).lowercased()
            if t.hasSuffix(" " + filler) { title = String(title.dropLast(filler.count + 1)) }
        }
        title = title.trimmingCharacters(in: CharacterSet(charactersIn: " :,-–!"))
            .replacingOccurrences(of: "  ", with: " ")
        if let f = title.first { title = f.uppercased() + title.dropFirst() }
        return TaskSuggestion(key: "", line: line, title: title, start: start, due: due,
                              priority: priority, people: people, kind: q.kind)
    }

    static let weekdays = ["montag": 2, "dienstag": 3, "mittwoch": 4, "donnerstag": 5, "freitag": 6, "samstag": 7, "sonntag": 1]

    /// Recognises German date phrases. Returns the date and the matched phrase.
    public static func parseDate(_ lower: String, now: Date) -> (Date, String)? {
        let today = Cal.day(now)
        func find(_ pattern: String) -> (String, [String])? {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)) else { return nil }
            var groups: [String] = []
            for i in 0..<m.numberOfRanges {
                if let r = Range(m.range(at: i), in: lower) { groups.append(String(lower[r])) } else { groups.append("") }
            }
            return (groups[0], groups)
        }
        let prefix = "(?:(?:bis|am|ab|zum|spätestens)\\s+)?"
        if let (p, g) = find(prefix + "(\\d{1,2})\\.(\\d{1,2})\\.(\\d{2,4})?") {
            let day = Int(g[1]) ?? 1, month = Int(g[2]) ?? 1
            var year = Int(g[3]) ?? Cal.shared.component(.year, from: now)
            if year < 100 { year += 2000 }
            if var d = Cal.shared.date(from: DateComponents(year: year, month: month, day: day)) {
                if g[3].isEmpty && d < Cal.add(days: -30, to: today) { d = Cal.shared.date(byAdding: .year, value: 1, to: d) ?? d }
                return (d, p)
            }
        }
        if let (p, _) = find(prefix + "übermorgen") { return (Cal.add(days: 2, to: today), p) }
        if let (p, _) = find(prefix + "morgen") { return (Cal.add(days: 1, to: today), p) }
        if let (p, _) = find(prefix + "heute") { return (today, p) }
        if let (p, g) = find("in (\\d{1,2}) (tagen|tag|wochen|woche)") {
            let n = Int(g[1]) ?? 1
            return (Cal.add(days: g[2].hasPrefix("woche") ? n * 7 : n, to: today), p)
        }
        if let (p, _) = find("(?:bis )?(?:ende der woche|diese woche|dieser woche)") {
            return (Cal.add(days: 4, to: Cal.week(containing: now).start), p) // Friday
        }
        if let (p, _) = find("(?:bis )?nächste(?:n|r)? woche") {
            return (Cal.add(days: 11, to: Cal.week(containing: now).start), p) // Friday next week
        }
        if let (p, g) = find(prefix + "(?:nächsten |kommenden )?(montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag)") {
            let target = weekdays[g[1]] ?? 2
            var d = Cal.add(days: 1, to: today)
            while Cal.shared.component(.weekday, from: d) != target { d = Cal.add(days: 1, to: d) }
            return (d, p)
        }
        return nil
    }

    /// Turns a quick note into a titled note. Nothing is dropped: lines that already carry a list marker
    /// (quick-note shortcuts "• ", "☐ ", "☑ ", "▎ ", "→") keep their meaning, plain lines become bullet points
    /// (split into sentences only at ". " / "; ", so decimals and URLs stay whole).
    public static func bulletize(_ text: String, title: String) -> String {
        var out: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("☐ ") || line.hasPrefix("☑ ") || line.hasPrefix("- [ ] ") || line.hasPrefix("- [x] ") {
                out.append(line); continue
            }
            if line.hasPrefix("──") { out.append("---"); continue }
            if line.hasPrefix("▎ ") { out.append("> " + line.dropFirst(2)); continue }
            var body = line
            for b in ["- ", "• ", "* "] where body.hasPrefix(b) { body = String(body.dropFirst(b.count)); break }
            var parts: [String] = []
            var cur = ""
            let chars = Array(body)
            for (i, c) in chars.enumerated() {
                cur.append(c)
                if (c == "." || c == ";"), i + 1 < chars.count, chars[i + 1] == " " {
                    parts.append(cur); cur = ""
                }
            }
            parts.append(cur)
            for part in parts {
                var p = part.trimmingCharacters(in: .whitespaces)
                if p.hasSuffix(";") || p.hasSuffix(".") { p.removeLast() }
                if p.isEmpty { continue }
                if let f = p.first { p = f.uppercased() + p.dropFirst() }
                out.append("- " + p)
            }
        }
        return ([title, ""] + out).joined(separator: "\n")
    }
}
