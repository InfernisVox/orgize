import SwiftUI
import OrguysCore

struct NodeView: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let planner: Planner
    let selected: Bool
    let linkTarget: Bool
    let onPortDrag: (PortKind, DragGesture.Value) -> Void
    let onPortDragEnd: (PortKind, DragGesture.Value) -> Void

    @ViewState private var hover = false
    @ViewState private var draft = ""
    @ViewState private var showConflicts = false
    @FocusState private var titleFocused: Bool

    var body: some View {
        let accent = task.accent(in: planner)
        let progress = planner.progress(of: task.id)
        let blockers = planner.openBlockers(of: task.id)
        let people = task.people.compactMap(planner.person)
        let conflicts = planner.conflicts(of: task.id)
        let old = TaskArchive.isOld(task, now: planner.now)

        VStack(alignment: .leading, spacing: Theme.m) {
            header(accent: accent, blocked: !blockers.isEmpty)
            title
            if let s = task.summary, store.editingTitleID != task.id {
                Text(s).font(.ui(13)).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            meta
            if progress.total > 0 {
                HStack(spacing: 8) {
                    ProgressLine(done: progress.done, total: progress.total, color: accent)
                    Text("\(progress.done)/\(progress.total)")
                        .font(.ui(12, .medium)).monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if !conflicts.isEmpty { conflictRow(conflicts) }
            if !people.isEmpty || !blockers.isEmpty {
                HStack {
                    if !people.isEmpty {
                        PeopleButton(task: task) { AvatarStack(people, size: 24) }
                    }
                    Spacer(minLength: 0)
                    if let b = blockers.first {
                        Text("wartet auf \(b.title.isEmpty ? "…" : b.title)")
                            .font(.ui(12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .padding(Theme.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(selected: selected || linkTarget)
        .overlay {
            if !conflicts.isEmpty && !selected {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .strokeBorder(Theme.conflict.opacity(0.8), lineWidth: 1.5)
            }
        }
        // Done: greyed out; archived ones (only shown with the archive switch) even more.
        .saturation(old ? 0 : 1)
        .opacity(task.archivedAt != nil ? 0.42 : (old ? 0.55 : 1))
        .overlay(alignment: .topTrailing) {
            if task.archivedAt != nil {
                Label("Archiv", systemImage: "archivebox")
                    .font(.ui(10.5, .medium)).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(.background.opacity(0.9)))
                    .overlay(Capsule().strokeBorder(.secondary.opacity(0.3)))
                    .offset(x: -8, y: -9)
                    .help("Im Projektarchiv. Rechtsklick → „Aus dem Archiv holen“")
            }
        }
        .overlay(alignment: .trailing) { port(.dependency).offset(x: 7) }
        .overlay(alignment: .bottom) { port(.subtask).offset(y: 7) }
        .overlay(alignment: .topLeading) {
            if selected && store.editingTitleID != task.id {
                NodeToolbar(task: task)
                    .offset(y: -56)
                    .transition(.scale(scale: 0.9, anchor: .bottomLeading).combined(with: .opacity))
            }
        }
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .animation(.spring(duration: 0.25), value: selected)
    }

    // MARK: Parts

    private func header(accent: Color, blocked: Bool) -> some View {
        HStack(spacing: Theme.s) {
            KindGlyph(kind: task.kind, color: accent, size: 10)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(accent.opacity(0.14)))
            Text(task.kind.label)
                .font(.ui(13, .medium))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if task.noteID != nil {
                Button { openNote() } label: { Image(systemName: "note.text").font(.ui(12)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Aus Notiz – öffnen").accessibilityLabel("Aus Notiz – öffnen")
            }
            if task.isFocus {
                Image(systemName: "star.fill").font(.ui(12)).foregroundStyle(Theme.accent).help("Fokus")
            }
            if blocked {
                Image(systemName: "lock.fill").font(.ui(11)).foregroundStyle(.secondary).help("Blockiert")
            }
            Button { store.toggleDone(task.id) } label: {
                CheckCircle(done: task.isDone, size: 20).accessibilityLabel(checkLabel(task))
            }
            .buttonStyle(.plain)
            .help(task.isDone ? "Wieder öffnen" : "Erledigt")
        }
    }

    private func openNote() {
        store.openNoteID = task.noteID
        store.section = .notes
    }

    @ViewBuilder
    private var title: some View {
        if store.editingTitleID == task.id {
            TextField("Titel", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.ui(16, .semibold))
                .focused($titleFocused)
                .onAppear { draft = task.title; DispatchQueue.main.async { titleFocused = true } }
                .onSubmit(commitTitle)
                .onChange(of: titleFocused) { _, f in if !f { commitTitle() } }
                .onKeyPress(.escape) { commitTitle(); return .handled }
        } else {
            Text(task.title.isEmpty ? "Ohne Titel" : task.title)
                .font(.ui(16, .semibold))
                .foregroundStyle(task.title.isEmpty ? .secondary : .primary)
                .strikethrough(task.isDone, color: .secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func commitTitle() {
        guard store.editingTitleID == task.id else { return }
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if t != task.title { store.update(task.id) { $0.title = t } }
        store.editingTitleID = nil
    }

    private var meta: some View {
        FlowLayout(spacing: 5) {
            if task.priority != .normal {
                PriorityMenu(task: task) { PriorityBadge(priority: task.priority) }
            }
            if let i = task.interval {
                DateButton(task: task) {
                    HStack(spacing: 5) {
                        Badge(text: Fmt.range(i), systemImage: "calendar")
                        if !task.kind.isMarker { Badge(text: Fmt.duration(i)) }
                    }
                }
            }
            if let h = task.estimateHours {
                Badge(text: "\(h.formatted(.number.precision(.fractionLength(0...1)))) h", systemImage: "clock")
            }
            TaskExtraBadges(task: task)
            TaskLinkChips(task: task)
            if let s = task.slot, s.end > Date(), !task.isDone {
                Badge(text: s.label, systemImage: "hammer", style: .soft(Theme.accent))
                    .help("Geplantes Zeitfenster")
            }
            if let names = task.pendingPeople, !names.isEmpty {
                Badge(text: names.joined(separator: ", ") + "?", systemImage: "person.badge.plus", style: .soft(Theme.accent))
                    .help("Nicht in deiner Personenliste – in den Details hinzufügen oder ablehnen")
            }
            if task.exportToCalendar {
                Image(systemName: "arrow.up.forward.app").font(.ui(10)).foregroundStyle(.secondary)
                    .padding(.top, 4)
                    .help("Wird in Google Kalender exportiert")
            }
        }
    }

    private func conflictRow(_ conflicts: [Conflict]) -> some View {
        Button { showConflicts.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(conflicts.count == 1 ? conflicts[0].message : "\(conflicts.count) Terminkonflikte")
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .font(.ui(12, .medium))
            .foregroundStyle(Theme.conflict)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.s)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.conflict.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showConflicts, arrowEdge: .bottom) {
            ConflictList(conflicts: conflicts).padding(14).frame(width: 320)
        }
    }

    private func port(_ kind: PortKind) -> some View {
        let visible = hover || selected
        return Circle()
            .fill(Theme.card)
            .overlay(Circle().strokeBorder(kind == .dependency ? Color.primary.opacity(0.5) : Palette.level2, lineWidth: 2))
            .frame(width: 13, height: 13)
            .padding(5)
            .contentShape(Circle())
            .opacity(visible ? 1 : 0)
            .scaleEffect(visible ? 1 : 0.5)
            .help(kind == .dependency ? "Ziehen: danach-Aufgabe verbinden" : "Ziehen: Subtask verbinden oder anlegen")
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named("board"))
                    .onChanged { onPortDrag(kind, $0) }
                    .onEnded { onPortDragEnd(kind, $0) }
            )
    }
}

// MARK: - Floating toolbar on the selected node

struct NodeToolbar: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                ForEach(TaskKind.allCases) { k in
                    Button { store.edit(task.id, "Art") { $0.kind = k } } label: { Label(k.label, systemImage: k.symbol) }
                }
            } label: {
                Image(systemName: task.kind.symbol)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(5)
            .help("Art")
            PriorityMenu(task: task) {
                Image(systemName: task.priority == .urgent ? "flame.fill" : "flag")
                    .foregroundStyle(task.priority == .normal ? Color.primary : (Palette.priority[task.priority] ?? .primary))
            }
            .padding(5)
            .help("Dringlichkeit")
            DateButton(task: task) { Image(systemName: "calendar").padding(5) }.help("Zeitraum")
            PeopleButton(task: task) { Image(systemName: "person.badge.plus").padding(5) }.help("Beteiligte")
            TaskAboutButton(task: task)
            Divider().frame(height: 16)
            Button { store.setFocus(task.isFocus ? nil : task.id) } label: {
                Image(systemName: task.isFocus ? "star.fill" : "star").foregroundStyle(task.isFocus ? .orange : .primary)
            }
            .buttonStyle(GhostButtonStyle(padding: 5))
            .help("Fokus in Menüleiste, Island & Widget")
            Button {
                NotificationCenter.default.post(name: .orgizeShowDetails, object: task.id)
            } label: { Image(systemName: "sidebar.right") }
            .buttonStyle(GhostButtonStyle(padding: 5))
            .help("Details & Notizen").accessibilityLabel("Details & Notizen")
            Button(role: .destructive) { store.delete(task.id) } label: { Image(systemName: "trash") }
                .buttonStyle(GhostButtonStyle(padding: 5))
                .help("Löschen (⌫)").accessibilityLabel("Löschen (⌫)")
        }
        .font(.ui(15))
        .padding(Theme.xs)
        .glassPanel(radius: 10)
        .fixedSize()
    }
}

extension Notification.Name {
    static let orgizeShowDetails = Notification.Name("orgize.showDetails")
}

// MARK: - Small editors used on the node

struct PriorityMenu<Content: View>: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    @ViewBuilder let label: () -> Content

    var body: some View {
        Menu {
            ForEach(Priority.allCases.reversed()) { p in
                Button { store.edit(task.id, "Priorität") { $0.priority = p } } label: {
                    if p == task.priority { Label(p.label, systemImage: "checkmark") } else { Text(p.label) }
                }
            }
        } label: { label() }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct DateButton<Content: View>: View {
    let task: TaskItem
    @ViewBuilder let label: () -> Content
    @ViewState private var open = false

    var body: some View {
        Button { open.toggle() } label: { label() }
            .buttonStyle(.plain)
            .popover(isPresented: $open, arrowEdge: .bottom) { DateEditor(taskID: task.id).padding(14).frame(width: 290) }
    }
}

struct DateEditor: View {
    @Environment(AppStore.self) private var store
    let taskID: UUID

    var body: some View {
        if let task = store.task(taskID) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionLabel(task.kind.isMarker ? "Datum" : "Zeitraum")
                    Spacer()
                    if task.interval != nil {
                        Button("Entfernen") { store.edit(taskID, "Zeitraum") { $0.start = nil; $0.end = nil } }
                            .buttonStyle(.plain).font(.ui(12)).foregroundStyle(.secondary)
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        Text(task.kind.isMarker ? "Am" : "Start").foregroundStyle(.secondary)
                        DatePicker("", selection: date(isStart: true), displayedComponents: .date).labelsHidden()
                    }
                    if !task.kind.isMarker {
                        GridRow {
                            Text("Ende").foregroundStyle(.secondary)
                            DatePicker("", selection: date(isStart: false), displayedComponents: .date).labelsHidden()
                        }
                    }
                }
                .font(.ui(13))
                if !task.kind.isMarker {
                    HStack(spacing: 5) {
                        ForEach([(1, "1 T"), (3, "3 T"), (7, "1 W"), (14, "2 W"), (30, "1 M")], id: \.0) { days, label in
                            let current = task.interval.map { Cal.days(from: $0.start, to: $0.end) + 1 }
                            Button(label) {
                                store.edit(taskID, "Dauer") { t in
                                    let s = t.start ?? Cal.day(Date())
                                    t.start = s; t.end = Cal.add(days: days - 1, to: s)
                                }
                            }
                            .buttonStyle(ChipStyle(on: current == days))
                        }
                    }
                }
                let conflicts = store.planner.conflicts(of: taskID)
                if !conflicts.isEmpty { ConflictList(conflicts: conflicts) }
            }
        }
    }

    private func date(isStart: Bool) -> Binding<Date> {
        Binding(
            get: {
                let t = store.task(taskID)
                return (isStart ? t?.interval?.start : t?.interval?.end) ?? Cal.day(Date())
            },
            set: { v in
                let d = Cal.day(v)
                store.edit(taskID, "Datum") { t in
                    if isStart {
                        let length = t.interval.map { Cal.days(from: $0.start, to: $0.end) } ?? 0
                        t.start = d
                        t.end = t.kind.isMarker ? d : Cal.add(days: length, to: d)
                    } else {
                        t.start = t.start ?? d
                        t.end = max(d, t.start ?? d)
                    }
                }
            }
        )
    }
}

struct PeopleButton<Content: View>: View {
    let task: TaskItem
    @ViewBuilder let label: () -> Content
    @ViewState private var open = false

    var body: some View {
        Button { open.toggle() } label: { label() }
            .buttonStyle(.plain)
            .popover(isPresented: $open, arrowEdge: .bottom) { PeopleEditor(taskID: task.id).padding(14).frame(width: 260) }
    }
}

struct PeopleEditor: View {
    @Environment(AppStore.self) private var store
    let taskID: UUID
    @ViewState private var name = ""

    var body: some View {
        let task = store.task(taskID)
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Beteiligte")
            ForEach(store.data.people) { p in
                let on = task?.people.contains(p.id) ?? false
                Button { store.togglePerson(p.id, on: taskID) } label: {
                    HStack(spacing: 8) {
                        MonogramAvatar(p, size: 22)
                        Text(p.name).font(.ui(14))
                        Spacer()
                        if on { Image(systemName: "checkmark").font(.ui(12, .semibold)) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            TextField("Neue Person …", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    let n = name.trimmingCharacters(in: .whitespaces)
                    guard !n.isEmpty else { return }
                    guard let p = store.person(named: n) else { return }
                    if !(store.task(taskID)?.people.contains(p.id) ?? false) { store.togglePerson(p.id, on: taskID) }
                    name = ""
                }
        }
    }
}

/// Conflicts with one-click fixes.
struct ConflictList: View {
    @Environment(AppStore.self) private var store
    let conflicts: [Conflict]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(conflicts) { c in
                VStack(alignment: .leading, spacing: 6) {
                    // The message leads to the task that clashes.
                    Button { store.reveal(c.taskID) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(c.message).multilineTextAlignment(.leading)
                            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                        }
                        .font(.ui(13))
                        .foregroundStyle(Theme.conflict)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Zur Aufgabe auf dem Board")
                    HStack(spacing: 6) {
                        switch c.kind {
                        case .endsAfterParent:
                            Button("Überaufgabe verlängern") { store.resolve(c, preferOther: true) }
                            Button("Subtask vorziehen") { store.resolve(c, preferOther: false) }
                        case .startsBeforeParent:
                            Button("Überaufgabe früher") { store.resolve(c, preferOther: true) }
                            Button("Subtask später") { store.resolve(c, preferOther: false) }
                        case .startsBeforeDependency:
                            Button("Danach einplanen") { store.resolve(c, preferOther: false) }
                        case .childEndsLater:
                            Button("Verlängern") { store.resolve(c, preferOther: false) }
                        }
                    }
                    .buttonStyle(OutlineButtonStyle())
                }
            }
        }
    }
}

struct NodeContextMenu: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let onAddSubtask: () -> Void
    var onArrangeChildren: (() -> Void)? = nil

    var body: some View {
        Button(task.isDone ? "Wieder öffnen" : "Als erledigt markieren") { store.toggleDone(task.id) }
        DueMenu(task: task)
        Button(task.isFocus ? "Fokus entfernen" : "Als Fokus setzen") { store.setFocus(task.isFocus ? nil : task.id) }
        if task.archivedAt != nil {
            Button("Aus dem Archiv holen") { store.unarchive([task.id]) }
        } else {
            Button("Ins Archiv") { store.archive([task.id]) }
        }
        Divider()
        Button("Subtask hinzufügen", action: onAddSubtask)
        if let onArrangeChildren, !store.planner.kids(task.id).isEmpty {
            Button("Subtasks darunter anordnen", action: onArrangeChildren)
        }
        Button("Umbenennen") { store.selection = task.id; store.editingTitleID = task.id }
        Menu("Priorität") {
            ForEach(Priority.allCases.reversed()) { p in
                Button(p.label) { store.edit(task.id, "Priorität") { $0.priority = p } }
            }
        }
        Menu("Farbe") {
            let current = task.googleColorID
            Button((current == nil ? "✓ " : "") + "Wie Projekt") { store.edit(task.id, "Farbe") { $0.googleColorID = nil } }
            Divider()
            ForEach(store.data.namedColorsFirst) { c in
                Button((current == c.id ? "✓ " : "") + store.data.colorName(c.id)) {
                    store.edit(task.id, "Farbe") { $0.googleColorID = c.id }
                }
            }
        }
        Menu("Art") {
            ForEach(TaskKind.allCases) { k in
                Button(k.label) { store.edit(task.id, "Art ändern") { $0.kind = k } }
            }
        }
        if task.parentID != nil {
            Button("Aus Übergeordneter lösen") { store.setParent(task.id, nil) }
        }
        if store.data.projects.count > 1 {
            Menu("In Projekt verschieben") {
                ForEach(store.data.projects.filter { $0.id != task.projectID }) { p in
                    Button(p.name) { store.moveTask(task.id, toProject: p.id) }
                }
            }
        }
        Divider()
        Button("Duplizieren") { store.duplicate(task.id) }
        Button("Löschen", role: .destructive) { store.delete(task.id) }
    }
}
