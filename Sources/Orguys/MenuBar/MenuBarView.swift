import SwiftUI
import OrguysCore

/// Label in the macOS menu bar: icon plus the current focus task.
/// Ticks every half minute, from the first time somebody looks.
@MainActor @Observable
final class MinuteClock {
    static let shared = MinuteClock()
    private(set) var now = Date()
    @ObservationIgnored private var timer: Timer?
    private init() {
        let t = Timer(timeInterval: 30, repeats: true) { _ in MainActor.assumeIsolated { MinuteClock.shared.now = Date() } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}

struct MenuBarLabel: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        // No TimelineView here: in a menu bar label it redraws without end and the app never finishes starting.
        label(nextEvent ? MinuteClock.shared.now : Date())
    }
    @AppStorage("menuBar.nextEvent") private var nextEvent = false

    @ViewBuilder private func label(_ now: Date) -> some View {
        let focus = store.planner.focus
        let next = nextEvent ? store.data.events.filter { !$0.isAllDay && !$0.isFromOrgize && $0.start > now && $0.start < now.addingTimeInterval(7200) }.min { $0.start < $1.start } : nil
        if let e = next {
            let m = Int((e.start.timeIntervalSince(now) / 60).rounded(.up))
            let title = e.title.count > 22 ? String(e.title.prefix(21)) + "…" : e.title
            Label { Text("\(title) · \(m < 60 ? "in \(m) Min." : Fmt.time.string(from: e.start))") } icon: { Image(nsImage: Logo.menuBarImage) }
        } else if store.data.showFocusInMenuBar, let focus {
            let title = focus.title.isEmpty ? "Ohne Titel" : focus.title
            Label { Text(title.count > 26 ? String(title.prefix(25)) + "…" : title) } icon: { Image(nsImage: Logo.menuBarImage) }
        } else {
            Image(nsImage: Logo.menuBarImage)
        }
    }
}

