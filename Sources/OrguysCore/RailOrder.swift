import Foundation

/// Order of the sections in the icon rail. Works on plain ids so it can be tested without the app.
public enum RailOrder {
    /// The saved order, repaired: unknown and double entries go, sections that are new since then
    /// come right after the one they follow in the standard order.
    public static func merged(saved: [String], standard: [String]) -> [String] {
        var out: [String] = []
        for id in saved where standard.contains(id) && !out.contains(id) { out.append(id) }
        for (i, id) in standard.enumerated() where !out.contains(id) {
            let before = standard[..<i].last { out.contains($0) }
            out.insert(id, at: before.flatMap { out.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        return out
    }

    public static func moved(_ order: [String], _ id: String, to target: Int) -> [String] {
        guard let from = order.firstIndex(of: id) else { return order }
        var out = order
        out.remove(at: from)
        out.insert(id, at: min(max(target, 0), out.count))
        return out
    }

    /// Slot an entry lands in after being dragged by `distance` points from slot `from`.
    public static func target(from: Int, distance: Double, pitch: Double, count: Int) -> Int {
        guard count > 0, pitch > 0 else { return from }
        return min(max(from + Int((distance / pitch).rounded()), 0), count - 1)
    }

    /// Slots the entry at `index` steps aside while the one at `from` hovers over `target`: -1, 0 or 1.
    public static func shift(index: Int, from: Int, target: Int) -> Int {
        if index > from && index <= target { return -1 }
        if index < from && index >= target { return 1 }
        return 0
    }
}
