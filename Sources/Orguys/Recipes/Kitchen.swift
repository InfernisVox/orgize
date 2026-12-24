import SwiftUI
import OrguysCore

// MARK: - Store actions

extension AppStore {
    /// "2 l Milch" as typed: amount and product apart.
    func addShoppingText(_ text: String) {
        let (q, name) = Quantity.split(text)
        addShopping(name, quantity: q)
    }

    /// Puts chosen ingredients (scaled) on the list; amounts of the same product add up.
    func addIngredients(_ list: [(name: String, quantity: Quantity?)], from label: String) {
        guard !list.isEmpty else { return }
        checkpoint("Zutaten auf Einkaufsliste", .shopping)
        for i in list { addShopping(i.name, quantity: i.quantity) }
        toast = Toast(text: "\(list.count) \(list.count == 1 ? "Zutat" : "Zutaten") auf der Einkaufsliste\(label.isEmpty ? "" : " · \(label)")")
    }
    func scaled(_ r: Recipe, servings: Int, only: Set<UUID>? = nil) -> [(name: String, quantity: Quantity?)] {
        let factor = Double(servings) / Double(max(r.servings, 1))
        return withSwaps(r).ingredients.filter { !$0.name.isEmpty && (only?.contains($0.id) ?? true) }
            .map { i in (i.name, i.amount.map { Quantity($0 * factor, i.unit ?? "") }) }
    }
    func inPantry(_ name: String) -> Bool { data.pantry.contains { $0.covers(name) && ($0.daysLeft() ?? 0) >= 0 } }

    func addPantry(_ text: String, expires: Date?) {
        let (q, name) = Quantity.split(text)
        guard !name.isEmpty else { return }
        checkpoint("Vorrat ergänzen", .kitchen)
        mutate { $0.pantry.append(PantryItem(name: name, emoji: Catalog.guess(name).emoji, amount: q?.label, expires: expires.map(Cal.day))) }
    }
    /// Everything ticked off moves from the list to the pantry.
    func boughtToPantry() {
        let bought = data.shopping.filter(\.done)
        guard !bought.isEmpty else { return }
        checkpoint("Gekauftes in den Vorrat", [.shopping, .kitchen])
        mutate { d in
            for b in bought {
                if let i = d.pantry.firstIndex(where: { $0.covers(b.name) }) { d.pantry[i].amount = b.note ?? d.pantry[i].amount; d.pantry[i].expires = nil }
                else { d.pantry.append(PantryItem(name: b.name, emoji: b.emoji, amount: b.note)) }
            }
            d.shopping.removeAll(where: \.done)
        }
        toast = Toast(text: "\(bought.count) Artikel im Vorrat")
    }
    func planMeal(_ e: MealPlanEntry) { checkpoint("Essensplan", .kitchen); mutate { $0.mealPlan.append(e) } }
    func editMeal(_ id: UUID, _ f: (inout MealPlanEntry) -> Void) {
        checkpoint("Essensplan", .kitchen)
        mutate { d in if let i = d.mealPlan.firstIndex(where: { $0.id == id }) { f(&d.mealPlan[i]) } }
    }
    func removeMeal(_ id: UUID) { checkpoint("Essensplan", .kitchen); mutate { $0.mealPlan.removeAll { $0.id == id } } }
}

// MARK: - Choosing ingredients

