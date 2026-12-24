import SwiftUI
import OrguysCore

/// Apple-Notes-like notes with a small, collapsible suggestion drawer.
struct NotesView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Group {
            if let id = store.openNoteID, let n = store.note(id), AppLock.shared.hides(n) {
                LockedView(title: n.title, reason: "die Notiz „\(n.title)“ zu zeigen").id(id)
            } else if let id = store.openNoteID, store.note(id) != nil {
                NoteEditor(noteID: id).id(id)
                    .transition(.opacity)
            } else {
                EmptyState(symbol: "note.text", title: "Keine Notiz",
                           text: "Neue Notiz mit ⌥⌘N oder über Spotlight „Zu orguys hinzufügen“.") {
                    Button("Neue Notiz") { store.newNote() }.buttonStyle(PrimaryButtonStyle())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Theme.quick, value: store.openNoteID)
        .onAppear {
            if store.openNoteID == nil || store.note(store.openNoteID) == nil { store.openNoteID = store.sortedNotes.first?.id }
        }
    }
}

/// shadcn-style empty state: icon tile, title, muted text, action.
struct EmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let text: String
    @ViewBuilder var actions: () -> Actions
    var body: some View {
        VStack(spacing: Theme.m) {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundStyle(Theme.mutedText)
                .frame(width: 48, height: 48)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.fill))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.border))
            Text(title).font(.ui(17, .semibold))
            Text(text).font(.ui(14)).foregroundStyle(Theme.mutedText).multilineTextAlignment(.center).frame(maxWidth: 360)
            actions().padding(.top, Theme.xs)
        }
        .padding(Theme.xxl)
        .appear()
    }
}

struct NoteEditor: View {
    @Environment(AppStore.self) private var store
    let noteID: UUID
    @AppStorage("notesDrawerOpen") private var drawerOpen = true
    @ViewState private var analysis = NoteAnalysis()
    @ViewState private var aiExtra: NoteAnalysis?
    @ViewState private var aiBusy = false
    @ViewState private var slash = SlashMenu()
    /// Title the links of other notes use.
    @ViewState private var title = ""

    var body: some View {
        let note = store.note(noteID) ?? Note()
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.m) {
                HStack(spacing: Theme.s) {
                    Badge(text: note.updatedAt.formatted(.dateTime.day().month(.wide).year().hour().minute()), systemImage: "clock")
                    if note.isLocked == true {
                        Button { AppLock.shared.lock() } label: { Badge(text: "Jetzt sperren", systemImage: "lock.open") }.buttonStyle(.plain)
                            .help("Alle gesperrten Notizen und Belege wieder verdecken")
                    }
                    if note.isPinned { Badge(text: "Angeheftet", systemImage: "pin", style: .soft(Theme.accent)) }
                    let linked = store.data.tasks.filter { $0.noteID == note.id }.count
                    if linked > 0 { Badge(text: "\(linked) Aufgaben", systemImage: "square.stack.3d.up") }
                }
                .padding(.horizontal, 5)
                NoteTagBar(note: note).padding(.horizontal, 5)
                NoteToolbar(note: note, menu: slash)
                MarkdownEditor(text: Binding(get: { store.note(noteID)?.body ?? "" },
                                             set: { store.setNoteBody(noteID, $0) }), menu: slash)
                    .id(noteID)
                    .overlay(alignment: .topLeading) {
                        GeometryReader { g in
                            if slash.active {
                                // Opens upwards when there is no room below the line.
                                let h = min(CGFloat(max(slash.items.count, 1)) * 44 + 40, 340)
                                let below = slash.anchor.y + 4
                                let y = below + h > g.size.height ? max(slash.anchor.y - 28 - h, 0) : below
                                SlashMenuView(menu: slash)
                                    .offset(x: min(max(slash.anchor.x - 6, 0), max(g.size.width - 290, 0)), y: y)
                                    .transition(.opacity)
                            }
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Text("/ für Blöcke, [[ für Notizen").font(.ui(11)).foregroundStyle(Theme.mutedText.opacity(0.7)).padding(6)
                    }
                AttachmentsView(items: note.attachments ?? []) { store.setNoteAttachments(noteID, $0) }
                    .padding(.horizontal, 5).padding(.bottom, Theme.m)
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, Theme.xxl)
            .padding(.top, Theme.xl)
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
        .onAppear {
            title = note.title
            slash.noteTitles = { store.sortedNotes.filter { $0.id != noteID && !$0.title.contains("[") && !$0.title.contains("]") }.map(\.title) }
            slash.openLink = { store.openNote(titled: $0) }
            slash.pasteImage = { png in
                let f = FileManager.default.temporaryDirectory.appendingPathComponent("Bild \(Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted))).png")
                defer { try? FileManager.default.removeItem(at: f) }
                do {
                    try png.write(to: f)
                    store.setNoteAttachments(noteID, (store.note(noteID)?.attachments ?? []) + [try AttachmentFiles.add(f)])
                } catch { NSAlert(error: error).runModal() }
            }
        }
        // Links to this note follow its first line, once you stop typing there or leave.
        .task(id: note.title) {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { followTitle() }
        }
        .onDisappear { followTitle() }
        .onChange(of: store.data.tasks.count) { refresh() }
        .onChange(of: store.data.shopping.count) { refresh() }
    }

