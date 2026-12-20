import SwiftUI
import OrguysCore

/// "Was koche ich heute?": one question at a time, then three suggestions.
struct MealQuizSheet: View {
    @Environment(AppStore.self) private var store
    let close: () -> Void
    @ViewState private var quiz = MealQuiz()
    @ViewState private var step = 0
    @ViewState private var offset = 0

    private let questions = 4

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.l) {
            HStack {
                Text("Was koche ich heute?").font(Typo.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(GhostButtonStyle(padding: 5))
            }
            if step < questions {
                ProgressLine(done: step, total: questions).frame(height: 4)
                question
            } else {
                result
            }
        }
        .padding(Theme.xl)
        .frame(width: 460)
        .animation(Theme.snappy, value: step)
    }

    @ViewBuilder
    private var question: some View {
        switch step {
        case 0:
            ask("Wie viel Zeit hast du?", MealQuiz.Time.allCases, \.label) { quiz.time = $0 }
        case 1:
            ask("Wie hungrig bist du?", MealQuiz.Hunger.allCases, \.label) { quiz.hunger = $0 }
        case 2:
            ask("Wonach ist dir?", MealQuiz.Mood.allCases, \.label) { quiz.mood = $0 }
        default:
            VStack(alignment: .leading, spacing: Theme.m) {
                Text("Muss etwas weg?").font(.ui(20, .semibold))
                Text("Eine Zutat, die du aufbrauchen willst, zum Beispiel Zucchini. Sonst einfach weiter.")
                    .font(.ui(13)).foregroundStyle(Theme.mutedText)
                TextField("Zutat", text: $quiz.ingredient).textFieldStyle(.roundedBorder).onSubmit { step += 1 }
                HStack {
                    Button("Zurück") { step -= 1 }.buttonStyle(OutlineButtonStyle(height: 30))
                    Spacer()
                    Button("Vorschläge zeigen") { step += 1 }.buttonStyle(PrimaryButtonStyle(height: 30))
                }
            }
        }
    }

    private func ask<T: Hashable>(_ title: String, _ options: [T], _ label: KeyPath<T, String>, set: @escaping (T) -> Void) -> some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            Text(title).font(.ui(20, .semibold))
            FlowLayout(spacing: 8) {
                ForEach(options, id: \.self) { o in
                    Button { set(o); step += 1 } label: {
                        Text(o[keyPath: label]).font(.ui(14, .medium)).padding(.horizontal, 14).frame(height: 38)
                            .background(Capsule().fill(Theme.muted))
                            .overlay(Capsule().strokeBorder(Theme.border))
                    }
                    .buttonStyle(.plain)
                }
            }
            if step > 0 { Button("Zurück") { step -= 1 }.buttonStyle(GhostButtonStyle()).foregroundStyle(Theme.mutedText) }
        }
    }

    private var result: some View {
        let ranked = quiz.ranked(store.data.recipes)
        let n = ranked.recipes.count
        let shown = n == 0 ? [] : (0..<min(3, n)).map { ranked.recipes[(offset + $0) % n] }
        return VStack(alignment: .leading, spacing: Theme.m) {
            if shown.isEmpty {
                Text("Noch keine Rezepte da. Importiere eins über einen Link.").font(.ui(14)).foregroundStyle(Theme.mutedText)
            } else {
                if ranked.relaxed {
                    Text("Nichts passt genau, das kommt am nächsten:").font(.ui(13)).foregroundStyle(Theme.mutedText)
                }
                ForEach(shown) { r in
                    Button { store.openRecipeID = r.id; close() } label: {
                        HStack(spacing: Theme.m) {
                            RecipeImage(recipe: r, height: 56, corner: 8).frame(width: 72)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.title).font(.ui(15, .medium)).lineLimit(2).multilineTextAlignment(.leading)
                                Text([r.minutes.map(RecipeFormat.duration), r.macros.map { "\(Int($0.kcal)) kcal" }]
                                    .compactMap { $0 }.joined(separator: " · "))
                                    .font(.ui(12.5)).foregroundStyle(Theme.mutedText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(Theme.mutedText)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Button("Neu starten") { quiz = MealQuiz(); step = 0; offset = 0 }.buttonStyle(OutlineButtonStyle(height: 30))
                Spacer()
                if n > 3 { Button("Andere zeigen") { offset += 3 }.buttonStyle(PrimaryButtonStyle(height: 30)) }
            }
        }
    }
}
