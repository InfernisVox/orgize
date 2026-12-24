import Foundation

/// A part of the method with its own heading: "Päckchen", "Glasur", "Salat".
public struct StepSection: Codable, Hashable, Sendable {
    public var title: String
    /// Index of its first step.
    public var start: Int
    public init(title: String, start: Int) { self.title = title; self.start = start }
}

public extension RecipeStructure {
    /// Steps after the parts that only bring them together.
    static let finishTitle = "Fertigstellen"
    static let restTitle = "Zubereitung"

    /// The parts a method falls into, in order; empty for a recipe that is one thing throughout.
    /// A part is named by a step ("Salat: Radicchio …", "Für die Glasur den Puderzucker …") or by the
    /// ingredients the step brings in ("Salat · 350 g"). A part made earlier and only used later
    /// ("mit der Glasur bepinseln") does not open a new one.
    static func sections(_ r: Recipe) -> [StepSection] {
        // Notes start with the part ("Marinade · hell"). One ingredient alone may just say "Saft": then a step has to name it.
        let heads = r.ingredients.compactMap { i in i.note?.first?.isUppercase == true && !isGarnish(i) ? group(i) : nil }
        let headings = Set(r.steps.compactMap { heading($0.text)?.title.lowercased() })
        let groups = Set(Dictionary(grouping: heads, by: { $0 }).filter { g in
            headings.contains(g.key) || g.value.count > 1 && g.key.split(separator: " ").count < 3
        }.keys)
        let byID = Dictionary(r.ingredients.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var used = Set<UUID>()
        /// Named only in the text: nothing but the wording says how long it goes on.
        struct Part { var key: String; var title: String; var fromText = false; var short = false }
        var named: [String: String] = [:]
        var current: Part?
        var perStep: [Part?] = []
        for step in r.steps {
            let fresh = (step.ingredientIDs ?? []).filter { used.insert($0).inserted }.compactMap { byID[$0] }.filter { !isGarnish($0) }
            var count: [String: Int] = [:], order: [String] = []
            for i in fresh {
                guard let g = group(i), groups.contains(g) else { continue }
                if count[g] == nil { order.append(g) }
                count[g, default: 0] += 1
            }
            let intro = heading(step.text)
            if let intro, groups.contains(intro.title.lowercased()) {
                current = Part(key: intro.title.lowercased(), title: intro.title)
            } else if let g = order.max(by: { count[$0]! < count[$1]! }) {
                current = Part(key: g, title: titled(g, r))
            } else if let intro {
                current = Part(key: intro.title.lowercased(), title: intro.title, fromText: true, short: intro.short)
            } else if let c = current {
                let tokens = words(step.text)
                // Another part is taken up again, or something new comes in that belongs to no part.
                let other = c.fromText && named.keys.contains { $0 != c.key && tokens.contains($0) }
                if other || (!fresh.isEmpty && (!c.fromText || c.short)) { current = nil }
            }
            if let c = current { named[c.key] = c.title }
            perStep.append(current)
        }
        guard !named.isEmpty else { return [] }
        // Steps before the first part (heating the oven) belong to it.
        if let first = perStep.firstIndex(where: { $0 != nil }) { for i in 0..<first { perStep[i] = perStep[first] } }
        let lastNamed = perStep.lastIndex { $0 != nil } ?? 0
        var out: [StepSection] = []
        for (i, p) in perStep.enumerated() {
            let title = p?.title ?? (i > lastNamed ? finishTitle : restTitle)
            if out.last?.title != title { out.append(StepSection(title: title, start: i)) }
        }
        return out.count > 1 ? out : []
    }

    /// A step's text without the heading its section already shows: "Salat: Radicchio …" → "Radicchio …".
    static func withoutHeading(_ text: String, _ title: String?) -> String {
        guard let title, text.lowercased().hasPrefix(title.lowercased() + ":") else { return text }
        let rest = text.dropFirst(title.count + 1).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? text : rest.prefix(1).uppercased() + rest.dropFirst()
    }

    /// The same for a note under an ingredient: "Salat · entkernt" → "entkernt".
    static func withoutPart(_ note: String?, _ title: String?) -> String? {
        guard let note, let title else { return note }
        var pieces = note.components(separatedBy: " · ")
        guard pieces[0].trimmingCharacters(in: .whitespaces).lowercased() == title.lowercased() else { return note }
        pieces.removeFirst()
        return pieces.isEmpty ? nil : pieces.joined(separator: " · ")
    }

    /// "Glasur: …" or "Für die Glasur …" (`short`: only this step is sure to belong to it).
    private static func heading(_ text: String) -> (title: String, short: Bool)? {
        let notParts: Set<String> = ["tipp", "tipps", "hinweis", "info", "achtung", "wichtig", "optional", "variante", "schritt", "vorbereitung", "tip", "note"]
        if let colon = text.firstIndex(of: ":") {
            let head = text[..<colon].trimmingCharacters(in: .whitespaces)
            let w = head.split(separator: " ")
            // "Würzöl anrühren:" is an instruction, "Zitronensirup:" a part.
            if (1...3).contains(w.count), let l = w.last?.first, l.isUppercase, head.allSatisfy({ $0.isLetter || " -&".contains($0) }),
               !notParts.contains(w[0].lowercased()) { return (head, false) }
        }
        if let m = text.range(of: #"^Für (?:den|die|das) \p{Lu}[\p{L}-]+"#, options: .regularExpression), let w = text[m].split(separator: " ").last {
            return (String(w), true)
        }
        return nil
    }

    private static func isGarnish(_ i: RecipeIngredient) -> Bool {
        let n = (i.note ?? "").lowercased()
        return ["garnier", "optional", "servier", "einfett", "bestäub", "bestreu"].contains { n.contains($0) }
    }

    /// The part as the recipe writes it: "glasur" → "Glasur".
    private static func titled(_ g: String, _ r: Recipe) -> String {
        for i in r.ingredients where group(i) == g {
            if let head = i.note?.components(separatedBy: " · ").first?.trimmingCharacters(in: .whitespaces) { return head.prefix(1).uppercased() + head.dropFirst() }
        }
        return g.prefix(1).uppercased() + g.dropFirst()
    }
}
