import SwiftUI
import AppKit
import OrgizeCore

/// "Rezepte": card grid, cook view with checkable steps, import from links.
struct RecipesView: View {
    @Environment(AppStore.self) private var store
    @ViewState private var showImport = false
    var scrolls = true

    var body: some View {
        Group {
            if let r = store.recipe(store.openRecipeID) {
                RecipeDetail(recipeID: r.id, scrolls: scrolls).id(r.id)
                    .transition(.opacity.combined(with: .offset(x: 12)))
            } else {
                grid.transition(.opacity)
            }
        }
        .animation(Theme.snappy, value: store.openRecipeID)
        .onReceive(NotificationCenter.default.publisher(for: .orgizeAddRecipe)) { _ in showImport = true }
        .sheet(isPresented: $showImport) { ImportRecipeSheet { showImport = false } }
    }

    private var filtered: [Recipe] {
        let q = store.recipeSearch.trimmingCharacters(in: .whitespaces).lowercased()
        return store.data.recipes.filter { r in
            let f: Bool = switch store.recipeFilter {
            case .all: true
            case .favorites: r.isFavorite
            case .quick: (r.minutes ?? 999) <= 30
            case .source(let h): r.sourceHost == h
            case .category(let c): r.category == c
            }
            guard f else { return false }
            if !store.recipeIngredients.isEmpty {
                let have = Set(r.ingredients.map { RecipesPanel.key($0.name) })
                guard store.recipeIngredients.isSubset(of: have) else { return false }
            }
            return q.isEmpty || r.title.lowercased().contains(q) || r.ingredients.contains { $0.name.lowercased().contains(q) }
        }
    }

    private var grid: some View {
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xl) {
                PageHeader(title: title, subtitle: subtitle)
                if store.data.recipes.isEmpty {
                    InlineImport().frame(maxWidth: 560).padding(.top, Theme.xl).frame(maxWidth: .infinity)
                } else if filtered.isEmpty {
                    EmptyState(symbol: "magnifyingglass", title: "Nichts gefunden", text: "Kein Rezept passt zu Suche und Filter.") {
                        EmptyView()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280, maximum: 380), spacing: Theme.gutter, alignment: .top)],
                              alignment: .leading, spacing: Theme.gutter) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { i, r in
                            RecipeCard(recipe: r).appear(i)
                        }
                    }
                }
            }
            .padding(Theme.page)
        }
    }

    private var title: String {
        switch store.recipeFilter {
        case .all: "Rezepte"
        case .favorites: "Favoriten"
        case .quick: "Schnelle Rezepte"
        case .source(let h): h
        case .category(let c): c.label
        }
    }

    private var subtitle: String {
        let n = filtered.count
        let base = n == 1 ? "1 Rezept" : "\(n) Rezepte"
        if !store.recipeIngredients.isEmpty {
            return base + " mit " + store.recipeIngredients.sorted().joined(separator: ", ")
        }
        return n == 1 ? base : base + " · Link einfügen, Orgize macht ein kurzes Rezept daraus"
    }
}

// MARK: - Card

