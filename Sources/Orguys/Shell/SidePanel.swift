import SwiftUI
import OrguysCore

/// Second column of the shell: title, search and a tree/list for the current section.
struct SidePanel: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch store.section {
            case .projects: ProjectsPanel()
            case .notes: NotesPanel()
            case .recipes: RecipesPanel()
            case .calendar: CalendarPanel()
            case .wheel: WheelPanel()
            case .movies: MoviesPanel()
            case .settings: SettingsPanel()
            default: EmptyView()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Panel title row, aligned with the top bar.
struct PanelHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack {
            Text(title).font(.ui(16, .semibold))
            Spacer()
            trailing()
        }
        .padding(.horizontal, Theme.l)
        .padding(.top, 20)
        .frame(height: 76)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }
}

/// Selectable sidebar row with hover + count.
struct PanelRow<Leading: View>: View {
    let title: String
    var count: Int? = nil
    var selected = false
    var muted = false
    var indent: CGFloat = 0
    @ViewBuilder var leading: () -> Leading
    let action: () -> Void
    @ViewState private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                leading().frame(width: 16)
                Text(title)
                    .font(.ui(14, selected ? .medium : .regular))
                    .foregroundStyle(selected ? Theme.foreground : muted ? Theme.mutedText : Theme.foreground.opacity(0.85))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let count { CountPill(n: count, active: selected) }
            }
            .padding(.leading, 10 + indent)
            .padding(.trailing, 8)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .fill(selected ? Theme.fill : hover ? Theme.muted : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(Theme.quick, value: hover)
        .animation(Theme.quick, value: selected)
    }
}

// MARK: - Projects

struct ProjectsPanel: View {
    @Environment(AppStore.self) private var store
    @ViewState private var search = ""
    @ViewState private var expanded: Set<UUID> = []
    @ViewState private var renaming: UUID?
    @ViewState private var draft = ""
    @FocusState private var renameFocused: Bool