/// Ingredients to tick before they go on the list; what is in the pantry starts unticked.
struct IngredientPicker: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let recipe: Recipe
    let servings: Int
    @ViewState private var chosen: Set<UUID> = []

    var body: some View {
        let r = store.withSwaps(recipe), factor = Double(servings) / Double(max(recipe.servings, 1))
        VStack(alignment: .leading, spacing: Theme.m) {
            HStack {
                Text("Auf die Einkaufsliste").font(.ui(16, .semibold))
                Spacer()
                Button(chosen.count == r.ingredients.count ? "Keine" : "Alle") { chosen = chosen.count == r.ingredients.count ? [] : Set(r.ingredients.map(\.id)) }
                    .buttonStyle(GhostButtonStyle(padding: 4)).font(.ui(12, .medium))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Each ingredient once with the whole amount (salt for the filling and the salad = one line).
                    ForEach(Array(IngredientTotals.of(r).enumerated()), id: \.offset) { _, total in
                        let ids = Set(total.indices.map { r.ingredients[$0].id })
                        let on = !ids.isDisjoint(with: chosen)
                        Button { if on { chosen.subtract(ids) } else { chosen.formUnion(ids) } } label: {
                            HStack(spacing: 10) {
                                CheckCircle(done: on, size: 18)
                                Text(total.name).font(.ui(14))
                                Text(total.amountText(factor: factor) ?? "").font(.ui(13)).foregroundStyle(Theme.mutedText).monospacedDigit()
                                Spacer()
                                if store.inPantry(total.name) { Badge(text: "im Vorrat", systemImage: "cabinet") }
                            }
                            .frame(minHeight: 32).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .frame(maxHeight: 360)
            let count = IngredientTotals.of(r).filter { t in t.indices.contains { chosen.contains(r.ingredients[$0].id) } }.count
            Button(count == 1 ? "1 Zutat hinzufügen" : "\(count) Zutaten hinzufügen") {
                store.addIngredients(store.scaled(recipe, servings: servings, only: chosen), from: recipe.title)
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction).disabled(chosen.isEmpty)
        }
        .padding(Theme.l).frame(width: 380)
        .onAppear { chosen = Set(r.ingredients.filter { !store.inPantry($0.name) }.map(\.id)) }
    }
}

struct AddIngredientsButton: View {
    let recipe: Recipe
    let servings: Int
    @ViewState private var open = false
    var body: some View {
        Button { open = true } label: { Label("Auf Einkaufsliste", systemImage: "cart.badge.plus") }
            .buttonStyle(OutlineButtonStyle(height: 36))
            .popover(isPresented: $open, arrowEdge: .top) { IngredientPicker(recipe: recipe, servings: servings) }
    }
}

// MARK: - Rating and remarks

struct RecipePersonal: View {
    @Environment(AppStore.self) private var store
    let recipe: Recipe
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { n in
                    Button { store.updateRecipe(recipe.id) { $0.rating = $0.rating == n ? nil : n } } label: {
                        Image(systemName: n <= (recipe.rating ?? 0) ? "star.fill" : "star").font(.system(size: 16))
                            .foregroundStyle(n <= (recipe.rating ?? 0) ? Theme.accent : Theme.mutedText)
                    }
                    .buttonStyle(.plain).accessibilityLabel("\(n) von 5 Sternen")
                }
                Spacer()
                Menu(recipe.lastCookedAt.map { "Gekocht: \(Fmt.dayMonth.string(from: $0))" } ?? "Noch nicht gekocht") {
                    Button("Heute gekocht") { store.updateRecipe(recipe.id) { $0.lastCookedAt = Date() } }
                    if recipe.lastCookedAt != nil { Button("Datum entfernen") { store.updateRecipe(recipe.id) { $0.lastCookedAt = nil } } }
                }
                .menuStyle(.button).buttonStyle(GhostButtonStyle(padding: 4)).font(.ui(12.5, .medium)).fixedSize()
            }
            TextField("Eigene Notiz, z. B. „nächstes Mal weniger Salz“", text: Binding(
                get: { store.recipe(recipe.id)?.remark ?? "" },
                set: { v in store.updateRecipe(recipe.id) { $0.remark = v.isEmpty ? nil : v } }), axis: .vertical)
                .textFieldStyle(.plain).font(.ui(14)).lineLimit(1...8)
        }
        .pageCard(padding: Theme.l)
    }
}

/// Keeps the display on while a recipe is open, for 45 minutes after the last tick.
struct KeepAwake: ViewModifier {
    let trigger: Int
    @AppStorage("recipe.keepAwake") private var on = true
    func body(content: Content) -> some View {
        content.task(id: "\(trigger)-\(on)") {
            guard on else { return }
            let a = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Rezept geöffnet")
            defer { ProcessInfo.processInfo.endActivity(a) }
            try? await Task.sleep(for: .seconds(45 * 60))
        }
    }
}

// MARK: - Meal plan

struct MealPlanView: View {
    @Environment(AppStore.self) private var store
    var scrolls = true
    @ViewState private var week = Cal.week(containing: Date()).start

