import SwiftUI
import OrguysCore

/// ⌘K: find anything, or run a command.
struct CommandPalette: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @ViewState private var query = ""
    @ViewState private var index = 0
    @ViewState private var hits: [SearchHit] = []
    @FocusState private var focused: Bool

    private struct Entry: Identifiable { let id: String; let title: String; let detail: String; let symbol: String; let run: () -> Void }

    var body: some View {
        let entries = self.entries
        ZStack(alignment: .top) {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { close() }
            VStack(spacing: 0) {
                HStack(spacing: Theme.m) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.mutedText)
                    TextField("Suchen oder Befehl eingeben …", text: $query)
                        .textFieldStyle(.plain).font(.ui(18)).focused($focused)
                        .onSubmit { run(entries) }
                        .onKeyPress(.downArrow) { index = min(index + 1, max(entries.count - 1, 0)); return .handled }
                        .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                        .onKeyPress(.escape) { close(); return .handled }
                }
                .padding(.horizontal, Theme.l).frame(height: 56)
                Rectangle().fill(Theme.border).frame(height: 1)
                if entries.isEmpty {
                    Text("Nichts gefunden.").font(.ui(14)).foregroundStyle(Theme.mutedText).frame(maxWidth: .infinity).padding(Theme.xl)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in row(e, i == index).id(i).onTapGesture { index = i; run(entries) } }
                            }
                            .padding(Theme.s)
                        }
                        .frame(maxHeight: 420).fixedSize(horizontal: false, vertical: true)
                        .onChange(of: index) { proxy.scrollTo(index) }
                    }
                }
            }
            .frame(width: 620)
            .glassPanel(radius: 16)
            .shadow(color: .black.opacity(0.4), radius: 30, y: 12)
            .padding(.top, 110)
        }
        .onAppear { focused = true }
        .task(id: query) {
            index = 0
            let q = query
            guard !q.trimmingCharacters(in: .whitespaces).isEmpty else { hits = []; return }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let d = store.data, hide = !AppLock.shared.isOpen
            let found = await Task.detached(priority: .userInitiated) { GlobalSearch.run(q, in: d, hideLocked: hide) }.value
            if !Task.isCancelled { hits = found }
        }
    }

    private func row(_ e: Entry, _ on: Bool) -> some View {
        HStack(spacing: Theme.m) {
            Image(systemName: e.symbol).foregroundStyle(on ? Theme.accent : Theme.mutedText).frame(width: 20)
            Text(e.title).font(.ui(14, .medium)).lineLimit(1)
            Spacer()
            Text(e.detail).font(.ui(12)).foregroundStyle(Theme.mutedText).lineLimit(1)
        }
        .padding(.horizontal, Theme.m).frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Theme.accentSoft : .clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    private func close() { store.showPalette = false }
    private func run(_ entries: [Entry]) {
        guard entries.indices.contains(index) else { return }
        let e = entries[index]
        close(); e.run()
    }

    private var entries: [Entry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        var cmds = commands
        if q.isEmpty { return Array(cmds.prefix(9)) }
        cmds = cmds.compactMap { c in GlobalSearch.score(q, title: c.title, body: c.detail).map { (c, $0) } }.sorted { $0.1 > $1.1 }.prefix(5).map(\.0)
        let found = hits.map { h in Entry(id: "\(h.target)", title: h.title, detail: h.detail, symbol: h.symbol) { open(h.target) } }
        let new = Entry(id: "new", title: "Neue Aufgabe: \(q)", detail: "Anlegen", symbol: "plus.circle") {
            store.quickAdd(q, at: Point(x: 80 + .random(in: 0...200), y: 80 + .random(in: 0...200)))
        }
        return cmds + found + [new]
    }

    private var commands: [Entry] {
        func c(_ t: String, _ d: String, _ s: String, _ r: @escaping () -> Void) -> Entry { Entry(id: "c-" + t, title: t, detail: d, symbol: s, run: r) }
        var out = [
            c("Neue Aufgabe", "⌥ Leertaste", "plus.circle") { store.showQuickAdd = true },
            c("Neue Notiz", "⌥⌘N", "square.and.pencil") { store.newNote(); store.section = .notes },
            c("Tag planen", "Kalender", "calendar.day.timeline.left") { store.calendarMode = .day; store.calendarDay = Cal.day(Date()); store.section = .calendar },
            c("Essensplan", "Rezepte", "fork.knife.circle") { store.openRecipeID = nil; store.showMealPlan = true; store.section = .recipes },
            c("Film hinzufügen", "Filme", "popcorn") { store.section = .movies; store.sheet = .addMovie },
            c("Was kann ich kochen?", "Aus dem Vorrat", "cabinet") { store.openRecipeID = nil; store.recipeFilter = .pantry; store.section = .recipes },
            c("Vorrat", "Einkaufsliste", "cabinet") { store.shoppingTab = .pantry; store.section = .shopping },
            c("Kanban zeigen", "Projekte", "rectangle.split.3x1") { store.taskView = .kanban; store.section = .projects },
            c("Rückblick starten", "Projekte durchsehen", "eye") {
                let due = store.reviewsDue
                store.sheet = .review((due.isEmpty ? store.data.projects.filter { ($0.reviewDays ?? 7) > 0 } : due).map(\.id))
            },
            c("Neues Projekt aus Vorlage", "Projekte", "square.on.square.dashed") { store.sheet = .templates },
            c("Überfällige auf heute verschieben", "Aufgaben", "clock.arrow.circlepath") {
                store.reschedule(Set(DayPlan.overdue(store.data).map(\.id)), to: Date(), name: "Überfällige verschieben")
            },
        ]
        if let f = store.planner.focus { out.append(c("Fokus-Timer starten", f.title, "timer") { FocusTimer.shared.start(f.id, store: store) }) }
        if store.data.calendar.isConnected { out.append(c("Kalender synchronisieren", "Google", "arrow.triangle.2.circlepath") { Task { await sync.sync() } }) }
        out += ([.recipes, .movies, .tasks, .free] + store.data.wheel.lists.map { .list($0.id) } as [WheelSource]).map { s in
            c("Glücksrad: " + store.wheelName(s).name, "Drehen", "dice") { store.openWheel(s) }
        }
        out += AppSection.allCases.map { s in c(s.label + " öffnen", "Seite", s.symbol) { store.section = s } }
        out += SettingsTab.allCases.map { t in c("Einstellungen: " + t.label, "Seite", t.symbol) { store.settingsTab = t; store.section = .settings } }
        return out
    }

    private func open(_ t: SearchHit.Target) {
        switch t {
        case .task(let id):
            if store.task(id)?.archivedAt != nil { store.unarchive([id]) }
            store.reveal(id)
            NotificationCenter.default.post(name: .orgizeShowDetails, object: id)
        case .note(let id): store.openNoteID = id; store.section = .notes
        case .recipe(let id): store.openRecipeID = id; store.section = .recipes
        case .project(let id): store.openProject(id)
        case .event(let id):
            if let e = store.data.events.first(where: { $0.id == id }) {
                store.calendarWeek = Cal.week(containing: e.start).start; store.calendarDay = Cal.day(e.start)
                store.selectedEventIDs = [id]; store.section = .calendar
            }
        case .shopping: store.shoppingTab = .list; store.section = .shopping
        case .receipt: store.section = .receipts
        case .movie(let id): store.section = .movies; store.sheet = .movie(id)
        }
    }
}