/// Window from the menu bar: focus task, this week's tasks with their subtasks (all checkable),
/// today's events and a quick-add field.
struct MenuBarView: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @Environment(\.openWindow) private var openWindow
    @ViewState private var quick = ""

    var body: some View {
        let planner = store.planner
        VStack(alignment: .leading, spacing: Theme.l) {
            header
            if let focus = planner.focus {
                FocusCard(task: focus, planner: planner, open: { open(focus.id) })
            } else {
                Text("Keine offenen Aufgaben 🎉").foregroundStyle(.secondary).font(Typo.callout)
            }
            ForEach(FocusTimer.shared.rounds) { r in
                HStack { Label(store.task(r.id)?.title ?? "Fokus", systemImage: "timer").font(.ui(13, .medium)).lineLimit(1); Spacer(); FocusTimerControls(round: r) }
            }
            ForEach(CookTimers.shared.ordered) { t in
                HStack { Label(t.title, systemImage: t.rang ? "bell.fill" : "frying.pan").font(.ui(13, .medium)).lineLimit(1); Spacer(); CookCountdown(timer: t).font(.ui(14, .semibold)); CookTimerStop(timer: t) }
            }
            weekSection(planner)
            todaySection(planner)
            quickAdd
            footer
        }
        .padding(Theme.l)
        .frame(width: 368)
        .tint(Theme.accent)
    }

    private var header: some View {
        HStack(alignment: .center) {
            Logo(size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("KW \(Cal.weekNumber(Date())) · \(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))".uppercased())
                    .font(.ui(11, .semibold)).tracking(0.3)
                    .foregroundStyle(Theme.accent)
                Text("orguys.").font(Typo.title)
            }
            Spacer()
            if store.data.calendar.isConnected {
                Button { Task { await sync.sync() } } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .rotationEffect(.degrees(sync.isBusy ? 360 : 0))
                        .animation(sync.isBusy ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: sync.isBusy)
                }
                .buttonStyle(GhostButtonStyle())
                .help("Google Kalender synchronisieren")
            }
        }
    }

    @ViewBuilder
    private func weekSection(_ planner: Planner) -> some View {
        // Top-level tasks of this week; their subtasks are listed indented underneath.
        let weekIDs = Set(planner.thisWeek.map(\.id))
        let week = planner.thisWeek.filter { t in
            t.id != planner.focus?.id && !(t.parentID.map { weekIDs.contains($0) } ?? false)
        }
        if !week.isEmpty {
            VStack(alignment: .leading, spacing: Theme.s) {
                SectionLabel("Diese Woche")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(week.prefix(6).enumerated()), id: \.element.id) { i, t in
                        if i > 0 { Divider().padding(.leading, 36) }
                        TaskLine(task: t, planner: planner, open: { open(t.id) })
                        ForEach(planner.kids(t.id).prefix(4)) { k in
                            TaskLine(task: k, planner: planner, style: .subtask, open: { open(k.id) })
                        }
                    }
                }
                .padding(.horizontal, Theme.m)
                .padding(.vertical, Theme.xs)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.fill))
                if week.count > 6 {
                    Text("+ \(week.count - 6) weitere").font(Typo.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func todaySection(_ planner: Planner) -> some View {
        let events = planner.events(on: Date())
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: Theme.s) {
                SectionLabel("Heute im Kalender")
                ForEach(events.prefix(5)) { e in
                    HStack(spacing: Theme.s) {
                        RoundedRectangle(cornerRadius: 2).fill(Color(hex: e.colorHex ?? "#66D575")).frame(width: 4, height: 20)
                        Text(e.isAllDay ? "ganztägig" : Fmt.time.string(from: e.start))
                            .font(Typo.subhead).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 64, alignment: .leading)
                        Text(e.title).font(Typo.callout).lineLimit(1)
                        if let u = e.meetingURL, e.end > Date() {
                            Spacer(minLength: 4)
                            Button("Beitreten") { NSWorkspace.shared.open(u) }.buttonStyle(OutlineButtonStyle(height: 26))
                        }
                    }
                }
            }
        }
    }

    private var quickAdd: some View {
        HStack(spacing: Theme.s) {
            Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent).font(.ui(17))
            TextField("Neue Aufgabe … z. B. „Mail an Tim ! 3t“", text: $quick)
                .textFieldStyle(.plain)
                .font(Typo.callout)
                .onSubmit {
                    store.quickAdd(quick, at: Point(x: 80 + Double.random(in: 0...200), y: 80 + Double.random(in: 0...200)))
                    quick = ""
                }
        }
        .padding(.horizontal, Theme.m)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous).fill(Theme.fill))
    }

    private var footer: some View {
        HStack {
            Button("orguys öffnen") { openMain() }
                .buttonStyle(PrimaryButtonStyle())
            Spacer()
            SettingsLink { Image(systemName: "gearshape") }
                .buttonStyle(GhostButtonStyle())
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                .buttonStyle(GhostButtonStyle())
                .help("Beenden").accessibilityLabel("Beenden")
        }
        .font(.ui(15))
    }

    private func openMain() {
        openWindow(id: "main")
        NSApp.activate()
    }

    private func open(_ id: UUID) {
        store.selection = id
        store.goToBoard(store.selection)
        openMain()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
        }
    }
}

struct FocusCard: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let planner: Planner
    /// Inside a card that already says "Fokus": no second title and no second background.
    var inCard = false
    let open: () -> Void

    var body: some View {
        let kids = planner.kids(task.id)
        let progress = planner.progress(of: task.id)
        VStack(alignment: .leading, spacing: Theme.m) {
            if !inCard {
                HStack(spacing: Theme.s) {
                    Image(systemName: task.isFocus ? "star.fill" : "scope").font(.ui(12, .semibold))
                    Text(task.isFocus ? "FOKUS" : "WICHTIGSTE AUFGABE").font(.ui(12, .semibold)).tracking(0.4)
                    Spacer()
                    if task.priority != .normal { PriorityBadge(priority: task.priority) }
                }
                .foregroundStyle(Theme.accent)
            }
            HStack(alignment: .top, spacing: Theme.m) {
                Button { store.toggleDone(task.id) } label: { CheckCircle(done: task.isDone, size: 24) }
                    .buttonStyle(.plain)
                    .help("Abhaken").accessibilityLabel(checkLabel(task))
                Button(action: open) {
                    Text(task.title.isEmpty ? "Ohne Titel" : task.title)
                        .font(.ui(18, .semibold))
                        .strikethrough(task.isDone, color: .secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                if inCard && task.priority != .normal { PriorityBadge(priority: task.priority) }
            }
            HStack(spacing: Theme.s) {
                if let i = task.interval {
                    Badge(text: Fmt.range(i), systemImage: "calendar")
                    Text(Fmt.due(i.end)).font(Typo.caption).foregroundStyle(i.end < Cal.day(Date()) ? Theme.red : Theme.mutedText)
                }
                Spacer()
                AvatarStack(task.people.compactMap(planner.person), size: 22)
            }
            .padding(.leading, 36)
            if !kids.isEmpty {
                ProgressLine(done: progress.done, total: progress.total).padding(.leading, 36)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(kids.prefix(6)) { k in
                        TaskLine(task: k, planner: planner, style: .subtask, open: open)
                    }
                }
            }
        }
        .padding(inCard ? 0 : Theme.l)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.accent.opacity(inCard ? 0 : 0.1)))
    }
}

