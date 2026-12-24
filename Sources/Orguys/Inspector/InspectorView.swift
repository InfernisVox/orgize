import SwiftUI
import OrguysCore

/// Slim "Details" panel. Everything structural (dates, priority, people, links)
/// is edited directly on the node; this holds the rest.
struct InspectorView: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    var scrolls = true

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    KindGlyph(kind: task.kind, color: task.accent(in: store.planner), size: 10)
                    SectionLabel(task.kind.label)
                    Spacer()
                    Button { NotificationCenter.default.post(name: .orgizeShowDetails, object: nil) } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(GhostButtonStyle(padding: 4))
                    .font(.ui(11, .semibold))
                    .help("Details schließen")
                }
                TextField("Titel", text: binding(\.title), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.ui(20, .semibold))
            }

            PendingPeopleRow(task: task)

            Picker("", selection: editBinding(\.status, "Status")) {
                ForEach(TaskStatus.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            TaskAboutEditor(taskID: task.id)

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Notizen")
                TextEditor(text: binding(\.notes))
                    .font(.ui(14))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
            }

            TaskExtrasSection(task: task)

            if let note = store.note(task.noteID) {
                Button {
                    store.openNoteID = note.id
                    store.section = .notes
                } label: {
                    Label("Aus Notiz „\(note.title)“", systemImage: "note.text")
                        .lineLimit(1)
                }
                .buttonStyle(OutlineButtonStyle())
            }

            TaskColorPicker(task: task)

            SlotRow(task: task)

            HStack {
                Label("Aufwand", systemImage: "clock").font(.ui(13)).foregroundStyle(.secondary)
                Spacer()
                TextField("–", value: binding(\.estimateHours), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                    .multilineTextAlignment(.trailing)
                Text("Std.").font(.ui(13)).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: editBinding(\.exportToCalendar, "Kalender-Export")) {
                    Label("In Google Kalender eintragen", systemImage: "calendar.badge.clock")
                }
                .disabled(!store.data.calendar.isConnected)
                if !store.data.calendar.isConnected {
                    Text("Google Kalender in den Einstellungen verbinden.")
                        .font(.ui(12)).foregroundStyle(.secondary)
                } else if task.exportToCalendar && task.interval == nil {
                    Text("Braucht einen Zeitraum, um exportiert zu werden.")
                        .font(.ui(12)).foregroundStyle(Theme.accent)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.ui(13))

            Text("Zeitraum, Dringlichkeit, Personen und Verbindungen bearbeitest du direkt am Knoten.")
                .font(.ui(12)).foregroundStyle(.secondary)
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
}

struct ChipStyle: ButtonStyle {
    let on: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(12, .medium))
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

/// Google colour of a task, shown with the user's own names ("Master", "Arbeit" …).
struct TaskColorPicker: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem

    var body: some View {
        let current = task.googleColorID
        let inherited = store.data.colorID(of: task)
        VStack(alignment: .leading, spacing: 6) {
            Label("Farbe", systemImage: "paintpalette").font(.ui(13)).foregroundStyle(.secondary)
            FlowLayout(spacing: 5) {
                chip(nil, name: "Wie Projekt", hex: nil, on: current == nil)
                ForEach(store.data.namedColorsFirst) { c in
                    chip(c.id, name: store.data.colorName(c.id), hex: c.hex, on: current == c.id)
                }
            }
            if current == nil, let i = inherited {
                Text("Erbt „\(store.data.colorName(i))“").font(.ui(11.5)).foregroundStyle(.secondary)
            }
        }
    }

    private func chip(_ id: String?, name: String, hex: String?, on: Bool) -> some View {
        Button { store.edit(task.id, "Farbe") { $0.googleColorID = id } } label: {
            HStack(spacing: 5) {
                if let hex { Circle().fill(Color(hex: hex)).frame(width: 9, height: 9) }
                Text(name).font(.ui(12, on ? .medium : .regular))
            }
            .padding(.horizontal, 8).frame(height: 24)
            .background(Capsule().fill(on ? Theme.accentSoft : Theme.muted))
            .overlay(Capsule().strokeBorder(on ? Theme.accent.opacity(0.6) : Theme.border))
        }
        .buttonStyle(.plain)
    }
}

/// Planned block of time. Tasks in hobby projects (DIY …) get a free block suggested from the calendar.
/// Names heard for this task that are not in the people list: added only when the user says so.
struct PendingPeopleRow: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem

    var body: some View {
        if let names = task.pendingPeople, !names.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(names, id: \.self) { name in
                    let similar: Person? = {
                        if case .unknown(let s?) = PeopleMatch.match(name, in: store.data.people) { return store.data.people.first { $0.id == s } }
                        return nil
                    }()
                    VStack(alignment: .leading, spacing: 6) {
                        Label("„\(name)“ ist nicht in deiner Personenliste. Hinzufügen?", systemImage: "person.badge.plus")
                            .font(.ui(12.5, .medium)).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            Button("Hinzufügen") { store.answerPendingName(name, .create) }
                                .buttonStyle(PrimaryButtonStyle())
                            if let similar {
                                Button("Ist \(similar.name)") { store.answerPendingName(name, .person(similar.id)) }
                                    .buttonStyle(OutlineButtonStyle())
                            }
                            Menu("Andere") {
                                ForEach(store.data.people) { p in Button(p.name) { store.answerPendingName(name, .person(p.id)) } }
                            }
                            .menuStyle(.button).fixedSize().disabled(store.data.people.isEmpty)
                            Button("Nein") { store.answerPendingName(name, .skip) }
                                .buttonStyle(GhostButtonStyle(padding: 6))
                                .help("Nicht hinzufügen; der Name bleibt in den Notizen.")
                        }
                        .font(.ui(12, .medium))
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.accent.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.accent.opacity(0.35)))
        }
    }
}

private struct SlotRow: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem

    var body: some View {
        let hobby = task.projectID.map { store.hobbyProjectIDs.contains($0) } ?? false
        if let s = task.slot {
            HStack {
                Label(s.label, systemImage: "hammer").font(.ui(13))
                Spacer()
                Button("Entfernen") { store.setSlot(nil, for: task.id) }
                    .buttonStyle(GhostButtonStyle(padding: 6)).font(.ui(12, .medium))
            }
        } else if hobby && !task.isDone {
            let suggestion = SlotSuggester().suggest(for: [task], data: store.data)[task.id]
            HStack {
                Label(suggestion.map { "Vorschlag: \($0.label)" } ?? "Kein freier Block in 14 Tagen", systemImage: "hammer")
                    .font(.ui(13)).foregroundStyle(.secondary)
                Spacer()
                if let suggestion {
                    Button("Übernehmen") { store.setSlot(suggestion, for: task.id) }
                        .buttonStyle(OutlineButtonStyle()).font(.ui(12, .medium))
                }
            }
        }
    }
}
