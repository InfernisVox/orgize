import SwiftUI
import OrguysCore

/// First view of every wheel: its list. Tap what should be on the wheel, nothing chosen = everything.
struct WheelChoice: View {
    @Environment(AppStore.self) private var store
    let source: WheelSource
    let entries: [WheelEntry]
    @Binding var picked: Set<UUID>
    /// Show only what is chosen (set after the questions).
    @Binding var onlyPicked: Bool
    /// nil: there is nothing useful to ask.
    let help: (() -> Void)?
    let spin: () -> Void
    @ViewState private var search = ""
    @ViewState private var draft = ""
    @FocusState private var typing: Bool

    static let width: CGFloat = 860
    private var isFilms: Bool { source == .movies }
    private var wide: CGFloat { isFilms ? 1160 : Self.width }

    var body: some View {
        let count = entries.filter { picked.contains($0.id) }.count
        let q = search.trimmingCharacters(in: .whitespaces)
        let shown = entries.filter { e in
            (!onlyPicked || count == 0 || picked.contains(e.id)) && (q.isEmpty || GlobalSearch.score(q, title: e.title, body: e.groups.joined(separator: " ") + " " + e.detail) != nil)
        }
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.l) {
                if source == .free { input }
                if !entries.isEmpty { summary(count) }
                if isFilms { films(shown) } else { groups(shown) }
                if shown.isEmpty, !entries.isEmpty { Text("Nichts gefunden.").font(.ui(14)).foregroundStyle(Theme.mutedText) }
            }
            .padding(.horizontal, Theme.xl).padding(.top, 4).padding(.bottom, 112)
            .frame(maxWidth: wide + 2 * Theme.xl).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .overlay(alignment: .bottom) { if !entries.isEmpty { buttons(count) } }
        .onAppear { if source == .free { typing = true } }
        .onChange(of: count) { _, n in if n == 0 { onlyPicked = false } }
    }

    // MARK: Above the list

    private func summary(_ count: Int) -> some View {
        HStack(spacing: Theme.s) {
            Text(count == 0 ? "Alle \(entries.count) kommen ins Rad. Tippe an, was zur Wahl stehen soll." : "\(count) von \(entries.count) ausgewählt")
                .font(.ui(13.5)).foregroundStyle(count == 0 ? Theme.mutedText : Theme.foreground).lineLimit(2)
                .contentTransition(.numericText())
            if count > 0 {
                Button(onlyPicked ? "Alle zeigen" : "Nur Auswahl zeigen") { onlyPicked.toggle() }.buttonStyle(GhostButtonStyle(padding: 6)).foregroundStyle(Theme.accent)
                Button("Aufheben") { picked = [] }.buttonStyle(GhostButtonStyle(padding: 6)).foregroundStyle(Theme.mutedText).help("Auswahl aufheben")
            }
            Spacer(minLength: 0)
            if entries.count > 12 { SearchField(prompt: "Suchen …", text: $search).frame(width: 190) }
        }
        .font(.ui(13))
        .frame(minHeight: 36)
        .animation(Theme.snappy, value: count)
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            HStack(spacing: Theme.s) {
                TextField("Eintrag und ↩", text: $draft)
                    .focused($typing).fieldBox(height: 42, focused: typing)
                    .onSubmit { store.addFreeWheelItems(draft); draft = ""; typing = true }
                if !entries.isEmpty {
                    Button("Als Liste sichern") { store.sheet = .newWheelList(store.data.wheel.free.map(\.title).joined(separator: "\n")) }.buttonStyle(OutlineButtonStyle(height: 42))
                    Button("Leeren") { store.removeFreeWheelItems(Set(entries.map(\.id))) }.buttonStyle(GhostButtonStyle()).font(.ui(13)).foregroundStyle(Theme.mutedText)
                }
            }
            if entries.isEmpty {
                Text("Was steht zur Wahl? Zum Beispiel Kino, Sofa, Freunde anrufen. Mehrere Zeilen kannst du auf einmal einfügen.")
                    .font(.ui(13.5)).foregroundStyle(Theme.mutedText)
            }
        }
    }

    // MARK: List

    private func toggle(_ id: UUID) { if picked.remove(id) == nil { picked.insert(id) } }

    private func groups(_ shown: [WheelEntry]) -> some View {
        var seen = Set<String>()
        let names = shown.compactMap(\.group).filter { seen.insert($0).inserted }
        let all: [(String?, [WheelEntry])] = names.map { n in (n, shown.filter { $0.group == n }) } + [(nil, shown.filter { $0.group == nil })]
        return LazyVStack(alignment: .leading, spacing: Theme.xl) {
            ForEach(all.filter { !$0.1.isEmpty }, id: \.0) { name, items in
                VStack(alignment: .leading, spacing: Theme.s) {
                    if !names.isEmpty {
                        let ids = Set(items.map(\.id)), on = ids.isSubset(of: picked)
                        HStack {
                            SectionLabel(name ?? "Ohne Kategorie")
                            CountPill(n: items.count)
                            Spacer()
                            Button(on ? "Keine davon" : "Alle davon") { if on { picked.subtract(ids) } else { picked.formUnion(ids) } }
                                .buttonStyle(GhostButtonStyle(padding: 4)).font(.ui(12.5)).foregroundStyle(Theme.mutedText)
                        }
                    }
                    VStack(spacing: 0) {
                        ForEach(items) { e in
                            WheelChoiceRow(entry: e, picked: picked.contains(e.id), remove: source == .free ? { store.removeFreeWheelItems([e.id]) } : nil) { toggle(e.id) }
                            if e.id != items.last?.id { Rectangle().fill(Theme.border).frame(height: 1) }
                        }
                    }
                    .pageCard(padding: 0)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                }
            }
        }
    }

    private func films(_ shown: [WheelEntry]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132, maximum: 190), spacing: Theme.gutter)], alignment: .leading, spacing: Theme.l) {
            ForEach(shown) { e in
                if let m = store.movie(e.id) { MovieCard(movie: m, picked: picked.contains(e.id)) { toggle(e.id) } }
            }
        }
    }

    // MARK: Floating buttons

    private func buttons(_ count: Int) -> some View {
        HStack(spacing: Theme.m) {
            if let help {
                Button(action: help) { Label("Hilf mir bei der Auswahl", systemImage: "questionmark.bubble").lineLimit(1).frame(maxWidth: .infinity) }
                    .buttonStyle(FloatingButtonStyle(primary: false)).help("Kurz nach Zeit, Budget und Lust fragen und passend auswählen")
            }
            Button(action: spin) {
                Label(count == 0 ? "Dreh das Rad" : "Dreh das Rad (\(count))", systemImage: "dice").lineLimit(1).frame(maxWidth: .infinity).contentTransition(.numericText())
            }
            .buttonStyle(FloatingButtonStyle(primary: true))
            // Where something is typed, ↩ belongs to the text field.
            .modifier(WheelDefaultAction(on: source != .free && search.isEmpty && !store.showQuickAdd && !store.showPalette))
        }
        .frame(maxWidth: wide)
        .padding(.horizontal, Theme.xl).padding(.bottom, Theme.xl).padding(.top, 44)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [.clear, Theme.background.opacity(0.92)], startPoint: .top, endPoint: .center).allowsHitTesting(false))
        .animation(Theme.snappy, value: count)
    }
}

