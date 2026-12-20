import Foundation

/// Notion-like shortcuts for plain-text quick notes. Applied after each edit:
/// "- " / "* " → "• ", "[] " / "[ ] " → "☐ ", "[x] " → "☑ ", "-> " → "→ ", "--- " → a divider line,
/// "1. " numbered lists. Return on a list line continues the list; Return on an empty list item ends it.
public enum QuickMarkdown {
    static let shortcuts: [(String, String)] = [
        ("- ", "• "), ("* ", "• "), ("[] ", "☐ "), ("[ ] ", "☐ "), ("[x] ", "☑ "), ("[X] ", "☑ "),
        ("--- ", "──────────\n"), ("> ", "▎ "),
    ]

    /// Transforms `new` (the text after an edit of `old`). Returns `new` unchanged when nothing applies.
    public static func apply(old: String, new: String) -> String {
        guard new.count > old.count else { return new }  // only react to typing, not deleting
        var lines = new.components(separatedBy: "\n")
        let oldLines = old.components(separatedBy: "\n")
        var changed = false

        // 1) Line-start shortcuts on the line that just changed.
        for i in lines.indices where !oldLines.contains(lines[i]) {
            for (from, to) in shortcuts where lines[i].hasPrefix(from) && !(i < oldLines.count && oldLines[i].hasPrefix(from)) {
                lines[i] = to + lines[i].dropFirst(from.count)
                changed = true
                break
            }
            if let r = lines[i].range(of: "-> ") {
                lines[i].replaceSubrange(r, with: "→ ")
                changed = true
            }
        }
        // 2) A newline was typed: continue or end the list of the previous line.
        if lines.count == oldLines.count + 1, let i = newLineIndex(old: oldLines, new: lines), i > 0 {
            let prev = lines[i - 1]
            if let marker = listMarker(prev) {
                if prev == marker {                      // empty item + Return → end the list
                    lines[i - 1] = ""
                    lines.remove(at: i)
                    return lines.joined(separator: "\n")
                }
                if lines[i].isEmpty || !lines[i].hasPrefix(nextMarker(marker)) {
                    lines[i] = nextMarker(marker) + lines[i]
                    changed = true
                }
            }
        }
        return changed ? lines.joined(separator: "\n") : new
    }

    /// Index of the line that a typed Return created (the empty or split-off line).
    static func newLineIndex(old: [String], new: [String]) -> Int? {
        var i = 0
        while i < old.count && i < new.count && old[i] == new[i] { i += 1 }
        return i + 1 < new.count ? i + 1 : (i < new.count ? i : nil)
    }

    static func listMarker(_ line: String) -> String? {
        for m in ["• ", "☐ ", "☑ ", "▎ "] where line.hasPrefix(m) { return m }
        let digits = line.prefix { $0.isNumber }
        if !digits.isEmpty, line.dropFirst(digits.count).hasPrefix(". ") { return "\(digits). " }
        return nil
    }

    static func nextMarker(_ m: String) -> String {
        if m == "☑ " { return "☐ " }
        if let n = Int(m.dropLast(2)) { return "\(n + 1). " }
        return m
    }
}
