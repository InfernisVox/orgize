import Foundation
import FoundationModels
import OrgizeCore

/// Optional refinement with Apple's on-device model (Apple Intelligence).
/// Runs locally, no network. Off by default because it costs CPU/GPU.
enum NoteAI {
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static var unavailableReason: String {
        switch SystemLanguageModel.default.availability {
        case .available: return ""
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return "Dieser Mac unterstützt Apple Intelligence nicht."
            case .appleIntelligenceNotEnabled: return "Apple Intelligence ist in den Systemeinstellungen ausgeschaltet."
            case .modelNotReady: return "Das Modell wird noch geladen."
            @unknown default: return "Apple Intelligence ist nicht verfügbar."
            }
        @unknown default: return "Apple Intelligence ist nicht verfügbar."
        }
    }

    private static let categoryIDs = Catalog.categories.map(\.id).joined(separator: ", ")

    /// Extra tasks/products the rules missed. Returns nil when the model is unavailable or fails.
    static func analyze(_ text: String) async -> NoteAnalysis? {
        guard isAvailable, text.count > 10 else { return nil }
        let session = LanguageModelSession(instructions: """
        Du extrahierst aus deutschen Notizen Aufgaben und Einkaufsprodukte.
        Antworte NUR mit JSON in genau diesem Format:
        {"tasks":[{"title":"kurzer Titel im Infinitiv","due":"YYYY-MM-DD oder null"}],
         "products":[{"name":"Produkt","emoji":"ein Emoji","categories":["kategorie1","kategorie2"]}]}
        Erlaubte Kategorien: \(categoryIDs). Höchstens 2 Kategorien pro Produkt, beste zuerst.
        Heute ist \(ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])).
        """)
        do {
            let response = try await session.respond(to: text)
            return parse(response.content)
        } catch {
            return nil
        }
    }

    /// Rewrites a quick note into a short titled note with bullet points.
    static func bulletize(_ text: String, title: String) async -> String? {
        guard isAvailable else { return nil }
        let session = LanguageModelSession(instructions: """
        Fasse die Notiz auf Deutsch in kurzen Stichpunkten zusammen. Jede Zeile beginnt mit "- ".
        Keine Einleitung, kein Fazit, nichts erfinden.
        """)
        guard let r = try? await session.respond(to: text) else { return nil }
        let lines = r.content.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("- ") || $0.hasPrefix("• ") }
            .map { $0.hasPrefix("• ") ? "- " + $0.dropFirst(2) : $0 }
        guard !lines.isEmpty else { return nil }
        return ([title, ""] + lines).joined(separator: "\n")
    }

    static func parse(_ raw: String) -> NoteAnalysis? {
        guard let start = raw.firstIndex(of: "{"), let end = raw.lastIndex(of: "}"),
              let data = String(raw[start...end]).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var a = NoteAnalysis()
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        for t in obj["tasks"] as? [[String: Any]] ?? [] {
            guard let title = (t["title"] as? String)?.trimmingCharacters(in: .whitespaces), title.count >= 3 else { continue }
            let due = (t["due"] as? String).flatMap(df.date(from:))
            a.tasks.append(TaskSuggestion(key: "t:" + title.lowercased(), line: title, title: title, start: nil, due: due,
                                          priority: nil, people: [], kind: nil))
        }
        let valid = Set(Catalog.categories.map(\.id))
        for p in obj["products"] as? [[String: Any]] ?? [] {
            guard let name = (p["name"] as? String)?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { continue }
            var cats = (p["categories"] as? [String] ?? []).filter(valid.contains)
            if cats.isEmpty { cats = Catalog.guess(name).categories }
            a.products.append(ProductSuggestion(key: "p:" + name.lowercased(), name: name,
                                                emoji: (p["emoji"] as? String) ?? Catalog.guess(name).emoji,
                                                categories: Array(cats.prefix(2))))
        }
        return a
    }
}
