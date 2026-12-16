import AppIntents
import FoundationModels
import OrgizeCore

/// Siri / Shortcuts: "Neue Aufgabe in Orgize" → Siri asks what to add → the dictation
/// (also a minute of free speech) is boiled down to a short task with details, dates and subtasks.
struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Aufgabe in Orgize anlegen"
    static let description = IntentDescription(
        "Diktierte Aufgabe: Orgize nimmt Titel, Termin, Priorität, Personen, Projekt und Subtasks heraus und legt sie an.")
    static let openAppWhenRun = false

    @Parameter(title: "Aufgabe", requestValueDialog: "Was soll ich in Orgize eintragen?")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let data = AppDelegate.store?.data ?? DataFile.load() ?? AppData()
        let v = await VoiceTaskAI.extract(text, people: data.people.map(\.name), projects: data.projects.map(\.name))
        var projectName = data.projects.first?.name ?? "Mein Projekt"
        if let store = AppDelegate.store {
            let id = store.addVoiceTask(v)
            projectName = store.project(store.task(id)?.projectID)?.name ?? projectName
        } else {
            var d = data
            let id = d.insert(v, projectID: nil, at: Point(x: 80, y: (d.tasks.map(\.position.y).max() ?? 0) + 320))
            projectName = d.projects.first { $0.id == d.tasks.first { $0.id == id }?.projectID }?.name ?? projectName
            try? DataFile.save(d)
        }
        return .result(dialog: IntentDialog(stringLiteral: VoiceTaskAI.summary(v, project: projectName)))
    }
}

/// Optional refinement with the on-device model; the rule-based parser is the fallback and supplies dates.
enum VoiceTaskAI {
    static func extract(_ text: String, people: [String], projects: [String]) async -> VoiceTask {
        let rules = VoiceTaskParser.parse(text, knownPeople: people, projects: projects)
        guard NoteAI.isAvailable, text.count > 25, let ai = await model(text, people: people, projects: projects) else { return rules }
        var v = ai
        // Dates from the rules are deterministic; keep them when the model found none.
        v.due = ai.due ?? rules.due
        v.start = ai.start ?? rules.start
        v.priority = ai.priority ?? rules.priority
        if v.people.isEmpty { v.people = rules.people }
        if v.projectName == nil { v.projectName = rules.projectName }
        if v.title.isEmpty { v.title = rules.title }
        return v
    }

    private static func model(_ text: String, people: [String], projects: [String]) async -> VoiceTask? {
        let today = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        let session = LanguageModelSession(instructions: """
        Du machst aus gesprochenem Deutsch genau eine Aufgabe. Nimm nur das Wichtige heraus, lass Füllwörter,
        Begründungen und Wiederholungen weg. Antworte NUR mit JSON in genau diesem Format:
        {"title":"kurzer Titel, höchstens 6 Wörter, Infinitiv","notes":["wichtiges Detail", "…"],
         "due":"YYYY-MM-DD oder null","start":"YYYY-MM-DD oder null",
         "priority":"niedrig|normal|hoch|dringend oder null","people":["Name"],"project":"Projektname oder null",
         "subtasks":["kurzer Schritt"]}
        Höchstens 5 notes und 6 subtasks, jeweils kurz. Subtasks nur, wenn ausdrücklich Teilschritte genannt werden.
        Heute ist \(today). Bekannte Personen: \(people.joined(separator: ", ")). Projekte: \(projects.joined(separator: ", ")).
        """)
        guard let r = try? await session.respond(to: text) else { return nil }
        var json = r.content
        if let a = json.firstIndex(of: "{"), let b = json.lastIndex(of: "}") { json = String(json[a...b]) }
        guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let title = (obj["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { return nil }
        let df = DateFormatter()
        df.calendar = Cal.shared; df.dateFormat = "yyyy-MM-dd"
        func date(_ k: String) -> Date? { (obj[k] as? String).flatMap { df.date(from: $0) }.map(Cal.day) }
        let prio: Priority? = switch (obj["priority"] as? String)?.lowercased() {
        case "niedrig": .low
        case "normal": .normal
        case "hoch": .high
        case "dringend": .urgent
        default: nil
        }
        let known = Set(people.map { $0.lowercased() })
        let named = (obj["people"] as? [String] ?? []).compactMap { n in
            people.first { $0.lowercased() == n.lowercased() || $0.lowercased().hasPrefix(n.lowercased() + " ") }
                ?? (known.isEmpty ? nil : nil)
        }
        let project = (obj["project"] as? String).flatMap { p in projects.first { $0.caseInsensitiveCompare(p) == .orderedSame } }
        return VoiceTask(title: String(title.prefix(80)),
                         notes: Array((obj["notes"] as? [String] ?? []).prefix(5)),
                         start: date("start"), due: date("due"), priority: prio, people: named,
                         projectName: project, subtasks: Array((obj["subtasks"] as? [String] ?? []).prefix(6)))
    }

    /// What Siri says back.
    static func summary(_ v: VoiceTask, project: String) -> String {
        var parts = ["„\(v.title)“"]
        if let d = v.due { parts.append("bis \(Fmt.due(d))") }
        parts.append("in \(project)")
        if !v.subtasks.isEmpty { parts.append("mit \(v.subtasks.count) Subtasks") }
        return "Angelegt: " + parts.joined(separator: " ")
    }
}

/// Fastest way in: ⌘Space, type "org", Tab, type the task, Return. Same parsing as dictation
/// (dates, priority, people, project), without the on-device model so it is instant.
struct QuickTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Aufgabe"
    static let description = IntentDescription("Aufgabe direkt eintippen: „Folien machen bis Fr !! mit Anna #Uni“. Termin, Wichtigkeit, Personen und Projekt werden herausgelesen.")
    static let openAppWhenRun = false

    @Parameter(title: "Aufgabe", requestValueDialog: "Welche Aufgabe? (z. B. „Folien machen bis Fr !! mit Anna #Uni“)")
    var text: String

    static var parameterSummary: some ParameterSummary { Summary("Aufgabe \(\.$text)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let data = AppDelegate.store?.data ?? DataFile.load() ?? AppData()
        let v = TypedTaskParser.parse(text, knownPeople: data.people.map(\.name), projects: data.projects.map(\.name))
        if let store = AppDelegate.store {
            _ = store.addVoiceTask(v)
        } else {
            var d = data
            _ = d.insert(v, projectID: nil, at: Point(x: 80, y: (d.tasks.map(\.position.y).max() ?? 0) + 320))
            try? DataFile.save(d)
        }
        var bits = ["✓ \(v.title)"]
        if let d = v.due { bits.append("bis \(Fmt.due(d))") }
        if let p = v.priority, p >= .high { bits.append(p == .urgent ? "dringend" : "wichtig") }
        if !v.people.isEmpty { bits.append("mit " + v.people.joined(separator: ", ")) }
        if let p = v.projectName { bits.append("in \(p)") }
        return .result(dialog: IntentDialog(stringLiteral: bits.joined(separator: " · ")))
    }
}
