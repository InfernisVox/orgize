import SwiftUI
import OrgizeCore

/// Right-hand panel to edit the selected task.
struct InspectorView: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    var scrolls = true

    @ViewState private var newPerson = ""

    var body: some View {
        let planner = store.planner
        let content = VStack(alignment: .leading, spacing: 18) {
                titleSection
                kindAndStatus
                prioritySection
                timeSection
                peopleSection(planner)
                relationsSection(planner)
                notesSection
                optionsSection
                deleteSection
            }
            .padding(16)
        if scrolls {
            ScrollView { content }
                .scrollIndicators(.never)
                .id(task.id)
        } else {
            content
        }
    }

    // MARK: Sections

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                KindGlyph(kind: task.kind, color: task.accent(in: store.planner), size: 10)
                SectionLabel(task.kind.label)
            }
            TextField("Titel", text: binding(\.title), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 18, weight: .semibold))
        }
    }

    private var kindAndStatus: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Status")
            Picker("", selection: editBinding(\.status, "Status")) {
                ForEach(TaskStatus.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack {
                SectionLabel("Art")
                Spacer()
                Picker("", selection: editBinding(\.kind, "Art")) {
                    ForEach(TaskKind.allCases) { k in Label(k.label, systemImage: k.symbol).tag(k) }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private var prioritySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Dringlichkeit")
            HStack(spacing: 6) {
                ForEach(Priority.allCases) { p in
                    let on = task.priority == p
                    let c = Palette.priority[p] ?? .gray
                    Button { store.edit(task.id, "Priorität") { $0.priority = p } } label: {
                        Text(p.label)
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .foregroundStyle(on ? (p == .urgent ? .white : c) : .secondary)
                            .background(RoundedRectangle(cornerRadius: 7).fill(on ? (p == .urgent ? c : c.opacity(0.14)) : .clear))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(on ? c.opacity(0.4) : Theme.border))
                    }
                    .buttonStyle(.plain)
                }
            }
            .animation(.easeOut(duration: 0.15), value: task.priority)
        }
    }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Zeitraum")
                Spacer()
                if task.interval != nil {
                    Button("Entfernen") { store.edit(task.id, "Zeitraum") { $0.start = nil; $0.end = nil } }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            if task.interval == nil {
                Button {
                    let s = Cal.day(Date())
                    store.edit(task.id, "Zeitraum") { $0.start = s; $0.end = task.kind.isMarker ? s : Cal.add(days: 6, to: s) }
                } label: { Label("Zeitraum festlegen", systemImage: "calendar.badge.plus") }
                .buttonStyle(OutlineButtonStyle())
            } else {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        Text(task.kind.isMarker ? "Datum" : "Start").foregroundStyle(.secondary)
                        DatePicker("", selection: dateBinding(isStart: true), displayedComponents: .date).labelsHidden()
                    }
                    if !task.kind.isMarker {
                        GridRow {
                            Text("Ende").foregroundStyle(.secondary)
                            DatePicker("", selection: dateBinding(isStart: false), in: (task.start ?? .distantPast)...,
                                       displayedComponents: .date).labelsHidden()
                        }
                    }
                }
                .font(.system(size: 12))
                if !task.kind.isMarker {
                    HStack(spacing: 5) {
                        ForEach([(1, "1 T"), (3, "3 T"), (7, "1 W"), (14, "2 W"), (30, "1 M")], id: \.0) { days, label in
                            let current = task.interval.map { Cal.days(from: $0.start, to: $0.end) + 1 }
                            Button(label) {
                                store.edit(task.id, "Dauer") { t in
                                    let s = t.start ?? Cal.day(Date())
                                    t.start = s; t.end = Cal.add(days: days - 1, to: s)
                                }
                            }
                            .buttonStyle(ChipStyle(on: current == days))
                        }
                    }
                }
            }
            HStack {
                Text("Aufwand").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                TextField("–", value: binding(\.estimateHours), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                    .multilineTextAlignment(.trailing)
                Text("Std.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    private func peopleSection(_ planner: Planner) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Beteiligte")
            FlowLayout(spacing: 6) {
                ForEach(store.data.people) { p in
                    let on = task.people.contains(p.id)
                    Button { store.togglePerson(p.id, on: task.id) } label: {
                        HStack(spacing: 6) {
                            MonogramAvatar(p, size: 18)
                            Text(p.name).font(.system(size: 12))
                        }
                        .padding(.leading, 3).padding(.trailing, 9).padding(.vertical, 3)
                        .background(Capsule().fill(on ? Palette.avatar(p.colorIndex).opacity(0.15) : .clear))
                        .overlay(Capsule().strokeBorder(on ? Palette.avatar(p.colorIndex).opacity(0.5) : Theme.border))
                        .opacity(on ? 1 : 0.65)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Farbe wechseln") { store.recolorPerson(p.id) }
                        Button("Person löschen", role: .destructive) { store.removePerson(p.id) }
                    }
                }
            }
            HStack {
                TextField("Person hinzufügen …", text: $newPerson)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addPerson)
                Button(action: addPerson) { Image(systemName: "plus") }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(newPerson.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func addPerson() {
        let name = newPerson.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let p = store.person(named: name)
        if !task.people.contains(p.id) { store.togglePerson(p.id, on: task.id) }
        newPerson = ""
    }

    private func relationsSection(_ planner: Planner) -> some View {
        let waitsFor = store.data.dependencies.filter { $0.to == task.id }
        let blocks = store.data.dependencies.filter { $0.from == task.id }
        let parents = store.data.tasks.filter { !planner.isSelfOrDescendant($0.id, of: task.id) }
        let kids = planner.kids(task.id)

        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Verbindungen")
            HStack {
                Text("Teil von").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: Binding(
                    get: { task.parentID },
                    set: { store.setParent(task.id, $0) }
                )) {
                    Text("–").tag(UUID?.none)
                    ForEach(parents) { Text($0.title.isEmpty ? "Ohne Titel" : $0.title).tag(Optional($0.id)) }
                }
                .labelsHidden()
                .frame(maxWidth: 170)
            }
            relationList("Wartet auf", deps: waitsFor, other: \.from, planner: planner)
            relationList("Danach", deps: blocks, other: \.to, planner: planner)
            if !kids.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Subtasks").font(.system(size: 12)).foregroundStyle(.secondary)
                    ForEach(kids) { k in
                        HStack(spacing: 8) {
                            Button { store.toggleDone(k.id) } label: { CheckCircle(done: k.isDone, color: Color(hex: "#22C55E"), size: 14) }
                                .buttonStyle(.plain)
                            Text(k.title.isEmpty ? "Ohne Titel" : k.title)
                                .font(.system(size: 12))
                                .strikethrough(k.isDone)
                                .lineLimit(1)
                            Spacer()
                            Button { store.selection = k.id } label: { Image(systemName: "arrow.right") }
                                .buttonStyle(GhostButtonStyle(padding: 3)).font(.system(size: 10))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func relationList(_ label: String, deps: [Dependency], other: KeyPath<Dependency, UUID>, planner: Planner) -> some View {
        if !deps.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
                ForEach(deps) { d in
                    if let t = planner.byID[d[keyPath: other]] {
                        HStack(spacing: 8) {
                            Image(systemName: t.isDone ? "checkmark.circle.fill" : "circle.dashed")
                                .foregroundStyle(t.isDone ? Color(hex: "#22C55E") : .secondary)
                                .font(.system(size: 12))
                            Button(t.title.isEmpty ? "Ohne Titel" : t.title) { store.selection = t.id }
                                .buttonStyle(.plain).font(.system(size: 12)).lineLimit(1)
                            Spacer()
                            Button { store.disconnect(d.id) } label: { Image(systemName: "xmark") }
                                .buttonStyle(GhostButtonStyle(padding: 3)).font(.system(size: 9))
                                .help("Verbindung lösen")
                        }
                    }
                }
            }
        }
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Notizen")
            TextEditor(text: binding(\.notes))
                .font(.system(size: 12.5))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 70)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { task.isFocus }, set: { store.setFocus($0 ? task.id : nil) })) {
                Label("Fokus in Menüleiste & Widget", systemImage: "star")
            }
            Toggle(isOn: editBinding(\.exportToCalendar, "Kalender-Export")) {
                Label("In Google Kalender eintragen", systemImage: "calendar.badge.clock")
            }
            .disabled(!store.data.calendar.isConnected)
            if !store.data.calendar.isConnected {
                Text("Google Kalender in den Einstellungen verbinden.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } else if task.exportToCalendar && task.interval == nil {
                Text("Braucht einen Zeitraum, um exportiert zu werden.")
                    .font(.system(size: 11)).foregroundStyle(.orange)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.system(size: 12))
    }

    private var deleteSection: some View {
        HStack {
            Button { store.duplicate(task.id) } label: { Label("Duplizieren", systemImage: "plus.square.on.square") }
                .buttonStyle(OutlineButtonStyle())
            Spacer()
            Button(role: .destructive) { store.delete(task.id) } label: { Label("Löschen", systemImage: "trash") }
                .buttonStyle(OutlineButtonStyle())
                .foregroundStyle(.red)
        }
        .padding(.top, 4)
    }

    // MARK: Bindings

    private func binding<V>(_ kp: WritableKeyPath<TaskItem, V>) -> Binding<V> {
        let id = task.id
        return Binding(
            get: { store.task(id)?[keyPath: kp] ?? task[keyPath: kp] },
            set: { v in store.update(id) { $0[keyPath: kp] = v } }
        )
    }

    private func editBinding<V>(_ kp: WritableKeyPath<TaskItem, V>, _ name: String) -> Binding<V> {
        let id = task.id
        return Binding(
            get: { store.task(id)?[keyPath: kp] ?? task[keyPath: kp] },
            set: { v in store.edit(id, name) { $0[keyPath: kp] = v } }
        )
    }

    private func dateBinding(isStart: Bool) -> Binding<Date> {
        let id = task.id
        return Binding(
            get: {
                let t = store.task(id) ?? task
                return (isStart ? t.interval?.start : t.interval?.end) ?? Cal.day(Date())
            },
            set: { v in
                let d = Cal.day(v)
                store.edit(id, "Datum") { t in
                    if isStart {
                        let length = t.interval.map { Cal.days(from: $0.start, to: $0.end) } ?? 0
                        t.start = d
                        t.end = t.kind.isMarker ? d : Cal.add(days: length, to: d)
                    } else {
                        t.end = max(d, t.start ?? d)
                    }
                }
            }
        )
    }
}

struct ChipStyle: ButtonStyle {
    let on: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .foregroundStyle(on ? Color(nsColor: .windowBackgroundColor) : .primary)
            .background(Capsule().fill(on ? Color.primary.opacity(0.88) : (configuration.isPressed ? Theme.muted : .clear)))
            .overlay(Capsule().strokeBorder(on ? .clear : Theme.borderStrong))
            .contentShape(Capsule())
    }
}

/// Simple wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += size.width + spacing
            maxX = max(maxX, x)
            rowH = max(rowH, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
    }
}
