import SwiftUI
import AppKit
import OrguysCore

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
            } else if store.showMealPlan {
                MealPlanView(scrolls: scrolls).transition(.opacity)
            } else if store.recipeFilter == .pantry && store.recipeSearch.isEmpty {
                PantryRecipesView(scrolls: scrolls).transition(.opacity)
            } else {
                grid.transition(.opacity)
            }
        }
        .animation(Theme.snappy, value: store.openRecipeID)
        .onReceive(NotificationCenter.default.publisher(for: .orgizeAddRecipe)) { _ in showImport = true }
        .onAppear { store.structureRecipes() }
        .onChange(of: store.data.recipes.count) { store.structureRecipes() }
        .autoTranslateRecipes()
        .sheet(isPresented: $showImport) { ImportRecipeSheet { showImport = false } }
    }

    private var filtered: [Recipe] {
        let q = store.recipeSearch.trimmingCharacters(in: .whitespaces).lowercased()
        return store.data.recipes.filter { r in
            let f: Bool = switch store.recipeFilter {
            case .all, .pantry: true
            case .favorites: r.isFavorite
            case .quick: (r.minutes ?? 999) <= 30
            case .source(let h): r.sourceHost == h
            case .category(let c): r.category == c
            case .diet(let d): r.diet?.fits(d) == true
            }
            guard f else { return false }
            if !store.recipeIngredients.isEmpty {
                let have = Set(r.ingredients.map { RecipesPanel.key($0.name) })
                guard store.recipeIngredients.isSubset(of: have) else { return false }
            }
            if let k = store.recipeMaxKcal { guard let m = r.displayMacros, m.kcal <= Double(k) else { return false } }
            if let t = store.recipeMaxMinutes { guard let m = r.minutes, m <= t else { return false } }
            // Several words or a comma list ("butter, zucker") must all appear: in the title or the ingredients.
            let terms = q.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init).filter { $0.count > 1 }
            return terms.allSatisfy { t in r.title.lowercased().contains(t) || r.ingredients.contains { $0.name.lowercased().contains(t) } }
        }
    }

    private var grid: some View {
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xl) {
                PageHeader(title: title, subtitle: subtitle) {
                    if !store.data.recipes.isEmpty { RecipeFilterBar() }
                }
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
        case .all, .pantry: "Rezepte"
        case .favorites: "Favoriten"
        case .quick: "Schnelle Rezepte"
        case .source(let h): h
        case .category(let c): c.label
        case .diet(let d): d.label
        }
    }

    private var subtitle: String {
        let n = filtered.count
        let base = n == 1 ? "1 Rezept" : "\(n) Rezepte"
        return n == 1 ? base : base + " · Link einfügen, orguys macht ein kurzes Rezept daraus"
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
                    HStack(spacing: 4) {
                        if let c = recipe.category {
                            Text("\(c.emoji) \(c.label)").font(.ui(11, .medium)).foregroundStyle(Theme.beige)
                                .padding(.horizontal, 7).frame(height: 22)
                                .background(Capsule().fill(.black.opacity(0.5)))
                        }
                        if let d = recipe.diet {
                            Text("\(d.emoji) \(d.short)").font(.ui(11, .semibold)).foregroundStyle(Theme.onAccent)
                                .padding(.horizontal, 7).frame(height: 22)
                                .background(Capsule().fill(Theme.lime.opacity(0.9)))
                        }
                    }
                    .padding(Theme.s)
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .bottomLeading) {
                    if let host = recipe.sourceHost {
                        Text(host).font(.ui(11, .medium)).foregroundStyle(Theme.beige)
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
                        if let m = recipe.displayMacros { MacroBars(macros: m) }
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
                        if let u = SafeFile.webURL(recipe.sourceURL) { Button("Quelle öffnen") { NSWorkspace.shared.open(u) } }
                        Button("Zutaten auf Einkaufsliste") { store.addIngredients(store.scaled(recipe, servings: recipe.servings).filter { !store.inPantry($0.name) }, from: recipe.title) }
                        Menu("Einplanen") {
                            ForEach(0..<7, id: \.self) { n in
                                let d = Cal.add(days: n, to: Cal.day(Date()))
                                Button(n == 0 ? "Heute Abend" : n == 1 ? "Morgen Abend" : Fmt.weekdayDay.string(from: d)) {
                                    store.planMeal(MealPlanEntry(day: d, meal: .dinner, recipeID: recipe.id, servings: recipe.servings))
                                    store.toast = .init(text: "\(recipe.title) eingeplant")
                                }
                            }
                        }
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
                .foregroundStyle(recipe.isFavorite ? Theme.accent : Theme.beige)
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
                if let k = recipe.displayMacros?.kcal { item("flame", "\(Int(k)) kcal") }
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
            if let k = recipe.displayMacros?.kcal { Badge(text: "\(Int(k)) kcal", systemImage: "flame") }
            Badge(text: "\(servings ?? recipe.servings) Port.", systemImage: "person.2")
            Badge(text: "\(recipe.steps.count) Schritte", systemImage: "list.number")
        }
    }
}

