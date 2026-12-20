import Foundation

/// What a receipt counts towards in a German tax return. Only for sorting; the user decides.
public enum TaxCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case workEquipment, training, homeOffice, travel, hospitality, phone, insurance, donation, health, household, childcare, other, personal

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .workEquipment: "Arbeitsmittel"
        case .training: "Fortbildung & Fachbücher"
        case .homeOffice: "Homeoffice"
        case .travel: "Fahrt & Reise"
        case .hospitality: "Bewirtung"
        case .phone: "Telefon & Internet"
        case .insurance: "Versicherung & Vorsorge"
        case .donation: "Spenden"
        case .health: "Gesundheit"
        case .household: "Handwerker & Haushaltshilfe"
        case .childcare: "Kinderbetreuung"
        case .other: "Sonstiges (absetzbar)"
        case .personal: "Privat (nicht absetzbar)"
        }
    }
    public var symbol: String {
        switch self {
        case .workEquipment: "laptopcomputer"
        case .training: "book"
        case .homeOffice: "house"
        case .travel: "car"
        case .hospitality: "fork.knife"
        case .phone: "phone"
        case .insurance: "shield"
        case .donation: "heart"
        case .health: "cross.case"
        case .household: "wrench.and.screwdriver"
        case .childcare: "figure.and.child.holdinghands"
        case .other: "tray"
        case .personal: "person"
        }
    }
    /// Counts into the deductible sum.
    public var deductible: Bool { self != .personal }
}

public struct Receipt: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// File inside the app's receipts folder (the original photo, scan or PDF).
    public var file: String
    public var merchant: String
    public var date: Date
    /// Total in cents, so sums are exact. nil = not recognised yet.
    public var cents: Int?
    /// nil = still to be sorted.
    public var category: TaxCategory?
    public var note: String?
    public var createdAt: Date

    public init(id: UUID = UUID(), file: String, merchant: String = "", date: Date = Date(), cents: Int? = nil,
                category: TaxCategory? = nil, note: String? = nil, createdAt: Date = Date()) {
        self.id = id; self.file = file; self.merchant = merchant; self.date = date; self.cents = cents
        self.category = category; self.note = note; self.createdAt = createdAt
    }

    public var year: Int { Calendar.current.component(.year, from: date) }
}

public enum Money {
    /// 123456 → "1.234,56"
    public static func text(_ cents: Int, grouping: Bool = true) -> String {
        let a = abs(cents)
        var whole = "\(a / 100)"
        if grouping {
            var i = whole.count - 3
            while i > 0 { whole.insert(".", at: whole.index(whole.startIndex, offsetBy: i)); i -= 3 }
        }
        return (cents < 0 ? "-" : "") + whole + "," + String(format: "%02d", a % 100)
    }

    /// "1.234,56 €", "12.50", "12" → cents
    public static func parse(_ raw: String) -> Int? {
        var s = raw.replacingOccurrences(of: "€", with: "").replacingOccurrences(of: "EUR", with: "", options: .caseInsensitive)
            .filter { !$0.isWhitespace }
        let negative = s.hasPrefix("-")
        if negative { s.removeFirst() }
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }) else { return nil }
        // The last separator is the decimal one when one or two digits follow it; everything else groups thousands.
        var whole = s, frac = ""
        if let i = s.lastIndex(where: { $0 == "." || $0 == "," }) {
            let tail = s[s.index(after: i)...]
            if tail.count <= 2 { whole = String(s[..<i]); frac = String(tail) }
        }
        let digits = whole.filter(\.isNumber)
        guard digits.count <= 9, let w = Int(digits.isEmpty ? "0" : digits) else { return nil }
        let f = Int(frac.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0
        return (w * 100 + f) * (negative ? -1 : 1)
    }
}

/// Reads shop, date and total from the text rows of a receipt (top to bottom).
public enum ReceiptParser {
    public struct Result: Equatable, Sendable {
        public var merchant: String?
        public var date: Date?
        public var cents: Int?
        public var category: TaxCategory?
    }

    public static func parse(_ rows: [String], now: Date = Date()) -> Result {
        let rows = rows.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let m = merchant(rows)
        return Result(merchant: m, date: date(rows, now: now), cents: total(rows), category: category(rows, merchant: m))
    }

    // MARK: Total

    private static let totalWords: [(String, Int)] = [
        ("zu zahlen", 5), ("zahlbetrag", 5), ("gesamtbetrag", 5), ("rechnungsbetrag", 5), ("endbetrag", 5), ("gesamtsumme", 5),
        ("brutto", 2), ("summe", 4), ("gesamt", 4), ("total", 4), ("betrag", 3),
    ]
    private static let notTotal = ["zwischensumme", "mwst", "mehrwert", "ust", "netto", "steuer", "rückgeld", "ruckgeld", "gegeben",
                                   "rabatt", "ersparnis", "gespart", "punkte", "pfand", "subtotal", "trinkgeld"]

