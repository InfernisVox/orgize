import SwiftUI
import OrguysCore

// MARK: - Bar above board and list

/// Board ↔ Liste, search and filter. The filter applies to both views.
struct TaskViewBar: View {
    @Environment(AppStore.self) private var store
    @ViewState private var showFilter = false

    var body: some View {
        @Bindable var store = store
        HStack(spacing: Theme.s) {
            SegmentedTabs(items: [(TaskViewMode.board, store.currentProjectID == nil ? "Übersicht" : "Board"), (.list, "Liste"), (.kanban, "Kanban")], selection: $store.taskView, fill: false)
                .fixedSize()
                .help(store.currentProjectID == nil ? "Alle Projekte als Karten, alle Aufgaben als Liste oder in Spalten" : "Aufgaben als Knoten, als Liste oder in Spalten zeigen")
            if store.taskView != .board || store.currentProjectID != nil {
                SearchField(prompt: "Aufgaben filtern …", text: $store.taskFilter.text)
                    .frame(maxWidth: 260)
                Button { showFilter.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.taskFilter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        Text("Filter")
                        if store.taskFilter.activeCount > 0 { CountPill(n: store.taskFilter.activeCount, active: true) }
                    }
                }
                .buttonStyle(OutlineButtonStyle())
                .popover(isPresented: $showFilter, arrowEdge: .bottom) { TaskFilterPopover().environment(store) }
                if store.taskFilter.isActive {
                    let (hits, _) = store.taskFilter.visibleIDs(in: tasksInScope)
                    Text("\(hits.count) von \(tasksInScope.count)").font(.ui(12)).foregroundStyle(Theme.mutedText).monospacedDigit()
                    Button("Zurücksetzen") { withAnimation(Theme.snappy) { store.taskFilter = TaskFilter() } }
                        .buttonStyle(GhostButtonStyle(padding: 6)).font(.ui(12, .medium))
                }
            }
            Spacer()
        }
        .padding(.horizontal, Theme.l)
        .padding(.vertical, Theme.s)
        .background(Theme.background)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    private var tasksInScope: [TaskItem] {
        store.data.tasks.filter { $0.archivedAt == nil && (store.currentProjectID == nil || $0.projectID == store.currentProjectID) }
    }
}

struct TaskFilterPopover: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: Theme.l) {
            SavedFilterRow()
            group("Status") {
                ForEach(TaskStatus.allCases) { s in chip(s.label, on: store.taskFilter.statuses.contains(s)) { toggle(&store.taskFilter.statuses, s) } }
            }
            group("Fällig") {
                ForEach(TaskFilter.Due.allCases) { d in chip(d.label, on: store.taskFilter.due == d) { store.taskFilter.due = d } }
            }
            group("Priorität") {
                ForEach(Priority.allCases.reversed()) { p in chip(p.label, on: store.taskFilter.priorities.contains(p)) { toggle(&store.taskFilter.priorities, p) } }
            }
            if !store.data.people.isEmpty {
                group("Personen") {
                    ForEach(store.data.people) { p in
                        Button { toggle(&store.taskFilter.people, p.id) } label: {
                            HStack(spacing: 5) { MonogramAvatar(p, size: 16); Text(p.name) }
                        }
                        .buttonStyle(ChipStyle(on: store.taskFilter.people.contains(p.id)))
                    }
                }
            }
            HStack {
                Text("Gilt für Liste und Board.").font(.ui(12)).foregroundStyle(Theme.mutedText)
                Spacer()
                Button("Alles zurücksetzen") { store.taskFilter = TaskFilter() }
                    .buttonStyle(GhostButtonStyle(padding: 6)).font(.ui(12, .medium))
                    .disabled(!store.taskFilter.isActive)
            }
        }
        .padding(Theme.l)
        .frame(width: 380)
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(title)
            FlowLayout(spacing: 6) { content() }
        }
    }

    private func chip(_ text: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(text, action: action).buttonStyle(ChipStyle(on: on))
    }

    private func toggle<T: Hashable>(_ set: inout Set<T>, _ v: T) {
        if set.contains(v) { set.remove(v) } else { set.insert(v) }
    }
}

// MARK: - List

