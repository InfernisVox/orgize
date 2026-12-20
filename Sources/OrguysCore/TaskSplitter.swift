import Foundation

/// Turns one dictation ("Ich muss morgen Anna anrufen und bis Freitag die Steuer machen, außerdem Kekse einpacken")
/// into separate task phrases. The local model does the splitting; each phrase keeps its dates and people,
/// so TypedTaskParser can read it like a typed quick-add. Without a model, `ruleSplit` cuts at obvious seams.
public enum TaskSplitter {
    public struct Item: Equatable, Sendable {
        public var text: String
        /// Category (project) the model picked from the list, if any.
        public var category: String?
        /// Index of the item this one is a subtask of.
        public var parent: Int?
        public init(text: String, category: String? = nil, parent: Int? = nil) {
            self.text = text; self.category = category; self.parent = parent
        }
    }

    public static func instructions(categories: [String]) -> String {
        """
        Du zerlegst ein gesprochenes Diktat in einzelne Aufgaben für eine To-do-Liste.
        Regeln:
        - Eine Zeile pro Aufgabe, Format: - <Aufgabe> | <Kategorie>
        - Unteraufgaben (Teilschritte einer größeren Aufgabe, z. B. nach "dafür", "dazu gehört", "und zwar", "Unteraufgaben", einem Doppelpunkt oder einer Aufzählung) schreibst du direkt unter die Hauptaufgabe mit zwei Bindestrichen: -- <Unteraufgabe>
        - Unteraufgaben bekommen keine Kategorie. Eigenständige Aufgaben werden keine Unteraufgaben.
        - Schreibe jede Aufgabe kurz im Stil einer To-do-Notiz: Tätigkeit zuerst, kein "ich muss", kein "noch", kein "auch".
        - Behalte Zeitangaben (morgen, bis Freitag, vor Weihnachten, am 3. März um 14 Uhr) und Personen (für Anna, mit Tom) in der Aufgabe, zu der sie gehören.
        - Gilt eine Zeitangabe für mehrere Aufgaben, schreibe sie bei jeder dazu.
        - Füllwörter, Begrüßungen und Gedanken ohne Aufgabe lässt du weg. Erfinde nichts dazu.
        - Kategorie: genau ein Name aus dieser Liste, sonst -
          \(categories.isEmpty ? "(keine Kategorien)" : categories.joined(separator: ", "))
        Antworte nur mit den Zeilen.

        Beispiel:
        Diktat: Also ich muss morgen unbedingt Mama anrufen und dann noch bis Freitag die Steuererklärung fertig machen, ach und Milch kaufen.
        - Mama anrufen morgen | -
        - Steuererklärung fertig machen bis Freitag | -
        - Milch kaufen | -

        Diktat: Umzug vorbereiten bis Ende des Monats, dafür Kartons besorgen, Transporter mieten und Nachsendeantrag stellen. Und Oma zum Geburtstag anrufen.
        - Umzug vorbereiten bis Ende des Monats | -
        -- Kartons besorgen
        -- Transporter mieten
        -- Nachsendeantrag stellen
        - Oma zum Geburtstag anrufen | -
        """
    }

    /// Reads "- Aufgabe | Kategorie" lines; tolerant of numbering, bullets and missing categories.
    public static func parse(_ answer: String, categories: [String]) -> [Item] {
        var out: [Item] = []
        for raw in answer.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.lowercased().hasPrefix("diktat") else { continue }
            // "-- x", "  - x", "    • x": a subtask of the last top-level item.
            let indented = raw.prefix(while: { $0 == " " || $0 == "\t" }).count >= 2
            let sub = (line.hasPrefix("--") || line.hasPrefix("—") || indented || line.hasPrefix("↳")) && out.contains { $0.parent == nil }
            line = line.replacingOccurrences(of: #"^(--+|—|↳|\d+[.)]|[-–•*])\s*"#, with: "", options: .regularExpression)
            let parts = line.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            var text = parts.first ?? ""
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: " .,;\"„“"))
            guard text.count > 1 else { continue }
            let cat = parts.count > 1 ? categories.first { $0.caseInsensitiveCompare(parts[1]) == .orderedSame } : nil
            if !out.contains(where: { $0.text.caseInsensitiveCompare(text) == .orderedSame }) {
                let parent = sub ? out.lastIndex { $0.parent == nil } : nil
                out.append(Item(text: text.prefix(1).uppercased() + text.dropFirst(), category: parent == nil ? cat : nil, parent: parent))
            }
        }
        return out
    }

    /// Fallback without a model: cuts at sentence ends and spoken joints ("und dann", "außerdem", "dann noch").
    public static func ruleSplit(_ text: String) -> [Item] {
        var out: [Item] = []
        for item in plainSplit(text) {
            // "Umzug vorbereiten: Kartons, Transporter und Nachsendeantrag" / "…, dafür Kartons besorgen und …"
            if let r = item.text.range(of: #"\s*(?::|,?\s+(?:dafür|dazu gehört|und zwar|unteraufgaben(?:\s+sind)?)\s*:?)\s+"#, options: [.regularExpression, .caseInsensitive]) {
                let head = String(item.text[..<r.lowerBound]), tail = String(item.text[r.upperBound...])
                let kids = tail.components(separatedBy: CharacterSet(charactersIn: ",;"))
                    .flatMap { $0.components(separatedBy: " und ") }
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count > 2 }
                if head.count > 2, kids.count >= 1 {
                    let p = out.count
                    out.append(Item(text: head))
                    out += kids.map { Item(text: $0.prefix(1).uppercased() + $0.dropFirst(), parent: p) }
                    continue
                }
            }
            out.append(item)
        }
        return out
    }

    static func plainSplit(_ text: String) -> [Item] {
        var s = " " + text.replacingOccurrences(of: "\n", with: ". ") + " "
        let joints = [#"\s+und\s+dann\s+(noch\s+)?"#, #",?\s+außerdem\s+(noch\s+)?"#, #",?\s+ach\s+und\s+"#,
                      #",?\s+dann\s+noch\s+"#, #",?\s+und\s+noch\s+"#, #",?\s+(und\s+)?(zweitens|drittens|viertens|als nächstes|danach)\s+"#,
                      #",?\s+und\s+(ich\s+muss|ich\s+sollte|ich\s+will|nicht\s+vergessen)\s+"#, #"[.!?;]\s+"#]
        for j in joints { s = s.replacingOccurrences(of: j, with: " ¶ ", options: [.regularExpression, .caseInsensitive]) }
        let lead = #"^(also|okay|ok|ähm|äh|erstens|zuerst|ich\s+muss|ich\s+sollte|ich\s+will|ich\s+möchte|bitte|nicht\s+vergessen|noch|auch|unbedingt)[\s,:]+"#
        return s.components(separatedBy: "¶").compactMap { piece in
            var p = piece.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
            for _ in 0..<4 { p = p.replacingOccurrences(of: lead, with: "", options: [.regularExpression, .caseInsensitive]) }
            p = p.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
            guard p.split(separator: " ").count >= 2 || p.count > 4 else { return nil }
            return Item(text: p.prefix(1).uppercased() + p.dropFirst())
        }
    }
}
