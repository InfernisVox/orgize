import SwiftUI
import OrguysCore

/// "Aus dem Vorrat": what can be cooked with what is there, things that expire soon first.
struct PantryRecipesView: View {
    @Environment(AppStore.self) private var store
    var scrolls = true
    @ViewState private var limit = 3
    @ViewState private var matches: [PantryMatch] = []

    private struct Key: Equatable { let pantry: [PantryItem]; let recipes: [UUID]; let day: Date }

    var body: some View {
        let expired = store.data.pantry.filter { ($0.daysLeft() ?? 0) < 0 }
        let shown = matches.filter { limit == 99 || $0.missing.count <= limit }
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xl) {
                PageHeader(title: "Aus dem Vorrat", subtitle: subtitle(shown)) {
                    if !matches.isEmpty {
                        SegmentedTabs(items: [(0, "Alles da"), (3, "Bis 3 fehlen"), (99, "Alle")], selection: $limit, fill: false).fixedSize()
                    }
                }
                if !expired.isEmpty {
                    Label("Abgelaufen und deshalb nicht mitgezählt: \(expired.map(\.name).joined(separator: ", "))", systemImage: "clock.badge.exclamationmark")
                        .font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                }
                if store.data.pantry.isEmpty {
                    EmptyState(symbol: "cabinet", title: "Dein Vorrat ist noch leer",
                               text: "Trag ein, was du da hast. Dann siehst du hier, was du damit kochen kannst und was bald weg muss.") {
                        Button("Vorrat öffnen") { store.shoppingTab = .pantry; store.section = .shopping }.buttonStyle(PrimaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity)
                } else if shown.isEmpty {
                    EmptyState(symbol: "fork.knife", title: matches.isEmpty ? "Kein Rezept passt zu deinem Vorrat" : limit == 0 ? "Für kein Rezept ist alles da" : "Überall fehlen mehr als \(limit) Zutaten",
                               text: "Gewürze, Öl und Wasser zählen nicht mit.") {
                        if !matches.isEmpty { Button("Alle zeigen") { limit = 99 }.buttonStyle(OutlineButtonStyle()) }
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    LazyVStack(spacing: Theme.s) { ForEach(shown.prefix(60)) { PantryMatchRow(match: $0) } }
                }
            }
            .padding(Theme.page).frame(maxWidth: 980, alignment: .leading).frame(maxWidth: .infinity)
        }
        // Ranked once per change of pantry or recipes, not on every redraw.
        .onChange(of: Key(pantry: store.data.pantry, recipes: store.data.recipes.map(\.id), day: Cal.day(Date())), initial: true) {
            matches = PantryMatch.rank(store.data.recipes, pantry: store.data.pantry)
        }
    }

    private func subtitle(_ shown: [PantryMatch]) -> String {
        let full = matches.filter(\.isComplete).count
        guard !matches.isEmpty else { return "Was du mit dem kochen kannst, was da ist" }
        return full == 0 ? "\(shown.count) Rezepte, was bald abläuft zuerst" : "\(full == 1 ? "Für 1 Rezept" : "Für \(full) Rezepte") ist alles da · was bald abläuft zuerst"
    }
}

private struct PantryMatchRow: View {
    @Environment(AppStore.self) private var store
    let match: PantryMatch
    @ViewState private var hover = false

    var body: some View {
        let r = match.recipe, total = match.have.count + match.missing.count
        HStack(alignment: .center, spacing: Theme.l) {
            RecipeImage(recipe: r, height: 78, corner: 10).frame(width: 104)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: Theme.s) {
                    Text(r.title).font(.ui(15, .semibold)).lineLimit(1)
                    if let m = r.minutes { Text(RecipeFormat.duration(m)).font(.ui(12.5)).foregroundStyle(Theme.mutedText) }
                }
                FlowLayout(spacing: 5) {
                    ForEach(match.expiring.prefix(3)) { i in
                        let d = i.daysLeft() ?? 0
                        Badge(text: "\(i.name) \(d == 0 ? "heute" : d == 1 ? "bis morgen" : "noch \(d) Tage")", systemImage: "clock", style: d <= 2 ? .soft(.red) : .soft(Theme.accent))
                    }
                    if match.isComplete { Badge(text: "Alles da", systemImage: "checkmark", style: .soft(Theme.accent)) }
                    else { Badge(text: "\(match.have.count) von \(total) da") }
                }
                if !match.missing.isEmpty {
                    Text("Fehlt: \(match.missing.prefix(6).joined(separator: ", "))\(match.missing.count > 6 ? " und \(match.missing.count - 6) weitere" : "")")
                        .font(.ui(12.5)).foregroundStyle(Theme.mutedText).lineLimit(2)
                }
            }
            Spacer(minLength: Theme.s)
            if !match.missing.isEmpty {
                Button { buy() } label: { Image(systemName: "cart.badge.plus") }.buttonStyle(IconButtonStyle())
                    .help("Fehlendes auf die Einkaufsliste").accessibilityLabel("Fehlendes für \(r.title) auf die Einkaufsliste")
            }
        }
        .padding(Theme.m)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(hover ? Theme.muted : Theme.cardColor))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.border))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { withAnimation(Theme.snappy) { store.openRecipeID = r.id } }
        .accessibilityElement(children: .contain).accessibilityAction(named: "Rezept öffnen") { store.openRecipeID = r.id }
        .help(match.seasoning.isEmpty ? "" : "Gewürze und Ähnliches, nicht im Vorrat eingetragen: \(match.seasoning.joined(separator: ", "))")
    }

    private func buy() {
        let r = match.recipe, missing = Set(match.missing)
        let ids = Set(IngredientTotals.of(r).filter { missing.contains($0.name) }.flatMap(\.indices).filter(r.ingredients.indices.contains).map { r.ingredients[$0].id })
        store.addIngredients(store.scaled(r, servings: r.servings, only: ids), from: r.title)
    }
}
