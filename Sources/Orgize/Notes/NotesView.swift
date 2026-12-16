import SwiftUI
import OrgizeCore

/// Apple-Notes-like notes with a small, collapsible suggestion drawer.
struct NotesView: View {
    @Environment(AppStore.self) private var store
    @ViewState private var search = ""

    var body: some View {
        HStack(alignment: .top, spacing: Theme.gutter) {
            list
                .frame(width: 320)
            Group {
                if let id = store.openNoteID, store.note(id) != nil {
                    NoteEditor(noteID: id).id(id)
                } else {
                ContentUnavailableView {
                    Label("Keine Notiz", systemImage: "note.text")
                } description: {
                    Text("Neue Notiz mit ⌥⌘N oder über Spotlight „Zu Orgize hinzufügen“.")
                } actions: {
                    Button("Neue Notiz") { store.newNote() }.buttonStyle(PrimaryButtonStyle())
                }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardColor))
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .padding(.top, Theme.s)
        }
        .padding(.horizontal, Theme.page)
        .padding(.bottom, 96)
        .onAppear {
            if store.openNoteID == nil || store.note(store.openNoteID) == nil { store.openNoteID = sorted.first?.id }
        }
    }

    private var sorted: [Note] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return store.data.notes
            .filter { q.isEmpty || $0.body.lowercased().contains(q) }
            .sorted { a, b in
                if a.isPinned != b.isPinned { return a.isPinned }
                return a.updatedAt > b.updatedAt
            }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Theme.l) {
            PageHeader(title: "Notizen", subtitle: "\(store.data.notes.count) Notizen") {
                Button { store.newNote() } label: { Image(systemName: "square.and.pencil") }
                    .buttonStyle(GlassCircleButtonStyle())
                    .help("Neue Notiz (⌥⌘N)")
            }
            .padding(.top, Theme.s)
            HStack(spacing: Theme.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 14))
                TextField("Suchen", text: $search).textFieldStyle(.plain).font(Typo.body)
            }
            .padding(.horizontal, Theme.m)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous).fill(Theme.fill))
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(sorted.enumerated()), id: \.element.id) { i, note in
                        if i > 0 { Divider().padding(.leading, Theme.l) }
                        row(note)
                    }
                }
                .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardColor))
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            }
            .scrollIndicators(.never)
        }
    }

    private func row(_ note: Note) -> some View {
        let open = store.openNoteID == note.id
        let linked = store.data.tasks.filter { $0.noteID == note.id }.count
        return Button { store.openNoteID = note.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if note.isPinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.orange) }
                    if note.id == store.data.inboxNoteID { Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 10)).foregroundStyle(.secondary) }
                    Text(note.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(note.updatedAt.formatted(Cal.shared.isDateInToday(note.updatedAt) ? .dateTime.hour().minute() : .dateTime.day().month(.abbreviated)))
                        .monospacedDigit()
                    Text(note.preview).lineLimit(1).foregroundStyle(.secondary)
                }
                .font(Typo.subhead)
                if linked > 0 {
                    Label("\(linked) Knoten", systemImage: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.l).padding(.vertical, Theme.m)
            .background(open ? Theme.accent.opacity(0.14) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(note.isPinned ? "Loslösen" : "Anheften") { store.togglePin(note.id) }
            Button("Löschen", role: .destructive) { store.deleteNote(note.id) }
        }
    }
}

struct NoteEditor: View {
    @Environment(AppStore.self) private var store
    let noteID: UUID
    @AppStorage("notesDrawerOpen") private var drawerOpen = true
    @ViewState private var analysis = NoteAnalysis()
    @ViewState private var aiExtra: NoteAnalysis?
    @ViewState private var aiBusy = false

