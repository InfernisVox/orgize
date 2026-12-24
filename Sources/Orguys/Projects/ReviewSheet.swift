import SwiftUI
import OrguysCore

/// Dialogs that belong to the main window as a whole.
enum MainSheet: Identifiable, Hashable {
    /// "Rückblick" through these projects.
    case review([UUID])
    case saveTemplate(UUID)
    case templates
    var id: Self { self }
}

extension AppStore {
    var reviewsDue: [Project] { ProjectReview.due(in: data) }

    func setReviewInterval(_ id: UUID, days: Int) {
        checkpoint("Rückblick-Abstand")
        mutate { d in if let i = d.projects.firstIndex(where: { $0.id == id }) { d.projects[i].reviewDays = days == Project.defaultReviewDays ? nil : days } }
    }
    func markReviewed(_ id: UUID) {
        checkpoint("Projekt durchgesehen")
        mutate { d in if let i = d.projects.firstIndex(where: { $0.id == id }) { d.projects[i].reviewedAt = Date() } }
    }
    static let reviewIntervals: [(Int, String)] = [(3, "Alle 3 Tage"), (7, "Jede Woche"), (14, "Alle 2 Wochen"), (30, "Jeden Monat"), (90, "Alle 3 Monate"), (0, "Nie")]
}

struct ReviewIntervalMenu: View {
    @Environment(AppStore.self) private var store
    let project: Project
    var body: some View {
        let now = project.reviewDays ?? Project.defaultReviewDays
        ForEach(AppStore.reviewIntervals, id: \.0) { days, label in
            Button((now == days ? "✓ " : "") + label) { store.setReviewInterval(project.id, days: days) }
        }
    }
}

/// One project after the other: what got done, what is late, what stands still. "Durchgesehen" sets the next date.
struct ReviewSheet: View {
    @Environment(AppStore.self) private var store
    let projects: [UUID]
    let close: () -> Void
    @ViewState private var index = 0
    @ViewState private var newTask = ""
    @ViewState private var reviewed = 0
    /// Ticked off during this review: they stay in their place until the next project.
    @ViewState private var groups: [Group] = []
    var scrolls = true

