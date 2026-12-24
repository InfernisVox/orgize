import Foundation

/// Reads and writes the single JSON data file shared by the app and the widget.
///
/// Location: ~/Library/Application Support/Orgize/data.json (the real home folder,
/// also when running inside the sandboxed widget extension).
public enum DataFile {
    public static let folderName = "Orgize"

    /// The user's real home directory, even inside an App Sandbox container.
    public static var realHome: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    public static var folder: URL {
        if let override = ProcessInfo.processInfo.environment["ORGIZE_DATA_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return realHome
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }

    public static var url: URL { folder.appendingPathComponent("data.json") }
    public static var backupURL: URL { folder.appendingPathComponent("data.backup.json") }

    public static func load() -> AppData? {
        load(from: url)
    }

    public static func load(from url: URL) -> AppData? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(AppData.self, from: data)
    }

    public static func encode(_ appData: AppData) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(appData)
    }

    public static func save(_ appData: AppData, to url: URL = DataFile.url) throws {
        try write(encode(appData), to: url)
    }

    public static func write(_ data: Data, to url: URL = DataFile.url) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try data.write(to: url, options: [.atomic])
        protect(url)
    }

    /// Only the user can read the data (folder 700, files 600).
    public static func protect(_ file: URL) {
        let fm = FileManager.default
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.deletingLastPathComponent().path)
    }

    /// Tightens everything in the data folder (older versions and hand-made copies could be world-readable):
    /// folders 700, files 600. Symbolic links are left alone.
    public static func protectAll() {
        let fm = FileManager.default
        let root = folder
        guard fm.fileExists(atPath: root.path) else { return }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return }
        for case let item as URL in walk {
            guard let v = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]), v.isSymbolicLink != true else { continue }
            let want: Int = v.isDirectory == true ? 0o700 : 0o600
            if let cur = (try? fm.attributesOfItem(atPath: item.path))?[.posixPermissions] as? Int, cur & 0o777 == want { continue }
            try? fm.setAttributes([.posixPermissions: want], ofItemAtPath: item.path)
        }
    }

    /// Keeps one copy of the file as it was when the app started.
    public static func makeLaunchBackup() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        try? fm.removeItem(at: backupURL)
        try? fm.copyItem(at: url, to: backupURL)
        protect(url)
        protect(backupURL)
    }
}
