import OrguysCore
import SwiftUI

/// Shown while several nodes are selected: the same date, status, priority or people for all of them at once.
struct MultiEditBar: View {
    @Environment(AppStore.self) private var store
    let ids: Set<UUID>
    @ViewState private var editingDates = false

    private var tasks: [TaskItem] { store.data.tasks.filter { ids.contains($0.id) } }

    var body: some View {
        HStack(spacing: 4) {
            Text("\(tasks.count) ausgewählt").font(.ui(13, .semibold)).padding(.horizontal, 8)
            Divider().frame(height: 18)
            Button { editingDates = true } label: { Label("Datum", systemImage: "calendar") }
                .popover(isPresented: $editingDates, arrowEdge: .top) {
                    DatesForMany(tasks: tasks) { change in store.editMany(ids, change) }
                }
                .help("Zeitraum für alle setzen")
            Menu {
                ForEach(TaskStatus.allCases) { s in Button(s.label) { store.editMany(ids, .status(s)) } }
            } label: { Label("Status", systemImage: "circle.dashed") }
            Menu {
                ForEach(Priority.allCases.reversed()) { p in Button(p.label) { store.editMany(ids, .priority(p)) } }
            } label: { Label("Priorität", systemImage: "flag") }
            Menu {
                if store.data.people.isEmpty { Text("Noch keine Personen") }
                ForEach(store.data.people) { p in
                    let all = tasks.allSatisfy { $0.people.contains(p.id) }
                    let some = tasks.contains { $0.people.contains(p.id) }
                    Button {
                        store.editMany(ids, all ? .removePerson(p.id) : .addPerson(p.id))
                    } label: {
                        if all { Label(p.name, systemImage: "checkmark") }
                        else if some { Label(p.name + " (bei manchen)", systemImage: "minus") }
                        else { Text(p.name) }
                    }
                }
            } label: { Label("Personen", systemImage: "person.2") }
            Divider().frame(height: 18)
            Button { store.selectedIDs = []; } label: { Image(systemName: "xmark") }
                .help("Auswahl aufheben")
                .accessibilityLabel("Auswahl aufheben")
        }
        .buttonStyle(GhostButtonStyle(padding: 7))
        .menuStyle(.button)
        .font(.ui(13, .medium))
        .fixedSize()
        .padding(.horizontal, 6).padding(.vertical, 5)
        .glassPanel(radius: 12)
        .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
    }
}

/// Start and end for several tasks; only the sides switched on are changed.
private struct DatesForMany: View {
    let tasks: [TaskItem]
    let apply: (BulkEdit) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var setStart = true
    @ViewState private var setEnd = true
    @ViewState private var start = Cal.day(Date())
    @ViewState private var end = Cal.day(Date())

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Zeitraum für \(tasks.count) Aufgaben")
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Toggle("Start", isOn: $setStart)
                    DatePicker("", selection: $start, displayedComponents: .date).labelsHidden().disabled(!setStart)
                }
                GridRow {
                    Toggle("Ende", isOn: $setEnd)
                    DatePicker("", selection: $end, displayedComponents: .date).labelsHidden().disabled(!setEnd)
                }
            }
            if setStart && setEnd && end < start {
                Text("Das Ende liegt vor dem Start.").font(.ui(12)).foregroundStyle(.red)
            }
            if tasks.contains(where: { $0.kind.isMarker }) {
                Text("Meilensteine bekommen einen Tag: das Ende, sonst den Start.").font(.ui(11.5)).foregroundStyle(.secondary)
            }
            HStack {
                Button("Für alle setzen") {
                    apply(.dates(start: setStart ? start : nil, end: setEnd ? end : nil)); dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(!(setStart || setEnd) || (setStart && setEnd && end < start))
                Spacer()
            }
            Divider()
            HStack(spacing: 6) {
                Text("Verschieben").font(.ui(12)).foregroundStyle(.secondary)
                ForEach([(-7, "−1 W"), (-1, "−1 T"), (1, "+1 T"), (7, "+1 W")], id: \.0) { n, title in
                    Button(title) { apply(.shiftDays(n)) }.buttonStyle(OutlineButtonStyle(height: 26))
                }
            }
            Button("Daten bei allen entfernen", role: .destructive) { apply(.clearDates); dismiss() }
                .buttonStyle(GhostButtonStyle(padding: 6))
        }
        .font(.ui(13))
        .padding(16)
        .frame(width: 300)
        .onAppear {
            // Start from what the selection already has in common, else today.
            let starts = Set(tasks.compactMap(\.start)), ends = Set(tasks.compactMap(\.end))
            if starts.count == 1, let s = starts.first { start = s }
            if ends.count == 1, let e = ends.first { end = e } else { end = max(end, start) }
        }
    }
}