    var body: some View {
        let planner = store.planner
        PanelHeader(title: "Projekte") {
            Menu {
                Button("Neues Projekt") { let id = store.addProject(); startRename(id) }
                Button("Aus Vorlage …") { store.sheet = .templates }
            } label: { Image(systemName: "plus") } primaryAction: { let id = store.addProject(); startRename(id) }
                .menuStyle(.button).menuIndicator(.hidden)
                .buttonStyle(GhostButtonStyle(padding: 6)).fixedSize()
                .foregroundStyle(Theme.mutedText)
                .help("Neues Projekt (gedrückt halten: aus Vorlage)").accessibilityLabel("Neues Projekt")
        }
        VStack(alignment: .leading, spacing: Theme.m) {
            SearchField(prompt: "Aufgaben suchen …", text: $search)
            if !search.isEmpty {
                searchResults(planner)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        PanelRow(title: "Übersicht", count: store.data.tasks.filter { !$0.isDone }.count,
                                 selected: store.currentProjectID == nil) {
                            Image(systemName: "circle.hexagongrid").font(.system(size: 13)).foregroundStyle(Theme.mutedText)
                        } action: { store.openProject(nil) }
                        SectionLabel("Projekte").padding(.horizontal, 10).padding(.top, Theme.m).padding(.bottom, Theme.xs)
                        ForEach(Array(store.data.projects.enumerated()), id: \.element.id) { i, p in
                            projectRow(p, planner: planner).appear(i)
                        }
                        let due = store.reviewsDue
                        PanelRow(title: "Rückblick", count: due.isEmpty ? nil : due.count, muted: due.isEmpty) {
                            Image(systemName: "eye").font(.system(size: 13)).foregroundStyle(due.isEmpty ? Theme.mutedText : Theme.accent)
                        } action: {
                            store.sheet = .review((due.isEmpty ? store.data.projects.filter { ($0.reviewDays ?? 7) > 0 } : due).map(\.id))
                        }
                        .padding(.top, Theme.m)
                        .help(due.isEmpty ? "Alle Projekte durchsehen (gerade ist keins dran)" : "Diese Projekte sind wieder dran")
                        PanelRow(title: "Vorlagen", count: store.data.templates.isEmpty ? nil : store.data.templates.count, muted: true) {
                            Image(systemName: "square.on.square.dashed").font(.system(size: 13)).foregroundStyle(Theme.mutedText)
                        } action: { store.sheet = .templates }
                    }
                    .padding(.bottom, Theme.l)
                }
                .scrollIndicators(.never)
            }
        }
        .padding(.horizontal, Theme.m)
        .padding(.top, Theme.m)
        .animation(Theme.snappy, value: expanded)
        .onAppear { if let id = store.currentProjectID { expanded.insert(id) } }
    }

    @ViewBuilder
    private func projectRow(_ p: Project, planner: Planner) -> some View {
        let roots = planner.roots.filter { $0.projectID == p.id }
        let open = store.data.tasks.filter { $0.projectID == p.id && !$0.isDone }.count
        let isOpen = expanded.contains(p.id)
        if renaming == p.id {
            HStack(spacing: 10) {
                ProjectDot(color: Color(hex: p.colorHex))
                TextField("Name", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($renameFocused)
                    .onSubmit { commitRename(p.id) }
                    .onExitCommand { renaming = nil }
            }
            .font(.ui(14))
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.accent.opacity(0.8), lineWidth: 1.5))
        } else {
            PanelRow(title: p.name, count: open, selected: store.currentProjectID == p.id) {
                ZStack {
                    ProjectDot(color: Color(hex: p.colorHex)).opacity(roots.isEmpty ? 1 : 0)
                    if !roots.isEmpty {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(hex: p.colorHex))
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                            .onTapGesture { toggle(p.id) }
                    }
                }
            } action: {
                store.openProject(p.id)
                expanded.insert(p.id)
            }
            .onTapGesture(count: 2) { startRename(p.id) }
            .contextMenu { ProjectMenu(project: p) { startRename(p.id) } }
            if isOpen {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(roots) { t in
                        taskRow(t, depth: 0, planner: planner)
                    }
                }
                .padding(.leading, 18)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Theme.border).frame(width: 1).padding(.leading, 18).padding(.vertical, 6)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func taskRow(_ t: TaskItem, depth: Int, planner: Planner) -> AnyView {
        let kids = planner.kids(t.id)
        return AnyView(VStack(alignment: .leading, spacing: 0) {
            PanelRow(title: t.title.isEmpty ? "Ohne Titel" : t.title, count: kids.isEmpty ? nil : kids.filter { !$0.isDone }.count,
                     selected: store.selection == t.id, muted: t.isDone, indent: CGFloat(depth) * 14) {
                Image(systemName: t.isDone ? "checkmark.square.fill" : (kids.isEmpty ? "square" : "folder"))
                    .font(.system(size: 12))
                    .foregroundStyle(t.isDone ? Theme.accent : Theme.mutedText)
            } action: {
                store.selection = t.id
                store.goToBoard(t.id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    NotificationCenter.default.post(name: .orgizeRevealTask, object: t.id)
                }
            }
            if depth < 2 {
                ForEach(kids) { taskRow($0, depth: depth + 1, planner: planner) }
            }
        })
    }

    private func searchResults(_ planner: Planner) -> some View {
        let q = search.lowercased()
        let hits = store.data.tasks.filter { $0.title.lowercased().contains(q) }.prefix(40)
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if hits.isEmpty {
                    Text("Keine Treffer").font(.ui(13)).foregroundStyle(Theme.mutedText).padding(10)
                }
                ForEach(Array(hits)) { t in
                    PanelRow(title: t.title, selected: store.selection == t.id, muted: t.isDone) {
                        ProjectDot(color: Color(hex: store.project(t.projectID)?.colorHex ?? "#888888"), size: 8)
                    } action: {
                        store.selection = t.id
                        store.goToBoard(t.id)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            NotificationCenter.default.post(name: .orgizeRevealTask, object: t.id)
                        }
                    }
                }
            }
        }
        .scrollIndicators(.never)
    }

    private func toggle(_ id: UUID) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    private func startRename(_ id: UUID) {
        draft = store.project(id)?.name ?? ""
        renaming = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { renameFocused = true }
    }

    private func commitRename(_ id: UUID) {
        let n = draft.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { store.renameProject(id, n) }
        renaming = nil
    }
}

// MARK: - Notes

struct NotesPanel: View {
    @Environment(AppStore.self) private var store
    /// After a click on a note the list holds the keyboard: ⌫ deletes (⌘Z brings it back), ↑/↓ moves.
    @FocusState private var listFocused: Bool