/// Tasks as rows: subtasks indented under their parent, done ones collapsed at the end.
/// In the overview the tasks are grouped by project.
struct TaskListView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("list.showDone") private var showDone = false
    @ViewState private var newTitle = ""
    @FocusState private var newFocused: Bool

    struct Row: Identifiable { let task: TaskItem; let depth: Int; let context: Bool; var id: UUID { task.id } }

    var body: some View {
        let planner = store.planner
        let pid = store.currentProjectID
        let scope = store.data.tasks.filter { $0.archivedAt == nil && (pid == nil || $0.projectID == pid) }
        let (hits, context) = store.taskFilter.visibleIDs(in: scope)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                if !store.taskFilter.isActive { OverdueBar(projectID: pid) }
                if let pid {
                    if !store.taskFilter.isActive { addRow(projectID: pid) }
                    section(nil, rows(planner, scope, hits, context, done: false))
                    doneSection(rows(planner, scope, hits, context, done: true))
                } else {
                    ForEach(store.data.projects) { p in
                        let inP = scope.filter { $0.projectID == p.id }
                        let open = rows(planner, inP, hits, context, done: false)
                        if !open.isEmpty { section(p, open) }
                    }
                    doneSection(rows(planner, scope, hits, context, done: true))
                }
                if hits.isEmpty {
                    Text(store.taskFilter.isActive ? "Keine Aufgabe passt zum Filter." : "Noch keine Aufgaben.")
                        .font(.ui(14)).foregroundStyle(Theme.mutedText)
                        .frame(maxWidth: .infinity).padding(.top, Theme.xxl)
                }
            }
            .padding(.horizontal, Theme.l)
            .padding(.bottom, Theme.xxl)
        }
        .background(Theme.background)
    }

    /// Open (or done) tasks in tree order; parents shown only for context keep their place but look faded.
    private func rows(_ planner: Planner, _ scope: [TaskItem], _ hits: Set<UUID>, _ context: Set<UUID>, done: Bool) -> [Row] {
        let ids = Set(scope.map(\.id))
        var out: [Row] = []
        func walk(_ t: TaskItem, _ depth: Int) {
            let show = hits.contains(t.id) || context.contains(t.id)
            if show && (t.isDone == done || (!done && context.contains(t.id))) {
                if !(done && context.contains(t.id) && !hits.contains(t.id)) {
                    out.append(Row(task: t, depth: depth, context: !hits.contains(t.id)))
                }
            }
            for k in planner.kids(t.id) where ids.contains(k.id) { walk(k, depth + 1) }
        }
        for r in planner.roots where ids.contains(r.id) { walk(r, 0) }
        // Subtasks whose parent sits in another project.
        for t in scope where t.parentID != nil && !ids.contains(t.parentID!) { walk(t, 0) }
        if done { return out.filter { !$0.context }.map { Row(task: $0.task, depth: 0, context: false) } }
        return out
    }

    @ViewBuilder
    private func section(_ project: Project?, _ rows: [Row]) -> some View {
        Section {
            ForEach(rows) { r in TaskRow(task: r.task, depth: r.depth, context: r.context) }
        } header: {
            if let project {
                HStack(spacing: Theme.s) {
                    ProjectDot(color: Color(hex: project.colorHex))
                    Text(project.name).font(.ui(13, .semibold))
                    CountPill(n: rows.filter { !$0.context }.count)
                    Spacer()
                    Button("Öffnen") { store.currentProjectID = project.id }
                        .buttonStyle(GhostButtonStyle(padding: 4)).font(.ui(12, .medium))
                }
                .padding(.vertical, Theme.s)
                .padding(.top, Theme.m)
                .background(Theme.background)
            }
        }
    }

    @ViewBuilder
    private func doneSection(_ rows: [Row]) -> some View {
        if !rows.isEmpty {
            Section {
                if showDone { ForEach(rows) { r in TaskRow(task: r.task, depth: 0, context: false, showProject: store.currentProjectID == nil) } }
            } header: {
                Button { withAnimation(Theme.snappy) { showDone.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                            .rotationEffect(.degrees(showDone ? 90 : 0))
                        Text("Erledigt").font(.ui(13, .semibold))
                        CountPill(n: rows.count)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.mutedText)
                .padding(.vertical, Theme.s).padding(.top, Theme.l)
                .background(Theme.background)
            }
        }
    }

    private func addRow(projectID: UUID) -> some View {
        HStack(spacing: Theme.m) {
            Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.mutedText).frame(width: 20)
            TextField("Neue Aufgabe – Enter legt sie an", text: $newTitle)
                .textFieldStyle(.plain).font(.ui(14))
                .focused($newFocused)
                .onSubmit(add)
        }
        .padding(.vertical, 10)
        .padding(.top, Theme.s)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    /// New task from the list: placed below the project's nodes so the board stays tidy.
    private func add() {
        let title = newTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        let inProject = store.data.tasks.filter { $0.projectID == store.currentProjectID }
        let x = inProject.map(\.position.x).min() ?? 0
        let y = (inProject.map(\.position.y).max() ?? -180) + 180
        store.addTask(title: title, at: Point(x: x, y: y), select: false, editTitle: false)
        newTitle = ""
        newFocused = true
    }
}