    var body: some View {
        let days = (0..<7).map { Cal.add(days: $0, to: week) }
        let entries = store.data.mealPlan.filter { $0.day >= week && $0.day < Cal.add(days: 7, to: week) }
        let withRecipe = entries.filter { store.recipe($0.recipeID) != nil }
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xl) {
                PageHeader(title: "Essensplan", subtitle: "KW \(Cal.weekNumber(week)) · \(Fmt.dayMonth.string(from: week)) – \(Fmt.dayMonth.string(from: days[6]))") {
                    HStack(spacing: Theme.s) {
                        Button { week = Cal.add(days: -7, to: week) } label: { Image(systemName: "chevron.left") }.buttonStyle(IconButtonStyle()).accessibilityLabel("Vorige Woche")
                        Button("Diese Woche") { week = Cal.week(containing: Date()).start }.buttonStyle(OutlineButtonStyle())
                        Button { week = Cal.add(days: 7, to: week) } label: { Image(systemName: "chevron.right") }.buttonStyle(IconButtonStyle()).accessibilityLabel("Nächste Woche")
                        Button { fill(withRecipe) } label: { Label("Zutaten auf Einkaufsliste", systemImage: "cart.badge.plus") }
                            .buttonStyle(PrimaryButtonStyle(height: 32)).disabled(withRecipe.isEmpty)
                            .help("Alle Rezepte dieser Woche. Was im Vorrat ist, bleibt weg.")
                    }
                }
                HStack(alignment: .top, spacing: Theme.s) {
                    ForEach(days, id: \.self) { day in
                        VStack(alignment: .leading, spacing: Theme.s) {
                            let today = Cal.shared.isDateInToday(day)
                            Text(Fmt.weekdayDay.string(from: day)).font(.ui(13, .semibold)).foregroundStyle(today ? Theme.accent : Theme.foreground)
                            ForEach(MealPlanEntry.Meal.allCases) { meal in MealCell(day: day, meal: meal, entries: entries.filter { $0.day == day && $0.meal == meal }) }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
            .padding(Theme.page)
        }
    }
    private func fill(_ list: [MealPlanEntry]) {
        let all = list.flatMap { e in store.recipe(e.recipeID).map { store.scaled($0, servings: e.servings) } ?? [] }
        let needed = all.filter { !store.inPantry($0.name) }
        if needed.isEmpty { store.toast = .init(text: "Alles schon im Vorrat", undo: false) } else { store.addIngredients(needed, from: "KW \(Cal.weekNumber(week))") }
    }
}

private struct MealCell: View {
    @Environment(AppStore.self) private var store
    let day: Date
    let meal: MealPlanEntry.Meal
    let entries: [MealPlanEntry]
    @ViewState private var picking = false
    @ViewState private var over = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(meal.label).font(.ui(11, .medium)).foregroundStyle(Theme.mutedText)
                Spacer()
                Button { picking = true } label: { Image(systemName: "plus").font(.system(size: 11, weight: .semibold)) }
                    .buttonStyle(GhostButtonStyle(padding: 4)).accessibilityLabel("\(meal.label) planen")
                    .popover(isPresented: $picking, arrowEdge: .bottom) { MealPicker { r, title in
                        store.planMeal(MealPlanEntry(day: day, meal: meal, recipeID: r?.id, title: title, servings: r?.servings ?? 2)); picking = false
                    } }
            }
            ForEach(entries) { e in card(e) }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(over ? Theme.accentSoft : Theme.cardColor))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.compactMap(UUID.init(uuidString:)).first, store.data.mealPlan.contains(where: { $0.id == id }) else { return false }
            store.editMeal(id) { $0.day = day; $0.meal = meal }
            return true
        } isTargeted: { over = $0 }
    }
    private func card(_ e: MealPlanEntry) -> some View {
        let r = store.recipe(e.recipeID)
        return VStack(alignment: .leading, spacing: 4) {
            if let r { RecipeImage(recipe: r, height: 52, corner: 6) }
            Text(r?.title ?? e.title ?? "Rezept gelöscht").font(.ui(12.5, .medium)).lineLimit(2)
            if r != nil { Text("\(e.servings) Port.").font(.ui(11)).foregroundStyle(Theme.mutedText) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        .draggable(e.id.uuidString)
        .onTapGesture { if let r { store.openRecipeID = r.id } }
        .contextMenu {
            if r != nil {
                Button("Rezept öffnen") { store.openRecipeID = e.recipeID }
                Menu("Portionen") { ForEach(1...10, id: \.self) { n in Button((n == e.servings ? "✓ " : "") + "\(n)") { store.editMeal(e.id) { $0.servings = n } } } }
            }
            Button("Entfernen", role: .destructive) { store.removeMeal(e.id) }
        }
    }
}

private struct MealPicker: View {
    @Environment(AppStore.self) private var store
    let choose: (Recipe?, String?) -> Void
    @ViewState private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        let q = text.trimmingCharacters(in: .whitespaces)
        let hits = q.isEmpty ? store.data.recipes : store.data.recipes.filter { GlobalSearch.score(q, title: $0.title) != nil }
        VStack(alignment: .leading, spacing: Theme.s) {
            TextField("Rezept suchen oder Text eingeben", text: $text).textFieldStyle(.roundedBorder).focused($focused)
                .onSubmit { if let r = hits.first, !q.isEmpty { choose(r, nil) } else if !q.isEmpty { choose(nil, q) } }
            if !q.isEmpty { Button("„\(q)“ ohne Rezept eintragen") { choose(nil, q) }.buttonStyle(GhostButtonStyle(padding: 6)) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(hits.prefix(60)) { r in
                        Button { choose(r, nil) } label: { HStack { Text(r.category?.emoji ?? "🍽️"); Text(r.title).lineLimit(1); Spacer() }.contentShape(Rectangle()) }
                            .buttonStyle(GhostButtonStyle(padding: 6))
                    }
                }
            }
            .frame(height: 240)
        }
        .font(.ui(13)).padding(Theme.m).frame(width: 300).onAppear { focused = true }
    }
}

