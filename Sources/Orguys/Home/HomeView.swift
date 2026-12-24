import SwiftUI
import AppKit
import OrguysCore

/// Start screen: what matters today, conflicts, notes, shopping. Setup lives in Einstellungen.
struct HomeView: View {
    @Environment(AppStore.self) private var store
    var scrolls = true

    var body: some View {
        let planner = store.planner
        let conflicts = planner.allConflicts
        let overdue = DayPlan.overdue(store.data)
        // The focus task and its subtasks have their own card on top, so the lists below leave them out.
        let focus = planner.focus
        let shown = Set([focus?.id].compactMap { $0 } + (focus.map { planner.kids($0.id).prefix(6).map(\.id) } ?? []))
        let late = overdue.filter { !shown.contains($0.id) }
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.gutter) {
                header(planner)
                statRow(planner, conflicts: conflicts.count, overdue: overdue.count)
                // Same 4-column gutter grid as the tiles above: each column spans two tiles.
                ColumnGrid(columns: 2, spacing: Theme.gutter) {
                    VStack(spacing: Theme.gutter) {
                        if store.data.tasks.isEmpty { startCard }
                        if let focus {
                            card(focus.isFocus ? "Fokus" : "Wichtigste Aufgabe", symbol: focus.isFocus ? "star.fill" : "scope", tint: Theme.accent) {
                                FocusCard(task: focus, planner: planner, inCard: true) { reveal(focus.id) }
                            }
                        }
                        if !late.isEmpty { overdueCard(late, count: overdue.count, planner) }
                        if !store.data.tasks.isEmpty { card("Als Nächstes", symbol: "arrow.forward.circle") {
                            // Overdue tasks have their own card, what ends today stands under "Heute".
                            let next = planner.upcoming(limit: .max).filter { t in
                                !shown.contains(t.id) && t.interval.map { $0.end >= Cal.add(days: 1, to: Cal.day(Date())) } == true
                            }.prefix(5)
                            if next.isEmpty {
                                empty(store.data.tasks.contains { !$0.isDone } ? "Nach heute ist nichts geplant."
                                      : "Nichts geplant. Gib Aufgaben einen Zeitraum, dann erscheinen sie hier.")
                            }
                            ForEach(next) { t in
                                TaskLine(task: t, planner: planner, style: .large) { reveal(t.id) }
                            }
                        } }
                        if !conflicts.isEmpty {
                            card("Terminkonflikte", symbol: "exclamationmark.triangle.fill", tint: Theme.conflict) {
                                ConflictList(conflicts: Array(conflicts.prefix(4)))
                                if conflicts.count > 4 {
                                    Button { store.reveal(conflicts[4].taskID) } label: {
                                        Text("+ \(conflicts.count - 4) weitere auf dem Board").font(.ui(12)).foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        notesCard
                        // Without the overdue card this column is the short one.
                        if late.isEmpty { shoppingCard }
                    }

                    VStack(spacing: Theme.gutter) {
                        todayCard(planner, shown: shown)
                        if !store.data.projects.isEmpty { projectsCard(planner) }
                        if let r = store.data.recipes.max(by: { ($0.lastCookedAt ?? .distantPast) < ($1.lastCookedAt ?? .distantPast) }), r.lastCookedAt != nil { recipeCard(r) }
                        if !late.isEmpty { shoppingCard }
                    }
                }
            }
            .padding(.horizontal, Theme.page)
            .padding(.top, Theme.l)
            .padding(.bottom, Theme.xxl)
            .frame(maxWidth: 1040)
            .frame(maxWidth: .infinity)
        }
    }

    /// One line: the date stands in the bar above.
    private func header(_ planner: Planner) -> some View {
        let hour = Cal.shared.component(.hour, from: Date())
        let greeting = hour < 11 ? "Guten Morgen" : (hour < 18 ? "Hallo" : "Guten Abend")
        let week = planner.thisWeek
        let done = week.filter(\.isDone).count
        return HStack(spacing: Theme.m) {
            Text(greeting).font(Typo.title)
            Spacer(minLength: Theme.m)
            if !week.isEmpty {
                Text("\(done) von \(week.count) Aufgaben dieser Woche erledigt")
                    .font(Typo.subhead).foregroundStyle(Theme.mutedText).lineLimit(1)
                ProgressLine(done: done, total: week.count).frame(width: 120).accessibilityHidden(true)
            }
        }
    }

    /// Everything past its date, the longest first. It stands above what comes next, so it does not crowd that out.
    private func overdueCard(_ late: [TaskItem], count: Int, _ planner: Planner) -> some View {
        card("Überfällig", symbol: "clock.badge.exclamationmark", tint: Theme.red, action: ("Alle \(count)", { openList(.overdue) })) {
            ForEach(late.prefix(5)) { t in
                TaskLine(task: t, planner: planner, style: .large, showsDelay: true) { reveal(t.id) }
            }
        }
    }

    /// The list of all projects with just the tasks a number stands for; the filter there shows what is set.
    private func openList(_ due: TaskFilter.Due = .any, _ statuses: Set<TaskStatus> = []) {
        var f = TaskFilter()
        f.due = due
        f.statuses = statuses
        store.taskFilter = f
        store.openProject(nil)
        store.taskView = .list
    }
    private var unfinished: Set<TaskStatus> { Set(TaskStatus.allCases).subtracting([.done]) }

    /// Nothing planned yet: the three ways to begin.
    private var startCard: some View {
        card("Loslegen", symbol: "sparkles", tint: Theme.accent) {
            Text("Hier steht später, was heute zählt. So kommt etwas hinein:").font(Typo.callout).foregroundStyle(Theme.mutedText).padding(.bottom, Theme.xs)
            startRow("square.stack.3d.up", "Projekt anlegen", "Aufgaben mit Zeitraum, Board und Zeitplan") { store.openProject(store.addProject()) }
            startRow("note.text", "Notiz schreiben", "orguys findet Aufgaben und Einkäufe darin") { store.newNote(); store.section = .notes }
            startRow("calendar", "Kalender ansehen", "Termine verbinden und Aufgaben einplanen") { store.section = .calendar }
        }
    }

    private func startRow(_ symbol: String, _ title: String, _ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.m) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ui(14, .medium))
                    Text(text).font(.ui(12)).foregroundStyle(Theme.mutedText)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mutedText)
            }
            .frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Slim number tiles.
    private func statRow(_ planner: Planner, conflicts: Int, overdue: Int) -> some View {
        let open = store.data.tasks.filter { !$0.isDone }.count
        let doneWeek = store.data.tasks.filter { $0.completedAt.map { Cal.days(from: $0, to: Date()) < 7 } == true }.count
        return ColumnGrid(columns: 4, spacing: Theme.gutter) {
            StatTile(title: "Offen", value: "\(open)", note: "in \(store.data.projects.count) Projekten", symbol: "circle.dashed") {
                openList(.any, unfinished)
            }
            StatTile(title: "Läuft heute", value: "\(planner.runningToday.count)", note: "parallel", symbol: "play.circle") {
                openList(.today, unfinished)
            }
            StatTile(title: "Erledigt (7 Tage)", value: "\(doneWeek)", note: "Aufgaben", symbol: "checkmark.circle") {
                openList(.any, [.done])
            }
            if conflicts > 0 {
                StatTile(title: "Konflikte", value: "\(conflicts)", note: "Termine prüfen", symbol: "exclamationmark.triangle", tint: Theme.conflict) {
                    if let c = planner.allConflicts.first { store.reveal(c.taskID) }
                }
            } else {
                StatTile(title: "Überfällig", value: "\(overdue)", note: overdue == 0 ? "alles im Plan" : "in der Liste verschieben",
                         symbol: "clock.badge.exclamationmark", tint: overdue > 0 ? Theme.red : nil) { openList(.overdue) }
            }
        }
    }

    private func projectsCard(_ planner: Planner) -> some View {
        let due = store.reviewsDue
        return card("Projekte", symbol: "square.stack.3d.up", action: ("Übersicht", { store.openProject(nil); store.taskView = .board })) {
            // The review belongs to this list instead of repeating it in a card of its own.
            if !due.isEmpty {
                HStack(spacing: Theme.s) {
                    Image(systemName: "eye").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
                    Text(due.count == 1 ? "1 Projekt wartet auf einen Rückblick" : "\(due.count) Projekte warten auf einen Rückblick")
                        .font(.ui(13)).lineLimit(1)
                    Spacer(minLength: Theme.s)
                    Button("Starten") { store.sheet = .review(due.map(\.id)) }.buttonStyle(OutlineButtonStyle(height: 26))
                }
                .padding(.leading, Theme.m).padding(.trailing, 6).frame(height: 38)
                .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.fill))
                .padding(.bottom, Theme.xs)
            }
            ForEach(store.data.projects) { p in
                let tasks = store.data.tasks.filter { $0.projectID == p.id }
                let done = tasks.filter(\.isDone).count
                Button { store.openProject(p.id) } label: {
                    HStack(spacing: Theme.m) {
                        ProjectDot(color: Color(hex: p.colorHex))
                        Text(p.name).font(Typo.body).lineLimit(1)
                        if due.count < store.data.projects.count, due.contains(where: { $0.id == p.id }) {
                            let seen = p.reviewedAt.map { "zuletzt vor \(Cal.days(from: $0, to: Date())) Tagen" } ?? "bisher noch keiner"
                            Image(systemName: "eye").font(.system(size: 11)).foregroundStyle(Theme.accent)
                                .help("Rückblick fällig, \(seen)").accessibilityLabel("Rückblick fällig, \(seen)")
                        }
                        Spacer()
                        ProgressLine(done: done, total: tasks.count, color: Color(hex: p.colorHex), height: 4).frame(width: 80)
                        Text("\(done)/\(tasks.count)").font(.ui(12)).monospacedDigit().foregroundStyle(Theme.mutedText)
                            .frame(width: 36, alignment: .trailing)
                    }
                    .frame(height: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func recipeCard(_ r: Recipe) -> some View {
        card("Zuletzt gekocht", symbol: "fork.knife", action: ("Alle", { store.section = .recipes })) {
            Button { store.openRecipeID = r.id; store.section = .recipes } label: {
                HStack(spacing: Theme.m) {
                    RecipeImage(recipe: r, height: 56, corner: 8).frame(width: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.title).font(.ui(15, .medium)).lineLimit(1)
                        Text([r.minutes.map(RecipeFormat.duration), r.macros.map { "\(Int($0.kcal)) kcal" },
                              "\(r.steps.filter(\.done).count)/\(r.steps.count) Schritte"].compactMap { $0 }.joined(separator: " · "))
                            .font(.ui(13)).foregroundStyle(Theme.mutedText)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func todayCard(_ planner: Planner, shown: Set<UUID>) -> some View {
        card("Heute", symbol: "calendar") {
            let events = planner.events(on: Date())
            let due = planner.data.tasks.filter { !$0.isDone && !shown.contains($0.id) && $0.interval.map { Cal.shared.isDateInToday($0.end) } == true }
            if events.isEmpty && due.isEmpty { empty("Keine Termine und \(planner.focus == nil ? "" : "sonst ")nichts fällig.") }
            if !events.isEmpty {
                // Wakes up only when an appointment begins or ends.
                TimelineView(.explicit([Date()] + DayAgenda.changes(events, on: Date()))) { _ in
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(DayAgenda.rows(events, on: Date())) { r in
                            Button { store.section = .calendar } label: { eventRow(r) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            ForEach(due) { t in TaskLine(task: t, planner: planner, style: .large) { reveal(t.id) } }
        }
    }

    private func eventRow(_ r: DayAgenda.Row) -> some View {
        let past = r.state == .past
        return HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: r.event.colorHex ?? "#3B82F6")).frame(width: 3, height: 16).opacity(past ? 0.4 : 1)
            Text(r.time).font(.ui(12)).monospacedDigit().foregroundStyle(Theme.mutedText).frame(width: 58, alignment: .leading)
            Text(r.event.title).font(Typo.body).lineLimit(1).foregroundStyle(past ? Theme.mutedText : Theme.foreground)
            Spacer(minLength: Theme.s)
            switch r.state {
            case .now: Text("jetzt").font(.ui(12, .medium)).foregroundStyle(Theme.accent)
            case .next: Text("als Nächstes").font(.ui(12, .medium)).foregroundStyle(Theme.accent)
            case .past: Text("vorbei").font(.ui(12)).foregroundStyle(Theme.mutedText)
            case .allDay, .later: EmptyView()
            }
        }
        .frame(minHeight: 30)
        .contentShape(Rectangle())
    }

    private var notesCard: some View {
        card("Notizen", symbol: "note.text", action: ("Neu", { store.newNote(); store.section = .notes })) {
            let notes = store.data.notes.sorted { $0.updatedAt > $1.updatedAt }.prefix(4)
            if notes.isEmpty { empty("Noch keine Notizen.") }
            ForEach(Array(notes)) { n in
                let open = n.isLocked == true ? NoteAnalysis() : store.suggestions(for: n)
                Button { store.openNoteID = n.id; store.section = .notes } label: {
                    HStack {
                        if n.isLocked == true { Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(Theme.mutedText) }
                        Text(n.title).font(Typo.body).lineLimit(1)
                        Spacer()
                        let c = open.tasks.count + open.products.count
                        if c > 0 {
                            Label("\(c)", systemImage: "sparkles").font(.ui(12)).foregroundStyle(Theme.accent)
                        }
                    }
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var shoppingCard: some View {
        card("Einkaufsliste", symbol: "cart") {
            let open = store.data.shopping.filter { !$0.done }
            if open.isEmpty {
                empty("Nichts zu kaufen.")
            } else {
                Button { store.section = .shopping } label: {
                    FlowLayout(spacing: 5) {
                        ForEach(open.prefix(12)) { i in Badge(text: "\(i.emoji) \(i.name)") }
                        if open.count > 12 { Badge(text: "+\(open.count - 12)") }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func reveal(_ id: UUID) { store.reveal(id) }

    private func empty(_ text: String) -> some View {
        Text(text).font(Typo.callout).foregroundStyle(.secondary)
    }
}

/// iOS-style card: symbol on a small tile + headline, content in 44 pt rows. The symbol bounces while the card is hovered.
@ViewBuilder
func card<Content: View>(_ title: String, symbol: String, tint: Color = .secondary,
                         action: (String, () -> Void)? = nil,
                         @ViewBuilder content: () -> Content) -> some View {
    HoverCard(title: title, symbol: symbol, tint: tint == .secondary ? Theme.mutedText : tint, action: action, content: content())
}

struct HoverCard<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: (String, () -> Void)?
    let content: Content
    @ViewState private var hover = false
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.xs) {
            HStack(spacing: Theme.s) {
                HoverIcon(symbol: symbol, hover: hover, size: 16, tint: tint)
                Text(title).font(Typo.headline)
                Spacer()
                if let action {
                    Button(action.0, action: action.1)
                        .buttonStyle(OutlineButtonStyle(height: 28))
                }
            }
            .padding(.bottom, Theme.s)
            content
        }
        .pageCard()
        .onHover { hover = $0 }
    }
}

/// Equal-width columns with a fixed gutter (children fill one column each, top-aligned).
/// Home uses it for both the tile row and the card columns, so all edges line up.
struct ColumnGrid: Layout {
    var columns: Int
    var spacing: CGFloat

    private func width(_ total: CGFloat) -> CGFloat {
        max(0, (total - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? 900
        let w = width(total)
        var rowHeights: [CGFloat] = []
        for (i, v) in subviews.enumerated() {
            let h = v.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
            if i % columns == 0 { rowHeights.append(h) } else { rowHeights[rowHeights.count - 1] = max(rowHeights.last!, h) }
        }
        let height = rowHeights.reduce(0, +) + spacing * CGFloat(max(0, rowHeights.count - 1))
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = width(bounds.width)
        var y = bounds.minY
        var rowH: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            let col = i % columns
            if col == 0 && i > 0 { y += rowH + spacing; rowH = 0 }
            let h = v.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
            rowH = max(rowH, h)
            v.place(at: CGPoint(x: bounds.minX + CGFloat(col) * (w + spacing), y: y), anchor: .topLeading,
                    proposal: ProposedViewSize(width: w, height: h))
        }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let note: String
    let symbol: String
    var tint: Color? = nil
    var action: (() -> Void)? = nil
    @ViewState private var hover = false
    var body: some View {
        if let action {
            Button(action: action) { tile }.buttonStyle(.plain).contentShape(Rectangle())
        } else {
            tile
        }
    }

    private var tile: some View {
        HStack(spacing: Theme.s) {
            Text(value).font(Typo.title).monospacedDigit().contentTransition(.numericText())
                .foregroundStyle(tint ?? Theme.foreground)
            Text(title).font(Typo.subhead).foregroundStyle(Theme.mutedText).lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(tint ?? (hover ? Theme.accent : Theme.mutedText))
        }
        .pageCard(padding: Theme.m)
        .hoverLift()
        .onHover { hover = $0 }
        .help("\(value) \(title) · \(note)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(title), \(note)")
    }
}
