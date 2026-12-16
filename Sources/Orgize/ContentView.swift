import SwiftUI
import OrgizeCore

struct ContentView: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @Environment(\.undoManager) private var undoManager
    @ViewState private var showDetails = false
    @ViewState private var columnVisibility: NavigationSplitViewVisibility = .all

    private var taskSection: Bool { store.section == .board || store.section == .timeline }

    var body: some View {
        @Bindable var store = store
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
        } detail: {
            ZStack(alignment: .top) {
                Group {
                    switch store.section {
                    case .home: HomeView()
                    case .board: BoardView()
                    case .timeline: GanttView()
                    case .notes: NotesView()
                    case .shopping: ShoppingView()
                    }
                }
                .transition(.opacity)
                if store.showQuickAdd {
                    QuickAddPanel()
                        .padding(.top, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.3), value: store.showQuickAdd)
            .animation(.easeInOut(duration: 0.18), value: store.section)
            .inspector(isPresented: Binding(get: { showDetails && taskSection && store.selectedTask != nil },
                                            set: { showDetails = $0 })) {
                Group {
                    if let t = store.selectedTask { InspectorView(task: t) }
                }
                .inspectorColumnWidth(min: 270, ideal: 300, max: 380)
            }
        }
        .toolbar { toolbar }
        .navigationTitle(store.section.label)
        .onAppear { store.undoManager = undoManager }
        .onChange(of: undoManager) { _, m in store.undoManager = m }
        .onReceive(NotificationCenter.default.publisher(for: .orgizeShowDetails)) { note in
            if let id = note.object as? UUID {
                store.selection = id
                showDetails = true
            } else {
                showDetails = false
            }
        }
        .onOpenURL(perform: open)
        .onReceive(NotificationCenter.default.publisher(for: .orgizeSetMode)) { note in
            if let m = note.object as? AppSection { store.section = m }
        }
    }

    /// orgize://task/<uuid> · orgize://note/<uuid> · orgize://home · orgize://notes · orgize://shopping
    /// orgize://capture?text=…
    private func open(_ url: URL) {
        switch url.host {
        case "task":
            guard let id = UUID(uuidString: url.lastPathComponent) else { return }
            store.selection = id
            if !taskSection { store.section = .board }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
            }
        case "note":
            store.openNoteID = UUID(uuidString: url.lastPathComponent)
            store.section = .notes
        case "capture":
            let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "text" }?.value ?? ""
            store.capture(text)
            store.openNoteID = store.data.inboxNoteID
            store.section = .notes
        case "notes": store.section = .notes
        case "shopping": store.section = .shopping
        case "board": store.section = .board
        case "timeline": store.section = .timeline
        default: store.section = .home
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if taskSection {
                Button { NotificationCenter.default.post(name: .orgizeNewNode, object: false) } label: {
                    Label("Neue Aufgabe", systemImage: "plus")
                }
                .help("Neue Aufgabe (⌘N)")
            }
            Button { store.showQuickAdd.toggle() } label: { Label("Schnell hinzufügen", systemImage: "bolt") }
                .help("Schnell hinzufügen (⌥ Leertaste)")
            if store.data.calendar.isConnected {
                Button { Task { await sync.sync() } } label: {
                    Label("Synchronisieren", systemImage: syncSymbol)
                }
                .help(syncHelp)
                .disabled(sync.isBusy)
            }
            if taskSection {
                Button {
                    if store.selection == nil { showDetails = false } else { showDetails.toggle() }
                } label: { Label("Details", systemImage: "sidebar.right") }
                .help("Details zur Auswahl")
                .disabled(store.selection == nil)
            }
        }
    }

    private var syncSymbol: String {
        switch sync.status {
        case .error: "exclamationmark.arrow.triangle.2.circlepath"
        case .syncing, .connecting: "arrow.triangle.2.circlepath.circle"
        case .idle: "arrow.triangle.2.circlepath"
        }
    }

    private var syncHelp: String {
        if case .error(let m) = sync.status { return m }
        if let d = store.data.calendar.lastSync { return "Zuletzt synchronisiert \(d.formatted(.relative(presentation: .named)))" }
        return "Google Kalender synchronisieren"
    }
}

extension Notification.Name {
    static let orgizeSetMode = Notification.Name("orgize.setMode")
}

// MARK: - Sidebar