    var body: some View {
        @Bindable var store = store
        PanelHeader(title: "Notizen") {
            Button { store.newNote() } label: { Image(systemName: "square.and.pencil") }
                .buttonStyle(GhostButtonStyle(padding: 6))
                .foregroundStyle(Theme.mutedText)
                .help("Neue Notiz (⌥⌘N)").accessibilityLabel("Neue Notiz")
        }
        VStack(alignment: .leading, spacing: Theme.m) {
            SearchField(text: $store.notesSearch)
            let tags = NoteTags.counts(store.data.notes)
            if !tags.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(tags, id: \.tag) { t in
                        let on = store.notesTag.map { NoteTags.same($0, t.tag) } ?? false
                        Button { withAnimation(Theme.snappy) { store.notesTag = on ? nil : t.tag } } label: {
                            HStack(spacing: 5) {
                                Text(t.tag).font(.ui(12, on ? .medium : .regular)).lineLimit(1)
                                Text("\(t.count)").font(.ui(11)).monospacedDigit().opacity(0.6)
                            }
                            .padding(.horizontal, 8).frame(height: 24)
                            .foregroundStyle(on ? Theme.onAccent : Theme.foreground.opacity(0.85))
                            .background(Capsule().fill(on ? Theme.accent : Theme.muted))
                            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.border))
                        }
                        .buttonStyle(.plain)
                        .help(on ? "Filter aufheben" : "Nur Notizen mit „\(t.tag)“")
                    }
                }
            }
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(store.sortedNotes.enumerated()), id: \.element.id) { i, note in
                        NoteRow(note: note, focused: listFocused) { listFocused = true }.appear(i)
                    }
                    if store.notesSearch.isEmpty && store.notesTag == nil { NoteTrash() }
                }
                .padding(.bottom, Theme.l)
            }
            .scrollIndicators(.never)
            .focusable()
            .focusEffectDisabled()
            .focused($listFocused)
            .onKeyPress(keys: [.delete, .deleteForward]) { _ in
                guard let id = store.openNoteID, store.note(id) != nil else { return .ignored }
                let notes = store.sortedNotes
                let i = notes.firstIndex { $0.id == id } ?? 0
                withAnimation(Theme.snappy) { store.deleteNote(id) }
                let rest = store.sortedNotes
                if !rest.isEmpty { store.openNoteID = rest[min(i, rest.count - 1)].id }
                return .handled
            }
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                let notes = store.sortedNotes
                guard !notes.isEmpty else { return .ignored }
                let i = notes.firstIndex { $0.id == store.openNoteID } ?? -1
                let j = press.key == .upArrow ? max(0, i - 1) : min(notes.count - 1, i + 1)
                store.openNoteID = notes[j].id
                return .handled
            }
        }
        .padding(.horizontal, Theme.m)
        .padding(.top, Theme.m)
    }
}

struct NoteRow: View {
    @Environment(AppStore.self) private var store
    let note: Note
    var focused = false
    var select: () -> Void = {}
    @ViewState private var hover = false

