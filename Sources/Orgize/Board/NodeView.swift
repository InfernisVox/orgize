import SwiftUI
import OrgizeCore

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
    @FocusState private var titleFocused: Bool

    var body: some View {
        let accent = task.accent(in: planner)
        let progress = planner.progress(of: task.id)
        let blockers = planner.openBlockers(of: task.id)
        let people = task.people.compactMap(planner.person)

        VStack(alignment: .leading, spacing: 8) {
            header(accent: accent, blocked: !blockers.isEmpty)
            title
            meta
            if progress.total > 0 {
                HStack(spacing: 8) {
                    ProgressLine(done: progress.done, total: progress.total, color: accent)
                    Text("\(progress.done)/\(progress.total)")
                        .font(.system(size: 10, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if !people.isEmpty || !blockers.isEmpty {
                HStack {
                    if !people.isEmpty { AvatarStack(people, size: 20) }
                    Spacer(minLength: 0)
                    if let b = blockers.first {
                        Text("wartet auf \(b.title.isEmpty ? "…" : b.title)")
                            .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .padding(.leading, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: Theme.radius, bottomLeadingRadius: Theme.radius)
                .fill(accent)
                .frame(width: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .cardStyle(selected: selected || linkTarget)
        .opacity(task.isDone ? 0.62 : 1)
        .overlay(alignment: .trailing) { port(.dependency).offset(x: 7) }
        .overlay(alignment: .bottom) { port(.subtask).offset(y: 7) }
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .animation(.spring(duration: 0.25), value: selected)
    }

    // MARK: Parts

    private func header(accent: Color, blocked: Bool) -> some View {
        HStack(spacing: 6) {
            KindGlyph(kind: task.kind, color: accent, size: 9)
            Text(task.kind.label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if task.isFocus {
                Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.orange).help("Fokus")
            }
            if blocked {
                Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(.secondary).help("Blockiert")
            }
            Button { store.toggleDone(task.id) } label: {
                CheckCircle(done: task.isDone, color: Color(hex: "#22C55E"), size: 15)
            }
            .buttonStyle(.plain)
            .help(task.isDone ? "Wieder öffnen" : "Erledigt")
        }
    }

    @ViewBuilder
    private var title: some View {
        if store.editingTitleID == task.id {
            TextField("Titel", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .semibold))
                .focused($titleFocused)
                .onAppear { draft = task.title; DispatchQueue.main.async { titleFocused = true } }
                .onSubmit(commitTitle)
                .onChange(of: titleFocused) { _, f in if !f { commitTitle() } }
                .onKeyPress(.escape) { commitTitle(); return .handled }
        } else {
            Text(task.title.isEmpty ? "Ohne Titel" : task.title)
                .font(.system(size: 14, weight: .semibold))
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
            if task.priority != .normal { PriorityBadge(priority: task.priority) }
            if let i = task.interval {
                Badge(text: Fmt.range(i), systemImage: "calendar")
                if !task.kind.isMarker { Badge(text: Fmt.duration(i)) }
            }
            if let h = task.estimateHours {
                Badge(text: "\(h.formatted(.number.precision(.fractionLength(0...1)))) h", systemImage: "clock")
            }
            if task.exportToCalendar {
                Image(systemName: "arrow.up.forward.app").font(.system(size: 9)).foregroundStyle(.secondary)
                    .help("Wird in Google Kalender exportiert")
            }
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

struct NodeContextMenu: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let onAddSubtask: () -> Void

    var body: some View {
        Button(task.isDone ? "Wieder öffnen" : "Als erledigt markieren") { store.toggleDone(task.id) }
        Button(task.isFocus ? "Fokus entfernen" : "Als Fokus setzen") { store.setFocus(task.isFocus ? nil : task.id) }
        Divider()
        Button("Subtask hinzufügen", action: onAddSubtask)
        Button("Umbenennen") { store.selection = task.id; store.editingTitleID = task.id }
        Menu("Priorität") {
            ForEach(Priority.allCases.reversed()) { p in
                Button(p.label) { store.edit(task.id, "Priorität") { $0.priority = p } }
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
        Divider()
        Button("Duplizieren") { store.duplicate(task.id) }
        Button("Löschen", role: .destructive) { store.delete(task.id) }
    }
}