    static func total(_ rows: [String]) -> Int? {
        var best: (score: Int, cents: Int)?
        for (i, row) in rows.enumerated() {
            let l = row.lowercased()
            guard let score = totalWords.filter({ l.contains($0.0) }).map(\.1).max(),
                  !notTotal.contains(where: { l.contains($0) }) else { continue }
            // Label and amount can end up on two rows.
            var value = amounts(row).last
            if value == nil, i + 1 < rows.count, !notTotal.contains(where: { rows[i + 1].lowercased().contains($0) }) {
                value = amounts(rows[i + 1]).last
            }
            guard let v = value, v > 0 else { continue }
            if best == nil || score > best!.score || (score == best!.score && v > best!.cents) { best = (score, v) }
        }
        if let best { return best.cents }
        // No label found: the largest amount that is neither cash handed over nor change.
        return rows.filter { r in let l = r.lowercased(); return !(notTotal + ["bar"]).contains { l.contains($0) } }
            .flatMap(amounts).filter { $0 > 0 }.max()
    }

    static func amounts(_ row: String) -> [Int] {
        // Two decimals; not part of a date (12.03.2026), a longer number or a percentage.
        matches(#"(?<![\d.,])(?:\d{1,3}(?:\.\d{3})+|\d{1,6})[,.]\s?\d{2}(?![\d]|[.,]\d|\s?%)"#, row).compactMap { Money.parse($0[0]) }
    }

    // MARK: Date

    private static let months = ["jan", "feb", "mär", "apr", "mai", "jun", "jul", "aug", "sep", "okt", "nov", "dez"]

    static func date(_ rows: [String], now: Date) -> Date? {
        let cal = Calendar.current
        func make(_ y: Int, _ m: Int, _ d: Int) -> Date? {
            let y = y < 100 ? 2000 + y : y
            guard (1...12).contains(m), (1...31).contains(d), y >= 2000,
                  let date = cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12)),
                  cal.component(.day, from: date) == d, date < now.addingTimeInterval(86400) else { return nil }
            return date
        }
        for row in rows {
            for m in matches(#"(?<!\d)(\d{1,2})[./-]\s?(\d{1,2})[./-]\s?(\d{4}|\d{2})(?!\d)"#, row) {
                if let d = make(Int(m[3])!, Int(m[2])!, Int(m[1])!) { return d }
            }
            for m in matches(#"(?<!\d)(20\d{2})-(\d{2})-(\d{2})(?!\d)"#, row) {
                if let d = make(Int(m[1])!, Int(m[2])!, Int(m[3])!) { return d }
            }
            for m in matches(#"(?<!\d)(\d{1,2})\.\s?([A-Za-zäÄ]{3,9})\.?\s(20\d{2})"#, row) {
                let name = m[2].lowercased().replacingOccurrences(of: "maerz", with: "mär")
                if let i = months.firstIndex(where: { name.hasPrefix($0) }), let d = make(Int(m[3])!, i + 1, Int(m[1])!) { return d }
            }
        }
        return nil
    }

    // MARK: Shop and category

    private static let shops: [(key: String, name: String, category: TaxCategory?)] = [
        ("rewe", "REWE", .personal), ("edeka", "EDEKA", .personal), ("aldi", "ALDI", .personal), ("lidl", "Lidl", .personal),
        ("penny", "PENNY", .personal), ("kaufland", "Kaufland", .personal), ("netto marken", "Netto", .personal), ("alnatura", "Alnatura", .personal),
        ("dm-drogerie", "dm", .personal), ("dm drogerie", "dm", .personal), ("rossmann", "Rossmann", .personal),
        ("mediamarkt", "MediaMarkt", .workEquipment), ("media markt", "MediaMarkt", .workEquipment), ("saturn", "Saturn", .workEquipment),
        ("conrad", "Conrad", .workEquipment), ("notebooksbilliger", "notebooksbilliger.de", .workEquipment), ("alternate", "Alternate", .workEquipment),
        ("gravis", "Gravis", .workEquipment), ("apple", "Apple", .workEquipment), ("staples", "Staples", .workEquipment), ("mcpaper", "McPaper", .workEquipment),
        ("thalia", "Thalia", .training), ("hugendubel", "Hugendubel", .training),
        ("deutsche bahn", "Deutsche Bahn", .travel), ("db fernverkehr", "Deutsche Bahn", .travel), ("flixbus", "FlixBus", .travel), ("lufthansa", "Lufthansa", .travel),
        ("aral", "Aral", .travel), ("shell", "Shell", .travel), ("esso", "Esso", .travel), ("totalenergies", "TotalEnergies", .travel),
        ("telekom", "Telekom", .phone), ("vodafone", "Vodafone", .phone), ("telefonica", "o2", .phone), ("1&1", "1&1", .phone),
        ("obi", "OBI", nil), ("bauhaus", "BAUHAUS", nil), ("hornbach", "HORNBACH", nil), ("toom", "toom", nil),
        ("ikea", "IKEA", nil), ("amazon", "Amazon", nil),
    ]
    private static let hints: [(String, TaxCategory)] = [
        ("apotheke", .health), ("arztpraxis", .health), ("zahnarzt", .health), ("optiker", .health), ("physiotherapie", .health),
        ("buchhandlung", .training), ("seminar", .training), ("weiterbildung", .training), ("kursgebühr", .training),
        ("tankstelle", .travel), ("fahrkarte", .travel), ("parkhaus", .travel), ("parkschein", .travel), ("taxi", .travel), ("hotel", .travel),
        ("restaurant", .hospitality), ("ristorante", .hospitality), ("gaststätte", .hospitality), ("bewirtung", .hospitality), ("café", .hospitality),
        ("spende", .donation), ("zuwendungsbestätigung", .donation), ("versicherung", .insurance),
        ("handwerk", .household), ("schornsteinfeger", .household), ("arbeitslohn", .household),
        ("kita", .childcare), ("kindergarten", .childcare), ("bürobedarf", .workEquipment),
    ]
    private static let notShop = ["kassenbon", "kassenbeleg", "rechnung", "beleg", "quittung", "kundenbeleg", "bon", "datum", "tel", "herzlich",
                                  "willkommen", "vielen dank", "steuernr", "ust", "www.", "seite", "kopie", "filiale", "markt "]

    private static func shop(_ text: String) -> (name: String, category: TaxCategory?)? {
        let l = text.lowercased()
        return shops.first { contains(word: $0.key, in: l) }.map { ($0.name, $0.category) }
    }

    private static func contains(word: String, in text: String) -> Bool {
        text.range(of: #"(?<![a-zäöüß])"# + NSRegularExpression.escapedPattern(for: word) + #"(?![a-zäöüß])"#, options: .regularExpression) != nil
    }

    static func merchant(_ rows: [String]) -> String? {
        for r in rows.prefix(8) { if let s = shop(r) { return s.name } }
        let r = rows.prefix(8).first { r in
            let l = r.lowercased()
            return r.filter(\.isLetter).count >= 3 && r.filter(\.isLetter).count > r.filter(\.isNumber).count
                && !notShop.contains { l.hasPrefix($0) } && amounts(r).isEmpty
        }
        return r.map { String($0.prefix(60)) }
    }

    static func category(_ rows: [String], merchant: String?) -> TaxCategory? {
        if let m = merchant, let s = shop(m) { return s.category }
        let text = rows.joined(separator: "\n").lowercased()
        return hints.first { contains(word: $0.0, in: text) || ($0.0.count > 5 && text.contains($0.0)) }?.1
    }

    private static func matches(_ pattern: String, _ s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }
}

