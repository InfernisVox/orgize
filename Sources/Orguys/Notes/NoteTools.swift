import SwiftUI
import UniformTypeIdentifiers
import OrguysCore

/// Row above the editor: contents, link to a note, find & replace, export; words at the end.
struct NoteToolbar: View {
    @Environment(AppStore.self) private var store
    let note: Note
    let menu: SlashMenu
    @ViewState private var showOutline = false

    var body: some View {
        let heads = NoteOutline.headings(note.body)
        HStack(spacing: 2) {
            Button { showOutline.toggle() } label: { Image(systemName: "list.bullet.indent") }
                .disabled(heads.isEmpty)
                .help(heads.isEmpty ? "Inhaltsverzeichnis (erscheint, sobald es Überschriften gibt)" : "Inhaltsverzeichnis")
                .accessibilityLabel("Inhaltsverzeichnis")
                .popover(isPresented: $showOutline, arrowEdge: .bottom) { outline(heads) }
            Menu {
                let others = store.sortedNotes.filter { $0.id != note.id }
                ForEach(others.prefix(30)) { n in Button(n.title) { menu.textView?.insertLink(n.title) } }
                if others.isEmpty { Text("Keine andere Notiz") }
            } label: { Image(systemName: "link") }
                .menuStyle(.button).menuIndicator(.hidden).fixedSize()
                .help("Notiz verlinken, oder „[[“ schreiben").accessibilityLabel("Notiz verlinken")
            Button { menu.textView?.find(replace: true) } label: { Image(systemName: "text.magnifyingglass") }
                .help("Suchen und ersetzen (⌘F, ⌥⌘F)").accessibilityLabel("Suchen und ersetzen")
            Menu {
                Button("Als Markdown sichern …") { NoteExport.markdown(note) }
                Button("Als PDF sichern …") { NoteExport.pdf(note) }
                Button(note.isLocked == true ? "Sperre aufheben" : "Sperren") { store.setNoteLocked(note.id, note.isLocked != true) }
                Button("Markdown kopieren") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(note.body, forType: .string)
                }
            } label: { Image(systemName: "square.and.arrow.up") }
                .menuStyle(.button).menuIndicator(.hidden).fixedSize()
                .help("Exportieren").accessibilityLabel("Notiz exportieren")
            Spacer()
            let n = NoteOutline.words(note.body)
            Text(n == 1 ? "1 Wort" : "\(n) Wörter").font(.ui(12)).monospacedDigit().foregroundStyle(Theme.mutedText)
                .help("\(note.body.count) Zeichen")
        }
        .buttonStyle(GhostButtonStyle(padding: 6))
        .foregroundStyle(Theme.mutedText)
    }

    private func outline(_ heads: [NoteOutline.Heading]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(heads) { h in
                    Button { showOutline = false; menu.textView?.jump(to: h.offset) } label: {
                        Text(h.title).font(.ui(14, h.level == 1 ? .semibold : .regular)).lineLimit(1)
                            .padding(.leading, CGFloat(h.level - 1) * 14)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(GhostButtonStyle(padding: 6))
                }
            }
            .padding(10)
        }
        .frame(width: 280, height: min(CGFloat(heads.count) * 34 + 20, 380))
    }
}

/// Notes that point here with [[Titel]].
struct BacklinksSection: View {
    @Environment(AppStore.self) private var store
    let note: Note
    var body: some View {
        let back = NoteLinks.backlinks(to: note, in: store.data.notes)
        if !back.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel("Verlinkt von")
                ForEach(back) { n in
                    Button { store.openNoteID = n.id } label: {
                        Label(n.title, systemImage: "note.text").font(.ui(14)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(GhostButtonStyle(padding: 6))
                }
            }
        }
    }
}

/// Deleted notes at the end of the list; they go for good after 30 days.
struct NoteTrash: View {
    @Environment(AppStore.self) private var store
    @ViewState private var open = false
    @ViewState private var asking = false

    var body: some View {
        let trash = store.data.trashedNotes
        if !trash.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Button { withAnimation(Theme.snappy) { open.toggle() } } label: {
                        Label("Papierkorb (\(trash.count))", systemImage: open ? "chevron.down" : "trash").font(.ui(13))
                    }
                    Spacer()
                    if open { Button("Leeren") { asking = true }.font(.ui(12)) }
                }
                .buttonStyle(GhostButtonStyle(padding: 6)).foregroundStyle(Theme.mutedText)
                if open {
                    ForEach(trash) { t in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.note.title).font(.ui(13)).lineLimit(1)
                                let left = max(0, TrashedNote.days - Cal.days(from: t.deletedAt, to: Date()))
                                Text(left == 1 ? "noch 1 Tag" : "noch \(left) Tage").font(.ui(11)).foregroundStyle(Theme.mutedText)
                            }
                            Spacer(minLength: 0)
                            Button { withAnimation(Theme.snappy) { store.restoreNote(t.id) } } label: { Image(systemName: "arrow.uturn.backward") }
                                .help("Zurückholen").accessibilityLabel("\(t.note.title) zurückholen")
                        }
                        .buttonStyle(GhostButtonStyle(padding: 5))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .contextMenu {
                            Button("Zurückholen") { store.restoreNote(t.id) }
                            Button("Endgültig löschen", role: .destructive) { store.discardTrash(t.id) }
                        }
                    }
                }
            }
            .padding(.top, Theme.m)
            .confirmationDialog("Papierkorb leeren?", isPresented: $asking) {
                Button("\(trash.count) endgültig löschen", role: .destructive) { store.discardTrash(nil) }
            } message: { Text("Die Notizen und ihre Dateien werden entfernt. Bis zum Beenden der App geht es mit ⌘Z zurück.") }
        }
    }
}