struct SidebarView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let planner = store.planner
        List {
            Section {
                ForEach(AppSection.allCases) { s in
                    Button { store.section = s } label: {
                        HStack(spacing: 9) {
                            Image(systemName: s.symbol)
                                .frame(width: 18)
                                .foregroundStyle(store.section == s ? Color.accentColor : .secondary)
                            Text(s.label)
                            Spacer()
                            badge(for: s, planner)
                        }
                        .font(.system(size: 13, weight: store.section == s ? .semibold : .regular))
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(store.section == s ? RoundedRectangle(cornerRadius: 7).fill(Theme.muted).padding(.horizontal, 6) : nil)
                }
            }
            if let focus = planner.focus {
                Section("Fokus") { row(focus, planner) }
            }
            let overdue = planner.overdue
            if !overdue.isEmpty {
                Section("Überfällig") { ForEach(overdue) { row($0, planner) } }
            }
            Section("Diese Woche · KW \(Cal.weekNumber(Date()))") {
                let week = planner.thisWeek
                if week.isEmpty {
                    Text("Nichts getimeboxt").foregroundStyle(.secondary).font(.system(size: 12))
                }
                ForEach(week) { row($0, planner) }
            }
        }
        .listStyle(.sidebar)
    }

    @ViewBuilder
    private func badge(for s: AppSection, _ planner: Planner) -> some View {
        switch s {
        case .board:
            let n = planner.allConflicts.count
            if n > 0 {
                Label("\(n)", systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(.titleAndIcon).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.orange)
                    .help("\(n) Terminkonflikte")
            }
        case .shopping:
            let n = store.data.shopping.filter { !$0.done }.count
            if n > 0 { Text("\(n)").font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary) }
        default: EmptyView()
        }
    }

    private func row(_ t: TaskItem, _ planner: Planner) -> some View {
        Button {
            store.selection = t.id
            if store.section != .board && store.section != .timeline { store.section = .board }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                NotificationCenter.default.post(name: .orgizeRevealTask, object: t.id)
            }
        } label: {
            HStack(spacing: 8) {
                KindGlyph(kind: t.kind, color: t.accent(in: planner), size: 8)
                Text(t.title.isEmpty ? "Ohne Titel" : t.title)
                    .lineLimit(1)
                    .strikethrough(t.isDone, color: .secondary)
                    .foregroundStyle(t.isDone ? .secondary : .primary)
                Spacer(minLength: 2)
                if !planner.conflicts(of: t.id).isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.system(size: 9))
                }
                if t.priority == .urgent { Image(systemName: "flame.fill").foregroundStyle(.red).font(.system(size: 9)) }
                if let i = t.interval {
                    Text(Fmt.dayMonth.string(from: i.end)).font(.system(size: 10.5)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .font(.system(size: 12.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(store.selection == t.id ? RoundedRectangle(cornerRadius: 7).fill(Theme.muted).padding(.horizontal, 6) : nil)
    }
}

// MARK: - Quick add

struct QuickAddPanel: View {
    @Environment(AppStore.self) private var store
    @ViewState private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let parsed = QuickAdd.parse(text)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.fill").foregroundStyle(.orange)
                TextField("Aufgabe … z. B. „UI Design !! 2w @Anna“", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($focused)
                    .onSubmit(submit)
                    .onKeyPress(.escape) { store.showQuickAdd = false; return .handled }
                if let sel = store.selectedTask {
                    Text("unter „\(sel.title.prefix(18))“ mit ⇧↩").font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 6) {
                if let p = parsed.priority { PriorityBadge(priority: p) }
                if let d = parsed.durationDays { Badge(text: "\(d) Tage ab heute", systemImage: "calendar") }
                if let k = parsed.kind { Badge(text: k.label) }
                ForEach(parsed.people, id: \.self) { Badge(text: $0, systemImage: "person") }
                if parsed.priority == nil && parsed.durationDays == nil && parsed.people.isEmpty && parsed.kind == nil {
                    Text("! hoch · !! dringend · 3t / 2w / 1m Zeitraum · @Name · #meilenstein #termin #review #abgabe")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .animation(.spring(duration: 0.2), value: parsed)
        }
        .padding(14)
        .frame(width: 520)
        .glassPanel(radius: 16)
        .shadow(color: .black.opacity(0.12), radius: 20, y: 8)
        .onAppear { focused = true }
        .background {
            // ⇧↩ adds as subtask of the selection.
            Button("") { submit(asSubtask: true) }
                .keyboardShortcut(.return, modifiers: .shift)
                .opacity(0)
        }
    }

    private func submit() { submit(asSubtask: false) }

    private func submit(asSubtask: Bool) {
        let parent = asSubtask ? store.selection : nil
        var pos = Point(x: 120, y: 120)
        if let p = store.task(parent) {
            pos = Point(x: p.position.x + Double(store.planner.kids(p.id).count) * 260, y: p.position.y + 190)
        } else {
            let v = store.data.viewport
            pos = Point(x: (400 - v.offsetX) / v.zoom + Double.random(in: -40...40),
                        y: (220 - v.offsetY) / v.zoom + Double.random(in: -40...40))
        }
        if let id = store.quickAdd(text, at: pos, parent: parent) {
            NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
        }
        text = ""
        store.showQuickAdd = false
    }
}
