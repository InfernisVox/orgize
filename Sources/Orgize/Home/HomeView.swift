import SwiftUI
import AppKit
import OrgizeCore

/// Start screen: what matters today, conflicts, notes, shopping and quick setup.
struct HomeView: View {
    @Environment(AppStore.self) private var store
    var scrolls = true

    var body: some View {
        let planner = store.planner
        let conflicts = planner.allConflicts
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xl) {
                header(planner)
                statRow(planner, conflicts: conflicts.count)
                HStack(alignment: .top, spacing: Theme.gutter) {
                    VStack(spacing: Theme.gutter) {
                        if let focus = planner.focus {
                            card("Fokus", symbol: "star.fill") {
                                FocusCard(task: focus, planner: planner) { reveal(focus.id) }
                            }
                        }
                        card("Als Nächstes", symbol: "arrow.forward.circle") {
                            let next = planner.upcoming(limit: 7).filter { $0.id != planner.focus?.id }
                            if next.isEmpty {
                                empty("Nichts geplant. Gib Aufgaben einen Zeitraum, dann erscheinen sie hier.")
                            }
                            ForEach(next) { t in
                                TaskLine(task: t, planner: planner, style: .large) { reveal(t.id) }
                            }
                        }
                        if !conflicts.isEmpty {
                            card("Terminkonflikte", symbol: "exclamationmark.triangle.fill", tint: .orange) {
                                ConflictList(conflicts: Array(conflicts.prefix(4)))
                                if conflicts.count > 4 {
                                    Text("+ \(conflicts.count - 4) weitere auf dem Board").font(.ui(12)).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: Theme.gutter) {
                        todayCard(planner)
                        projectsCard(planner)
                        if let r = store.data.recipes.first { recipeCard(r) }
                        notesCard
                        shoppingCard
                    }
                    .frame(maxWidth: .infinity)
                }
                SetupCards()
            }
            .padding(.horizontal, Theme.page)
            .padding(.top, Theme.s)
            .padding(.top, Theme.l)
            .padding(.bottom, Theme.xxl)
            .frame(maxWidth: 1040)
            .frame(maxWidth: .infinity)
        }
    }

    private func header(_ planner: Planner) -> some View {
        let hour = Cal.shared.component(.hour, from: Date())
        let greeting = hour < 11 ? "Guten Morgen" : (hour < 18 ? "Hallo" : "Guten Abend")
        let week = planner.thisWeek
        let done = week.filter(\.isDone).count
        return VStack(alignment: .leading, spacing: Theme.m) {
            PageHeader(title: greeting,
                       subtitle: Date().formatted(.dateTime.weekday(.wide).day().month(.wide)) + " · KW \(Cal.weekNumber(Date()))")
            if !week.isEmpty {
                HStack(spacing: Theme.m) {
                    ProgressLine(done: done, total: week.count).frame(width: 160)
                    Text("\(done) von \(week.count) Aufgaben dieser Woche erledigt")
                        .font(Typo.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// KPI tiles (shadcn dashboard style).
    private func statRow(_ planner: Planner, conflicts: Int) -> some View {
        let open = store.data.tasks.filter { !$0.isDone }.count
        let doneWeek = store.data.tasks.filter { $0.completedAt.map { Cal.days(from: $0, to: Date()) < 7 } == true }.count
        return HStack(spacing: Theme.gutter) {
            StatTile(title: "Offen", value: "\(open)", note: "in \(store.data.projects.count) Projekten", symbol: "circle.dashed")
            StatTile(title: "Läuft heute", value: "\(planner.runningToday.count)", note: "parallel", symbol: "play.circle")
            StatTile(title: "Erledigt (7 Tage)", value: "\(doneWeek)", note: "Aufgaben", symbol: "checkmark.circle")
            StatTile(title: "Konflikte", value: "\(conflicts)", note: conflicts == 0 ? "alles im Plan" : "Termine prüfen",
                     symbol: "exclamationmark.triangle", tint: conflicts > 0 ? Theme.accent : nil)
        }
    }

    private func projectsCard(_ planner: Planner) -> some View {
        card("Projekte", symbol: "square.stack.3d.up", action: ("Übersicht", { store.openProject(nil) })) {
            ForEach(store.data.projects) { p in
                let tasks = store.data.tasks.filter { $0.projectID == p.id }
                let done = tasks.filter(\.isDone).count
                Button { store.openProject(p.id) } label: {
                    HStack(spacing: Theme.m) {
                        ProjectDot(color: Color(hex: p.colorHex))
                        Text(p.name).font(Typo.body).lineLimit(1)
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

    private func todayCard(_ planner: Planner) -> some View {
        card("Heute", symbol: "calendar") {
            let events = planner.events(on: Date())
            let due = planner.data.tasks.filter { !$0.isDone && $0.interval.map { Cal.shared.isDateInToday($0.end) } == true }
            if events.isEmpty && due.isEmpty { empty("Keine Termine und nichts fällig.") }
            ForEach(events) { e in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2).fill(Color(hex: e.colorHex ?? "#3B82F6")).frame(width: 3, height: 16)
                    Text(e.isAllDay ? "ganztägig" : e.start.formatted(.dateTime.hour().minute()))
                        .font(.ui(12)).monospacedDigit().foregroundStyle(.secondary).frame(width: 58, alignment: .leading)
                    Text(e.title).font(Typo.body).lineLimit(1)
                }
            }
            ForEach(due) { t in TaskLine(task: t, planner: planner, style: .large) { reveal(t.id) } }
        }
    }

    private var notesCard: some View {
        card("Notizen", symbol: "note.text", action: ("Neu", { store.newNote(); store.section = .notes })) {
            let notes = store.data.notes.sorted { $0.updatedAt > $1.updatedAt }.prefix(4)
            if notes.isEmpty { empty("Noch keine Notizen.") }
            ForEach(Array(notes)) { n in
                let open = store.suggestions(for: n)
                Button { store.openNoteID = n.id; store.section = .notes } label: {
                    HStack {
                        Text(n.title).font(Typo.body).lineLimit(1)
                        Spacer()
                        let c = open.tasks.count + open.products.count
                        if c > 0 {
                            Label("\(c)", systemImage: "sparkles").font(.ui(12)).foregroundStyle(Theme.accent)
                        }
                    }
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

    private func reveal(_ id: UUID) {
        store.selection = id
        store.goToBoard(store.selection)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(Typo.callout).foregroundStyle(.secondary)
    }
}

/// iOS-style card: orange symbol + headline, content in 44 pt rows.
@ViewBuilder
func card<Content: View>(_ title: String, symbol: String, tint: Color = .secondary,
                         action: (String, () -> Void)? = nil,
                         @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: Theme.xs) {
        HStack(spacing: Theme.s) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint == .secondary ? Theme.mutedText : tint)
                .frame(width: 20)
            Text(title).font(Typo.headline)
            Spacer()
            if let action {
                Button(action.0, action: action.1)
                    .buttonStyle(OutlineButtonStyle(height: 28))
            }
        }
        .padding(.bottom, Theme.s)
        content()
    }
    .pageCard()
}

// MARK: - Setup: widgets, island, Spotlight

struct SetupCards: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            Text("Überall dabei").font(Typo.title)
            HStack(alignment: .top, spacing: Theme.gutter) {
                card("Widgets", symbol: "square.grid.2x2") {
                    HStack(alignment: .top, spacing: 10) {
                        WidgetThumb { FocusWidgetContent(family: .small, date: Date(), data: store.data) }
                        WidgetThumb { WeekWidgetContent(family: .small, date: Date(), data: store.data) }
                        WidgetThumb { ShoppingWidgetContent(family: .small, data: store.data) }
                    }
                    Text("Rechtsklick auf den Schreibtisch → „Widgets bearbeiten …“ → „Orgize“ suchen und ziehen.")
                        .font(.ui(13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Schreibtisch zeigen") { showDesktop() }.buttonStyle(PrimaryButtonStyle())
                        Button("Widget-Einstellungen") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")!)
                        }
                        .buttonStyle(OutlineButtonStyle())
                    }
                }
                VStack(spacing: Theme.gutter) {
                    card("Island an der Notch", symbol: "capsule.fill") {
                        Toggle(isOn: Binding(get: { store.data.islandEnabled }, set: { store.setIslandEnabled($0) })) {
                            Text("Beim Überfahren der Notch: nächste Aufgaben und 4 Schnellnotizen.")
                                .font(.ui(13)).foregroundStyle(.secondary)
                        }
                        .toggleStyle(.switch).controlSize(.small)
                    }
                    card("Spotlight", symbol: "magnifyingglass") {
                        Text("⌘ Leertaste, „Zu Orgize hinzufügen“ tippen, Text eingeben. Er landet in der Notiz „Eingang“, Aufgaben darin werden als Knoten vorgeschlagen.")
                            .font(.ui(13)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// Hides all windows so the desktop (and its "Edit Widgets" menu) is reachable.
    private func showDesktop() {
        NSApp.hide(nil)
        NSWorkspace.shared.hideOtherApplications()
    }
}

private struct WidgetThumb<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .padding(Theme.m)
            .frame(width: 152, height: 152, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.background))
            .allowsHitTesting(false)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let note: String
    let symbol: String
    var tint: Color? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            HStack {
                Text(title).font(.ui(13, .medium)).foregroundStyle(Theme.mutedText)
                Spacer()
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(tint ?? Theme.mutedText)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.ui(28, .semibold)).monospacedDigit().contentTransition(.numericText())
                    .foregroundStyle(tint ?? Theme.foreground)
                Text(note).font(.ui(12)).foregroundStyle(Theme.mutedText)
            }
        }
        .pageCard(padding: Theme.l)
        .hoverLift()
    }
}
