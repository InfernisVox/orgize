import CommonCrypto
import CryptoKit
import Foundation

/// Key for encrypted backups, made from the user's password. Only this (never the password) is kept in the keychain,
/// so automatic backups need no typing; on another Mac the password makes the same key again.
public struct BackupKey: Codable, Hashable, Sendable {
    public var salt: Data
    public var rounds: UInt32
    public var key: Data

    /// PBKDF2-HMAC-SHA256 with the number of rounds OWASP recommends; makes guessing slow.
    public static let defaultRounds: UInt32 = 600_000
    static let roundRange: ClosedRange<UInt32> = 100_000...5_000_000
    public static let minPassword = 8

    public init(password: String, salt: Data? = nil, rounds: UInt32 = defaultRounds) throws {
        let salt = salt ?? BackupFile.random(16)
        guard Self.roundRange.contains(rounds), salt.count == 16 else { throw BackupFile.Failure.damaged }
        // The same letters typed on different keyboards can be different bytes (ä as one or two characters).
        let pw = Array(password.precomposedStringWithCanonicalMapping.utf8)
        var out = [UInt8](repeating: 0, count: 32)
        let status = pw.withUnsafeBytes { p in
            salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p.baseAddress?.assumingMemoryBound(to: CChar.self), pw.count,
                                     s.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count)
            }
        }
        guard status == Int32(kCCSuccess), !pw.isEmpty else { throw BackupFile.Failure.damaged }
        self.salt = salt; self.rounds = rounds; key = Data(out)
    }

    public var encoded: String? { (try? JSONEncoder().encode(self))?.base64EncodedString() }
    public init?(encoded: String) {
        guard let d = Data(base64Encoded: encoded), let k = try? JSONDecoder().decode(BackupKey.self, from: d),
              k.key.count == 32, k.salt.count == 16, Self.roundRange.contains(k.rounds) else { return nil }
        self = k
    }
}

/// An encrypted file: "ORGUYSB1", kind, rounds, salt, file number, then the content in pieces of 4 MB, each sealed with
/// AES-256-GCM. Every file has its own key (HKDF over the random file number). Each piece also proves its place and
/// whether it is the last one, so a shortened or rearranged file is noticed.
public enum BackupFile {
    public static let fileExtension = "orguysbackup"
    public enum Kind: UInt8, Sendable { case data = 1, archive = 2 }
    public enum Failure: LocalizedError, Equatable {
        case notABackup, damaged, wrongPassword, noKey
        public var errorDescription: String? {
            switch self {
            case .notABackup: "Das ist kein verschlüsseltes orguys-Backup."
            case .damaged: "Das Backup ist beschädigt oder unvollständig."
            case .wrongPassword: "Das Passwort passt nicht zu diesem Backup."
            case .noKey: "Der Schlüssel für die Backups fehlt im Schlüsselbund. Lege das Passwort in den Einstellungen neu fest."
            }
        }
    }
    static let magic = Data("ORGUYSB1".utf8)
    static let headerSize = 8 + 1 + 4 + 16 + 16
    static let piece = 4 * 1024 * 1024

    public struct Header: Sendable {
        public var kind: Kind
        public var rounds: UInt32
        public var salt: Data
        var number: Data
        var bytes: Data { magic + Data([kind.rawValue]) + BackupFile.big(rounds) + salt + number }
    }

    static func random(_ n: Int) -> Data { Data((0..<n).map { _ in UInt8.random(in: 0...255) }) } // SystemRandomNumberGenerator
    static func big(_ v: UInt32) -> Data { withUnsafeBytes(of: v.bigEndian) { Data($0) } }
    static func big(_ v: UInt64) -> Data { withUnsafeBytes(of: v.bigEndian) { Data($0) } }

