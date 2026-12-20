import Foundation

/// Parses quick-add text like `UI Design !! 2w @Anna #meilenstein`.
///
/// - `!` hoch, `!!` dringend, `!-` niedrig
/// - `3t` / `3d` Tage, `2w` Wochen, `1m` Monate (Zeitraum ab heute)
/// - `@Name` Person (Unterstrich für Leerzeichen: `@Anna_Schmidt`)
/// - `#meilenstein`, `#termin`, `#review`, `#abgabe`, `#praesentation`, `#phase`
public struct QuickAddResult: Equatable, Sendable {
    public var title: String
    public var priority: Priority?
    public var durationDays: Int?
    public var people: [String]
    public var kind: TaskKind?
}

public enum QuickAdd {
    public static func parse(_ text: String) -> QuickAddResult {
        var r = QuickAddResult(title: "", priority: nil, durationDays: nil, people: [], kind: nil)
        var words: [String] = []
        for raw in text.split(separator: " ", omittingEmptySubsequences: true) {
            let w = String(raw)
            let lower = w.lowercased()
            if w == "!" { r.priority = .high; continue }
            if w.count >= 2, w.allSatisfy({ $0 == "!" }) { r.priority = .urgent; continue }
            if w == "!-" { r.priority = .low; continue }
            if w.hasPrefix("@"), w.count > 1 {
                r.people.append(String(w.dropFirst()).replacingOccurrences(of: "_", with: " "))
                continue
            }
            if w.hasPrefix("#"), let k = kind(for: String(lower.dropFirst())) { r.kind = k; continue }
            if let days = duration(lower) { r.durationDays = days; continue }
            words.append(w)
        }
        r.title = words.joined(separator: " ")
        return r
    }

    static func duration(_ s: String) -> Int? {
        guard let unit = s.last, let n = Int(s.dropLast()), n > 0, n < 1000 else { return nil }
        switch unit {
        case "t", "d": return n
        case "w": return n * 7
        case "m": return n * 30
        default: return nil
        }
    }

    static func kind(for tag: String) -> TaskKind? {
        switch tag {
        case "meilenstein", "ms", "milestone": .milestone
        case "termin", "event": .appointment
        case "review": .review
        case "abgabe", "deadline": .deadline
        case "praesentation", "präsentation", "pres": .presentation
        case "phase": .phase
        case "aufgabe", "task": .task
        default: nil
        }
    }
}
