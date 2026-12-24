import Foundation

/// Compiled patterns, kept. Compiling costs far more than matching, and the note analysis and the parsers
/// run on every edit. (`NSRegularExpression` itself may be used from several threads.)
public enum CachedRegex {
    private struct Key: Hashable { let pattern: String; let options: UInt }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [Key: NSRegularExpression] = [:]

    public static func get(pattern: String, options: NSRegularExpression.Options = []) throws -> NSRegularExpression {
        let key = Key(pattern: pattern, options: options.rawValue)
        lock.lock(); defer { lock.unlock() }
        if let r = cache[key] { return r }
        let r = try NSRegularExpression(pattern: pattern, options: options)
        cache[key] = r
        return r
    }
}
