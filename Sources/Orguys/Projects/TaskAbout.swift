import AppKit
import SwiftUI
import OrguysCore

/// "Kurzbeschreibung" and links of a task: in the details panel and in a popover on the node.
struct TaskAboutEditor: View {
    @Environment(AppStore.self) private var store
    let taskID: UUID
    var focusFirst = false
    @ViewState private var newLink = ""
    @ViewState private var problem = false
    @ViewState private var over = false
    @FocusState private var summaryFocused: Bool
    @FocusState private var linkFocused: Bool

    var body: some View {
        let links = store.task(taskID)?.links ?? []
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Kurzbeschreibung")
                TextField("Worum geht es? Ein, zwei Sätze.", text: Binding(
                    get: { store.task(taskID)?.summary ?? "" },
                    set: { v in store.update(taskID) { $0.summary = v.isEmpty ? nil : v } }
                ), axis: .vertical)
                .textFieldStyle(.plain).font(.ui(14)).lineLimit(1...6)
                .focused($summaryFocused)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(summaryFocused ? Theme.accent.opacity(0.7) : Theme.border))
            }
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel("Links")
                ForEach(links) { row($0) }
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mutedText).frame(width: 16)
                    TextField("Adresse einfügen", text: $newLink).textFieldStyle(.plain).font(.ui(13)).focused($linkFocused).onSubmit(add)
                        .onChange(of: newLink) { problem = false }
                    if !newLink.isEmpty { Button("Hinzufügen", action: add).buttonStyle(ChipStyle(on: true)) }
                }
                .frame(minHeight: 26)
                if problem {
                    Text("Das ist keine Web- oder E-Mail-Adresse.").font(.ui(12)).foregroundStyle(Theme.red)
                }
            }
            .padding(over ? 6 : 0)
            .background(RoundedRectangle(cornerRadius: 8).fill(over ? Theme.accentSoft : .clear))
            .dropDestination(for: URL.self) { urls, _ in
                let new = urls.compactMap { TaskLink.make($0.absoluteString) }
                append(new)
                return !new.isEmpty
            } isTargeted: { over = $0 }
        }
        .onAppear { if focusFirst { DispatchQueue.main.async { summaryFocused = true } } }
    }

    private func row(_ l: TaskLink) -> some View {
        HStack(spacing: 8) {
            Button { TaskLinkChips.open(l) } label: { Image(systemName: l.isMail ? "envelope" : "link").font(.system(size: 11, weight: .semibold)) }
                .buttonStyle(.plain).foregroundStyle(Theme.accent).frame(width: 16)
                .help("Öffnen: \(l.url)").accessibilityLabel("Link öffnen")
            TextField(TaskLink(url: l.url).label, text: Binding(
                get: { store.task(taskID)?.links?.first { $0.id == l.id }?.title ?? "" },
                set: { v in store.update(taskID) { t in if let i = t.links?.firstIndex(where: { $0.id == l.id }) { t.links![i].title = v } } }
            ))
            .textFieldStyle(.plain).font(.ui(13)).help("Eigener Name für \(l.url)")
            Button { change { $0.removeAll { $0.id == l.id } } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                .buttonStyle(.plain).foregroundStyle(Theme.mutedText).accessibilityLabel("Link entfernen")
        }
        .frame(minHeight: 26)
    }

    private func add() {
        guard !newLink.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        guard let l = TaskLink.make(newLink) else { problem = true; return }
        append([l]); newLink = ""; linkFocused = true
    }
    private func append(_ new: [TaskLink]) {
        let known = Set((store.task(taskID)?.links ?? []).map(\.url)), fresh = new.filter { !known.contains($0.url) }
        if !fresh.isEmpty { change { $0 += fresh } }
    }
    private func change(_ f: @escaping (inout [TaskLink]) -> Void) {
        store.edit(taskID, "Links") { t in var l = t.links ?? []; f(&l); t.links = l.isEmpty ? nil : l }
    }
}

/// Links as chips that open on a click.
struct TaskLinkChips: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    var limit = 4
    var body: some View {
        let links = task.links ?? []
        ForEach(links.prefix(limit)) { l in
            Button { Self.open(l) } label: {
                Badge(text: l.label.count > 26 ? String(l.label.prefix(25)) + "…" : l.label, systemImage: l.isMail ? "envelope" : "link", style: .soft(Theme.accent))
            }
            .buttonStyle(.plain).help(l.url)
            .contextMenu {
                Button("Öffnen") { Self.open(l) }
                Button("Adresse kopieren") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(l.url, forType: .string) }
                Button("Entfernen", role: .destructive) { store.edit(task.id, "Links") { t in t.links?.removeAll { $0.id == l.id }; if t.links?.isEmpty == true { t.links = nil } } }
            }
        }
        if links.count > limit { Badge(text: "+\(links.count - limit)", systemImage: "link") }
    }
    /// Web and mail only (TaskLink.target checks it), never a program.
    static func open(_ l: TaskLink) { if let u = l.target { NSWorkspace.shared.open(u) } }
}

/// Opens the editor above from the node's toolbar.
struct TaskAboutButton: View {
    let task: TaskItem
    @ViewState private var open = false
    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: "link").foregroundStyle(task.summary != nil || task.links != nil ? Theme.accent : .primary).padding(5)
        }
        .buttonStyle(.plain)
        .help("Kurzbeschreibung und Links").accessibilityLabel("Kurzbeschreibung und Links")
        .popover(isPresented: $open, arrowEdge: .bottom) { TaskAboutEditor(taskID: task.id, focusFirst: true).padding(16).frame(width: 330) }
    }
}
