import Foundation

/// Tags on notes: free text, compared without case, written without „#“.
public enum NoteTags {
    /// Offered even when no note uses them yet.
    public static let suggestions = ["DIY", "Langzeitprojekt", "Idee", "To-do", "Einkauf", "Anruf", "Arbeit", "Privat", "Wichtig"]

    public static func clean(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: CharacterSet(charactersIn: "#,;").union(.whitespacesAndNewlines))
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return t.isEmpty ? nil : String(t.prefix(40))
    }

    public static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: .caseInsensitive) == .orderedSame
    }

    /// Every tag in use with its number of notes: most used first, then alphabetical.
    public static func counts(_ notes: [Note]) -> [(tag: String, count: Int)] {
        var out: [String: (String, Int)] = [:]
        for n in notes { for t in n.tags ?? [] { out[t.lowercased(), default: (t, 0)].1 += 1 } }
        return out.values.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.localizedStandardCompare($1.0) == .orderedAscending }
            .map { (tag: $0.0, count: $0.1) }
    }
}

public extension Note {
    func has(tag: String) -> Bool { (tags ?? []).contains { NoteTags.same($0, tag) } }

    mutating func add(tag raw: String) {
        guard let t = NoteTags.clean(raw), !has(tag: t) else { return }
        tags = (tags ?? []) + [t]
    }

    mutating func remove(tag: String) {
        let rest = (tags ?? []).filter { !NoteTags.same($0, tag) }
        tags = rest.isEmpty ? nil : rest
    }
}