    var body: some View {
        let open = store.openNoteID == note.id, hidden = AppLock.shared.hides(note)
        Button { store.openNoteID = note.id; select() } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if note.isLocked == true { Image(systemName: hidden ? "lock.fill" : "lock.open").font(.system(size: 10)).foregroundStyle(Theme.mutedText).accessibilityLabel("Gesperrt") }
                    if note.isPinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(Theme.accent) }
                    if note.id == store.data.inboxNoteID {
                        Image(systemName: "tray.and.arrow.down").font(.system(size: 10)).foregroundStyle(Theme.mutedText)
                    }
                    Text(note.title).font(.ui(14, .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(note.updatedAt.formatted(Cal.shared.isDateInToday(note.updatedAt)
                                                  ? .dateTime.hour().minute() : .dateTime.day().month(.abbreviated)))
                        .font(.ui(12)).monospacedDigit().foregroundStyle(Theme.mutedText)
                }
                Text(hidden ? "Gesperrt" : note.preview).font(.ui(13)).foregroundStyle(Theme.mutedText).lineLimit(1)
                if !hidden, let tags = note.tags {
                    Text(tags.joined(separator: " · ")).font(.ui(11, .medium)).foregroundStyle(Theme.accent.opacity(0.85)).lineLimit(1)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .fill(open ? (focused ? Theme.accent.opacity(0.14) : Theme.fill) : hover ? Theme.muted : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(Theme.quick, value: hover)
        .contextMenu {
            Button(note.isPinned ? "Loslösen" : "Anheften") { store.togglePin(note.id) }
            Button("Als Markdown sichern …") { store.withNote(note, "die Notiz „\(note.title)“ zu sichern") { NoteExport.markdown($0) } }
            Button("Als PDF sichern …") { store.withNote(note, "die Notiz „\(note.title)“ zu sichern") { NoteExport.pdf($0) } }
            Button(note.isLocked == true ? "Sperre aufheben" : "Sperren") { store.setNoteLocked(note.id, note.isLocked != true) }
            Button("Löschen", role: .destructive) { store.deleteNote(note.id) }
                .keyboardShortcut(.delete, modifiers: [])
        }
    }
}

// MARK: - Recipes

struct RecipesPanel: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let all = store.data.recipes
        let sources = Dictionary(grouping: all.compactMap(\.sourceHost), by: { $0 }).mapValues(\.count)
            .sorted { $0.value > $1.value }
        PanelHeader(title: "Rezepte") {
            Button { NotificationCenter.default.post(name: .orgizeAddRecipe, object: nil) } label: { Image(systemName: "plus") }
                .buttonStyle(GhostButtonStyle(padding: 6))
                .foregroundStyle(Theme.mutedText)
                .help("Rezept hinzufügen").accessibilityLabel("Rezept hinzufügen")
        }
        VStack(alignment: .leading, spacing: Theme.m) {
            SearchField(prompt: "Rezepte oder Zutaten …", text: $store.recipeSearch)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    PanelRow(title: "Essensplan", selected: store.showMealPlan && store.openRecipeID == nil) {
                        Image(systemName: "calendar").font(.system(size: 13)).foregroundStyle(Theme.mutedText)
                    } action: { withAnimation(Theme.snappy) { store.openRecipeID = nil; store.showMealPlan = true } }
                    filterRow("Aus dem Vorrat", "cabinet", nil, .pantry)
                    filterRow("Alle Rezepte", "book", all.count, .all)
                    filterRow("Favoriten", "heart", all.filter(\.isFavorite).count, .favorites)
                    filterRow("Bis 30 Minuten", "timer", all.filter { ($0.minutes ?? 999) <= 30 }.count, .quick)
                    let cats = RecipeCategory.allCases.filter { c in all.contains { $0.category == c } }
                    if !cats.isEmpty {
                        PanelSection("Kategorien") {
                            ForEach(cats) { c in
                                PanelRow(title: c.label, count: all.filter { $0.category == c }.count,
                                         selected: store.recipeFilter == .category(c) && store.openRecipeID == nil) {
                                    Text(c.emoji).font(.system(size: 12))
                                } action: {
                                    withAnimation(Theme.snappy) { store.recipeFilter = .category(c); store.openRecipeID = nil }
                                }
                            }
                        }
                    }
                    let diets = RecipeDiet.allCases.map { d in (d, all.filter { $0.diet?.fits(d) == true }.count) }.filter { $0.1 > 0 }
                    if !diets.isEmpty {
                        PanelSection("Ernährung") {
                            ForEach(diets, id: \.0) { d, n in
                                PanelRow(title: d.label, count: n,
                                         selected: store.recipeFilter == .diet(d) && store.openRecipeID == nil) {
                                    Text(d.emoji).font(.system(size: 12))
                                } action: {
                                    withAnimation(Theme.snappy) { store.recipeFilter = .diet(d); store.openRecipeID = nil }
                                }
                            }
                        }
                    }
                    let ingredients = RecipesPanel.commonIngredients(all)
                    if !ingredients.isEmpty {
                        PanelSection("Zutaten", open: false, badge: store.recipeIngredients.isEmpty ? nil : "\(store.recipeIngredients.count)") {
                            if !store.recipeIngredients.isEmpty {
                                Button("Auswahl zurücksetzen") { withAnimation(Theme.snappy) { store.recipeIngredients = [] } }
                                    .buttonStyle(.plain).font(.ui(11)).foregroundStyle(Theme.mutedText).padding(.horizontal, 10)
                            }
                            FlowLayout(spacing: 5) {
                                ForEach(ingredients, id: \.self) { name in
                                    let on = store.recipeIngredients.contains(name)
                                    Button {
                                        withAnimation(Theme.snappy) {
                                            if on { store.recipeIngredients.remove(name) } else { store.recipeIngredients.insert(name) }
                                            store.openRecipeID = nil
                                        }
                                    } label: {
                                        Text(name).font(.ui(12, on ? .medium : .regular))
                                            .padding(.horizontal, 8).frame(height: 24)
                                            .foregroundStyle(on ? Theme.onAccent : Theme.foreground.opacity(0.85))
                                            .background(Capsule().fill(on ? Theme.accent : Theme.muted))
                                            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.border))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 8)
                        }
                    }
                    if !sources.isEmpty {
                        PanelSection("Quellen") {
                            ForEach(sources, id: \.key) { host, n in
                                filterRow(host, "link", n, .source(host))
                            }
                        }
                    }
                    if !all.isEmpty {
                        PanelSection("Zuletzt") {
                            ForEach(all.prefix(6)) { r in
                                PanelRow(title: r.title, selected: store.openRecipeID == r.id) {
                                    Image(systemName: "fork.knife").font(.system(size: 12)).foregroundStyle(Theme.mutedText)
                                } action: { withAnimation(Theme.snappy) { store.openRecipeID = r.id } }
                            }
                        }
                    }
                }
                .padding(.bottom, Theme.l)
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, Theme.m)
        .padding(.top, Theme.m)
    }

    /// Ingredient names used by the recipes, most frequent first (for the filter chips).
    static func commonIngredients(_ recipes: [Recipe]) -> [String] {
        var count: [String: Int] = [:]
        for r in recipes {
            for name in Set(r.ingredients.map { RecipesPanel.key($0.name) }) where name.count > 2 { count[name, default: 0] += 1 }
        }
        return count.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(18).map(\.key)
    }

    /// "brauner Zucker" → "Zucker", "Liter Apfelsaft" → "Apfelsaft": the last noun is the ingredient.
    static func key(_ name: String) -> String {
        let words = name.replacingOccurrences(of: #"\(.*?\)"#, with: "", options: .regularExpression)
            .split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        let noun = words.last { $0.first?.isUppercase == true } ?? words.last ?? name
        return noun.trimmingCharacters(in: .punctuationCharacters)
    }

    private func filterRow(_ title: String, _ symbol: String, _ n: Int?, _ f: RecipeFilter) -> some View {
        PanelRow(title: title, count: n, selected: store.recipeFilter == f && store.openRecipeID == nil && !store.showMealPlan) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Theme.mutedText)
        } action: {
            withAnimation(Theme.snappy) {
                store.recipeFilter = f
                store.openRecipeID = nil
            }
        }
    }
}