struct RecipeCard: View {
    @Environment(AppStore.self) private var store
    let recipe: Recipe
    @ViewState private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { open() } label: { RecipeImage(recipe: recipe, height: 156, corner: 0) }
                .buttonStyle(.plain)
                .overlay(alignment: .topTrailing) { favoriteButton.padding(Theme.s) }
                .overlay(alignment: .topLeading) {
                    if let c = recipe.category {
                        Text("\(c.emoji) \(c.label)").font(.ui(11, .medium)).foregroundStyle(.white)
                            .padding(.horizontal, 7).frame(height: 22)
                            .background(Capsule().fill(.black.opacity(0.5)))
                            .padding(Theme.s)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if let host = recipe.sourceHost {
                        Text(host).font(.ui(11, .medium)).foregroundStyle(.white)
                            .padding(.horizontal, 6).frame(height: 20)
                            .background(RoundedRectangle(cornerRadius: 5).fill(.black.opacity(0.45)))
                            .padding(Theme.s)
                            .allowsHitTesting(false)
                    }
                }
            VStack(alignment: .leading, spacing: Theme.m) {
                Button { open() } label: {
                    // Two lines reserved for title and preview: every card in the grid has the same height.
                    Text(recipe.title).font(.ui(16, .semibold)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                RecipeMeta(recipe: recipe, compact: true).lineLimit(1)
                Text(preview).font(.ui(13)).foregroundStyle(Theme.mutedText).lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if expanded {
                    VStack(alignment: .leading, spacing: Theme.m) {
                        Rectangle().fill(Theme.border).frame(height: 1)
                        IngredientList(recipe: recipe, servings: recipe.servings, compact: true)
                        if let m = recipe.macros { MacroBars(macros: m) }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
                HStack(spacing: Theme.s) {
                    Button { open() } label: { Label("Kochen", systemImage: "play.fill") }
                        .buttonStyle(PrimaryButtonStyle(height: 32))
                    Button { withAnimation(Theme.snappy) { expanded.toggle() } } label: {
                        HStack(spacing: 4) {
                            Text(expanded ? "Weniger" : "Zutaten & Makros")
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                    }
                    .buttonStyle(OutlineButtonStyle())
                    Spacer(minLength: 0)
                    Menu {
                        if let s = recipe.sourceURL, let u = URL(string: s) { Button("Quelle öffnen") { NSWorkspace.shared.open(u) } }
                        Button("Zutaten auf Einkaufsliste") { store.addIngredientsToShopping(recipe, servings: recipe.servings) }
                        CategoryMenu(recipe: recipe)
                        Divider()
                        Button("Löschen", role: .destructive) { store.deleteRecipe(recipe.id) }
                    } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.button).buttonStyle(GhostButtonStyle(padding: 6)).menuIndicator(.hidden).fixedSize()
                }
            }
            .padding(Theme.l)
        }
        .background(Theme.cardColor)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.border))
        .hoverLift()
        .contextMenu {
            Button("Öffnen") { open() }
            Button(recipe.isFavorite ? "Aus Favoriten entfernen" : "Zu Favoriten") { toggleFavorite() }
            CategoryMenu(recipe: recipe)
            Divider()
            Button("Löschen", role: .destructive) { store.deleteRecipe(recipe.id) }
        }
    }

    private var preview: String {
        let names = recipe.ingredients.map(\.name)
        let shown = names.prefix(5).joined(separator: " · ")
        return names.count > 5 ? shown + "  +\(names.count - 5)" : shown
    }

    private var favoriteButton: some View {
        Button { toggleFavorite() } label: {
            Image(systemName: recipe.isFavorite ? "heart.fill" : "heart")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(recipe.isFavorite ? Theme.accent : .white)
                .symbolEffect(.bounce, value: recipe.isFavorite)
                .frame(width: 30, height: 30)
                .background(Circle().fill(.black.opacity(0.35)))
        }
        .buttonStyle(.plain)
        .help("Favorit")
    }

    private func toggleFavorite() { store.updateRecipe(recipe.id) { $0.isFavorite.toggle() } }
    private func open() { withAnimation(Theme.snappy) { store.openRecipeID = recipe.id } }
}

/// Photo or a calm placeholder tile.
struct RecipeImage: View {
    let recipe: Recipe
    var height: CGFloat
    var corner: CGFloat = Theme.cardRadius