struct WheelDefaultAction: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.keyboardShortcut(.defaultAction) } else { content } }
}

/// Large button that floats above a list.
private struct FloatingButtonStyle: ButtonStyle {
    let primary: Bool
    func makeBody(configuration: Configuration) -> some View { Inner(c: configuration, primary: primary) }
    struct Inner: View {
        let c: Configuration
        let primary: Bool
        @ViewState private var hover = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            c.label.font(.ui(15.5, .semibold))
                .padding(.horizontal, Theme.l).frame(height: 52)
                .foregroundStyle(primary ? Theme.onAccent : Theme.foreground)
                .background(shape.fill(primary ? Theme.accent : Theme.fill))
                .overlay(shape.fill(.white.opacity(hover ? 0.08 : 0)))
                .overlay(shape.strokeBorder(primary ? .clear : Theme.borderStrong))
                .contentShape(shape)
                .shadow(color: .black.opacity(0.5), radius: hover ? 20 : 14, y: 6)
                .scaleEffect(c.isPressed ? 0.98 : 1)
                .offset(y: hover ? -1 : 0)
                .onHover { hover = $0 }
                .animation(Theme.quick, value: hover).animation(Theme.quick, value: c.isPressed)
        }
    }
}

private struct WheelChoiceRow: View {
    let entry: WheelEntry
    let picked: Bool
    let remove: (() -> Void)?
    let toggle: () -> Void
    @ViewState private var hover = false

    var body: some View {
        HStack(spacing: Theme.m) {
            Button(action: toggle) {
                HStack(spacing: Theme.m) {
                    PickMark(on: picked)
                    if !entry.emoji.isEmpty { Text(entry.emoji).font(.system(size: 20)) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title).font(.ui(14.5, .medium)).lineLimit(2).multilineTextAlignment(.leading)
                        if !entry.detail.isEmpty { Text(entry.detail).font(.ui(12.5)).foregroundStyle(Theme.mutedText).lineLimit(2).multilineTextAlignment(.leading) }
                    }
                    Spacer(minLength: Theme.m)
                    if let t = entry.timeLabel { Badge(text: t, systemImage: "clock") }
                    if let c = entry.cost { Badge(text: c.label, systemImage: "eurosign") }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(picked ? .isSelected : [])
            if let remove {
                Button(action: remove) { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                    .buttonStyle(GhostButtonStyle(padding: 6)).foregroundStyle(Theme.mutedText).accessibilityLabel("\(entry.title) entfernen")
            }
        }
        .padding(.horizontal, Theme.l).padding(.vertical, Theme.m)
        .background(picked ? Theme.accentSoft : hover ? Theme.muted : .clear)
        .onHover { hover = $0 }
        .animation(Theme.quick, value: picked)
    }
}
