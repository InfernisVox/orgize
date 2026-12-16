import SwiftUI
import OrgizeCore

enum MainMode: String, CaseIterable, Identifiable {
    case board, timeline
    var id: String { rawValue }
    var label: String { self == .board ? "Board" : "Zeitplan" }
    var symbol: String { self == .board ? "point.3.connected.trianglepath.dotted" : "chart.bar.xaxis" }
}

struct ContentView: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @Environment(\.undoManager) private var undoManager
    @AppStorage("mainMode") private var mode: MainMode = .board
    @AppStorage("showInspector") private var showInspector = true
    @ViewState private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        @Bindable var store = store
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            ZStack(alignment: .top) {
                Group {
                    switch mode {
                    case .board: BoardView()
                    case .timeline: GanttView()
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
            .animation(.easeInOut(duration: 0.2), value: mode)
            .inspector(isPresented: $showInspector) {
                Group {
                    if let t = store.selectedTask {
                        InspectorView(task: t)
                    } else {
                        ContentUnavailableView("Nichts ausgewählt", systemImage: "cursorarrow.click",
                                               description: Text("Wähle einen Knoten aus oder lege mit Doppelklick einen neuen an."))
                    }
                }
                .inspectorColumnWidth(min: 280, ideal: 310, max: 380)
            }
        }
        .toolbar { toolbar }
        .navigationTitle("")
        .onAppear { store.undoManager = undoManager }
        .onChange(of: undoManager) { _, m in store.undoManager = m }
        .onChange(of: store.selection) { _, s in if s != nil && !showInspector { showInspector = true } }
        .onOpenURL { url in
            // orgize://task/<uuid>
            if url.host == "task", let id = UUID(uuidString: url.lastPathComponent) {
                store.selection = id
                NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .orgizeSetMode)) { note in
            if let m = note.object as? MainMode { mode = m }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("Ansicht", selection: $mode) {
                ForEach(MainMode.allCases) { m in Label(m.label, systemImage: m.symbol).tag(m) }
            }
            .pickerStyle(.segmented)
            .labelStyle(.titleAndIcon)
            .frame(width: 230)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { NotificationCenter.default.post(name: .orgizeNewNode, object: false) } label: {
                Label("Neue Aufgabe", systemImage: "plus")
            }
            .help("Neue Aufgabe (⌘N)")
            Button { store.showQuickAdd.toggle() } label: { Label("Schnell hinzufügen", systemImage: "bolt") }
                .help("Schnell hinzufügen (⌥ Leertaste)")
            if store.data.calendar.isConnected {
                Button { Task { await sync.sync() } } label: {
                    Label("Synchronisieren", systemImage: syncSymbol)
                }
                .help(syncHelp)
                .disabled(sync.isBusy)
            }
            Button { showInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.right") }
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
        List(selection: Binding(get: { store.selection }, set: { id in
            store.selection = id
            if let id { NotificationCenter.default.post(name: .orgizeRevealTask, object: id) }
        })) {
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
            Section("Alle Aufgaben") {
                ForEach(planner.roots) { t in tree(t, planner) }
            }
        }
        .listStyle(.sidebar)
    }

    private func tree(_ t: TaskItem, _ planner: Planner) -> AnyView {
        let kids = planner.kids(t.id)
        if kids.isEmpty { return AnyView(row(t, planner)) }
        return AnyView(DisclosureGroup {
            ForEach(kids) { tree($0, planner) }
        } label: { row(t, planner) })
    }

    private func row(_ t: TaskItem, _ planner: Planner) -> some View {
        HStack(spacing: 8) {
            KindGlyph(kind: t.kind, color: t.accent(in: planner), size: 8)
            Text(t.title.isEmpty ? "Ohne Titel" : t.title)
                .lineLimit(1)
                .strikethrough(t.isDone, color: .secondary)
                .foregroundStyle(t.isDone ? .secondary : .primary)
            Spacer(minLength: 2)
            if t.priority == .urgent { Image(systemName: "flame.fill").foregroundStyle(.red).font(.system(size: 9)) }
            if let i = t.interval {
                Text(Fmt.dayMonth.string(from: i.end)).font(.system(size: 10.5)).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .font(.system(size: 12.5))
        .tag(t.id)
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
