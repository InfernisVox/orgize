import SwiftUI
import OrgizeCore

/// "Habe ich nicht": replacements for one ingredient, for this cooking only or saved into the recipe.
struct SwapSheet: View {
    @Environment(AppStore.self) private var store
    let request: SwapRequest
    let servings: Int
    @ViewState private var picked: String?
    @ViewState private var ideas: [IngredientSwap] = []
    @ViewState private var thinking = false
    @ViewState private var roles: [FlavorRole] = []

    var body: some View {
        let recipe = store.recipe(request.recipeID)
        let ing = recipe?.ingredients.first { $0.id == request.ingredientID }
        let table = ing.map { Substitutions.lookup($0.name) } ?? []
        let all = table + ideas
        let factor = Double(servings) / Double(max(recipe?.servings ?? 1, 1))
        VStack(alignment: .leading, spacing: Theme.l) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ersatz für \(ing.map { line($0, factor) } ?? "")").font(Typo.headline)
                    Text("Etwas geschmacklich Ähnliches aus dem, was du meist da hast.")
                        .font(.ui(13)).foregroundStyle(Theme.mutedText)
                }
                Spacer()
                Button { store.swapRequest = nil } label: { Image(systemName: "xmark") }.buttonStyle(GhostButtonStyle(padding: 5))
            }
            let list = VStack(alignment: .leading, spacing: Theme.s) {
                    ForEach(table) { swap in option(swap, ing: ing, factor: factor) }
                    if !roles.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles").font(.system(size: 11))
                            Text("Was \(ing?.name ?? "es") hier beiträgt: \(roles.map(\.label).joined(separator: ", "))")
                        }
                        .font(.ui(12.5, .medium)).foregroundStyle(Theme.mutedText)
                        .padding(.top, table.isEmpty ? 0 : 6)
                        .help("Eingeschätzt von \(SwapAI.engine ?? "")")
                    }
                    ForEach(ideas) { swap in option(swap, ing: ing, factor: factor) }
                    if thinking {
                        HStack(spacing: 8) {
                            LoadingSpinner(size: 16)
                            Text("\(SwapAI.engine ?? "") prüft, was die Zutat in „\(recipe?.title ?? "")“ macht …")
                                .font(.ui(13)).foregroundStyle(Theme.mutedText).shimmer()
                        }
                        .padding(.vertical, 6)
                        ForEach(0..<2, id: \.self) { _ in
                            HStack(spacing: 12) {
                                SkeletonBlock(width: 18, height: 18, radius: 9)
                                VStack(alignment: .leading, spacing: 7) {
                                    SkeletonBlock(width: 160, height: 12)
                                    SkeletonBlock(width: 240, height: 9)
                                }
                                Spacer()
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: Theme.controlRadius + 2).fill(Theme.fill.opacity(0.5)))
                        }
                    } else if all.isEmpty {
                        Text(SwapAI.engine != nil ? "Dafür kenne ich leider keinen guten Ersatz."
                             : "Dafür kenne ich keinen Ersatz. Mit dem lokalen Sprachmodell (Einstellungen › Rezepte) kämen Vorschläge passend zum Gericht dazu.")
                            .font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                    }
                }
            ViewThatFits(in: .vertical) {
                list
                ScrollView { list }
            }
            .frame(maxHeight: 420, alignment: .top)
            HStack {
                Button("Abbrechen") { store.swapRequest = nil }.buttonStyle(OutlineButtonStyle(height: 30))
                Spacer()
                let swap = all.first { $0.id == picked }
                Button("Im Rezept speichern") {
                    if let swap { store.saveSwap(swap, recipeID: request.recipeID, ingredientID: request.ingredientID) }
                    store.swapRequest = nil
                }
                .buttonStyle(OutlineButtonStyle(height: 30)).disabled(swap == nil)
                Button("Nur dieses Mal") {
                    if let swap { withAnimation(Theme.snappy) { store.swaps[request.ingredientID] = swap } }
                    store.swapRequest = nil
                }
                .buttonStyle(PrimaryButtonStyle(height: 30)).disabled(swap == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.xl)
        .frame(width: 500)
        .animation(Theme.snappy, value: ideas)
        .animation(Theme.snappy, value: thinking)
        .task {
            if picked == nil { picked = table.first?.id }
            guard let recipe, let ing, SwapAI.engine != nil else { return }
            thinking = true
            (roles, ideas) = await SwapAI.suggest(missing: ing, in: recipe, known: table)
            thinking = false
            if picked == nil { picked = ideas.first?.id }
        }
    }

    private func line(_ ing: RecipeIngredient, _ factor: Double) -> String {
        (ing.amount.map { RecipeFormat.amount($0 * factor, unit: ing.unit) + " " } ?? "") + ing.name
    }

    private func option(_ swap: IngredientSwap, ing: RecipeIngredient?, factor: Double) -> some View {
        let on = picked == swap.id
        return Button { picked = swap.id } label: {
            HStack(alignment: .top, spacing: Theme.m) {
                ZStack {
                    Circle().strokeBorder(on ? Theme.accent : Theme.mutedText.opacity(0.6), lineWidth: 1.5)
                    if on { Circle().fill(Theme.accent).padding(4) }
                }
                .frame(width: 16, height: 16).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(swap.title).font(.ui(14, .semibold))
                        if swap.generated { Badge(text: "gleiche Rolle", systemImage: "arrow.triangle.branch") }
                    }
                    if let ing {
                        let a = swap.applied(to: ing)
                        Text(line(a, factor)).font(.ui(13.5)).foregroundStyle(Theme.foreground.opacity(0.85))
                    }
                    Text(swap.why).font(.ui(12.5)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.m)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius + 2).fill(on ? Theme.accentSoft : Theme.fill.opacity(0.5)))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius + 2).strokeBorder(on ? Theme.accent.opacity(0.5) : Theme.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Right-click on an ingredient: "Habe ich nicht …", or back to the original after a one-time swap.
struct IngredientSwapMenu: ViewModifier {
    @Environment(AppStore.self) private var store
    let recipeID: UUID
    let ingredient: RecipeIngredient

    func body(content: Content) -> some View {
        content.contextMenu {
            if store.swaps[ingredient.id] != nil {
                Button { withAnimation(Theme.snappy) { store.swaps[ingredient.id] = nil } } label: {
                    Label("Wieder das Original verwenden", systemImage: "arrow.uturn.backward")
                }
            } else {
                Button { store.swapRequest = SwapRequest(recipeID: recipeID, ingredientID: ingredient.id) } label: {
                    Label("Habe ich nicht …", systemImage: "arrow.triangle.2.circlepath")
                }
            }
        }
    }
}

extension View {
    func swapMenu(_ recipeID: UUID?, _ ingredient: RecipeIngredient) -> some View {
        Group {
            if let recipeID { modifier(IngredientSwapMenu(recipeID: recipeID, ingredient: ingredient)) } else { self }
        }
    }
}