    var body: some View {
        // Fixed-size box: the photo fills it but never grows the layout or the click area beyond it.
        Color.clear
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .overlay { photo.allowsHitTesting(false) }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    @ViewBuilder private var photo: some View {
        ZStack {
            if let img = RecipeImages.image(recipe.imageFile) {
                Image(nsImage: img).resizable().scaledToFill()
            } else {
                let seed = recipe.title.unicodeScalars.reduce(0) { $0 + Int($1.value) }
                let c = Color(hex: Project.palette[seed % Project.palette.count])
                LinearGradient(colors: [c.opacity(0.28), c.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "fork.knife").font(.system(size: 28, weight: .light)).foregroundStyle(c)
            }
        }
    }
}

struct RecipeMeta: View {
    let recipe: Recipe
    var servings: Int? = nil
    var compact = false
    var body: some View {
        if compact {
            HStack(spacing: Theme.m) {
                if let m = recipe.minutes { item("clock", RecipeFormat.duration(m)) }
                if let k = recipe.macros?.kcal { item("flame", "\(Int(k)) kcal") }
                item("person.2", "\(recipe.servings)")
                item("list.number", "\(recipe.steps.count)")
            }
            .font(.ui(13)).foregroundStyle(Theme.mutedText)
        } else {
            full
        }
    }

    private func item(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 4) { Image(systemName: symbol).font(.system(size: 11)); Text(text).lineLimit(1) }.fixedSize()
    }

    private var full: some View {
        HStack(spacing: Theme.s) {
            if let m = recipe.minutes { Badge(text: RecipeFormat.duration(m), systemImage: "clock") }
            if let k = recipe.macros?.kcal { Badge(text: "\(Int(k)) kcal", systemImage: "flame") }
            Badge(text: "\(servings ?? recipe.servings) Port.", systemImage: "person.2")
            Badge(text: "\(recipe.steps.count) Schritte", systemImage: "list.number")
        }
    }
}

struct IngredientList: View {
    let recipe: Recipe
    let servings: Int
    var compact = false

    var body: some View {
        let factor = Double(servings) / Double(max(recipe.servings, 1))
        VStack(alignment: .leading, spacing: compact ? 6 : 0) {
            ForEach(Array(recipe.ingredients.enumerated()), id: \.element.id) { i, ing in
                HStack(alignment: .firstTextBaseline, spacing: Theme.m) {
                    Text(ing.amount.map { RecipeFormat.amount($0 * factor, unit: ing.unit) } ?? "")
                        .font(.ui(compact ? 13 : 14, .medium)).monospacedDigit()
                        .foregroundStyle(Theme.foreground)
                        .frame(width: compact ? 64 : 84, alignment: .trailing)
                        .contentTransition(.numericText())
                    Text(ing.name).font(.ui(compact ? 13 : 15)).foregroundStyle(Theme.foreground.opacity(0.9))
                    Spacer(minLength: 0)
                }
                .padding(.vertical, compact ? 0 : 9)
                .overlay(alignment: .bottom) {
                    if !compact && i < recipe.ingredients.count - 1 { Rectangle().fill(Theme.border).frame(height: 1) }
                }
            }
        }
        .animation(Theme.snappy, value: servings)
    }
}

struct MacroBars: View {
    let macros: Macros
    var body: some View {
        let total = max(macros.protein * 4 + macros.carbs * 4 + macros.fat * 9, 1)
        VStack(alignment: .leading, spacing: Theme.s) {
            HStack {
                Text("Pro Portion").font(.ui(12, .medium)).foregroundStyle(Theme.mutedText)
                Spacer()
                Text("\(Int(macros.kcal)) kcal\(macros.estimated ? " · grob geschätzt" : "")")
                    .font(.ui(12)).foregroundStyle(Theme.mutedText)
            }
            GeometryReader { g in
                HStack(spacing: 2) {
                    Capsule().fill(Color(hex: "#3B82F6")).frame(width: max(4, g.size.width * macros.protein * 4 / total))
                    Capsule().fill(Color(hex: "#F59E0B")).frame(width: max(4, g.size.width * macros.carbs * 4 / total))
                    Capsule().fill(Color(hex: "#EC4899")).frame(width: max(4, g.size.width * macros.fat * 9 / total))
                }
            }
            .frame(height: 6)
            HStack(spacing: Theme.m) {
                macro("Eiweiß", macros.protein, "#3B82F6")
                macro("Kohlenhydrate", macros.carbs, "#F59E0B")
                macro("Fett", macros.fat, "#EC4899")
            }
        }
    }

    private func macro(_ name: String, _ g: Double, _ hex: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(Color(hex: hex)).frame(width: 6, height: 6)
            Text("\(name) ").foregroundStyle(Theme.mutedText) + Text("\(Int(g)) g").foregroundStyle(Theme.foreground)
        }
        .font(.ui(12))
    }
}

// MARK: - Detail / cook mode

struct RecipeDetail: View {
    @Environment(AppStore.self) private var store
    @Environment(CookShareSession.self) private var share
    let recipeID: UUID
    var scrolls = true
    @ViewState private var servings = 0