    struct Group: Identifiable { let title: String; let symbol: String; let ids: [UUID]; var note: String? = nil; var id: String { title } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if index < projects.count, let p = store.project(projects[index]) {
                header(p)
                Rectangle().fill(Theme.border).frame(height: 1)
                MaybeScroll(scrolls: scrolls) { content(p).padding(Theme.xl) }.frame(maxHeight: .infinity)
                Rectangle().fill(Theme.border).frame(height: 1)
                footer(p)
            } else {
                finished
            }
        }
        .frame(width: 600, height: 620)
        .background(Theme.background)
        .onAppear(perform: load)
        .onChange(of: index) { load() }
    }

    private func load() {
        guard index < projects.count, let p = store.project(projects[index]) else { groups = []; return }
        groups = Self.groups(ProjectReview(p, planner: store.planner))
    }

    static func groups(_ r: ProjectReview) -> [Group] {
        [Group(title: "Überfällig", symbol: "clock.badge.exclamationmark", ids: r.overdue.map(\.id)),
         Group(title: "Steht an", symbol: "calendar", ids: r.next.map(\.id)),
         Group(title: "Ohne Datum", symbol: "questionmark.circle", ids: r.undated.map(\.id), note: "Braucht das einen Termin, oder kann es weg?"),
         Group(title: "Wartet auf anderes", symbol: "lock", ids: r.waiting.map(\.id)),
         Group(title: "Irgendwann", symbol: "moon.zzz", ids: r.someday.map(\.id)),
         Group(title: "Geschafft seit dem letzten Mal", symbol: "checkmark.circle", ids: r.done.map(\.id))]
            .filter { !$0.ids.isEmpty }
    }

    private func header(_ p: Project) -> some View {
        let r = ProjectReview(p, planner: store.planner)
        let days = p.reviewedAt.map { Cal.days(from: $0, to: Date()) }
        return VStack(alignment: .leading, spacing: Theme.s) {
            HStack(spacing: Theme.s) {
                Text(projects.count > 1 ? "Rückblick · \(index + 1) von \(projects.count)" : "Rückblick").font(.ui(13, .medium)).foregroundStyle(Theme.mutedText)
                Spacer()
                Menu(AppStore.reviewIntervals.first { $0.0 == p.reviewDays ?? Project.defaultReviewDays }?.1 ?? "Alle \(p.reviewDays ?? 7) Tage") { ReviewIntervalMenu(project: p) }
                    .menuStyle(.button).buttonStyle(OutlineButtonStyle(height: 26)).fixedSize().help("Wie oft dieses Projekt drankommt")
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(GhostButtonStyle(padding: 5)).accessibilityLabel("Schließen")
            }
            HStack(spacing: 10) {
                ProjectDot(color: Color(hex: p.colorHex), size: 12)
                Text(p.name).font(.ui(22, .semibold)).lineLimit(1)
            }
            HStack(spacing: 6) {
                Badge(text: "\(r.openCount) offen", systemImage: "circle.dashed")
                if !r.done.isEmpty { Badge(text: "\(r.done.count) geschafft", systemImage: "checkmark", style: .soft(Theme.accent)) }
                if r.isStalled { Badge(text: "Nichts eingeplant", systemImage: "pause.circle", style: .soft(Theme.conflict)) }
                Text(days.map { $0 == 0 ? "Heute schon durchgesehen" : $0 == 1 ? "Zuletzt gestern" : "Zuletzt vor \($0) Tagen" } ?? "Noch nie durchgesehen")
                    .font(.ui(12.5)).foregroundStyle(Theme.mutedText)
            }
        }
        .padding(.horizontal, Theme.xl).padding(.vertical, Theme.l)
    }

    private func content(_ p: Project) -> some View {
        VStack(alignment: .leading, spacing: Theme.xl) {
            let shown = groups.isEmpty ? Self.groups(ProjectReview(p, planner: store.planner)) : groups
            ForEach(shown) { g in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: g.symbol).font(.system(size: 12, weight: .semibold))
                        Text(g.title).font(.ui(13, .semibold))
                        if let n = g.note { Text(n).font(.ui(12.5)).foregroundStyle(Theme.mutedText) }
                    }
                    .foregroundStyle(g.title == "Überfällig" ? Theme.red : Theme.foreground)
                    .padding(.bottom, 4)
                    ForEach(g.ids.prefix(40), id: \.self) { id in if let t = store.task(id) { ReviewRow(task: t, reveal: { close(); store.reveal(id) }) } }
                    if g.ids.count > 40 { Text("und \(g.ids.count - 40) weitere").font(.ui(12.5)).foregroundStyle(Theme.mutedText).padding(.leading, 28) }
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.mutedText).frame(width: 20)
                TextField("Fehlt etwas? Neue Aufgabe in „\(p.name)“", text: $newTask).textFieldStyle(.plain).font(.ui(14)).onSubmit { add(p) }
            }
            .frame(minHeight: 32)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func add(_ p: Project) {
        let t = newTask.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        store.addTask(title: t, toProject: p.id)
        newTask = ""; load()
    }

    private func footer(_ p: Project) -> some View {
        HStack(spacing: Theme.s) {
            Button("Projekt öffnen") { close(); store.openProject(p.id) }.buttonStyle(OutlineButtonStyle(height: 34))
            Spacer()
            Button("Überspringen") { withAnimation(Theme.snappy) { index += 1 } }.buttonStyle(GhostButtonStyle()).foregroundStyle(Theme.mutedText)
            Button("Durchgesehen") { store.markReviewed(p.id); reviewed += 1; withAnimation(Theme.snappy) { index += 1 } }
                .buttonStyle(PrimaryButtonStyle(height: 34)).keyboardShortcut(.return, modifiers: .command).help("Durchgesehen (⌘↩)")
        }
        .padding(.horizontal, Theme.xl).padding(.vertical, Theme.m)
    }

    private var finished: some View {
        VStack(spacing: Theme.m) {
            Image(systemName: "checkmark.circle").font(.system(size: 40, weight: .light)).foregroundStyle(Theme.accent)
            Text(reviewed == 0 ? "Für heute übersprungen" : reviewed == 1 ? "1 Projekt durchgesehen" : "\(reviewed) Projekte durchgesehen").font(.ui(20, .semibold))
            if let next = store.data.projects.filter({ $0.nextReview != nil }).min(by: { $0.nextReview! < $1.nextReview! }), let d = next.nextReview, d > Date() {
                Text("Als Nächstes: \(next.name), \(Fmt.due(d))").font(.ui(14)).foregroundStyle(Theme.mutedText)
            }
            Button("Fertig", action: close).buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction).padding(.top, Theme.s)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ReviewRow: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let reveal: () -> Void
    @ViewState private var hover = false
    var body: some View {
        let late = !task.isDone && (task.interval.map { $0.end < Cal.day(Date()) } ?? false)
        HStack(spacing: 10) {
            Button { store.toggleDone(task.id) } label: { CheckCircle(done: task.isDone, size: 18) }.buttonStyle(.plain)
                .accessibilityLabel(task.isDone ? "Wieder öffnen" : "Erledigt")
            VStack(alignment: .leading, spacing: 1) {
                Text(task.title.isEmpty ? "Ohne Titel" : task.title).font(.ui(14)).strikethrough(task.isDone)
                    .foregroundStyle(task.isDone ? Theme.mutedText : Theme.foreground).lineLimit(1)
                if let s = task.summary, !task.isDone { Text(s).font(.ui(12)).foregroundStyle(Theme.mutedText).lineLimit(1) }
            }
            Spacer(minLength: Theme.s)
            if !task.isDone {
                if hover {
                    Button(action: reveal) { Image(systemName: "arrow.up.right") }.buttonStyle(GhostButtonStyle(padding: 5)).help("Auf dem Board zeigen").accessibilityLabel("Auf dem Board zeigen")
                }
                DateButton(task: task) {
                    if let i = task.interval { Badge(text: late ? Fmt.due(i.end) : Fmt.range(i), systemImage: "calendar", style: late ? .soft(.red) : .outline) }
                    else { Badge(text: task.isSomeday == true ? "Irgendwann" : "Datum", systemImage: task.isSomeday == true ? "moon.zzz" : "calendar.badge.plus") }
                }
            }
        }
        .padding(.vertical, 5).padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.muted : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu {
            DueMenu(task: task)
            Divider()
            Button("Auf dem Board zeigen", action: reveal)
            Button("Löschen", role: .destructive) { store.delete(task.id) }
        }
    }
}

/// On the home page while a review is due.
struct ReviewCard: View {
    @Environment(AppStore.self) private var store
    let due: [Project]
    var body: some View {
        card("Rückblick", symbol: "eye", tint: Theme.accent, action: ("Starten", { store.sheet = .review(due.map(\.id)) })) {
            Text(due.count == 1 ? "Ein Projekt wartet auf einen Blick." : "\(due.count) Projekte warten auf einen Blick.").font(Typo.callout).foregroundStyle(.secondary)
            ForEach(due.prefix(4)) { p in
                Button { store.sheet = .review([p.id]) } label: {
                    HStack(spacing: Theme.m) {
                        ProjectDot(color: Color(hex: p.colorHex))
                        Text(p.name).font(Typo.body).lineLimit(1)
                        Spacer()
                        Text(p.reviewedAt.map { "vor \(Cal.days(from: $0, to: Date())) Tagen" } ?? "noch nie").font(.ui(12)).foregroundStyle(Theme.mutedText)
                    }
                    .frame(height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
