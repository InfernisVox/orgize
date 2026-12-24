import Foundation

public enum BackupInterval: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, hourly, sixHours, daily, weekly
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .off: "Aus"
        case .hourly: "Stündlich"
        case .sixHours: "Alle 6 Stunden"
        case .daily: "Täglich"
        case .weekly: "Wöchentlich"
        }
    }
    public var seconds: TimeInterval? {
        switch self { case .off: nil; case .hourly: 3600; case .sixHours: 6 * 3600; case .daily: 86_400; case .weekly: 7 * 86_400 }
    }
}

public struct BackupSettings: Codable, Hashable, Sendable {
    public var interval: BackupInterval = .off
    public var keep = 14
    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        interval = (try? c.decode(BackupInterval.self, forKey: .interval)) ?? .off
        keep = min(max((try? c.decode(Int.self, forKey: .keep)) ?? 14, 1), 200)
    }
}

/// Dated copies of data.json in the folder "backups" next to it.
public enum Backups {
    public struct Entry: Identifiable, Hashable, Sendable {
        public var url: URL
        public var date: Date
        public var id: String { url.lastPathComponent }
    }
    private static func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f
    }
    public static func folder(in root: URL = DataFile.folder) -> URL { root.appendingPathComponent("backups", isDirectory: true) }

    /// Newest first.
    public static func list(in root: URL = DataFile.folder) -> [Entry] {
        let f = formatter()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(in: root), includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { u in
            let n = u.lastPathComponent
            guard n.hasPrefix("orguys-"), n.hasSuffix(".json"), let d = f.date(from: String(n.dropFirst(7).dropLast(5))) else { return nil }
            return Entry(url: u, date: d)
        }
        .sorted { $0.date > $1.date }
    }

    public static func isDue(_ s: BackupSettings, last: Date?, now: Date = Date()) -> Bool {
        guard let every = s.interval.seconds else { return false }
        return last.map { now.timeIntervalSince($0) >= every } ?? true
    }

    /// Writes a copy and removes the oldest beyond `keep` (0 = remove nothing).
    @discardableResult
    public static func make(_ data: AppData, keep: Int, in root: URL = DataFile.folder, now: Date = Date()) throws -> URL {
        let url = folder(in: root).appendingPathComponent("orguys-\(formatter().string(from: now)).json")
        try DataFile.save(data, to: url)
        if keep > 0 { for e in list(in: root).dropFirst(keep) { try? FileManager.default.removeItem(at: e.url) } }
        return url
    }
}

public extension DataFile {
    enum LoadResult {
        case ok(AppData)
        /// First start: there is no file.
        case missing
        /// The file was unreadable. It is kept as `kept`; `data` comes from `source`, if any backup could be read.
        case recovered(AppData?, source: String?, kept: URL?)
    }

    /// Reads the data file. An unreadable one is set aside and never overwritten.
    static func loadSafely(in root: URL = DataFile.folder, now: Date = Date()) -> LoadResult {
        let fm = FileManager.default
        let file = root.appendingPathComponent("data.json")
        guard fm.fileExists(atPath: file.path) else { return .missing }
        if let d = load(from: file) { return .ok(d) }
        let kept = root.appendingPathComponent("data.unlesbar-\(Int(now.timeIntervalSince1970)).json")
        let copied = (try? fm.copyItem(at: file, to: kept)) != nil
        if copied { protect(kept) }
        let backup = root.appendingPathComponent("data.backup.json")
        if let d = load(from: backup) { return .recovered(d, source: "Sicherung vom letzten Start", kept: copied ? kept : nil) }
        for e in Backups.list(in: root) {
            if let d = load(from: e.url) {
                return .recovered(d, source: "Backup vom \(e.date.formatted(.dateTime.day().month().year().hour().minute().locale(Locale(identifier: "de_DE"))))", kept: copied ? kept : nil)
            }
        }
        return .recovered(nil, source: nil, kept: copied ? kept : nil)
    }
}
