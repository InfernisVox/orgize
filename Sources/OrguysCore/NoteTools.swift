import Foundation

/// Headings and counts of a Markdown note.
public enum NoteOutline {
    public struct Heading: Identifiable, Hashable, Sendable {
        public let id: Int   // line number
        public let level: Int
        public let title: String
        /// UTF-16 offset of the line in the note.
        public let offset: Int
    }
    public static func headings(_ body: String) -> [Heading] {
        var out: [Heading] = [], offset = 0, code = false
        for (n, line) in body.components(separatedBy: "\n").enumerated() {
            defer { offset += line.utf16.count + 1 }
            if line.hasPrefix("```") { code.toggle(); continue }
            guard !code, let level = [1, 2, 3].first(where: { line.hasPrefix(String(repeating: "#", count: $0) + " ") }) else { continue }
            let title = Note.plain(line)
            if !title.isEmpty { out.append(Heading(id: n, level: level, title: title, offset: offset)) }
        }
        return out
    }
    public static func words(_ body: String) -> Int {
        var n = 0
        body.enumerateSubstrings(in: body.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in n += 1 }
        return n
    }
}

/// Markdown tables: "| a | b |" lines with a "| --- | --- |" line below the first.
public enum MarkdownTable {
    public static let template = "| Spalte 1 | Spalte 2 |\n| -------- | -------- |\n|          |          |"
    public static func isRow(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("|") && t.dropFirst().contains("|")
    }
    /// Cells of a row; "\|" stays part of a cell.
    public static func cells(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        var out: [String] = [], cur = "", escaped = false
        for c in t {
            if c == "|" && !escaped { out.append(cur.trimmingCharacters(in: .whitespaces)); cur = "" } else { cur.append(c) }
            escaped = c == "\\" && !escaped
        }
        let rest = cur.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { out.append(rest) }
        return out
    }
    public static func isSeparator(_ line: String) -> Bool {
        let c = cells(line)
        return isRow(line) && !c.isEmpty && c.allSatisfy { $0.contains("-") && $0.allSatisfy { "-:".contains($0) } }
    }
    /// The rows padded so that the columns stand below each other.
    public static func align(_ lines: [String]) -> [String] {
        let rows = lines.map { (sep: isSeparator($0), cells: cells($0)) }
        let columns = rows.map(\.cells.count).max() ?? 0
        guard columns > 0 else { return lines }
        let widths = (0..<columns).map { c in max(3, rows.filter { !$0.sep }.map { c < $0.cells.count ? $0.cells[c].count : 0 }.max() ?? 0) }
        return rows.map { row in
            "| " + (0..<columns).map { c in
                let cell = c < row.cells.count ? row.cells[c] : ""
                guard row.sep else { return cell + String(repeating: " ", count: widths[c] - cell.count) }
                let left = cell.hasPrefix(":"), right = cell.count > 1 && cell.hasSuffix(":")
                return (left ? ":" : "-") + String(repeating: "-", count: widths[c] - 2) + (right ? ":" : "-")
            }.joined(separator: " | ") + " |"
        }
    }
}
