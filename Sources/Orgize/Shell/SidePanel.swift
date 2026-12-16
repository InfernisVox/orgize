import SwiftUI
import OrgizeCore

/// Second column of the shell: title, search and a tree/list for the current section.
struct SidePanel: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch store.section {
            case .projects: ProjectsPanel()
            case .notes: NotesPanel()
            case .recipes: RecipesPanel()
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
            Button { let id = store.addProject(); startRename(id) } label: { Image(systemName: "plus") }
                .buttonStyle(GhostButtonStyle(padding: 6))
                .foregroundStyle(Theme.mutedText)
                .help("Neues Projekt")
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
            .contextMenu { projectMenu(p) }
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

    @ViewBuilder
    private func projectMenu(_ p: Project) -> some View {
        Button("Öffnen") { store.openProject(p.id) }
        Button("Umbenennen") { startRename(p.id) }
        Menu("Farbe") {
            ForEach(Project.palette.indices, id: \.self) { i in
                Button(colorName(i)) { store.recolorProject(p.id, i) }
            }
        }
        Divider()
        Button("Projekt löschen", role: .destructive) { store.deleteProject(p.id) }
    }

    private func colorName(_ i: Int) -> String {
        ["Blau", "Grün", "Gelb", "Pink", "Violett", "Türkis", "Rot", "Grau"][i % 8]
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

    var body: some View {
        @Bindable var store = store
        PanelHeader(title: "Notizen") {
            Button { store.newNote() } label: { Image(systemName: "square.and.pencil") }
                .buttonStyle(GhostButtonStyle(padding: 6))
                .foregroundStyle(Theme.mutedText)
                .help("Neue Notiz (⌥⌘N)")
        }
        VStack(alignment: .leading, spacing: Theme.m) {
            SearchField(text: $store.notesSearch)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(store.sortedNotes.enumerated()), id: \.element.id) { i, note in
                        NoteRow(note: note).appear(i)
                    }
                }
                .padding(.bottom, Theme.l)
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, Theme.m)
        .padding(.top, Theme.m)
    }
}

struct NoteRow: View {
    @Environment(AppStore.self) private var store
    let note: Note
    @ViewState private var hover = false

    var body: some View {
        let open = store.openNoteID == note.id
        Button { store.openNoteID = note.id } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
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
                Text(note.preview).font(.ui(13)).foregroundStyle(Theme.mutedText).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .fill(open ? Theme.fill : hover ? Theme.muted : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(Theme.quick, value: hover)
        .contextMenu {
            Button(note.isPinned ? "Loslösen" : "Anheften") { store.togglePin(note.id) }
            Button("Löschen", role: .destructive) { store.deleteNote(note.id) }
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
                .help("Rezept hinzufügen")
        }
        VStack(alignment: .leading, spacing: Theme.m) {
            SearchField(prompt: "Rezepte oder Zutaten …", text: $store.recipeSearch)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    filterRow("Alle Rezepte", "book", all.count, .all)
                    filterRow("Favoriten", "heart", all.filter(\.isFavorite).count, .favorites)
                    filterRow("Bis 30 Minuten", "timer", all.filter { ($0.minutes ?? 999) <= 30 }.count, .quick)
                    if !sources.isEmpty {
                        SectionLabel("Quellen").padding(.horizontal, 10).padding(.top, Theme.m).padding(.bottom, Theme.xs)
                        ForEach(sources, id: \.key) { host, n in
                            filterRow(host, "link", n, .source(host))
                        }
                    }
                    if !all.isEmpty {
                        SectionLabel("Zuletzt").padding(.horizontal, 10).padding(.top, Theme.m).padding(.bottom, Theme.xs)
                        ForEach(all.prefix(6)) { r in
                            PanelRow(title: r.title, selected: store.openRecipeID == r.id) {
                                Image(systemName: "fork.knife").font(.system(size: 12)).foregroundStyle(Theme.mutedText)
                            } action: { withAnimation(Theme.snappy) { store.openRecipeID = r.id } }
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

    private func filterRow(_ title: String, _ symbol: String, _ n: Int, _ f: RecipeFilter) -> some View {
        PanelRow(title: title, count: n, selected: store.recipeFilter == f && store.openRecipeID == nil) {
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
