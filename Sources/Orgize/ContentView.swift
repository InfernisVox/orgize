import SwiftUI
import OrgizeCore

struct ContentView: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @Environment(\.undoManager) private var undoManager
    @ViewState private var showDetails = false

    private var taskSection: Bool { store.section == .board || store.section == .timeline }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()
            Group {
                switch store.section {
                case .home: HomeView()
                case .board: BoardPage(showDetails: $showDetails)
                case .timeline: GanttView().background(Theme.cardColor)
                case .notes: NotesView()
                case .shopping: ShoppingView()
                }
            }
            .transition(.opacity)

            if store.showQuickAdd {
                QuickAddPanel()
                    .padding(.top, Theme.l)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .trailing) {
            if showDetails && taskSection, let t = store.selectedTask {
                DetailsPanel(task: t) { showDetails = false }
                    .padding(Theme.l)
                    .padding(.bottom, 80)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            TabBar().padding(.bottom, Theme.l)
        }
        .animation(.spring(duration: 0.3), value: store.showQuickAdd)
        .animation(.spring(duration: 0.32), value: showDetails)
        .animation(.easeInOut(duration: 0.18), value: store.section)
        .tint(Theme.accent)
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
}

extension Notification.Name {
    static let orgizeSetMode = Notification.Name("orgize.setMode")
}

// MARK: - Floating glass tab bar (iOS 26 style)

struct TabBar: View {
    @Environment(AppStore.self) private var store
    @Namespace private var ns

    var body: some View {
        HStack(spacing: Theme.m) {
            HStack(spacing: 0) {
                ForEach(AppSection.allCases) { s in
                    let on = store.section == s
                    Button { store.section = s } label: {
                        VStack(spacing: 2) {
                            Image(systemName: on ? s.selectedSymbol : s.symbol)
                                .font(.system(size: 17, weight: .medium))
                                .frame(height: 22)
                            Text(s.label).font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(on ? Theme.accent : Color.primary)
                        .frame(width: 84, height: 52)
                        .background {
                            if on {
                                Capsule().fill(Theme.accent.opacity(0.14))
                                    .matchedGeometryEffect(id: "tab", in: ns)
                            }
                        }
                        .overlay(alignment: .topTrailing) { badge(s).offset(x: -18, y: 4) }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("\(s.label) (⌘\((AppSection.allCases.firstIndex(of: s) ?? 0) + 1))")
                }
            }
            .padding(Theme.xs)
            .glassEffect(.regular, in: Capsule())

            Button { store.showQuickAdd.toggle() } label: { Image(systemName: "plus") }
                .buttonStyle(GlassCircleButtonStyle(tint: Theme.accent))
                .scaleEffect(1.2)
                .help("Schnell hinzufügen (⌥ Leertaste)")
        }
        .animation(.spring(duration: 0.3, bounce: 0.2), value: store.section)
    }

    @ViewBuilder
    private func badge(_ s: AppSection) -> some View {
        let n: Int = switch s {
        case .board: store.planner.allConflicts.count
        case .shopping: store.data.shopping.filter { !$0.done }.count
        default: 0
        }
        if n > 0 {
            Text("\(n)")
                .font(.system(size: 10, weight: .bold)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .frame(minWidth: 16, minHeight: 16)
                .background(Capsule().fill(s == .board ? Color.orange : Color.red))
                .help(s == .board ? "\(n) Terminkonflikte" : "\(n) offen")
        }
    }
}

// MARK: - Board page: canvas with floating large title and glass buttons

struct BoardPage: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @Binding var showDetails: Bool

    var body: some View {
        BoardView()
            .overlay(alignment: .top) {
                PageHeader(title: "Board", subtitle: subtitle) {
                    HStack(spacing: Theme.s) {
                        if store.data.calendar.isConnected {
                            Button { Task { await sync.sync() } } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                                .buttonStyle(GlassCircleButtonStyle())
                                .disabled(sync.isBusy)
                                .help(syncHelp)
                        }
                        Button { showDetails.toggle() } label: { Image(systemName: "sidebar.right") }
                            .buttonStyle(GlassCircleButtonStyle())
                            .disabled(store.selection == nil)
                            .help("Details zur Auswahl")
                        Button { NotificationCenter.default.post(name: .orgizeNewNode, object: false) } label: {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(GlassCircleButtonStyle())
                        .help("Neue Aufgabe (⌘N) – oder Doppelklick aufs Board")
                    }
                }
                .padding(.horizontal, Theme.page)
                .padding(.top, Theme.s)
                .allowsHitTesting(true)
            }
    }

    private var subtitle: String {
        let open = store.data.tasks.filter { !$0.isDone }.count
        return "\(open) offen"
    }

    private var syncHelp: String {
        if case .error(let m) = sync.status { return m }
        if let d = store.data.calendar.lastSync { return "Zuletzt synchronisiert \(d.formatted(.relative(presentation: .named)))" }
        return "Google Kalender synchronisieren"
    }
}

// MARK: - Details panel (floating sheet on the right)

struct DetailsPanel: View {
    let task: TaskItem
    let close: () -> Void

    var body: some View {
        InspectorView(task: task)
            .frame(width: 340)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardColor))
            .shadow(color: .black.opacity(0.12), radius: 24, y: 8)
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
                    .font(.system(size: 17))
                    .focused($focused)
                    .onSubmit(submit)
                    .onKeyPress(.escape) { store.showQuickAdd = false; return .handled }
                if let sel = store.selectedTask {
                    Text("unter „\(sel.title.prefix(18))“ mit ⇧↩").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 6) {
                if let p = parsed.priority { PriorityBadge(priority: p) }
                if let d = parsed.durationDays { Badge(text: "\(d) Tage ab heute", systemImage: "calendar") }
                if let k = parsed.kind { Badge(text: k.label) }
                ForEach(parsed.people, id: \.self) { Badge(text: $0, systemImage: "person") }
                if parsed.priority == nil && parsed.durationDays == nil && parsed.people.isEmpty && parsed.kind == nil {
                    Text("! hoch · !! dringend · 3t / 2w / 1m Zeitraum · @Name · #meilenstein #termin #review #abgabe")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .animation(.spring(duration: 0.2), value: parsed)
        }
        .padding(14)
        .frame(width: 560)
        .glassPanel(radius: 24)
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