struct TaskRow: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let depth: Int
    let context: Bool
    var showProject = false
    @ViewState private var hover = false

    var body: some View {
        let planner = store.planner
        let selected = store.selection == task.id
        let overdue = !task.isDone && (task.interval.map { $0.end < Cal.day(Date()) } ?? false)
        HStack(spacing: Theme.m) {
            Button { store.toggleDone(task.id) } label: { CheckCircle(done: task.isDone, size: 18) }.accessibilityLabel(checkLabel(task))
                .buttonStyle(.plain)
                .help(task.isDone ? "Wieder öffnen" : "Erledigt")
            KindGlyph(kind: task.kind, color: task.accent(in: planner), size: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title.isEmpty ? "Ohne Titel" : task.title)
                    .font(.ui(14, depth == 0 && !planner.kids(task.id).isEmpty ? .semibold : .regular))
                    .strikethrough(task.isDone)
                    .foregroundStyle(task.isDone ? Theme.mutedText : Theme.foreground)
                    .lineLimit(1)
                if let line = (task.summary ?? task.notes).split(separator: "\n").first, !line.isEmpty {
                    Text(line).font(.ui(12)).foregroundStyle(Theme.mutedText).lineLimit(1)
                }
            }
            Spacer(minLength: Theme.m)
            if showProject, let p = store.project(task.projectID) {
                HStack(spacing: 4) { ProjectDot(color: Color(hex: p.colorHex), size: 8); Text(p.name) }
                    .font(.ui(12)).foregroundStyle(Theme.mutedText)
            }
            TaskExtraBadges(task: task)
            TaskLinkChips(task: task, limit: 2)
            let progress = planner.progress(of: task.id)
            if progress.total > 0 { Badge(text: "\(progress.done)/\(progress.total)", systemImage: "checklist") }
            if let s = task.slot, s.end > Date() { Badge(text: s.label, systemImage: "hammer", style: .soft(Theme.accent)) }
            if task.priority != .normal { PriorityBadge(priority: task.priority) }
            if let i = task.interval {
                Badge(text: overdue ? Fmt.due(i.end) : Fmt.range(i), systemImage: "calendar", style: overdue ? .soft(.red) : .outline)
            }
            if !task.people.isEmpty { AvatarStack(task.people.compactMap(planner.person), size: 20) }
        }
        .padding(.leading, CGFloat(depth) * 22)
        .padding(.vertical, 8)
        .padding(.horizontal, Theme.s)
        .opacity(context ? 0.45 : 1)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(selected ? Theme.accent.opacity(0.12) : (hover ? Theme.muted : .clear)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { NotificationCenter.default.post(name: .orgizeShowDetails, object: task.id) }
        .simultaneousGesture(TapGesture().onEnded { store.selection = task.id; store.selectedIDs = [task.id] })
        .contextMenu {
            Button("Details") { NotificationCenter.default.post(name: .orgizeShowDetails, object: task.id) }
            Button("Auf dem Board zeigen") { store.taskViewIsList = false; store.goToBoard(task.id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NotificationCenter.default.post(name: .orgizeRevealTask, object: task.id) } }
            Divider()
            NodeContextMenu(task: task, onAddSubtask: {
                store.addTask(at: Point(x: task.position.x, y: task.position.y + 200), parent: task.id, select: true, editTitle: false)
                NotificationCenter.default.post(name: .orgizeShowDetails, object: store.selection)
            })
        }
        .animation(Theme.quick, value: hover)
    }
}

// MARK: - Time suggestions for hobby projects

/// "Zeitvorschläge": free blocks for open DIY tasks, worked out automatically from the calendar.
/// Übernehmen plans the block, „Anderer“ looks for the next free one.
struct SlotSuggestionsCard: View {
    @Environment(AppStore.self) private var store
    let projectID: UUID?
    @AppStorage("slots.collapsed") private var collapsed = false
    @ViewState private var skipped: Set<UUID> = []
    @ViewState private var later: [UUID: Int] = [:]

