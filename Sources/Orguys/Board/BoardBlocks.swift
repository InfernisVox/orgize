import SwiftUI
import OrguysCore

// Frames around nodes and saved task blocks ("Fotos bearbeiten": the same steps every time).

// MARK: - Popover with saved blocks

struct BlocksPopover: View {
    @Environment(AppStore.self) private var store
    let canSaveSelection: Bool
    let onInsert: (TaskPreset, Date?) -> Void
    let onSaveSelection: () -> Void
    @ViewState private var editing: TaskPreset?
    @ViewState private var useDates = true
    @ViewState private var start = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            if let editing {
                BlockEditor(preset: editing) { saved in
                    if let saved { store.savePreset(saved) }
                    self.editing = nil
                }
            } else {
                list
            }
        }
        .padding(Theme.l)
        .frame(width: 380)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            HStack {
                Text("Blöcke").font(Typo.headline)
                Spacer()
                Button { editing = TaskPreset(name: "Neuer Block", steps: [TaskPreset.Step(title: "Schritt 1", days: 1)]) } label: {
                    Label("Neu", systemImage: "plus")
                }
                .buttonStyle(OutlineButtonStyle(height: 28))
            }
            Text("Feste Abläufe, die du immer wieder brauchst. Ein Klick legt sie als Ganzes aufs Board, in einem beschrifteten Rahmen.")
                .font(.ui(12)).foregroundStyle(Theme.mutedText)
            HStack {
                Toggle("Mit Terminen ab", isOn: $useDates).toggleStyle(.checkbox).font(.ui(13))
                DatePicker("", selection: $start, displayedComponents: .date).labelsHidden().disabled(!useDates)
            }
            if store.data.presets.isEmpty {
                Text("Noch keine Blöcke. Wähle Knoten auf dem Board und speichere sie als Block, oder lege oben einen neuen an.")
                    .font(.ui(13)).foregroundStyle(Theme.mutedText).padding(.vertical, Theme.s)
            }
            ForEach(store.data.presets) { p in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(p.name).font(.ui(14, .semibold))
                        Text("\(p.totalDays) \(p.totalDays == 1 ? "Tag" : "Tage")").font(.ui(12)).foregroundStyle(Theme.mutedText)
                        Spacer()
                        Button("Einfügen") { onInsert(p, useDates ? start : nil) }
                            .buttonStyle(PrimaryButtonStyle(height: 26))
                        Menu {
                            Button("Bearbeiten …") { editing = p }
                            Button("Löschen", role: .destructive) { store.deletePreset(p.id) }
                        } label: { Image(systemName: "ellipsis") }
                            .menuStyle(.borderlessButton).fixedSize()
                    }
                    Text(p.steps.map { "\($0.title) · \($0.durationText)" }.joined(separator: "  →  "))
                        .font(.ui(12)).foregroundStyle(Theme.mutedText).lineLimit(3)
                }
                .padding(Theme.m)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.muted.opacity(0.6)))
            }
            if canSaveSelection {
                Button { onSaveSelection() } label: { Label("Auswahl als Block speichern …", systemImage: "square.and.arrow.down") }
                    .buttonStyle(OutlineButtonStyle(height: 30))
            }
        }
    }
}

/// Name and steps of a block (title, days, optional upper end); the steps follow each other.
struct BlockEditor: View {
    @ViewState var preset: TaskPreset
    let done: (TaskPreset?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            TextField("Name des Blocks", text: $preset.name).textFieldStyle(.roundedBorder).font(.ui(14, .semibold))
            ForEach($preset.steps) { $s in
                HStack(spacing: 6) {
                    TextField("Schritt", text: $s.title).textFieldStyle(.roundedBorder)
                    TextField("", value: $s.days, format: .number).textFieldStyle(.roundedBorder).frame(width: 46).multilineTextAlignment(.trailing)
                    Text("bis").font(.ui(12)).foregroundStyle(Theme.mutedText)
                    TextField("–", value: $s.daysMax, format: .number).textFieldStyle(.roundedBorder).frame(width: 46).multilineTextAlignment(.trailing)
                    Text("Tage").font(.ui(12)).foregroundStyle(Theme.mutedText)
                    Button { remove(s.id) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain).foregroundStyle(Theme.mutedText)
                }
            }
            Button { add() } label: { Label("Schritt", systemImage: "plus") }.buttonStyle(OutlineButtonStyle(height: 26))
            Text("½ Tag schreibst du als 0,5. Die Schritte laufen nacheinander.").font(.ui(12)).foregroundStyle(Theme.mutedText)
            HStack {
                Spacer()
                Button("Abbrechen") { done(nil) }.buttonStyle(OutlineButtonStyle(height: 28))
                Button("Speichern") { done(normalised()) }.buttonStyle(PrimaryButtonStyle(height: 28))
                    .disabled(preset.steps.isEmpty)
            }
        }
    }

    private func add() {
        preset.steps.append(TaskPreset.Step(title: "Schritt \(preset.steps.count + 1)", days: 1))
    }

    private func remove(_ id: UUID) { preset.steps.removeAll { $0.id == id } }

    /// Lays the steps out left to right, linked one after the other.
    private func normalised() -> TaskPreset {
        var p = preset
        for i in p.steps.indices {
            p.steps[i].x = Double(i) * 324
            p.steps[i].y = 0
            p.steps[i].parent = nil
            if p.steps[i].days <= 0 { p.steps[i].days = 1 }
            if let m = p.steps[i].daysMax, m <= p.steps[i].days { p.steps[i].daysMax = nil }
        }
        return TaskPreset(id: p.id, name: p.name, steps: p.steps)
    }
}
