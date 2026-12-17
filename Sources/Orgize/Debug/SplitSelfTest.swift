import Foundation
import OrgizeCore

/// `Orgize --split-test`: lets the local model split a few dictations into tasks, prints them and exits.
enum SplitSelfTest {
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--split-test") else { return }
        let cats = ["Uni", "Haushalt", "Arbeit", "Weihnachten"]
        let cases = [
            "Kekse vor Weihnachten einpacken",
            "Also ich muss morgen den Müll rausbringen und dann noch bis Freitag die Hausarbeit für Statistik abgeben, ach und für Dominik ein Geschenk kaufen vor Weihnachten.",
            "Ähm okay, nächste Woche Montag Zahnarzt um 10 Uhr, Wohnung putzen, Wäsche waschen und dann am Mittwoch mit Anna die Präsentation vorbereiten, die ist wichtig.",
            "Ich sollte heute Abend noch die Rechnung von der Werkstatt bezahlen. Morgen früh Brötchen holen. Und ich muss Tom zurückrufen wegen dem Umzug am Samstag.",
            "Ich muss den Umzug vorbereiten bis Ende des Monats, dafür Kartons besorgen, einen Transporter mieten und den Nachsendeantrag stellen. Und Oma anrufen.",
            "Weihnachtsfeier planen, Unteraufgaben sind Raum buchen, Essen bestellen und Einladungen verschicken bis nächsten Montag.",
            "Für die Präsentation am Mittwoch noch Folien machen und die Zahlen von Anna einholen, außerdem Fahrrad zur Werkstatt bringen.",
            "Für die Arbeit Bericht schreiben bis Ende März und den Kunden Meier anrufen, privat Fahrrad reparieren lassen.",
        ]
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            for c in cases {
                let t0 = Date()
                let raw = await LocalLLM.shared.generate(system: TaskSplitter.instructions(categories: cats), user: "Diktat: " + c,
                                                         maxTokens: 300, temperature: 0.1) ?? ""
                print("== \(c)  (\(String(format: "%.1f", Date().timeIntervalSince(t0))) s)")
                for i in TaskSplitter.parse(raw, categories: cats) {
                    let v = TypedTaskParser.parse(i.text, knownPeople: ["Anna", "Dominik", "Tom"], projects: cats)
                    print(i.parent == nil ? "  →" : "      ↳", i.text, "|", i.category ?? "-", "  ⇒", v.title, v.due.map { "bis \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "", v.people)
                }
                print("  regel:", TaskSplitter.ruleSplit(c).map { ($0.parent == nil ? "" : "↳") + $0.text })
            }
            sem.signal()
        }
        sem.wait()
        exit(0)
    }
}