struct IngredientList: View {
    @Environment(AppStore.self) private var store
    let recipe: Recipe
    let servings: Int
    var compact = false
    /// Right-click "Habe ich nicht …" (the cook view only).
    var swappable = false

    var body: some View {
        let factor = Double(servings) / Double(max(recipe.servings, 1))
        // Each ingredient once with the whole amount; below it what it is for ("Päckchen, Glasur").
        let totals = IngredientTotals.of(recipe)
        VStack(alignment: .leading, spacing: compact ? 6 : 0) {
            ForEach(Array(totals.enumerated()), id: \.offset) { i, total in
                let members = total.indices.map { recipe.ingredients[$0] }
                let ing = members[0]
                // Real ingredients first, then seasoning under its own small heading.
                if total.condiment, i > 0, !totals[i - 1].condiment {
                    Text(IngredientTotals.seasoningTitle).font(.ui(compact ? 11.5 : 12, .medium)).foregroundStyle(Theme.mutedText)
                        .padding(.top, compact ? 8 : 18).padding(.bottom, compact ? 0 : 2)
                }
                HStack(alignment: .firstTextBaseline, spacing: Theme.m) {
                    Text(total.amountText(factor: factor) ?? "")
                        .font(.ui(compact ? 13 : 14, .medium)).monospacedDigit()
                        .foregroundStyle(Theme.foreground)
                        .frame(width: compact ? 64 : 84, alignment: .trailing)
                        .contentTransition(.numericText())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(total.name).font(.ui(compact ? 13 : 15)).foregroundStyle(Theme.foreground.opacity(0.9))
                        if !compact, let n = total.scaledNote(factor: factor), !n.isEmpty {
                            HStack(spacing: 6) {
                                Text(n).font(.ui(12.5)).foregroundStyle(Theme.mutedText)
                                if members.contains(where: { store.swaps[$0.id] != nil }) {
                                    Text("nur heute").font(.ui(11, .medium)).foregroundStyle(Theme.accent)
                                        .padding(.horizontal, 6).padding(.vertical, 1)
                                        .background(Capsule().fill(Theme.accentSoft))
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .background(RoundedRectangle(cornerRadius: 5).fill(members.contains { $0.edited == true } ? Theme.accent.opacity(0.07) : .clear).padding(-3))
                .contentShape(Rectangle())
                .swapMenu(swappable ? recipe.id : nil, ing)
                .padding(.vertical, compact ? 0 : 9)
                .overlay(alignment: .bottom) {
                    if !compact && i < totals.count - 1 && totals[i + 1].condiment == total.condiment {
                        Rectangle().fill(Theme.border).frame(height: 1)
                    }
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
            Text("\(Text("\(name) ").foregroundStyle(Theme.mutedText))\(Text("\(Int(g)) g").foregroundStyle(Theme.foreground))")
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
    /// The steps column has no room for ingredients next to the text.
    @ViewState private var narrow = false
    /// The recipe card floats beside the steps: left or right, or minimised to a small pill.
    @AppStorage("recipe.cardRight") private var cardRight = false
    @AppStorage("recipe.cardMinimized") private var cardMinimized = false
    @ViewState private var cardDrag: CGFloat = 0
    @ViewState private var editing = false
    @AppStorage("recipe.showTimeline") private var showTimeline = false
    @AppStorage("recipe.fullText") private var fullStepText = false
    @AppStorage("recipe.keepAwake") private var keepAwake = true

    var body: some View {
        let base = store.recipe(recipeID) ?? Recipe(title: "")
        let r = editing ? base : store.withSwaps(base)
        let servings = self.servings > 0 ? self.servings : r.servings
        let done = r.steps.filter(\.done).count
        HStack(alignment: .top, spacing: 0) {
            if !cardRight && !cardMinimized { recipeCard(r, servings: servings).transition(.move(edge: .leading).combined(with: .opacity)) }
            stepsColumn(r, done: done, servings: servings)
            if cardRight && !cardMinimized { recipeCard(r, servings: servings).transition(.move(edge: .trailing).combined(with: .opacity)) }
        }
        .overlay(alignment: cardRight ? .topTrailing : .topLeading) {
            if cardMinimized { minimizedPill(r).padding(Theme.m).transition(.scale(scale: 0.8).combined(with: .opacity)) }
        }
        .animation(Theme.snappy, value: cardRight)
        .animation(Theme.snappy, value: cardMinimized)
        .animation(Theme.snappy, value: done)
        .modifier(KeepAwake(trigger: done))
        .onAppear {
            if self.servings == 0 { self.servings = r.servings }
            #if DEBUG
            if let n = ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT_SERVINGS"].flatMap(Int.init) { self.servings = n } // captures only
            #endif
        }
        .onChange(of: share.servingsVersion) {
            if share.isSharing(r.id), let n = share.remoteServings { withAnimation(Theme.snappy) { self.servings = n } }
        }
        .onChange(of: servings) { _, n in if share.isSharing(r.id), n > 0 { share.sendServings(n) } }
        .sheet(item: Binding(get: { store.swapRequest?.recipeID == recipeID ? store.swapRequest : nil },
                             set: { store.swapRequest = $0 })) { req in
            SwapSheet(request: req, servings: servings).environment(store)
        }
    }

    /// Small pill for the minimised recipe card: title, and a click brings the card back.
    private func minimizedPill(_ r: Recipe) -> some View {
        Button { cardMinimized = false } label: {
            HStack(spacing: 8) {
                Image(systemName: "book.pages").font(.system(size: 12, weight: .medium))
                Text(r.title).font(.ui(13, .medium)).lineLimit(1).frame(maxWidth: 220)
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.mutedText)
            }
            .padding(.horizontal, 12).frame(height: 34)
            .glassPanel(radius: 17)
        }
        .buttonStyle(.plain)
        .help("Rezept wieder aufklappen")
    }

    /// The floating recipe card. Drag its top bar sideways to move it to the other side.
    private func recipeCard(_ r: Recipe, servings: Int) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Rezept").font(.ui(12, .medium)).foregroundStyle(Theme.mutedText)
                Capsule().fill(Theme.mutedText.opacity(0.35)).frame(width: 30, height: 4).frame(maxWidth: .infinity)
                Button { cardRight.toggle() } label: {
                    Image(systemName: cardRight ? "arrow.left.to.line" : "arrow.right.to.line").font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(GhostButtonStyle(padding: 5)).foregroundStyle(Theme.mutedText)
                .help(cardRight ? "Nach links" : "Nach rechts")
                Button { cardMinimized = true } label: {
                    Image(systemName: "minus").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle(padding: 5)).foregroundStyle(Theme.mutedText)
                .help("Minimieren: mehr Platz für die Schritte")
            }
            .padding(.horizontal, Theme.m).padding(.top, Theme.s).padding(.bottom, 2)
            .contentShape(Rectangle())
            .pointerStyle(.grabIdle)
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { cardDrag = $0.translation.width }
                .onEnded { v in
                    if v.translation.width > 80 { cardRight = true } else if v.translation.width < -80 { cardRight = false }
                    withAnimation(Theme.snappy) { cardDrag = 0 }
                })
            MaybeScroll(scrolls: scrolls) {
                recipeContent(r, servings: servings).padding(.horizontal, Theme.l).padding(.bottom, Theme.l).padding(.top, Theme.s)
            }
        }
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.cardColor))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.border))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 14, y: 4)
        .offset(x: cardDrag * 0.4)
        .padding(Theme.m)
        .resizableWidth("recipeCard", default: 400, range: 320...640, edge: cardRight ? .leading : .trailing)
    }

    @ViewBuilder
    private func participants(_ r: Recipe) -> some View {
        if share.isSharing(r.id) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Gerade dabei").font(Typo.headline)
                    Spacer()
                    Circle().fill(Theme.green).frame(width: 7, height: 7)
                    Text("live").font(.ui(12)).foregroundStyle(Theme.mutedText)
                }
                HStack(spacing: 8) {
                    Text(ShareAvatar.emoji(for: share.sessionName)).font(.system(size: 18)).frame(width: 30, height: 30)
                        .background(Circle().fill(Theme.accentSoft))
                    Text(share.sessionName).font(.ui(13.5))
                    Text("du").font(.ui(11.5, .medium)).foregroundStyle(Theme.mutedText)
                        .padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Theme.muted))
                    Spacer(minLength: 4)
                    let mine = share.doneBy.values.filter { $0 == share.sessionName }.count
                    if mine > 0 { Text("\(mine) ✓").font(.ui(12)).foregroundStyle(Theme.mutedText).monospacedDigit() }
                }
                if share.people.allSatisfy({ $0 == share.sessionName }) {
                    Text("Sobald jemand beitritt oder etwas abhakt, erscheint er hier.")
                        .font(.ui(12.5)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(share.people.filter { $0 != share.sessionName }, id: \.self) { name in
                    HStack(spacing: 8) {
                        Text(ShareAvatar.emoji(for: name)).font(.system(size: 18)).frame(width: 30, height: 30)
                            .background(Circle().fill(Theme.muted))
                        Text(name).font(.ui(13.5))
                        Spacer(minLength: 4)
                        let n = share.doneBy.values.filter { $0 == name }.count
                        if n > 0 { Text("\(n) ✓").font(.ui(12)).foregroundStyle(Theme.mutedText).monospacedDigit() }
                        Button { Task { await share.remove(name) } } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.mutedText)
                                .frame(width: 22, height: 22).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("\(name) aus der Sitzung entfernen")
                        .accessibilityLabel("\(name) entfernen")
                    }
                    .contextMenu { Button("\(name) entfernen", role: .destructive) { Task { await share.remove(name) } } }
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .pageCard(padding: Theme.l)
            .animation(Theme.snappy, value: share.people)
        }
    }

    private func recipeContent(_ r: Recipe, servings: Int) -> some View {
                VStack(alignment: .leading, spacing: Theme.l) {
                    participants(r)
                    RecipeImage(recipe: r, height: 210)
                    if editing {
                        TextField("Titel", text: Binding(get: { r.title }, set: { v in store.updateRecipe(r.id) { $0.title = v; $0.titleEdited = true } }),
                                  axis: .vertical)
                            .textFieldStyle(.plain).font(.ui(24, .semibold))
                            .padding(6).background(RoundedRectangle(cornerRadius: 8).fill(Theme.accent.opacity(0.06)))
                    } else {
                        Text(r.title).font(.ui(24, .semibold)).tracking(-0.3).fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, r.titleEdited == true ? 4 : 0)
                            .background(RoundedRectangle(cornerRadius: 6).fill(r.titleEdited == true ? Theme.accent.opacity(0.06) : .clear))
                    }
                    if let lang = r.translatedFrom {
                        Label("Automatisch übersetzt aus \(Locale.current.localizedString(forLanguageCode: lang) ?? lang)", systemImage: "character.book.closed")
                            .font(.ui(12)).foregroundStyle(Theme.mutedText)
                    }
                    RecipeMeta(recipe: r, servings: servings)
                    HStack(spacing: Theme.s) {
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
                    DietMenu(recipe: r)
                    }
                    VStack(alignment: .leading, spacing: Theme.s) {
                        HStack {
                            Text("Zutaten").font(Typo.headline)
                            Spacer()
                            stepper(servings)
                        }
                        if editing { IngredientEditor(recipe: store.recipe(recipeID) ?? r) } else { IngredientList(recipe: r, servings: servings, swappable: true) }
                    }
                    .pageCard(padding: Theme.l)
                    RecipePersonal(recipe: r)
                    if let m = r.displayMacros { MacroBars(macros: m).pageCard(padding: Theme.l) }
                    if r.steps.count > 1 {
                        Button { withAnimation(Theme.snappy) { showTimeline.toggle() } } label: {
                            Label(showTimeline ? "Zeitstrahl ausblenden" : "Ablauf als Zeitstrahl", systemImage: "chart.bar.xaxis")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(OutlineButtonStyle(height: 36))
                    }
                    HStack(spacing: Theme.s) {
                        AddIngredientsButton(recipe: store.recipe(recipeID) ?? r, servings: servings)
                        if let u = SafeFile.webURL(r.sourceURL) {
                            Button { NSWorkspace.shared.open(u) } label: { Label("Quelle", systemImage: "arrow.up.right") }
                                .buttonStyle(OutlineButtonStyle(height: 36))
                        }
                    }
                }
    }

    private func stepsButtons(_ r: Recipe, base: Recipe, done: Int, servings: Int) -> some View {
        HStack(spacing: Theme.s) {
            if editing {
                Button { withAnimation(Theme.snappy) { editing = false } } label: { Label("Fertig", systemImage: "checkmark") }
                    .buttonStyle(PrimaryButtonStyle())
            } else {
                Button { withAnimation(Theme.snappy) { editing = true } } label: { Label("Bearbeiten", systemImage: "pencil") }
                    .buttonStyle(OutlineButtonStyle())
            }
            if !editing { NewTimerButton(recipe: r); RecipeShareMenu(recipe: base, servings: servings) }
            Menu {
                Button { withAnimation(Theme.snappy) { showTimeline.toggle() } } label: {
                    Label(showTimeline ? "Zeitstrahl ausblenden" : "Als Zeitstrahl zeigen", systemImage: "chart.bar.xaxis")
                }
                .labelStyle(.titleAndIcon)
                Toggle("Schritte als ganzer Text", isOn: $fullStepText)
                Toggle("Bildschirm anlassen", isOn: $keepAwake)
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(GhostButtonStyle()).fixedSize()
            if done > 0 && !editing {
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
        .fixedSize()
    }

    private func stepsColumn(_ base: Recipe, done: Int, servings: Int) -> some View {
            // Amounts for the chosen servings, also those inside step texts and notes. Editing shows what is stored.
            let r = editing ? base : ServingText.scaled(base, to: servings)
            return MaybeScroll(scrolls: scrolls) {
                VStack(alignment: .leading, spacing: Theme.l) {
                    VStack(alignment: .leading, spacing: 2) {
                        let title = Text("Schritte").font(Typo.largeTitle).tracking(-0.4).fixedSize()
                        // In a narrow column the buttons show only their symbol, then move below the title.
                        ViewThatFits(in: .horizontal) {
                            HStack { title; Spacer(); stepsButtons(r, base: base, done: done, servings: servings) }
                            HStack { title; Spacer(); stepsButtons(r, base: base, done: done, servings: servings).labelStyle(.iconOnly) }
                            VStack(alignment: .leading) { title; stepsButtons(r, base: base, done: done, servings: servings).labelStyle(.iconOnly) }
                        }
                        Text(done == r.steps.count && done > 0 ? "Alles erledigt. Guten Appetit!" : "\(done) von \(r.steps.count) erledigt · zum Abhaken antippen")
                            .font(Typo.callout).foregroundStyle(Theme.mutedText)
                            .contentTransition(.numericText())
                    }
                    ProgressLine(done: done, total: r.steps.count)
                    CookTogetherBar(recipe: base, servings: servings)
                    if showTimeline && !editing {
                        RecipeTimelineView(recipe: r) { withAnimation(Theme.snappy) { showTimeline = false } }.pageCard(padding: Theme.l)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if editing { StepsEditor(recipe: r) } else {
                    VStack(spacing: Theme.s) {
                        let current = r.steps.firstIndex { !$0.done }
                        let sections = RecipeStructure.sections(r)
                        ForEach(Array(r.steps.enumerated()), id: \.element.id) { i, step in
                            if let part = sections.first(where: { $0.start == i }) { StepDivider(title: part.title, first: i == 0) }
                            StepRow(index: i + 1, step: step, current: i == current, recipe: r, section: sections.last { $0.start <= i }?.title, stacked: narrow,
                                    stamp: share.isSharing(r.id) && step.done ? share.doneBy[i] : nil,
                                    me: share.sessionName) {
                                withAnimation(Theme.snappy) { store.toggleStep(r.id, step.id) }
                                if share.isSharing(r.id) { share.sendStep(index: i, done: !step.done) }
                            }
                            .appear(i)
                        }
                    }
                    }
                    if !showTimeline && !editing && r.steps.count > 1 {
                        Button { withAnimation(Theme.snappy) { showTimeline = true } } label: {
                            Label("Ablauf als Zeitstrahl", systemImage: "chart.bar.xaxis")
                                .font(.ui(13)).foregroundStyle(Theme.mutedText)
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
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
                .frame(maxWidth: 900, alignment: .leading)
                .padding(narrow ? Theme.l : Theme.page)
                .onGeometryChange(for: Bool.self) { $0.size.width < 540 } action: { narrow = $0 }
                .frame(maxWidth: .infinity, alignment: cardMinimized ? .center : .leading)
            }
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

/// Between the parts of a method: "Glasur" and a hairline.
struct StepDivider: View {
    let title: String
    var first = false
    var body: some View {
        HStack(spacing: Theme.m) {
            Text(title).font(.ui(13, .semibold)).foregroundStyle(Theme.foreground)
            Rectangle().fill(Theme.borderStrong).frame(height: 1)
        }
        .padding(.top, first ? 0 : Theme.l).padding(.bottom, 2)
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityAddTraits(.isHeader)
    }
}

/// One step in three columns: number (tick), the ingredients it needs with their state, what to do.
struct StepRow: View {
    let index: Int
    let step: RecipeStep
    let current: Bool
    /// With the amounts for the chosen servings.
    var recipe: Recipe? = nil
    /// Heading above this step; not repeated in its text.
    var section: String? = nil
    /// Ingredients above the text instead of next to it.
    var stacked = false
    /// Cooking together: who ticked this step (shown as a stamp).
    var stamp: String? = nil
    var me: String = ""
    let toggle: () -> Void
    @ViewState private var hover = false
    @AppStorage("recipe.fullText") private var fullText = false

    var body: some View {
        let ings = (step.ingredientIDs ?? []).compactMap { id in recipe?.ingredients.first { $0.id == id } }
        let text = RecipeStructure.withoutHeading(step.text, section)
        Button(action: toggle) {
            HStack(alignment: .top, spacing: Theme.l) {
                ZStack {
                    Text("\(index)").font(.ui(15, .semibold)).monospacedDigit()
                        .foregroundStyle(current ? Theme.onAccent : Theme.mutedText)
                        .opacity(step.done ? 0 : 1)
                    CheckCircle(done: step.done, size: 32, ring: .clear).opacity(step.done ? 1 : 0)
                }
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(step.done ? .clear : current ? Theme.accent : Theme.fill))
                let row = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.s)) : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.l))
                row {
                if recipe != nil && !(stacked && ings.isEmpty) {
                    VStack(alignment: .leading, spacing: 7) {
                        if ings.isEmpty {
                            Text("–").font(.ui(14)).foregroundStyle(Theme.mutedText.opacity(0.6))
                        }
                        ForEach(ings) { ing in
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(alignment: .firstTextBaseline, spacing: 5) {
                                    if let a = ing.amount {
                                        Text(RecipeFormat.amount(a, unit: ing.unit)).font(.ui(14, .semibold)).monospacedDigit()
                                    }
                                    Text(ing.name).font(.ui(14))
                                }
                                if let n = RecipeStructure.withoutPart(ing.note, section), !n.isEmpty {
                                    Text(n).font(.ui(12.5)).foregroundStyle(Theme.mutedText)
                                }
                            }
                            .padding(.horizontal, ing.edited == true ? 5 : 0).padding(.vertical, ing.edited == true ? 2 : 0)
                            .background(RoundedRectangle(cornerRadius: 5).fill(ing.edited == true ? Theme.accent.opacity(0.07) : .clear))
                            .swapMenu(recipe?.id, ing)
                        }
                    }
                    .frame(width: stacked ? nil : 210, alignment: .leading)
                    .padding(.top, 5)
                    .strikethrough(step.done, color: Theme.mutedText)
                    Rectangle().fill(Theme.border).frame(width: stacked ? nil : 1, height: stacked ? 1 : nil).padding(.vertical, 2)
                }
                VStack(alignment: .leading, spacing: 6) {
                    // Same font for every state: highlighting must not change line breaks.
                    Group {
                        if fullText {
                            Text(text)
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(RecipeStructure.keywords(text).enumerated()), id: \.offset) { _, line in
                                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                                        Circle().fill(Theme.mutedText.opacity(0.6)).frame(width: 4, height: 4).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 4 }
                                        Text(line)
                                    }
                                }
                            }
                        }
                    }
                    .font(.ui(15.5))
                    .lineSpacing(3)
                    .foregroundStyle(step.done ? Theme.mutedText : Theme.foreground)
                    .strikethrough(step.done, color: Theme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(fullText ? "" : step.text)
                    if step.minutes != nil || step.passive == true {
                        HStack(spacing: 6) {
                            if let m = step.minutes, step.done { Badge(text: RecipeFormat.duration(m), systemImage: "timer") }
                            if step.passive == true { Badge(text: "läuft nebenbei", systemImage: "hourglass") }
                        }
                    }
                    if let stamp {
                        CookStamp(name: stamp, me: stamp == me)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 5)
                .padding(.bottom, stacked && !step.done && RecipeStructure.timerMinutes(step.text) != nil ? 32 : 0) // room for the timer button
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(Theme.l)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(current ? Theme.accentSoft : hover ? Theme.muted : step.edited == true ? Theme.accent.opacity(0.04)
                      : step.done ? Theme.cardColor : Theme.foreground.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(current ? Theme.accent.opacity(0.6) : Theme.border, lineWidth: current ? 1.5 : 1))
            .contentShape(Rectangle())
            .opacity(step.done ? 0.7 : 1)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) { if !step.done { timerButton.padding(Theme.m) } }
        .onHover { hover = $0 }
        .animation(Theme.quick, value: hover)
        .animation(Theme.snappy, value: step.done)
        .animation(Theme.snappy, value: current)
        .animation(.spring(response: 0.28, dampingFraction: 0.55), value: stamp)
    }

    /// Sits on top of the row, since the whole row is already the button that ticks the step.
    @ViewBuilder private var timerButton: some View {
        // Only where the recipe names a time itself; `step.minutes` may be an estimate for the timeline.
        if let m = RecipeStructure.timerMinutes(step.text) {
            if let t = CookTimers.shared.timer(for: step.id) {
                Button { CookTimers.shared.remove(t.id) } label: {
                    Label { CookCountdown(timer: t) } icon: { Image(systemName: t.rang ? "bell.fill" : "timer") }
                }
                .buttonStyle(PrimaryButtonStyle(height: 28)).help("Timer beenden")
            } else {
                Button { CookTimers.shared.start(step: index - 1, of: recipe, minutes: Double(m)) } label: {
                    Label("Timer \(RecipeFormat.duration(m))", systemImage: "play.fill")
                }
                .buttonStyle(OutlineButtonStyle(height: 28))
            }
        }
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
                    Text("Link von Chefkoch & Co. einfügen. orguys liest Zutaten und Schritte und macht daraus ein kurzes Rezept.")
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
                Text("Link einfügen, eine Kochbuchseite fotografieren oder Text hineinkopieren.").font(.ui(14)).foregroundStyle(Theme.mutedText)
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
    enum Mode: Hashable { case link, photo, text }
    @ViewState private var mode: Mode = .link
    @ViewState private var link = ""
    @ViewState private var text = ""
    /// Text read from a photo, to be checked before it becomes a recipe.
    @ViewState private var scanned = ""
    @ViewState private var reading = false
    @ViewState private var busy = false
    @ViewState private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            SegmentedTabs(items: [(Mode.link, "Link"), (.photo, "Foto"), (.text, "Text")], selection: $mode)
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
                Text("orguys lädt nur diese eine Seite und ihr Foto. Funktioniert mit allen Seiten, die Rezeptdaten mitliefern (Chefkoch, Lecker, Kitchen Stories, …).")
                    .font(.ui(12)).foregroundStyle(Theme.mutedText)
                if !store.data.network.recipeImport {
                    HStack(spacing: Theme.s) {
                        Image(systemName: "network.slash").foregroundStyle(Theme.mutedText)
                        Text("Internetzugriff für Rezept-Links ist aus. Rezepte als Text gehen immer.")
                            .font(.ui(12)).foregroundStyle(Theme.mutedText)
                        Spacer()
                        Button("Erlauben") { store.setNetwork(.recipeImport, true); error = nil }
                            .buttonStyle(OutlineButtonStyle(height: 28))
                    }
                }
            } else if mode == .photo {
                RecipePhotoField(text: $scanned, error: $error, reading: $reading)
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
            if busy {
                // Skeleton of the recipe that is being read.
                HStack(alignment: .top, spacing: Theme.m) {
                    SkeletonBlock(width: 112, height: 84, radius: 10)
                    VStack(alignment: .leading, spacing: 10) {
                        SkeletonBlock(width: 200, height: 14)
                        HStack(spacing: 6) { ForEach(0..<3, id: \.self) { _ in SkeletonBlock(width: 54, height: 16, radius: 8) } }
                        SkeletonLines(count: 2, height: 9)
                    }
                }
                .padding(Theme.m)
                .background(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.border))
                .transition(.opacity.combined(with: .move(edge: .top)))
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
                        if busy { LoadingSpinner(size: 14, color: Theme.onAccent) }
                        Text(busy ? "Lese Rezept …" : mode == .link ? "Importieren" : "Übernehmen")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy || reading || (mode == .link ? link.isEmpty : (mode == .photo ? scanned : text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .keyboardShortcut(.defaultAction)
            }
        }
        .onChange(of: mode) { error = nil }
        .animation(Theme.snappy, value: mode)
        .animation(Theme.snappy, value: error)
        .animation(Theme.snappy, value: busy)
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
                    : await RecipeImporter.importText(mode == .photo ? scanned : text, simplifyWithAI: ai)
                busy = false
                store.addRecipe(r)
                withAnimation(Theme.snappy) { store.openRecipeID = r.id }
                link = ""; text = ""; scanned = ""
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

/// Filters on the recipe page: calories per serving and total time.
struct RecipeFilterBar: View {
    @Environment(AppStore.self) private var store
    @ViewState private var showQuiz = false

    var body: some View {
        HStack(spacing: Theme.s) {
            Button { showQuiz = true } label: { Label("Was koche ich?", systemImage: "sparkles") }
                .buttonStyle(OutlineButtonStyle())
                .sheet(isPresented: $showQuiz) { MealQuizSheet { showQuiz = false } }
            menu("flame", store.recipeMaxKcal.map { "bis \($0) kcal" } ?? "Kalorien",
                 active: store.recipeMaxKcal != nil,
                 options: [300, 400, 500, 600, 800].map { ($0, "bis \($0) kcal pro Portion") }) { store.recipeMaxKcal = $0 }
            menu("timer", store.recipeMaxMinutes.map { "bis \($0) Min." } ?? "Kochzeit",
                 active: store.recipeMaxMinutes != nil,
                 options: [15, 20, 30, 45, 60, 90].map { ($0, "bis \($0) Minuten") }) { store.recipeMaxMinutes = $0 }
            if store.recipeMaxKcal != nil || store.recipeMaxMinutes != nil {
                Button("Zurücksetzen") { withAnimation(Theme.snappy) { store.recipeMaxKcal = nil; store.recipeMaxMinutes = nil } }
                    .buttonStyle(GhostButtonStyle()).foregroundStyle(Theme.mutedText)
            }
        }
    }

    private func menu(_ symbol: String, _ label: String, active: Bool, options: [(Int, String)],
                      set: @escaping (Int?) -> Void) -> some View {
        Menu {
            Button("Alle") { withAnimation(Theme.snappy) { set(nil) } }
            Divider()
            ForEach(options, id: \.0) { v, text in Button(text) { withAnimation(Theme.snappy) { set(v) } } }
        } label: {
            Label(label, systemImage: symbol)
        }
        .menuStyle(.button).menuIndicator(.visible)
        .buttonStyle(OutlineButtonStyle())
        .tint(active ? Theme.accent : nil)
        .fixedSize()
    }
}

/// Who ticked a step while cooking together: their animal and name, small under the step.
struct CookStamp: View {
    let name: String
    var me = false

    /// Small line under a ticked step: the person's animal and name.
    var body: some View {
        HStack(spacing: 5) {
            Text(ShareAvatar.emoji(for: name)).font(.system(size: 12))
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.muted))
            Text(me ? "\(name) (du)" : name).font(.ui(12)).lineLimit(1)
        }
        .foregroundStyle(Theme.mutedText)
        .help("Abgehakt von \(name)")
    }
}


// MARK: - Diet tag

/// Vegetarisch / Vegan picker next to the category.
struct DietMenu: View {
    @Environment(AppStore.self) private var store
    let recipe: Recipe

    var body: some View {
        Menu {
            ForEach(RecipeDiet.allCases) { d in
                Button("\(d.emoji) \(d.label)") { store.updateRecipe(recipe.id) { $0.diet = d } }
            }
            Divider()
            Button("Mit Fleisch oder Fisch") { store.updateRecipe(recipe.id) { $0.diet = nil } }
        } label: {
            HStack(spacing: 6) {
                Text(recipe.diet.map { "\($0.emoji) \($0.label)" } ?? "Ernährung")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.ui(13, .medium))
            .foregroundStyle(recipe.diet == nil ? Theme.mutedText : Theme.accent)
        }
        .menuStyle(.button).menuIndicator(.hidden)
        .buttonStyle(OutlineButtonStyle(height: 30))
        .fixedSize()
        .help("Vegetarisch oder vegan markieren")
    }
}
