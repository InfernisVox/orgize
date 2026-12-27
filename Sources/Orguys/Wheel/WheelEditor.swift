import SwiftUI
import OrguysCore

/// A list behind a wheel: ideas by category, ticked-off ones at the end.
struct WheelEditor: View {
    @Environment(AppStore.self) private var store
    let list: WheelList
    var scrolls = true
    @ViewState private var editing: WheelItem?
    @ViewState private var confirmDelete = false

    var body: some View {
        let open = list.open, done = list.items.filter { $0.doneAt != nil }.sorted { $0.doneAt! > $1.doneAt! }
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xl) {
                HStack(spacing: Theme.m) {
                    Button { store.wheelRoute = .wheel(.list(list.id)) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(IconButtonStyle()).help("Zum Rad").accessibilityLabel("Zum Rad")
                    EmojiField(emoji: Binding(get: { list.emoji }, set: { store.renameWheelList(list.id, emoji: $0) }))
                    TextField("Name", text: Binding(get: { list.name }, set: { store.renameWheelList(list.id, name: $0) }))
                        .textFieldStyle(.plain).font(Typo.title)
                    Button { confirmDelete = true } label: { Image(systemName: "trash") }
                        .buttonStyle(IconButtonStyle()).help("Liste löschen").accessibilityLabel("Liste löschen")
                        .confirmationDialog("„\(list.name)“ mit \(list.items.count) Einträgen löschen?", isPresented: $confirmDelete) {
                            Button("Liste löschen", role: .destructive) { store.deleteWheelList(list.id) }
                        }
                    Button { editing = WheelItem(title: "") } label: { Label("Idee", systemImage: "plus") }.buttonStyle(PrimaryButtonStyle(height: 32))
                }
                if list.items.isEmpty {
                    Text("Noch nichts drin. Trag deine erste Idee ein.").font(.ui(14)).foregroundStyle(Theme.mutedText)
                }
                ForEach(list.categories, id: \.self) { c in
                    let items = open.filter { $0.category == c }
                    if !items.isEmpty { group(c, items) }
                }
                let loose = open.filter { $0.category == nil }
                if !loose.isEmpty { group(list.categories.isEmpty ? "Ideen" : "Ohne Kategorie", loose) }
                if !done.isEmpty {
                    group("Schon gemacht", done) {
                        Button("Alle zurückholen") { store.setWheelItemsDone(in: list.id, false) }
                            .buttonStyle(GhostButtonStyle(padding: 4)).font(.ui(12.5)).foregroundStyle(Theme.mutedText)
                    }
                }
            }
            .padding(Theme.xl)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity)
        }
        .animation(Theme.snappy, value: list)
        .sheet(item: $editing) { i in
            WheelItemSheet(item: i, isNew: !list.items.contains { $0.id == i.id }, categories: list.categories) { store.saveWheelItem($0, in: list.id) }
            close: { editing = nil }
                .tint(Theme.accent).foregroundStyle(Theme.foreground).preferredColorScheme(.dark)
        }
    }

    private func group(_ title: String, _ items: [WheelItem], @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            HStack { SectionLabel(title); CountPill(n: items.count); Spacer(); trailing() }
            VStack(spacing: 0) {
                ForEach(items) { i in
                    WheelItemRow(item: i, edit: { editing = i }, toggle: { store.setWheelItemsDone([i.id], in: list.id, i.doneAt == nil) },
                                 delete: { store.deleteWheelItem(i.id, in: list.id) })
                    if i.id != items.last?.id { Rectangle().fill(Theme.border).frame(height: 1) }
                }
            }
            .pageCard(padding: 0)
        }
    }
}

private struct WheelItemRow: View {
    let item: WheelItem
    let edit: () -> Void
    let toggle: () -> Void
    let delete: () -> Void
    @ViewState private var hover = false

    var body: some View {
        HStack(alignment: .center, spacing: Theme.m) {
            Button(action: toggle) { CheckCircle(done: item.doneAt != nil) }.buttonStyle(.plain)
                .help(item.doneAt == nil ? "Als gemacht abhaken" : "Zurück aufs Rad")
            Button(action: edit) {
                HStack(spacing: Theme.m) {
                    if let e = item.emoji, !e.isEmpty { Text(e).font(.system(size: 20)) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.ui(14.5, .medium)).foregroundStyle(item.doneAt == nil ? Theme.foreground : Theme.mutedText)
                        if let d = item.doneAt {
                            Text("Gemacht am \(d.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "de_DE"))))")
                                .font(.ui(12.5)).foregroundStyle(Theme.mutedText)
                        } else if let d = item.detail, !d.isEmpty {
                            Text(d).font(.ui(12.5)).foregroundStyle(Theme.mutedText).lineLimit(2).multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: Theme.m)
                    if item.doneAt == nil {
                        if let t = item.time { Badge(text: t.label, systemImage: "clock") }
                        if let c = item.cost { Badge(text: c.label, systemImage: "eurosign") }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.l).padding(.vertical, Theme.m)
        .background(hover ? Theme.muted : .clear)
        .onHover { hover = $0 }
        .contextMenu {
            Button("Bearbeiten …", action: edit)
            Button(item.doneAt == nil ? "Als gemacht abhaken" : "Zurück aufs Rad", action: toggle)
            Button("Löschen", role: .destructive, action: delete)
        }
    }
}

/// Exactly one symbol; typing another replaces it.
struct EmojiField: View {
    @Binding var emoji: String
    var body: some View {
        TextField("🎯", text: Binding(get: { emoji }, set: { emoji = $0.last.map(String.init) ?? "" }))
            .textFieldStyle(.plain).font(.system(size: 20)).multilineTextAlignment(.center)
            .frame(width: 40, height: 36)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.fill))
            .help("Symbol (⌃⌘ Leertaste öffnet die Emoji-Auswahl)").accessibilityLabel("Symbol")
    }
}

/// Heading, description, category, rough price and time frame of one idea.
struct WheelItemSheet: View {
    @ViewState var item: WheelItem
    let isNew: Bool
    let categories: [String]
    let save: (WheelItem) -> Void
    let close: () -> Void
    @FocusState private var titleFocused: Bool

