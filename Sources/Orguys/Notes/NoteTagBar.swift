import SwiftUI
import OrguysCore

/// Tags of a note above the editor: a chip per tag (✕ removes it) and „Tag“ to add more.
struct NoteTagBar: View {
    @Environment(AppStore.self) private var store
    let note: Note
    @ViewState private var adding = false

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(note.tags ?? [], id: \.self) { tag in
                TagChip(tag: tag) { withAnimation(Theme.snappy) { store.removeTag(tag, from: note.id) } }
            }
            Button { adding = true } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                    Text(note.tags == nil ? "Tag hinzufügen" : "Tag").font(.ui(12))
                }
                .foregroundStyle(Theme.mutedText)
                .padding(.horizontal, 9).frame(height: 24)
                .overlay(Capsule().strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $adding, arrowEdge: .bottom) { TagPicker(noteID: note.id) { adding = false } }
        }
    }
}

struct TagChip: View {
    let tag: String
    let remove: () -> Void
    @ViewState private var hover = false

    var body: some View {
        HStack(spacing: 5) {
            Text(tag).font(.ui(12, .medium)).lineLimit(1)
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).frame(width: 14, height: 14).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hover ? 1 : 0.45)
            .help("Tag entfernen")
            .accessibilityLabel("Tag \(tag) entfernen")
        }
        .foregroundStyle(Theme.accent)
        .padding(.leading, 10).padding(.trailing, 5).frame(height: 24)
        .background(Capsule().fill(Theme.accent.opacity(0.12)))
        .onHover { hover = $0 }
    }
}

/// Type a new tag or pick one: first those in use, then the suggestions.
private struct TagPicker: View {
    @Environment(AppStore.self) private var store
    let noteID: UUID
    let close: () -> Void
    @ViewState private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let note = store.note(noteID) ?? Note()
        let used = NoteTags.counts(store.data.notes).map(\.tag)
        let all = used + NoteTags.suggestions.filter { s in !used.contains { NoteTags.same($0, s) } }
        let free = all.filter { !note.has(tag: $0) && (text.isEmpty || $0.localizedCaseInsensitiveContains(text)) }
        VStack(alignment: .leading, spacing: Theme.m) {
            TextField("Neuer Tag", text: $text)
                .textFieldStyle(.plain).font(.ui(14))
                .focused($focused)
                .fieldBox()
                .onSubmit {
                    guard NoteTags.clean(text) != nil else { return close() }
                    store.addTag(text, to: noteID)
                    text = ""
                }
            if !free.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(free.prefix(18), id: \.self) { t in
                        Button(t) { store.addTag(t, to: noteID); text = "" }.buttonStyle(ChipStyle(on: false))
                    }
                }
            }
        }
        .padding(Theme.m)
        .frame(width: 280)
        .onAppear { focused = true }
    }
}
