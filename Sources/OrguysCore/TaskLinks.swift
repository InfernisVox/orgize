import Foundation

/// An address kept with a task: the Figma file, the ticket, the mail address of the caretaker.
public struct TaskLink: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// Own name; empty = the address is shown.
    public var title: String
    public var url: String
    public init(id: UUID = UUID(), title: String = "", url: String) { self.id = id; self.title = title; self.url = url }

    /// What was typed, completed to an address: "figma.com/x" → https, "a@b.de" → mailto. nil: not an address.
    public static func make(_ text: String, title: String = "") -> TaskLink? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count <= 4000, !s.contains(where: \.isWhitespace) else { return nil }
        let full: String
        if s.range(of: #"^[^@/:]+@[^@/:]+\.[^@/:.]{2,}$"#, options: .regularExpression) != nil { full = "mailto:" + s }
        // "localhost:3000" and "firma.de:8080/x" have a port, not a scheme.
        else if s.range(of: #"^[a-zA-Z][a-zA-Z0-9+.\-]*:(?!\d)"#, options: .regularExpression) != nil { full = s }
        else if s.range(of: #"^([^/:.]+\.)+[^/:.\d][^/:.]+(:\d+)?([/?#].*)?$"#, options: .regularExpression) != nil
                    || s.hasPrefix("localhost") { full = "https://" + s }
        else { return nil }
        let link = TaskLink(title: title.trimmingCharacters(in: .whitespacesAndNewlines), url: full)
        return link.target == nil ? nil : link
    }

    /// The address to open: web and mail only. A data file from elsewhere could name file:// or another app's scheme.
    public var target: URL? {
        if let u = SafeFile.webURL(url) { return u }
        guard let u = URL(string: url), u.scheme?.lowercased() == "mailto", url.contains("@") else { return nil }
        return u
    }

    public var isMail: Bool { url.lowercased().hasPrefix("mailto:") }

    /// Name, else host without "www." (or the mail address).
    public var label: String {
        if !title.isEmpty { return title }
        if isMail { return String(url.dropFirst(7).prefix { $0 != "?" }) }
        let host = target?.host ?? url
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

public extension TaskItem {
    /// Everything of a task the search looks at besides the title.
    var searchText: String {
        ([summary ?? "", notes] + (links ?? []).flatMap { [$0.title, $0.url] } + (checklist ?? []).map(\.title))
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// Summary, notes and links as they go into an exported calendar event.
    var exportText: String {
        [summary ?? "", notes, (links ?? []).map { $0.title.isEmpty ? $0.url : "\($0.title): \($0.url)" }.joined(separator: "\n")]
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