    var body: some View {
        let r = store.recipe(recipeID) ?? Recipe(title: "")
        let servings = self.servings > 0 ? self.servings : r.servings
        let done = r.steps.filter(\.done).count
        HStack(alignment: .top, spacing: 0) {
            MaybeScroll(scrolls: scrolls) {
                VStack(alignment: .leading, spacing: Theme.l) {
                    RecipeImage(recipe: r, height: 210)
                    Text(r.title).font(.ui(24, .semibold)).tracking(-0.3).fixedSize(horizontal: false, vertical: true)
                    RecipeMeta(recipe: r, servings: servings)
                    Menu {
                        ForEach(RecipeCategory.allCases) { c in
                            Button("\(c.emoji) \(c.label)") { store.updateRecipe(r.id) { $0.category = c } }
                        }
                        Divider()
                        Button("Ohne Kategorie") { store.updateRecipe(r.id) { $0.category = nil } }
                    } label: {
                        HStack(spacing: 6) {
                            Text(r.category.map { "\($0.emoji) \($0.label)" } ?? "Kategorie wählen")
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        }
                        .font(.ui(13, .medium))
                    }
                    .menuStyle(.button).menuIndicator(.hidden)
                    .buttonStyle(OutlineButtonStyle(height: 30))
                    .fixedSize()
                    VStack(alignment: .leading, spacing: Theme.s) {
                        HStack {
                            Text("Zutaten").font(Typo.headline)
                            Spacer()
                            stepper(servings)
                        }
                        IngredientList(recipe: r, servings: servings)
                    }
                    .pageCard(padding: Theme.l)
                    if let m = r.macros { MacroBars(macros: m).pageCard(padding: Theme.l) }
                    HStack(spacing: Theme.s) {
                        Button { store.addIngredientsToShopping(r, servings: servings) } label: {
                            Label("Auf Einkaufsliste", systemImage: "cart.badge.plus")
                        }
                        .buttonStyle(OutlineButtonStyle(height: 36))
                        if let s = r.sourceURL, let u = URL(string: s) {
                            Button { NSWorkspace.shared.open(u) } label: { Label("Quelle", systemImage: "arrow.up.right") }
                                .buttonStyle(OutlineButtonStyle(height: 36))
                        }
                    }
                }
                .padding(Theme.xl)
            }
            .frame(width: 400)
            .background(Theme.sidebar)
            .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1) }

            MaybeScroll(scrolls: scrolls) {
                VStack(alignment: .leading, spacing: Theme.l) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Schritte").font(Typo.largeTitle).tracking(-0.4)
                            Text(done == r.steps.count && done > 0 ? "Alles erledigt. Guten Appetit!" : "\(done) von \(r.steps.count) erledigt · zum Abhaken antippen")
                                .font(Typo.callout).foregroundStyle(Theme.mutedText)
                                .contentTransition(.numericText())
                        }
                        Spacer()
                        if done > 0 {
                            Button {
                                if share.isSharing(r.id) {
                                    for (i, s) in r.steps.enumerated() where s.done { share.sendStep(index: i, done: false) }
                                }
                                withAnimation(Theme.snappy) { store.resetSteps(r.id) }
                            } label: {
                                Label("Zurücksetzen", systemImage: "arrow.counterclockwise")
                            }
                            .buttonStyle(OutlineButtonStyle())
                            .transition(.opacity)
                        }
                    }
                    ProgressLine(done: done, total: r.steps.count)
                    CookTogetherBar(recipe: r, servings: servings)
                    VStack(spacing: Theme.s) {
                        let current = r.steps.firstIndex { !$0.done }
                        ForEach(Array(r.steps.enumerated()), id: \.element.id) { i, step in
                            StepRow(index: i + 1, step: step, current: i == current) {
                                withAnimation(Theme.snappy) { store.toggleStep(r.id, step.id) }
                                if share.isSharing(r.id) { share.sendStep(index: i, done: !step.done) }
                            }
                            .appear(i)
                        }
                    }
                    if done == r.steps.count && done > 0 {
                        HStack(spacing: Theme.m) {
                            Image(systemName: "checkmark.seal.fill").font(.system(size: 22)).foregroundStyle(Theme.accent)
                                .symbolEffect(.bounce, value: done)
                            Text("Fertig gekocht.").font(Typo.headline)
                        }
                        .pageCard(padding: Theme.l)
                        .transition(.scale(scale: 0.95).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: 720, alignment: .leading)
                .padding(Theme.page)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .animation(Theme.snappy, value: done)
        .onAppear { if self.servings == 0 { self.servings = r.servings } }
        .onChange(of: share.servingsVersion) {
            if share.isSharing(r.id), let n = share.remoteServings { withAnimation(Theme.snappy) { self.servings = n } }
        }
        .onChange(of: servings) { _, n in if share.isSharing(r.id), n > 0 { share.sendServings(n) } }
    }