// MARK: - Pantry

struct PantryView: View {
    @Environment(AppStore.self) private var store
    @ViewState private var input = ""
    @ViewState private var hasDate = false
    @ViewState private var date = Cal.add(days: 7, to: Date())

    var body: some View {
        let items = store.data.pantry.sorted { ($0.expires ?? .distantFuture, $0.name) < ($1.expires ?? .distantFuture, $1.name) }
        VStack(alignment: .leading, spacing: Theme.l) {
            HStack(spacing: Theme.m) {
                TextField("Was hast du da? Zum Beispiel „500 g Reis“", text: $input).textFieldStyle(.plain).font(.ui(16)).onSubmit(add)
                Toggle("Haltbar bis", isOn: $hasDate).toggleStyle(.checkbox)
                if hasDate { DatePicker("", selection: $date, displayedComponents: .date).labelsHidden() }
                Button("Hinzufügen", action: add).buttonStyle(PrimaryButtonStyle(height: 32)).disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, Theme.l).frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: Theme.l, style: .continuous).fill(Theme.cardColor))
            if items.isEmpty {
                EmptyState(symbol: "cabinet", title: "Vorrat ist leer", text: "Was hier steht, wird bei Rezepten nicht noch einmal eingekauft. Abgehaktes von der Einkaufsliste kannst du mit einem Klick übernehmen.") { EmptyView() }
                    .frame(maxWidth: .infinity)
            }
            VStack(spacing: 0) { ForEach(items) { row($0) } }
            if !items.isEmpty {
                Button { store.openRecipeID = nil; store.recipeFilter = .pantry; store.section = .recipes } label: { Label("Was kann ich damit kochen?", systemImage: "fork.knife") }
                    .buttonStyle(OutlineButtonStyle())
            }
        }
    }
    private func add() { store.addPantry(input, expires: hasDate ? date : nil); input = "" }

    private func row(_ i: PantryItem) -> some View {
        let left = i.daysLeft()
        return HStack(spacing: Theme.m) {
            Text(i.emoji).font(.ui(20))
            Text(i.name).font(.ui(15, .medium))
            if let a = i.amount { Text(a).font(.ui(13)).foregroundStyle(Theme.mutedText) }
            Spacer()
            if let left, let e = i.expires {
                Badge(text: left < 0 ? "abgelaufen" : left == 0 ? "bis heute" : left <= 7 ? "noch \(left) \(left == 1 ? "Tag" : "Tage")" : "bis \(Fmt.dayMonth.string(from: e))",
                      systemImage: "clock", style: left <= 2 ? .soft(.red) : .outline)
            }
            Button { store.addShopping(i.name, emoji: i.emoji); store.toast = .init(text: "\(i.name) auf der Einkaufsliste", undo: false) } label: { Image(systemName: "cart.badge.plus") }
                .buttonStyle(IconButtonStyle()).help("Nachkaufen").accessibilityLabel("\(i.name) nachkaufen")
            Button {
                store.checkpoint("Vorrat ändern", .kitchen)
                store.mutate { $0.pantry.removeAll { $0.id == i.id } }
                store.toast = .init(text: "\(i.name) aufgebraucht")
            } label: { Image(systemName: "checkmark") }
                .buttonStyle(IconButtonStyle()).help("Aufgebraucht").accessibilityLabel("\(i.name) aufgebraucht")
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
        .contextMenu {
            Menu("Haltbar bis") {
                ForEach([1, 3, 7, 14, 30, 90, 365], id: \.self) { n in
                    Button(n == 1 ? "Morgen" : n == 365 ? "1 Jahr" : "\(n) Tage") { set(i.id) { $0.expires = Cal.add(days: n, to: Cal.day(Date())) } }
                }
                Button("Ohne Datum") { set(i.id) { $0.expires = nil } }
            }
        }
    }
    private func set(_ id: UUID, _ f: @escaping (inout PantryItem) -> Void) {
        store.checkpoint("Vorrat ändern", .kitchen)
        store.mutate { d in if let k = d.pantry.firstIndex(where: { $0.id == id }) { f(&d.pantry[k]) } }
    }
}