extension AppStore {
    func restoreNote(_ id: UUID) {
        guard let t = data.trashedNotes.first(where: { $0.id == id }) else { return }
        checkpoint("Notiz zurückholen", .notes)
        mutate(tasks: false) { d in
            d.trashedNotes.removeAll { $0.id == id }
            if !d.notes.contains(where: { $0.id == id }) { d.notes.insert(t.note, at: 0) }
        }
        openNoteID = id
    }
    /// One note, or everything (nil), out of the trash for good.
    func discardTrash(_ id: UUID?) {
        checkpoint("Papierkorb leeren", .notes)
        for t in data.trashedNotes where id == nil || t.id == id { AttachmentFiles.removed.formUnion((t.note.attachments ?? []).map(\.file)) }
        mutate(tasks: false) { $0.trashedNotes.removeAll { id == nil || $0.id == id } }
    }
    /// Opens the note a [[link]] names, or starts it.
    func openNote(titled t: String) {
        if let n = NoteLinks.note(titled: t, in: data.notes) { openNoteID = n.id } else { _ = newNote(body: "# \(t)\n") }
    }
    /// After the first line changed: links to the old title follow. Titles used twice stay as they are.
    func renameLinks(from old: String, note id: UUID) {
        guard let n = note(id), !n.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, n.title != old,
              !data.notes.contains(where: { $0.id != id && [old, n.title].contains($0.title) }),
              !n.title.contains("["), !n.title.contains("]") else { return }
        let changedBodies = data.notes.compactMap { o -> (UUID, String)? in
            let b = NoteLinks.renaming(old, to: n.title, in: o.body)
            return b == o.body ? nil : (o.id, b)
        }
        guard !changedBodies.isEmpty else { return }
        mutate(tasks: false) { d in
            for (i, b) in changedBodies { if let k = d.notes.firstIndex(where: { $0.id == i }) { d.notes[k].body = b } }
        }
    }
    func setNoteAttachments(_ id: UUID, _ a: [Attachment]) {
        checkpoint("Dateien der Notiz", .notes)
        mutate(tasks: false) { d in
            if let i = d.notes.firstIndex(where: { $0.id == id }) { d.notes[i].attachments = a.isEmpty ? nil : a; d.notes[i].updatedAt = Date() }
        }
    }
}

@MainActor
enum NoteExport {
    static func fileName(_ n: Note) -> String {
        let t = n.title.components(separatedBy: CharacterSet(charactersIn: "/:\\\n")).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Notiz" : String(t.prefix(100))
    }
    static func markdown(_ n: Note) {
        guard let url = ask(n, UTType(filenameExtension: "md") ?? .plainText, "md") else { return }
        do { try Data(n.body.utf8).write(to: url, options: .atomic); NSWorkspace.shared.activateFileViewerSelecting([url]) } catch { NSAlert(error: error).runModal() }
    }
    static func pdf(_ n: Note) {
        guard let url = ask(n, .pdf, "pdf") else { return }
        if writePDF(n, to: url) { NSWorkspace.shared.activateFileViewerSelecting([url]) } else {
            NSAlert(error: CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])).runModal()
        }
    }
    private static func ask(_ n: Note, _ type: UTType, _ ext: String) -> URL? {
        let p = NSSavePanel()
        p.allowedContentTypes = [type]
        p.nameFieldStringValue = fileName(n) + "." + ext
        return p.runModal() == .OK ? p.url : nil
    }
    /// The editor itself, printed on A4 in light colours.
    static func writePDF(_ n: Note, to url: URL) -> Bool {
        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 595, height: 842)
        info.topMargin = 56; info.bottomMargin = 56; info.leftMargin = 56; info.rightMargin = 56
        info.isHorizontallyCentered = false; info.isVerticallyCentered = false
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        let tv = MarkdownTextView(usingTextLayoutManager: false)
        tv.exporting = true
        tv.appearance = NSAppearance(named: .aqua)
        tv.frame = NSRect(x: 0, y: 0, width: 483, height: 10)
        tv.isRichText = false; tv.drawsBackground = false
        tv.isVerticallyResizable = true; tv.isHorizontallyResizable = false
        tv.textContainer?.containerSize = NSSize(width: 483, height: CGFloat.greatestFiniteMagnitude)
        tv.layoutManager?.delegate = tv
        // Folded parts are printed too.
        tv.string = n.body.replacingOccurrences(of: "▸ ", with: "▾ ")
        tv.restyle()
        if let tc = tv.textContainer { tv.layoutManager?.ensureLayout(for: tc) }
        tv.sizeToFit()
        let op = NSPrintOperation(view: tv, printInfo: info)
        op.showsPrintPanel = false; op.showsProgressPanel = false
        op.jobTitle = n.title
        return op.run() && FileManager.default.fileExists(atPath: url.path)
    }
}