    private func stepper(_ servings: Int) -> some View {
        HStack(spacing: 0) {
            Button { if servings > 1 { self.servings = servings - 1 } } label: { Image(systemName: "minus").frame(width: 28, height: 28) }
            Text("\(servings) Port.").font(.ui(13, .medium)).monospacedDigit().frame(minWidth: 64)
                .contentTransition(.numericText())
            Button { self.servings = servings + 1 } label: { Image(systemName: "plus").frame(width: 28, height: 28) }
        }
        .buttonStyle(GhostButtonStyle(padding: 0))
        .font(.system(size: 11, weight: .semibold))
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.border))
        .animation(Theme.snappy, value: servings)
    }
}

struct StepRow: View {
    let index: Int
    let step: RecipeStep
    let current: Bool
    let toggle: () -> Void
    @ViewState private var hover = false

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .top, spacing: Theme.l) {
                ZStack {
                    Text("\(index)").font(.ui(13, .semibold)).monospacedDigit()
                        .foregroundStyle(current ? .white : Theme.mutedText)
                        .opacity(step.done ? 0 : 1)
                    CheckCircle(done: step.done, size: 28, ring: .clear).opacity(step.done ? 1 : 0)
                }
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(step.done ? .clear : current ? Theme.accent : Theme.fill))
                Text(step.text)
                    .font(.ui(current ? 17 : 16, current ? .medium : .regular))
                    .lineSpacing(3)
                    .foregroundStyle(step.done ? Theme.mutedText : Theme.foreground)
                    .strikethrough(step.done, color: Theme.mutedText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
            .padding(Theme.l)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(current ? Theme.accentSoft : hover ? Theme.muted : Theme.cardColor))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(current ? Theme.accent.opacity(0.6) : Theme.border, lineWidth: current ? 1.5 : 1))
            .contentShape(Rectangle())
            .opacity(step.done ? 0.7 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(Theme.quick, value: hover)
        .animation(Theme.snappy, value: step.done)
        .animation(Theme.snappy, value: current)
    }
}

// MARK: - Import

/// Link field shown on the empty page.
struct InlineImport: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.l) {
            HStack(spacing: Theme.m) {
                Image(systemName: "fork.knife").font(.system(size: 18)).foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.accentSoft))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Erstes Rezept hinzufügen").font(.ui(17, .semibold))
                    Text("Link von Chefkoch & Co. einfügen. Orgize liest Zutaten und Schritte und macht daraus ein kurzes Rezept.")
                        .font(.ui(14)).foregroundStyle(Theme.mutedText)
                }
            }
            ImportForm(onDone: {})
        }
        .pageCard(padding: Theme.xl)
    }
}

struct ImportRecipeSheet: View {
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.l) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Rezept hinzufügen").font(.ui(18, .semibold))
                Text("Link einfügen oder Rezepttext hineinkopieren.").font(.ui(14)).foregroundStyle(Theme.mutedText)
            }
            ImportForm(onDone: close, showCancel: true)
        }
        .padding(Theme.xl)
        .frame(width: 540)
        .background(Theme.cardColor)
    }
}