    var body: some View {
        let note = store.note(noteID) ?? Note()
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(note.updatedAt.formatted(.dateTime.day().month(.wide).year().hour().minute()))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                TextEditor(text: Binding(get: { store.note(noteID)?.body ?? "" },
                                         set: { store.setNoteBody(noteID, $0) }))
                    .font(.system(size: 16))
                    .lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 22)
            }
            .padding(.top, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            drawer(note)
        }
        .task(id: note.body) {
            // Debounced, cheap rule-based pass on every edit.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let n = store.note(noteID) else { return }
            analysis = store.suggestions(for: n, extra: aiExtra)
            // Optional on-device model, much less often.
            guard store.data.useAppleIntelligence, NoteAI.isAvailable else { return }
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            aiBusy = true
            let extra = await NoteAI.analyze(n.body)
            aiBusy = false
            guard !Task.isCancelled, let extra else { return }
            aiExtra = extra
            if let n = store.note(noteID) { analysis = store.suggestions(for: n, extra: extra) }
        }
        .onChange(of: store.data.tasks.count) { refresh() }
        .onChange(of: store.data.shopping.count) { refresh() }
        .toolbar {
            ToolbarItem {
                Button { withAnimation(.spring(duration: 0.3)) { drawerOpen.toggle() } } label: {
                    Label("Vorschläge", systemImage: "sparkles")
                }
                .help("Vorschläge ein-/ausblenden")
            }
        }
    }

    private func refresh() {
        if let n = store.note(noteID) { analysis = store.suggestions(for: n, extra: aiExtra) }
    }

    // MARK: Drawer

    @ViewBuilder
    private func drawer(_ note: Note) -> some View {
        let count = analysis.tasks.count + analysis.products.count
        let linked = store.data.tasks.filter { $0.noteID == note.id }
        if drawerOpen {
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Label("Vorschläge", systemImage: "sparkles").font(.system(size: 14, weight: .semibold))
                        if aiBusy { ProgressView().controlSize(.mini) }
                        Spacer()
                        Button { withAnimation(.spring(duration: 0.3)) { drawerOpen = false } } label: {
                            Image(systemName: "chevron.right.2")
                        }
                        .buttonStyle(GhostButtonStyle(padding: 4)).font(.system(size: 11))
                    }
                    if count == 0 {
                        Text("Keine neuen Vorschläge. Schreib z. B. „Folien vorbereiten bis Freitag“ oder „Milch kaufen“.")
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    if !analysis.tasks.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                SectionLabel("Aufgaben")
                                Spacer()
                                if analysis.tasks.count > 1 {
                                    Button("Alle als Knoten") {
                                        for t in analysis.tasks { store.acceptTask(t, from: noteID) }
                                    }
                                    .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.accent)
                                }
                            }
                            ForEach(analysis.tasks) { TaskSuggestionCard(s: $0, noteID: noteID) }
                        }
                    }
                    if !analysis.products.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel("Einkaufen")
                            ForEach(analysis.products) { ProductSuggestionCard(p: $0, noteID: noteID) }
                        }
                    }
                    if !linked.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            SectionLabel("Verknüpfte Knoten")
                            ForEach(linked) { t in
                                TaskLine(task: t, planner: store.planner) { reveal(t.id) }
                            }
                        }
                    }
                }
                .padding(Theme.l)
            }
            .frame(width: 296)
            .background(Theme.background.opacity(0.6))
            .transition(.move(edge: .trailing).combined(with: .opacity))
        } else {
            // Collapsed: a small pill at the side.
            Button { withAnimation(.spring(duration: 0.3)) { drawerOpen = true } } label: {
                VStack(spacing: 6) {
                    Image(systemName: "sparkles")
                    Text("\(count)").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                }
                .padding(.vertical, 10).padding(.horizontal, 7)
                .glassPanel(radius: 12)
            }
            .buttonStyle(.plain)
            .help("\(analysis.tasks.count) Aufgaben, \(analysis.products.count) Produkte erkannt")
            .padding(.trailing, 10)
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, 14)
            .transition(.opacity)
        }
    }

    private func reveal(_ id: UUID) {
        store.selection = id
        store.section = .board
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
        }
    }
}

struct TaskSuggestionCard: View {
    @Environment(AppStore.self) private var store
    let s: TaskSuggestion
    let noteID: UUID

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(s.title).font(.system(size: 14, weight: .medium)).lineLimit(2)
            if s.due != nil || s.priority != nil || !s.people.isEmpty {
                FlowLayout(spacing: 4) {
                    if let p = s.priority { PriorityBadge(priority: p) }
                    if let d = s.due { Badge(text: Fmt.due(d), systemImage: "calendar") }
                    ForEach(s.people, id: \.self) { Badge(text: $0, systemImage: "person") }
                }
            }
            HStack(spacing: 6) {
                Button { store.acceptTask(s, from: noteID) } label: {
                    Label("Als Knoten", systemImage: "plus")
                }
                .buttonStyle(OutlineButtonStyle())
                Spacer()
                Button { store.markHandled(s.key, in: noteID) } label: { Image(systemName: "xmark") }
                    .buttonStyle(GhostButtonStyle(padding: 4)).font(.system(size: 11))
                    .help("Ignorieren")
            }
        }
        .padding(Theme.m)
        .cardStyle(radius: 16)
    }
}

struct ProductSuggestionCard: View {
    @Environment(AppStore.self) private var store
    let p: ProductSuggestion
    let noteID: UUID

    var body: some View {
        HStack(spacing: 8) {
            Text(p.emoji).font(.system(size: 22))
            VStack(alignment: .leading, spacing: 4) {
                Text(p.name).font(.system(size: 14, weight: .medium))
                HStack(spacing: 4) {
                    ForEach(p.categories, id: \.self) { id in
                        let c = Catalog.category(id)
                        Button { store.acceptProduct(p, category: id, from: noteID) } label: {
                            Text("\(c.emoji) \(c.name)").font(.system(size: 12)).lineLimit(1)
                        }
                        .buttonStyle(ChipStyle(on: id == p.categories.first))
                        .help("Zur Einkaufsliste: \(c.name)")
                    }
                }
            }
            Spacer(minLength: 0)
            Button { store.markHandled(p.key, in: noteID) } label: { Image(systemName: "xmark") }
                .buttonStyle(GhostButtonStyle(padding: 4)).font(.system(size: 11))
                .help("Ignorieren")
        }
        .padding(Theme.m)
        .cardStyle(radius: 16)
    }
}
