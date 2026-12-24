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
    /// Copies are only written encrypted; the key is in the keychain.
    public var encrypted = false
    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        interval = (try? c.decode(BackupInterval.self, forKey: .interval)) ?? .off
        keep = min(max((try? c.decode(Int.self, forKey: .keep)) ?? 14, 1), 200)
        encrypted = (try? c.decode(Bool.self, forKey: .encrypted)) ?? false
    }
}

/// Dated copies of data.json in the folder "backups" next to it.
public enum Backups {
    public struct Entry: Identifiable, Hashable, Sendable {
        public var url: URL
        public var date: Date
        public var isEncrypted: Bool { url.pathExtension == BackupFile.fileExtension }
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
            guard n.hasPrefix("orguys-"), ["json", BackupFile.fileExtension].contains(u.pathExtension),
                  let d = f.date(from: String(u.deletingPathExtension().lastPathComponent.dropFirst(7))) else { return nil }
            return Entry(url: u, date: d)
        }
        .sorted { $0.date > $1.date }
    }

    public static func isDue(_ s: BackupSettings, last: Date?, now: Date = Date()) -> Bool {
        guard let every = s.interval.seconds else { return false }
        return last.map { now.timeIntervalSince($0) >= every } ?? true
    }

    /// Writes a copy and removes the oldest beyond `keep` (0 = remove nothing). With `key` only the encrypted file
    /// reaches the disk of the backup folder.
    @discardableResult
    public static func make(_ data: AppData, keep: Int, key: BackupKey? = nil, in root: URL = DataFile.folder, now: Date = Date()) throws -> URL {
        let name = "orguys-\(formatter().string(from: now))"
        var url = folder(in: root).appendingPathComponent(name + ".json")
        if let key {
            let plain = try temporary(), fm = FileManager.default
            defer { try? fm.removeItem(at: plain.deletingLastPathComponent()) }
            try DataFile.save(data, to: plain)
            url = folder(in: root).appendingPathComponent(name + "." + BackupFile.fileExtension)
            try fm.createDirectory(at: folder(in: root), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try BackupFile.encrypt(plain, to: url, kind: .data, key: key)
        } else { try DataFile.save(data, to: url) }
        if keep > 0 { for e in list(in: root).dropFirst(keep) { try? FileManager.default.removeItem(at: e.url) } }
        return url
    }

    /// A file name in a new folder only the user can open; the caller removes the folder.
    public static func temporary(_ name: String = "data.json") throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orguys-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return dir.appendingPathComponent(name)
    }

    /// Writes the encrypted version of an older plain copy and checks that it can be read back. The plain file stays;
    /// what happens to it is up to the caller.
    public static func encrypted(_ e: Entry, key: BackupKey) throws -> URL {
        let target = e.url.deletingPathExtension().appendingPathExtension(BackupFile.fileExtension)
        try BackupFile.encrypt(e.url, to: target, kind: .data, key: key)
        let check = try temporary()
        defer { try? FileManager.default.removeItem(at: check.deletingLastPathComponent()) }
        try BackupFile.decrypt(target, to: check, key: key)
        guard try Data(contentsOf: check) == Data(contentsOf: e.url) else {
            try? FileManager.default.removeItem(at: target)
            throw BackupFile.Failure.damaged
        }
        return target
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