struct ImportForm: View {
    @Environment(AppStore.self) private var store
    let onDone: () -> Void
    var showCancel = false
    enum Mode: Hashable { case link, text }
    @ViewState private var mode: Mode = .link
    @ViewState private var link = ""
    @ViewState private var text = ""
    @ViewState private var busy = false
    @ViewState private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            SegmentedTabs(items: [(Mode.link, "Link"), (Mode.text, "Text")], selection: $mode)
            if mode == .link {
                HStack(spacing: Theme.s) {
                    HStack(spacing: Theme.s) {
                        Image(systemName: "link").font(.system(size: 13)).foregroundStyle(Theme.mutedText)
                        TextField("https://www.chefkoch.de/rezepte/…", text: $link)
                            .textFieldStyle(.plain).focused($focused).onSubmit(run)
                    }
                    .fieldBox(focused: focused)
                    Button("Einfügen") {
                        if let s = NSPasteboard.general.string(forType: .string) { link = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }
                    .buttonStyle(OutlineButtonStyle(height: 36))
                }
                Text("Orgize lädt nur diese eine Seite und ihr Foto. Funktioniert mit allen Seiten, die Rezeptdaten mitliefern (Chefkoch, Lecker, Kitchen Stories, …).")
                    .font(.ui(12)).foregroundStyle(Theme.mutedText)
            } else {
                TextEditor(text: $text)
                    .font(.ui(14))
                    .scrollContentBackground(.hidden)
                    .padding(Theme.s)
                    .frame(height: 180)
                    .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.cardColor))
                    .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.border))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Titel in der ersten Zeile\n200 g Mehl\n2 Eier\n…\nZubereitung …")
                                .font(.ui(14)).foregroundStyle(Theme.mutedText.opacity(0.7))
                                .padding(Theme.s + 5).allowsHitTesting(false)
                        }
                    }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.ui(13)).foregroundStyle(Theme.red)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            HStack {
                if store.data.useAppleIntelligence && NoteAI.isAvailable {
                    Label("Schritte mit Apple Intelligence kürzen", systemImage: "sparkles")
                        .font(.ui(12)).foregroundStyle(Theme.mutedText)
                }
                Spacer()
                if showCancel { Button("Abbrechen", action: onDone).buttonStyle(OutlineButtonStyle(height: 36)).keyboardShortcut(.cancelAction) }
                Button(action: run) {
                    HStack(spacing: 6) {
                        if busy { ProgressView().controlSize(.small).tint(.white) }
                        Text(busy ? "Lese Rezept …" : mode == .link ? "Importieren" : "Übernehmen")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy || (mode == .link ? link.isEmpty : text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .keyboardShortcut(.defaultAction)
            }
        }
        .animation(Theme.snappy, value: mode)
        .animation(Theme.snappy, value: error)
        .onAppear { focused = true }
    }

    private func run() {
        guard !busy else { return }
        error = nil
        busy = true
        let ai = store.data.useAppleIntelligence
        Task {
            do {
                let r: Recipe = mode == .link
                    ? try await RecipeImporter.importRecipe(from: link, simplifyWithAI: ai)
                    : await RecipeImporter.importText(text, simplifyWithAI: ai)
                busy = false
                store.addRecipe(r)
                withAnimation(Theme.snappy) { store.openRecipeID = r.id }
                link = ""; text = ""
                onDone()
            } catch {
                busy = false
                self.error = (error as? LocalizedError)?.errorDescription ?? "Laden fehlgeschlagen: \(error.localizedDescription)"
            }
        }
    }
}

/// "Kategorie ›" menu for a recipe.
struct CategoryMenu: View {
    @Environment(AppStore.self) private var store
    let recipe: Recipe
    var body: some View {
        Menu("Kategorie") {
            ForEach(RecipeCategory.allCases) { c in
                Button { store.updateRecipe(recipe.id) { $0.category = c } } label: {
                    if recipe.category == c { Label("\(c.emoji) \(c.label)", systemImage: "checkmark") } else { Text("\(c.emoji) \(c.label)") }
                }
            }
            Divider()
            Button("Ohne Kategorie") { store.updateRecipe(recipe.id) { $0.category = nil } }
        }
    }
}
