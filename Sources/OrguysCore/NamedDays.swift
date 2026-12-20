import Foundation

/// German holidays and named days ("bis Weihnachten" → 24 Dec), always the next one from today.
public enum NamedDays {
    /// Spoken name (lowercase, regex-ready) → date in a given year.
    static let days: [(String, (Int) -> DateComponents)] = [
        ("heiligabend|weihnachten|x-?mas|weihnachtsabend", { DateComponents(year: $0, month: 12, day: 24) }),
        ("1\\.\\s*weihnachtsfeiertag|erster\\s+weihnachtsfeiertag", { DateComponents(year: $0, month: 12, day: 25) }),
        ("2\\.\\s*weihnachtsfeiertag|zweiter\\s+weihnachtsfeiertag", { DateComponents(year: $0, month: 12, day: 26) }),
        ("silvester|jahresende|ende\\s+des\\s+jahres|jahreswechsel", { DateComponents(year: $0, month: 12, day: 31) }),
        ("neujahr", { DateComponents(year: $0, month: 1, day: 1) }),
        ("nikolaus", { DateComponents(year: $0, month: 12, day: 6) }),
        ("1\\.\\s*advent|erste[nr]?\\s+advent|advent", { advent($0, 1) }),
        ("2\\.\\s*advent|zweite[nr]?\\s+advent", { advent($0, 2) }),
        ("3\\.\\s*advent|dritte[nr]?\\s+advent", { advent($0, 3) }),
        ("4\\.\\s*advent|vierte[nr]?\\s+advent", { advent($0, 4) }),
        ("valentinstag", { DateComponents(year: $0, month: 2, day: 14) }),
        ("halloween", { DateComponents(year: $0, month: 10, day: 31) }),
        ("reformationstag", { DateComponents(year: $0, month: 10, day: 31) }),
        ("allerheiligen", { DateComponents(year: $0, month: 11, day: 1) }),
        ("tag\\s+der\\s+(?:deutschen\\s+)?einheit", { DateComponents(year: $0, month: 10, day: 3) }),
        ("tag\\s+der\\s+arbeit|erster\\s+mai|1\\.\\s*mai", { DateComponents(year: $0, month: 5, day: 1) }),
        ("muttertag", { y in
            // second Sunday in May
            DateComponents(year: y, month: 5, weekday: 1, weekdayOrdinal: 2)
        }),
        ("weiberfastnacht", { easter($0, -52) }),
        ("rosenmontag|fasching|karneval|fastnacht", { easter($0, -48) }),
        ("aschermittwoch", { easter($0, -46) }),
        ("gründonnerstag", { easter($0, -3) }),
        ("karfreitag", { easter($0, -2) }),
        ("ostermontag", { easter($0, 1) }),
        ("ostern|ostersonntag", { easter($0, 0) }),
        ("christi\\s+himmelfahrt|himmelfahrt|vatertag", { easter($0, 39) }),
        ("pfingstmontag", { easter($0, 50) }),
        ("pfingsten|pfingstsonntag", { easter($0, 49) }),
        ("fronleichnam", { easter($0, 60) }),
    ]

    /// All names as one regex alternative (longer names first so "ostermontag" beats "ostern").
    static var pattern: String { days.map(\.0).joined(separator: "|") }

    /// The next date (today or later) of the named day.
    public static func next(_ name: String, after today: Date) -> Date? {
        let n = name.lowercased().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard let entry = days.first(where: { e in
            (try? NSRegularExpression(pattern: "^(?:" + e.0 + ")$", options: .caseInsensitive))
                .map { $0.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)) != nil } ?? false
        }) else { return nil }
        let day = Cal.day(today)
        let year = Cal.shared.component(.year, from: day)
        for y in [year, year + 1] {
            if let d = Cal.shared.date(from: entry.1(y)).map(Cal.day), d >= day { return d }
        }
        return nil
    }

    /// n-th Sunday of Advent: the 4th is the last Sunday before 25 December.
    static func advent(_ y: Int, _ n: Int) -> DateComponents {
        let xmas = Cal.shared.date(from: DateComponents(year: y, month: 12, day: 25))!
        let wd = Cal.shared.component(.weekday, from: xmas) // 1 = Sunday
        let fourth = Cal.add(days: -(wd == 1 ? 7 : wd - 1), to: xmas)
        return Cal.shared.dateComponents([.year, .month, .day], from: Cal.add(days: -7 * (4 - n), to: fourth))
    }

    /// Easter Sunday (Gauss/Meeus) plus an offset in days.
    static func easter(_ y: Int, _ offset: Int) -> DateComponents {
        let a = y % 19, b = y / 100, c = y % 100, d = b / 4, e = b % 4
        let f = (b + 8) / 25, g = (b - f + 1) / 3, h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31, day = (h + l - 7 * m + 114) % 31 + 1
        let base = Cal.shared.date(from: DateComponents(year: y, month: month, day: day))!
        return Cal.shared.dateComponents([.year, .month, .day], from: Cal.add(days: offset, to: base))
    }

    static let months = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august",
                         "september", "oktober", "november", "dezember"]
}
