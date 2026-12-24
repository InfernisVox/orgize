import AppKit
import SwiftUI
import OrguysCore

/// Key for encrypted backups, in the keychain of this Mac. The password itself is stored nowhere.
@MainActor
enum BackupVault {
    private static let service = "de.orgize.backup"
    /// Test instances with their own data folder never touch the real keychain entry.
    private static let isolated = ProcessInfo.processInfo.environment["ORGIZE_DATA_DIR"]?.isEmpty == false
    private static var memory: String?

    static var key: BackupKey? { (isolated ? memory : Keychain.get("key", service: service)).flatMap(BackupKey.init(encoded:)) }
    static func save(_ k: BackupKey) throws {
        guard let text = k.encoded else { throw BackupFile.Failure.damaged }
        if isolated { memory = text; return }
        guard Keychain.set(text, for: "key", service: service) else { throw Problem.keychain }
    }
    #if DEBUG
    static func forget() { if isolated { memory = nil } }
    #endif

    enum Problem: LocalizedError {
        case keychain
        var errorDescription: String? { "Der Schlüssel ließ sich nicht im Schlüsselbund ablegen. Die Backups bleiben, wie sie waren." }
    }

    /// The key copies must be written with: nil = plain. Encrypted but without a key throws; it never falls back to plain.
    static func writingKey(_ d: AppData) throws -> BackupKey? {
        guard d.backup.encrypted else { return nil }
        guard let k = key else { throw BackupFile.Failure.noKey }
        return k
    }

    enum Opened: Sendable { case data(AppData), needsPassword }
    /// Reads .json, .zip or an encrypted file. Without `password` the key of this Mac is tried.
    static func open(_ url: URL, password: String? = nil) async throws -> Opened {
        let encrypted = BackupFile.isEncrypted(url)
        if encrypted, password == nil {
            guard let h = try? BackupFile.header(of: url), let k = key, k.salt == h.salt, k.rounds == h.rounds else { return .needsPassword }
        }
        let own = encrypted && password == nil ? key : nil
        return try await Task.detached(priority: .userInitiated) {
            guard encrypted else { return .data(try DataArchive.read(url)) }
            let k = try own ?? BackupFile.key(for: url, password: password ?? "")
            let isArchive = try BackupFile.header(of: url).kind == .archive
            let plain = try Backups.temporary(isArchive ? "orguys.zip" : "data.json")
            defer { try? FileManager.default.removeItem(at: plain.deletingLastPathComponent()) }
            try BackupFile.decrypt(url, to: plain, key: k)
            return .data(try DataArchive.read(plain))
        }.value
    }

    static func export(_ data: AppData, to target: URL, key: BackupKey?) async throws {
        try await Task.detached(priority: .userInitiated) {
            guard let key else { try DataArchive.export(data, to: target); return }
            let zip = try Backups.temporary("orguys.zip")
            defer { try? FileManager.default.removeItem(at: zip.deletingLastPathComponent()) }
            try DataArchive.export(data, to: zip)
            try BackupFile.encrypt(zip, to: target, kind: .archive, key: key)
        }.value
    }

    /// Encrypts older plain copies. Each one goes to the Trash only after its encrypted version was read back.
    static func encryptOld(_ entries: [Backups.Entry], key: BackupKey) async throws -> Int {
        try await Task.detached(priority: .userInitiated) {
            var n = 0
            for e in entries where !e.isEncrypted {
                _ = try Backups.encrypted(e, key: key)
                try FileManager.default.trashItem(at: e.url, resultingItemURL: nil)
                n += 1
            }
            return n
        }.value
    }
}

/// Dated copies in the background, at the interval from the settings (off by default).
@MainActor @Observable
final class BackupService {
    static let shared = BackupService()
    /// Why the last automatic copy was not written.
    private(set) var problem: String?
    @ObservationIgnored private var timer: Timer?
    func start(store: AppStore) {
        timer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak store] _ in
            MainActor.assumeIsolated { if let store { BackupService.shared.check(store) } }
        }
        timer?.tolerance = 600
        check(store)
    }
    func check(_ store: AppStore) {
        guard store.data.backup.interval != .off, Backups.isDue(store.data.backup, last: Backups.list().first?.date) else { return }
        Task { try? await make(store, keep: store.data.backup.keep) }
    }
    /// keep 0 = remove no older copies.
    func make(_ store: AppStore, keep: Int) async throws {
        let data = store.data
        do {
            let key = try BackupVault.writingKey(data)
            try await Task.detached(priority: .utility) { _ = try Backups.make(data, keep: keep, key: key) }.value
            if problem != nil { problem = nil }
        } catch {
            // Say it once, not every half hour.
            if problem == nil { store.toast = AppStore.Toast(text: "Backup nicht angelegt: \(error.localizedDescription)") }
            problem = error.localizedDescription
            throw error
        }
    }
}