/// Table and file names for handing a year's receipts to a tax adviser or ELSTER.
public enum ReceiptExport {
    static func iso(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Folder of a receipt inside the export.
    public static func folder(_ r: Receipt) -> String { safe(r.category?.label ?? "Noch offen") }

    public static func fileName(_ r: Receipt) -> String {
        let parts = [iso(r.date), safe(r.merchant), r.cents.map { Money.text($0, grouping: false) + " EUR" } ?? ""].filter { !$0.isEmpty }
        let ext = (r.file as NSString).pathExtension
        return parts.joined(separator: " ") + (ext.isEmpty ? "" : "." + ext)
    }

    static func safe(_ s: String) -> String {
        String(s.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ")).prefix(80))
    }

    /// Semicolons and decimal commas: opens correctly in German Excel and Numbers (with byte order mark for umlauts).
    public static func csv(_ rows: [(receipt: Receipt, path: String)]) -> String {
        func cell(_ s: String) -> String {
            // A leading = + - @ would run as a formula in Excel.
            let t = s.first.map { "=+-@\t".contains($0) } == true ? "'" + s : s
            return "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var out = "Datum;Geschäft;Kategorie;Betrag (EUR);Notiz;Datei\r\n"
        for (r, path) in rows.sorted(by: { $0.receipt.date < $1.receipt.date }) {
            let d = Calendar.current.dateComponents([.year, .month, .day], from: r.date)
            out += [String(format: "%02d.%02d.%04d", d.day ?? 0, d.month ?? 0, d.year ?? 0), cell(r.merchant),
                    cell(r.category?.label ?? "Noch offen"), r.cents.map { Money.text($0, grouping: false) } ?? "",
                    cell(r.note ?? ""), cell(path)].joined(separator: ";") + "\r\n"
        }
        return "\u{FEFF}" + out
    }
}