    init(item: WheelItem, isNew: Bool, categories: [String], save: @escaping (WheelItem) -> Void, close: @escaping () -> Void) {
        _item = ViewState(initialValue: item)
        self.isNew = isNew; self.categories = categories; self.save = save; self.close = close
    }

    var body: some View {
        let title = item.title.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: Theme.l) {
            Text(isNew ? "Neue Idee" : "Idee bearbeiten").font(Typo.headline)
            HStack(spacing: Theme.s) {
                EmojiField(emoji: text(\.emoji))
                TextField("Überschrift", text: $item.title).focused($titleFocused).fieldBox(focused: titleFocused)
            }
            field("Beschreibung") {
                TextField("Worum geht es, was braucht ihr?", text: text(\.detail), axis: .vertical)
                    .textFieldStyle(.plain).font(.ui(14)).lineLimit(3...6)
                    .padding(Theme.m)
                    .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.cardColor))
                    .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).strokeBorder(Theme.border))
            }
            field("Kategorie") {
                TextField("Zum Beispiel Draußen", text: text(\.category)).fieldBox()
                if !categories.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(categories, id: \.self) { c in chip(c, item.category == c) { item.category = item.category == c ? nil : c } }
                    }
                }
            }
            field("Preis, grob") {
                FlowLayout(spacing: 6) { ForEach(WheelCost.allCases, id: \.self) { c in chip(c.label, item.cost == c) { item.cost = item.cost == c ? nil : c } } }
            }
            field("Zeitrahmen") {
                FlowLayout(spacing: 6) { ForEach(WheelTime.allCases, id: \.self) { t in chip(t.label, item.time == t) { item.time = item.time == t ? nil : t } } }
            }
            HStack {
                Spacer()
                Button("Abbrechen", action: close).buttonStyle(OutlineButtonStyle(height: 34)).keyboardShortcut(.cancelAction)
                Button("Sichern") {
                    var i = item; i.title = title
                    i.category = i.category?.trimmingCharacters(in: .whitespaces)
                    if i.category?.isEmpty == true { i.category = nil }
                    save(i); close()
                }
                .buttonStyle(PrimaryButtonStyle(height: 34)).disabled(title.isEmpty).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.xl).frame(width: 480)
        .onAppear { titleFocused = isNew }
    }

    private func text(_ k: WritableKeyPath<WheelItem, String?>) -> Binding<String> {
        Binding(get: { item[keyPath: k] ?? "" }, set: { item[keyPath: k] = $0.isEmpty ? nil : $0 })
    }

    private func field(_ label: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) { SectionLabel(label); content() }
    }

    private func chip(_ label: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label).font(.ui(13, .medium)).padding(.horizontal, 12).frame(height: 30)
                .foregroundStyle(on ? Theme.onAccent : Theme.foreground)
                .background(Capsule().fill(on ? Theme.accent : Theme.muted))
                .overlay(Capsule().strokeBorder(on ? .clear : Theme.border))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// New list: name, symbol and, if wanted, the first entries, one per line.
struct NewWheelListSheet: View {
    @Environment(AppStore.self) private var store
    let close: () -> Void
    @ViewState private var name = ""
    @ViewState private var emoji = "🎯"
    @ViewState private var lines: String
    @FocusState private var focused: Bool

    init(lines: String, close: @escaping () -> Void) {
        _lines = ViewState(initialValue: lines)
        self.close = close
    }

    var body: some View {
        let clean = name.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: Theme.l) {
            Text("Eigene Liste").font(Typo.headline)
            HStack(spacing: Theme.s) {
                EmojiField(emoji: $emoji)
                TextField("Name, zum Beispiel Filmabend", text: $name).focused($focused).fieldBox(focused: focused)
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Einträge, einer pro Zeile")
                TextEditor(text: $lines).font(.ui(14)).scrollContentBackground(.hidden).padding(Theme.s).frame(height: 160)
                    .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.cardColor))
                    .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).strokeBorder(Theme.border))
                Text("Beschreibung, Preis und Zeitrahmen kannst du danach ergänzen.").font(.ui(12.5)).foregroundStyle(Theme.mutedText)
            }
            HStack {
                Spacer()
                Button("Abbrechen", action: close).buttonStyle(OutlineButtonStyle(height: 34)).keyboardShortcut(.cancelAction)
                Button("Liste anlegen") {
                    let items = WheelItem.lines(lines)
                    let id = store.addWheelList(name: clean, emoji: emoji, items: items)
                    store.wheelRoute = items.isEmpty ? .edit(id) : .wheel(.list(id))
                    store.section = .wheel
                    close()
                }
                .buttonStyle(PrimaryButtonStyle(height: 34)).disabled(clean.isEmpty).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.xl).frame(width: 460)
        .onAppear { focused = true }
    }
}
