import Foundation
import FoundationModels
import OrguysCore

/// Splits one dictation into tasks with the local Qwen model (Apple Intelligence as fallback, rules without either).
enum DictationSplitter {
    static var engine: String? { SwapAI.engine }

    static func split(_ text: String, categories: [String]) async -> [TaskSplitter.Item] {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }
        let system = TaskSplitter.instructions(categories: categories)
        let user = "Diktat: " + clean
        var answer: String?
        if LocalLLM.isInstalled {
            answer = await LocalLLM.shared.generate(system: system, user: user, maxTokens: 400, temperature: 0.1)
        } else if NoteAI.isAvailable {
            answer = try? await LanguageModelSession(instructions: system).respond(to: user).content
        }
        let items = answer.map { TaskSplitter.parse($0, categories: categories) } ?? []
        return items.isEmpty ? TaskSplitter.ruleSplit(clean) : items
    }
}