/// What the checkbox of a task does, for VoiceOver.
@MainActor func checkLabel(_ t: TaskItem) -> String {
    "\(t.title.isEmpty ? "Ohne Titel" : t.title) \(t.isDone ? "wieder öffnen" : "abhaken")"
}

/// Mark in front of a task: the colour is always its project's, the shape tells milestones and appointments apart.
struct TaskMark: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    var size: CGFloat = 8
    var body: some View {
        let p = store.project(task.projectID)
        KindGlyph(kind: task.kind, color: p.map { Color(hex: $0.colorHex) } ?? Theme.mutedText, size: size)
            .help(p?.name ?? "Ohne Projekt").accessibilityHidden(true)
    }
}

/// One checkable task row. `.subtask` rows are indented and slightly smaller.
struct TaskLine: View {
    enum Style { case regular, large, subtask }
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let planner: Planner
    var style: Style = .regular
    /// "seit 11 Tagen" in red instead of the date (rows that are all overdue).
    var showsDelay = false
    let open: () -> Void

    var body: some View {
        let sub = style == .subtask
        HStack(spacing: Theme.s + 2) {
            if sub {
                // Hairline "elbow" marks a subtask.
                Path { p in p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 0, y: 10)); p.addLine(to: CGPoint(x: 10, y: 10)) }
                    .stroke(Color.secondary.opacity(0.5), lineWidth: 1.2)
                    .frame(width: 10, height: 10)
                    .offset(y: -4)
            }
            Button { store.toggleDone(task.id) } label: {
                CheckCircle(done: task.isDone, size: sub ? 18 : (style == .large ? 22 : 20))
            }
            .buttonStyle(.plain)
            .help(task.isDone ? "Wieder öffnen" : "Abhaken").accessibilityLabel(checkLabel(task))
            if !sub { TaskMark(task: task) }
            Button(action: open) {
                Text(task.title.isEmpty ? "Ohne Titel" : task.title)
                    .font(.ui(sub ? 13 : (style == .large ? 15 : 14)))
                    .strikethrough(task.isDone, color: .secondary)
                    .foregroundStyle(task.isDone ? .secondary : .primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if planner.isBlocked(task.id) { Image(systemName: "lock.fill").font(.ui(11)).foregroundStyle(.secondary).help("Wartet auf eine andere Aufgabe").accessibilityLabel("Wartet auf eine andere Aufgabe") }
            if task.priority == .urgent { Image(systemName: "flame.fill").font(.ui(11)).foregroundStyle(Theme.red).help("Dringend").accessibilityLabel("Dringend") }
            if let i = task.interval {
                if showsDelay {
                    Text(Fmt.delay(i.end)).font(Typo.caption).monospacedDigit().foregroundStyle(Theme.red).fixedSize()
                        .help("Fällig am \(Fmt.dayMonth.string(from: i.end))")
                } else {
                    let late = !task.isDone && i.end < Cal.day(Date())
                    Text(Fmt.dayMonth.string(from: i.end)).font(Typo.caption).monospacedDigit().foregroundStyle(late ? Theme.red : Theme.mutedText)
                        .help(late ? "Überfällig" : "")
                }
            }
        }
        .padding(.leading, sub ? 14 : 0)
        .frame(minHeight: sub ? 32 : (style == .large ? 40 : 40))
    }
}
