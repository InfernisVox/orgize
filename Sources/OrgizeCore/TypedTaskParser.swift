import Foundation

/// Short typed tasks (Spotlight "org", quick entry): pulls out time frame, importance, people and project,
/// the rest is the task.
///   "Folien fertig machen bis Fr !! mit Anna #Website" → title "Folien fertig machen", due Friday, high, Anna, Website
///   "Angebot schreiben nächste Woche wichtig @Ben"      → due next week, high, Ben
///   "Umzug planen 3.1.–10.1."                            → start 3 Jan, due 10 Jan
public enum TypedTaskParser {
    static let weekdays: [(String, Int)] = [
        ("montag", 2), ("mo", 2), ("dienstag", 3), ("di", 3), ("mittwoch", 4), ("mi", 4), ("donnerstag", 5), ("do", 5),
        ("freitag", 6), ("fr", 6), ("samstag", 7), ("sa", 7), ("sonntag", 1), ("so", 1),
    ]

    public static func parse(_ raw: String, now: Date = Date(), knownPeople: [String] = [], projects: [String] = []) -> VoiceTask {
        var text = " " + raw.trimmingCharacters(in: .whitespacesAndNewlines) + " "
        let today = Cal.day(now)

        func take(_ pattern: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let r = Range(m.range, in: text) else { return nil }
            let groups = (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
            text.replaceSubrange(r, with: " ")
            return groups
        }

        // Importance
        var priority: Priority?
        if take(#"(?<=\s)!!!(?=\s)"#) != nil || take(#"\b(sehr dringend|dringend|asap|sofort|eilt|p1)\b"#) != nil { priority = .urgent }
        if priority == nil, take(#"(?<=\s)!!?(?=\s)"#) != nil || take(#"\b(sehr wichtig|wichtig|hohe prio(rität)?|prio|p2)\b"#) != nil { priority = .high }
        if priority == nil, take(#"\b(unwichtig|keine eile|irgendwann|p4)\b"#) != nil { priority = .low }
        // Trailing "!" glued to a word ("anrufen!")
        if priority == nil, text.trimmingCharacters(in: .whitespaces).hasSuffix("!") { priority = .high }
        text = text.replacingOccurrences(of: "!", with: " ")

        // Project: #Name (matches a known project by prefix)
        var project: String?
        if let g = take(#"#([\p{L}\d_-]+)"#) {
            let p = g[1].lowercased()
            project = projects.first { $0.lowercased() == p } ?? projects.first { $0.lowercased().hasPrefix(p) }
                ?? projects.first { $0.lowercased().replacingOccurrences(of: " ", with: "").hasPrefix(p) } ?? g[1]
        }

        // People: @Name, "mit Anna (und Ben)", or a known first name anywhere
        var people: [String] = []
        func addPerson(_ n: String) {
            let name = knownPeople.first { $0.lowercased() == n.lowercased() || $0.lowercased().hasPrefix(n.lowercased() + " ") } ?? n
            if !people.contains(name) { people.append(name) }
        }
        while let g = take(#"@([\p{L}][\p{L}\d_-]*)"#) { addPerson(g[1]) }
        if let g = take(#"\bmit\s+(\p{Lu}[\p{L}-]+)(?:\s*(?:,|und|&)\s*(\p{Lu}[\p{L}-]+))*"#) {
            for n in g[0].replacingOccurrences(of: #"(?i)^\s*mit\s+"#, with: "", options: .regularExpression)
                .components(separatedBy: CharacterSet(charactersIn: ",&")).flatMap({ $0.components(separatedBy: " und ") }) {
                let t = n.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { addPerson(t) }
            }
        }
        for name in knownPeople where !people.contains(name) {
            let first = name.split(separator: " ").first.map(String.init) ?? name
            if take(#"\b"# + NSRegularExpression.escapedPattern(for: first) + #"\b"#) != nil { people.append(name) }
        }

        // Time frame
        var start: Date?, due: Date?
        func date(_ d: String, _ m: String, _ y: String) -> Date? {
            var c = Cal.shared.dateComponents([.year], from: today)
            c.day = Int(d); c.month = Int(m)
            if !y.isEmpty, let yy = Int(y) { c.year = yy < 100 ? 2000 + yy : yy }
            guard var dt = Cal.shared.date(from: c) else { return nil }
            if y.isEmpty, dt < Cal.add(days: -30, to: today) { dt = Cal.shared.date(byAdding: .year, value: 1, to: dt) ?? dt }
            return Cal.day(dt)
        }
        func weekday(_ w: String, next: Bool) -> Date? {
            guard let target = weekdays.first(where: { $0.0 == w.lowercased() })?.1 else { return nil }
            let cur = Cal.shared.component(.weekday, from: today)
            var diff = (target - cur + 7) % 7
            if diff == 0 { diff = 7 }
            return Cal.add(days: diff + (next ? 7 : 0), to: today)
        }
        let wd = weekdays.map(\.0).joined(separator: "|")
        if let g = take(#"\b(?:vom\s+|von\s+|ab\s+)?(\d{1,2})\.(\d{1,2})\.(\d{2,4})?\s*(?:-|–|bis)\s*(\d{1,2})\.(\d{1,2})\.(\d{2,4})?"#) {
            start = date(g[1], g[2], g[3]); due = date(g[4], g[5], g[6])
        } else if let g = take(#"\b(?:bis|zum|am|ab|spätestens)?\s*(\d{1,2})\.(\d{1,2})\.(\d{2,4})?"#) {
            let d = date(g[1], g[2], g[3])
            if g[0].lowercased().contains("ab") { start = d } else { due = d }
        }
        if due == nil, take(#"\b(?:bis\s+)?übermorgen\b"#) != nil { due = Cal.add(days: 2, to: today) }
        if due == nil, take(#"\b(?:bis\s+)?morgen\b"#) != nil { due = Cal.add(days: 1, to: today) }
        if due == nil, take(#"\b(?:bis\s+)?heute(?:\s+abend)?\b"#) != nil { due = today }
        if due == nil, let g = take(#"\bin\s+(\d{1,2})\s+(tagen|tag|wochen|woche|monaten|monat)\b"#), let n = Int(g[1]) {
            due = g[2].hasPrefix("monat") ? Cal.shared.date(byAdding: .month, value: n, to: today).map(Cal.day)
                : Cal.add(days: g[2].hasPrefix("woche") ? n * 7 : n, to: today)
        }
        if due == nil, take(#"\b(?:bis\s+)?(?:ende\s+(?:der|dieser)\s+woche|diese\s+woche|wochenende)\b"#) != nil {
            due = weekday("fr", next: false).map { Cal.shared.component(.weekday, from: today) == 6 ? today : $0 }
        }
        if due == nil, take(#"\b(?:bis\s+)?(?:nächste|kommende)n?\s+woche\b"#) != nil {
            start = weekday("mo", next: false); due = start.map { Cal.add(days: 4, to: $0) }
        }
        if due == nil, take(#"\b(?:bis\s+)?(?:ende\s+des\s+monats|monatsende|ende\s+(?:dieses\s+)?monats)\b"#) != nil {
            let r = Cal.shared.range(of: .day, in: .month, for: today)!
            var c = Cal.shared.dateComponents([.year, .month], from: today); c.day = r.count
            due = Cal.shared.date(from: c).map(Cal.day)
        }
        if due == nil, take(#"\b(?:bis\s+)?nächsten\s+monat\b"#) != nil {
            due = Cal.shared.date(byAdding: .month, value: 1, to: today).map(Cal.day)
        }
        if due == nil, let g = take(#"\bkw\s*(\d{1,2})\b"#), let w = Int(g[1]) {
            var c = DateComponents(); c.weekOfYear = w; c.yearForWeekOfYear = Cal.shared.component(.yearForWeekOfYear, from: today); c.weekday = 2
            if let mo = Cal.shared.date(from: c) { start = Cal.day(mo); due = Cal.add(days: 4, to: Cal.day(mo)) }
        }
        // Weekdays. Two-letter forms ("do", "so") only with "bis/am" or as the last word, since they are ordinary words too.
        let longDays = weekdays.map(\.0).filter { $0.count > 2 }.joined(separator: "|")
        if due == nil, let g = take(#"\b(?:bis|am|zum|spätestens)?\s*(?:nächsten\s+|kommenden\s+)?("# + longDays + #")\b"#)
            ?? take(#"\b(?:bis|am|zum|spätestens)\s+("# + wd + #")\.?(?=\s)"#)
            ?? take(#"\s("# + wd + #")\.?\s*$"#) {
            due = weekday(g[1], next: false)
        }
        if let s = start, let d = due, s > d { start = d }

        // Title: what is left.
        var title = text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–"))
        for end in [" bis", " am", " und", " mit", " für", " zum"] where title.lowercased().hasSuffix(end) {
            title = String(title.dropLast(end.count)).trimmingCharacters(in: .whitespaces)
        }
        if let f = title.first { title = f.uppercased() + title.dropFirst() }
        if title.isEmpty { title = "Neue Aufgabe" }
        return VoiceTask(title: title, start: start, due: due, priority: priority, people: people, projectName: project)
    }
}