extension Notification.Name {
    static let orgizeAddRecipe = Notification.Name("orgize.addRecipe")
}

/// Right-click on a project, the same in the sidebar and on its card in the overview.
struct ProjectMenu: View {
    @Environment(AppStore.self) private var store
    let project: Project
    let rename: () -> Void
    private static let colors = ["Blau", "Grün", "Gelb", "Pink", "Violett", "Türkis", "Rot", "Grau"]
    var body: some View {
        Button("Öffnen") { store.openProject(project.id) }
        Button("Umbenennen", action: rename)
        Menu("Farbe") {
            ForEach(Project.palette.indices, id: \.self) { i in
                Button(Self.colors[i % Self.colors.count]) { store.recolorProject(project.id, i) }
            }
        }
        GoogleColorMenu(project: project)
        Menu("Rückblick") {
            Button("Jetzt durchsehen …") { store.sheet = .review([project.id]) }
            Divider()
            ReviewIntervalMenu(project: project)
        }
        Button("Als Vorlage sichern …") { store.sheet = .saveTemplate(project.id) }
        Divider()
        Button("Projekt löschen", role: .destructive) { store.deleteProject(project.id) }
    }
}

/// Context menu: which Google Calendar colour belongs to this project folder.
struct GoogleColorMenu: View {
    @Environment(AppStore.self) private var store
    let project: Project
    var body: some View {
        Menu("Google-Kalenderfarbe") {
            Button { store.setProjectGoogleColor(project.id, nil) } label: {
                if project.googleColorID == nil { Label("Keine", systemImage: "checkmark") } else { Text("Keine") }
            }
            // Your named colours first, then Google's standard ones.
            ForEach([store.data.namedColors, store.data.otherColors].filter { !$0.isEmpty }, id: \.self) { group in
                Divider()
                ForEach(group) { c in
                    let owner = store.data.projects.first { $0.googleColorID == c.id && $0.id != project.id }
                    Button { store.setProjectGoogleColor(project.id, c.id) } label: {
                        let name = store.data.colorName(c.id)
                        let title = owner.map { "\(name) (jetzt \($0.name))" } ?? name
                        if project.googleColorID == c.id { Label(title, systemImage: "checkmark") } else { Text(title) }
                    }
                }
            }
        }
    }
}

/// A side-panel section whose title folds it in and out (remembered per title).
struct PanelSection<Content: View>: View {
    let title: String
    var badge: String? = nil
    @ViewBuilder var content: () -> Content
    @AppStorage private var open: Bool

    init(_ title: String, open: Bool = true, badge: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.badge = badge
        self.content = content
        _open = AppStorage(wrappedValue: open, "panel.open." + title)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button { withAnimation(Theme.snappy) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    SectionLabel(title)
                    if let badge {
                        Text(badge).font(.ui(10, .semibold)).foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 5).background(Capsule().fill(Theme.accent))
                    }
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(open ? 0 : -90)).foregroundStyle(Theme.mutedText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10).padding(.top, Theme.m).padding(.bottom, Theme.xs)
            if open {
                VStack(alignment: .leading, spacing: 2) { content() }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}
