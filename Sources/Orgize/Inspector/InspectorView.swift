import SwiftUI
import OrgizeCore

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
                    .font(.system(size: 10, weight: .semibold))
                    .help("Details schließen")
                }
                TextField("Titel", text: binding(\.title), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .semibold))
            }

            Picker("", selection: editBinding(\.status, "Status")) {
                ForEach(TaskStatus.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Notizen")
                TextEditor(text: binding(\.notes))
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
            }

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

            HStack {
                Label("Aufwand", systemImage: "clock").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                TextField("–", value: binding(\.estimateHours), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                    .multilineTextAlignment(.trailing)
                Text("Std.").font(.system(size: 12)).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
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

            Text("Zeitraum, Dringlichkeit, Personen und Verbindungen bearbeitest du direkt am Knoten.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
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