    var body: some View {
        let list = suggestions
        let planned = plannedSlots
        if !list.isEmpty || !planned.isEmpty {
            VStack(alignment: .leading, spacing: Theme.s) {
                Button { withAnimation(Theme.snappy) { collapsed.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "hammer").foregroundStyle(Theme.accent)
                        Text("Zeitvorschläge").font(.ui(13, .semibold))
                        if !list.isEmpty { CountPill(n: list.count) }
                        Spacer()
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                            .rotationEffect(.degrees(collapsed ? -90 : 0)).foregroundStyle(Theme.mutedText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Freie Zeiten aus deinem Kalender: unter der Woche 18–21 Uhr, am Wochenende und an Feiertagen 10–18 Uhr, mit 15 Minuten Abstand zu Terminen. Dauer = Aufwand der Aufgabe, sonst 2 Std.")
                if !collapsed {
                    ForEach(list.prefix(5), id: \.task.id) { s in
                        row(s.task, s.slot)
                    }
                    if !planned.isEmpty {
                        SectionLabel("Geplant").padding(.top, 4)
                        ForEach(planned.prefix(4), id: \.id) { t in
                            HStack(spacing: Theme.s) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.title.isEmpty ? "Ohne Titel" : t.title).font(.ui(13)).lineLimit(1)
                                    Text(t.slot!.label).font(.ui(12)).foregroundStyle(Theme.mutedText)
                                }
                                Spacer()
                                Button { store.setSlot(nil, for: t.id) } label: { Image(systemName: "xmark") }
                                    .buttonStyle(GhostButtonStyle(padding: 4)).font(.ui(11))
                                    .help("Zeitfenster entfernen").accessibilityLabel("Zeitfenster entfernen")
                            }
                        }
                    }
                }
            }
            .padding(Theme.m)
            .frame(width: 320)
            .glassPanel(radius: 12)
        }
    }

    private var suggestions: [(task: TaskItem, slot: TimeSlot)] {
        // „Anderer“: the task's slot is searched again with the earlier proposals blocked.
        var out = store.slotSuggestions(projectID: projectID, skipped: skipped)
        for (id, n) in later where n > 0 {
            guard let i = out.firstIndex(where: { $0.task.id == id }) else { continue }
            // Each earlier proposal counts as taken, so the search lands on the next free block.
            var blocked = store.data
            var slot = out[i].slot
            for _ in 0..<n {
                var taken = TaskItem(title: "")
                taken.slot = slot
                blocked.tasks.append(taken)
                guard let next = SlotSuggester().suggest(for: [out[i].task], data: blocked)[id] else { break }
                slot = next
            }
            out[i].slot = slot
        }
        return out.sorted { $0.slot.start < $1.slot.start }
    }

    private var plannedSlots: [TaskItem] {
        let ids = projectID.map { Set([$0]) } ?? store.hobbyProjectIDs
        return store.data.tasks.filter { t in
            guard let pid = t.projectID, ids.contains(pid), let s = t.slot else { return false }
            return s.end > Date() && !t.isDone
        }.sorted { $0.slot!.start < $1.slot!.start }
    }

    private func row(_ t: TaskItem, _ slot: TimeSlot) -> some View {
        HStack(spacing: Theme.s) {
            VStack(alignment: .leading, spacing: 1) {
                Text(t.title.isEmpty ? "Ohne Titel" : t.title).font(.ui(13, .medium)).lineLimit(1)
                Text(slot.label).font(.ui(12)).foregroundStyle(Theme.mutedText).monospacedDigit()
            }
            Spacer()
            Button { later[t.id, default: 0] += 1 } label: { Image(systemName: "arrow.forward") }
                .buttonStyle(GhostButtonStyle(padding: 5)).font(.ui(11))
                .help("Anderen freien Termin vorschlagen").accessibilityLabel("Anderen freien Termin vorschlagen")
            Button("Übernehmen") { store.setSlot(slot, for: t.id); later[t.id] = nil }
                .buttonStyle(OutlineButtonStyle()).font(.ui(12, .medium))
        }
        .contextMenu {
            Button("Für diese Aufgabe nichts vorschlagen") { skipped.insert(t.id) }
        }
    }
}