    private func followTitle() {
        guard let n = store.note(noteID), !title.isEmpty, n.title != title else { return }
        store.renameLinks(from: title, note: noteID)
        title = n.title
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
            Rectangle().fill(Theme.border).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Label("Vorschläge", systemImage: "sparkles").font(.ui(14, .semibold))
                        if aiBusy { LoadingSpinner(size: 12) }
                        Spacer()
                        Button { withAnimation(.spring(duration: 0.3)) { drawerOpen = false } } label: {
                            Image(systemName: "chevron.right.2")
                        }
                        .buttonStyle(GhostButtonStyle(padding: 4)).font(.ui(11))
                    }
                    if aiBusy {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(0..<2, id: \.self) { _ in
                                VStack(alignment: .leading, spacing: 8) {
                                    SkeletonBlock(width: 140, height: 12)
                                    SkeletonLines(count: 2, height: 9)
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.border))
                            }
                        }
                        .transition(.opacity)
                    }
                    if count == 0 && !aiBusy {
                        Text("Keine neuen Vorschläge. Schreib z. B. „Folien vorbereiten bis Freitag“ oder „Milch kaufen“.")
                            .font(.ui(13)).foregroundStyle(.secondary)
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
                                    .buttonStyle(.plain).font(.ui(12)).foregroundStyle(Theme.accent)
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
                    BacklinksSection(note: note)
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
            .background(Theme.sidebar)
            .resizableWidth("notesDrawer", default: 304, range: 260...560, edge: .leading)
            .transition(.move(edge: .trailing).combined(with: .opacity))
        } else {
            // Collapsed: a small pill at the side.
            Button { withAnimation(.spring(duration: 0.3)) { drawerOpen = true } } label: {
                VStack(spacing: 6) {
                    Image(systemName: "sparkles")
                    Text("\(count)").font(.ui(12, .semibold)).monospacedDigit()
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
        store.goToBoard(store.selection)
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
            Text(s.title).font(.ui(14, .medium)).lineLimit(2)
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
                    .buttonStyle(GhostButtonStyle(padding: 4)).font(.ui(11))
                    .help("Ignorieren").accessibilityLabel("Ignorieren")
            }
        }
        .padding(Theme.m)
        .cardStyle(radius: 10)
    }
}

struct ProductSuggestionCard: View {
    @Environment(AppStore.self) private var store
    let p: ProductSuggestion
    let noteID: UUID

    var body: some View {
        HStack(spacing: 8) {
            Text(p.emoji).font(.ui(22))
            VStack(alignment: .leading, spacing: 4) {
                Text(p.name).font(.ui(14, .medium))
                HStack(spacing: 4) {
                    ForEach(p.categories, id: \.self) { id in
                        let c = Catalog.category(id)
                        Button { store.acceptProduct(p, category: id, from: noteID) } label: {
                            Text("\(c.emoji) \(c.name)").font(.ui(12)).lineLimit(1)
                        }
                        .buttonStyle(ChipStyle(on: id == p.categories.first))
                        .help("Zur Einkaufsliste: \(c.name)")
                    }
                }
            }
            Spacer(minLength: 0)
            Button { store.markHandled(p.key, in: noteID) } label: { Image(systemName: "xmark") }
                .buttonStyle(GhostButtonStyle(padding: 4)).font(.ui(11))
                .help("Ignorieren").accessibilityLabel("Ignorieren")
        }
        .padding(Theme.m)
        .cardStyle(radius: 10)
    }
}
