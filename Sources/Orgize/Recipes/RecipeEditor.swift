import SwiftUI
import OrgizeCore

/// Editing a recipe in place: amounts, units, names, states, steps; add and remove. Everything the user
/// touches is marked `edited` and shown with a faint tint.
struct IngredientEditor: View {
    @Environment(AppStore.self) private var store
    let recipe: Recipe

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(recipe.ingredients) { ing in
                HStack(spacing: 6) {
                    TextField("Menge", text: amountBinding(ing)).frame(width: 52).multilineTextAlignment(.trailing)
                    TextField("Einheit", text: field(ing, \.unit)).frame(width: 52)
                    VStack(spacing: 3) {
                        TextField("Zutat", text: Binding(get: { ing.name }, set: { v in change(ing) { $0.name = v } }))
                        TextField("Zustand, z. B. zimmerwarm", text: field(ing, \.note)).font(.ui(12)).foregroundStyle(Theme.mutedText)
                    }
                    Button { store.updateRecipe(recipe.id) { r in r.ingredients.removeAll { $0.id == ing.id }; restructure(&r) } } label: {
                        Image(systemName: "minus.circle").foregroundStyle(Theme.mutedText)
                    }
                    .buttonStyle(.plain).help("Zutat entfernen")
                }
                .textFieldStyle(.roundedBorder)
                .font(.ui(13))
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 7).fill(ing.edited == true ? Theme.accent.opacity(0.07) : .clear))
            }
            Button {
                store.updateRecipe(recipe.id) { $0.ingredients.append(RecipeIngredient(text: "", name: "", edited: true)) }
            } label: { Label("Zutat hinzufügen", systemImage: "plus") }
                .buttonStyle(GhostButtonStyle()).foregroundStyle(Theme.accent)
        }
    }

    private func change(_ ing: RecipeIngredient, _ m: (inout RecipeIngredient) -> Void) {
        store.updateRecipe(recipe.id) { r in
            guard let i = r.ingredients.firstIndex(where: { $0.id == ing.id }) else { return }
            m(&r.ingredients[i])
            r.ingredients[i].edited = true
            r.macros = r.macros?.estimated == false ? r.macros : nil
            restructure(&r)
        }
    }

    private func field(_ ing: RecipeIngredient, _ key: WritableKeyPath<RecipeIngredient, String?>) -> Binding<String> {
        Binding(get: { ing[keyPath: key] ?? "" }, set: { v in change(ing) { $0[keyPath: key] = v.isEmpty ? nil : v } })
    }

    private func amountBinding(_ ing: RecipeIngredient) -> Binding<String> {
        Binding(get: { ing.amount.map { RecipeFormat.amount($0, unit: nil) } ?? "" },
                set: { v in
                    let t = v.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "½", with: "0.5")
                        .replacingOccurrences(of: "¼", with: "0.25").replacingOccurrences(of: "¾", with: "0.75")
                    change(ing) { $0.amount = Double(t.trimmingCharacters(in: .whitespaces)) }
                })
    }
}

/// Steps while editing: text fields, add, remove, move up.
struct StepsEditor: View {
    @Environment(AppStore.self) private var store
    let recipe: Recipe

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            ForEach(Array(recipe.steps.enumerated()), id: \.element.id) { i, step in
                HStack(alignment: .top, spacing: Theme.m) {
                    Text("\(i + 1)").font(.ui(14, .semibold)).monospacedDigit().foregroundStyle(Theme.mutedText)
                        .frame(width: 32, height: 32).background(RoundedRectangle(cornerRadius: 9).fill(Theme.fill))
                    TextField("Was ist zu tun?", text: Binding(get: { step.text }, set: { v in
                        store.updateRecipe(recipe.id) { r in
                            guard let k = r.steps.firstIndex(where: { $0.id == step.id }) else { return }
                            r.steps[k].text = v
                            r.steps[k].edited = true
                            r.steps[k].ingredientIDs = nil; r.steps[k].minutes = nil; r.steps[k].passive = nil
                            restructure(&r)
                        }
                    }), axis: .vertical)
                    .textFieldStyle(.plain).font(.ui(15)).lineLimit(1...8)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 9).fill(step.edited == true ? Theme.accent.opacity(0.06) : Theme.cardColor))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.border))
                    VStack(spacing: 4) {
                        Button { move(step.id, by: -1) } label: { Image(systemName: "arrow.up") }.disabled(i == 0).help("Nach oben")
                        Button { store.updateRecipe(recipe.id) { r in r.steps.removeAll { $0.id == step.id }; restructure(&r) } } label: {
                            Image(systemName: "trash")
                        }
                        .help("Schritt löschen")
                    }
                    .buttonStyle(GhostButtonStyle(padding: 5)).foregroundStyle(Theme.mutedText)
                }
            }
            Button {
                store.updateRecipe(recipe.id) { r in var s = RecipeStep(text: ""); s.edited = true; r.steps.append(s) }
            } label: { Label("Schritt hinzufügen", systemImage: "plus") }
                .buttonStyle(OutlineButtonStyle())
        }
    }

    private func move(_ id: UUID, by d: Int) {
        store.updateRecipe(recipe.id) { r in
            guard let i = r.steps.firstIndex(where: { $0.id == id }), r.steps.indices.contains(i + d) else { return }
            r.steps.swapAt(i, i + d)
        }
    }
}

/// Re-links steps and ingredients after an edit (keeps the user's own changes).
func restructure(_ r: inout Recipe) {
    r.structured = nil
    r = RecipeStructure.apply(r)
}