    private static func fileKey(_ k: BackupKey, _ h: Header) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: k.key), salt: h.number, info: Data("orguys backup".utf8), outputByteCount: 32)
    }
    private static func nonce(_ i: UInt64) throws -> AES.GCM.Nonce { try AES.GCM.Nonce(data: Data(repeating: 0, count: 4) + big(i)) }
    private static func proof(_ h: Header, _ i: UInt64, last: Bool) -> Data { h.bytes + big(i) + Data([last ? 1 : 0]) }

    public static func isEncrypted(_ url: URL) -> Bool { (try? header(of: url)) != nil }

    public static func header(of url: URL) throws -> Header {
        let f = try FileHandle(forReadingFrom: url)
        defer { try? f.close() }
        return try readHeader(f)
    }
    private static func readHeader(_ f: FileHandle) throws -> Header {
        guard let d = try f.read(upToCount: headerSize), d.count == headerSize, d.prefix(8) == magic, let kind = Kind(rawValue: d[8]) else { throw Failure.notABackup }
        let rounds = d[9..<13].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard BackupKey.roundRange.contains(rounds) else { throw Failure.damaged }
        return Header(kind: kind, rounds: rounds, salt: Data(d[13..<29]), number: Data(d[29..<45]))
    }

    /// Encrypts `source` into `target` (written next to it first, so a half-written file never has the final name).
    public static func encrypt(_ source: URL, to target: URL, kind: Kind, key: BackupKey) throws {
        let fm = FileManager.default
        let part = target.deletingLastPathComponent().appendingPathComponent(".\(target.lastPathComponent).\(UUID().uuidString.prefix(8))")
        guard fm.createFile(atPath: part.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        defer { try? fm.removeItem(at: part) }
        let input = try FileHandle(forReadingFrom: source), out = try FileHandle(forWritingTo: part)
        defer { try? input.close(); try? out.close() }
        let h = Header(kind: kind, rounds: key.rounds, salt: key.salt, number: random(16)), k = fileKey(key, h)
        try out.write(contentsOf: h.bytes)
        var i: UInt64 = 0
        var chunk = try input.read(upToCount: piece) ?? Data()
        while true {
            let following = chunk.count == piece ? try input.read(upToCount: piece) ?? Data() : Data()
            let last = following.isEmpty
            try autoreleasepool {
                let box = try AES.GCM.seal(chunk, using: k, nonce: nonce(i), authenticating: proof(h, i, last: last))
                try out.write(contentsOf: big(UInt32(chunk.count)) + box.ciphertext + box.tag)
            }
            if last { break }
            chunk = following; i += 1
        }
        try out.synchronize()
        if fm.fileExists(atPath: target.path) { _ = try fm.replaceItemAt(target, withItemAt: part) } else { try fm.moveItem(at: part, to: target) }
    }

    /// Decrypts into `target` (a file only the user can read; the caller deletes it).
    @discardableResult
    public static func decrypt(_ source: URL, to target: URL, key: BackupKey) throws -> Kind {
        let fm = FileManager.default
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let h = try readHeader(input)
        guard h.salt == key.salt, h.rounds == key.rounds else { throw Failure.wrongPassword }
        guard fm.createFile(atPath: target.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        let out = try FileHandle(forWritingTo: target)
        var complete = false
        defer { try? out.close(); if !complete { try? fm.removeItem(at: target) } }
        let k = fileKey(key, h)
        var i: UInt64 = 0
        var size = try input.read(upToCount: 4) ?? Data()
        while true {
            guard size.count == 4 else { throw Failure.damaged }
            let n = Int(size.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
            guard n <= piece, let sealed = try input.read(upToCount: n + 16), sealed.count == n + 16 else { throw Failure.damaged }
            let following = try input.read(upToCount: 4) ?? Data(), last = following.isEmpty
            try autoreleasepool {
                do {
                    let box = try AES.GCM.SealedBox(nonce: nonce(i), ciphertext: sealed.prefix(n), tag: sealed.suffix(16))
                    try out.write(contentsOf: AES.GCM.open(box, using: k, authenticating: proof(h, i, last: last)))
                } catch is CryptoKitError { throw i == 0 ? Failure.wrongPassword : Failure.damaged }
            }
            if last { break }
            size = following; i += 1
        }
        complete = true
        return h.kind
    }

    /// The key for this file made from a typed password. Whether it is right shows when decrypting.
    public static func key(for url: URL, password: String) throws -> BackupKey {
        let h = try header(of: url)
        return try BackupKey(password: password, salt: h.salt, rounds: h.rounds)
    }
}
