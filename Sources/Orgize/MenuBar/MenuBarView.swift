import SwiftUI
import OrgizeCore

/// Label in the macOS menu bar: icon plus the current focus task.
struct MenuBarLabel: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let focus = store.planner.focus
        if store.data.showFocusInMenuBar, let focus {
            let title = focus.title.isEmpty ? "Ohne Titel" : focus.title
            Label(title.count > 26 ? String(title.prefix(25)) + "…" : title, systemImage: "scope")
        } else {
            Image(systemName: "scope")
        }
    }
}

/// Popover from the menu bar: focus task with subtasks, this week's timeboxes, today's events.
struct MenuBarView: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @Environment(\.openWindow) private var openWindow
    @ViewState private var quick = ""

    var body: some View {
        let planner = store.planner
        VStack(alignment: .leading, spacing: 14) {
            header
            if let focus = planner.focus {
                FocusCard(task: focus, planner: planner, open: { open(focus.id) })
            } else {
                Text("Keine offenen Aufgaben 🎉").foregroundStyle(.secondary).font(.system(size: 12))
            }
            weekSection(planner)
            todaySection(planner)
            quickAdd
            footer
        }
        .padding(14)
        .frame(width: 340)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("Orgize").font(.system(size: 13, weight: .semibold))
                Text("KW \(Cal.weekNumber(Date())) · \(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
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
        let week = planner.thisWeek.filter { $0.id != planner.focus?.id }
        if !week.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Diese Woche")
                ForEach(week.prefix(7)) { t in
                    TaskLine(task: t, planner: planner, open: { open(t.id) })
                }
                if week.count > 7 {
                    Text("+ \(week.count - 7) weitere").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func todaySection(_ planner: Planner) -> some View {
        let events = planner.events(on: Date())
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Heute im Kalender")
                ForEach(events.prefix(5)) { e in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(Color(hex: e.colorHex ?? "#66D575")).frame(width: 3, height: 16)
                        Text(e.isAllDay ? "ganztägig" : Fmt.time.string(from: e.start))
                            .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 58, alignment: .leading)
                        Text(e.title).font(.system(size: 12)).lineLimit(1)
                    }
                }
            }
        }
    }

    private var quickAdd: some View {
        HStack(spacing: 6) {
            Image(systemName: "plus").foregroundStyle(.secondary).font(.system(size: 11))
            TextField("Schnell hinzufügen … z. B. „Mail an Tim ! 3t @Tim“", text: $quick)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .onSubmit {
                    store.quickAdd(quick, at: Point(x: 80 + Double.random(in: 0...200), y: 80 + Double.random(in: 0...200)))
                    quick = ""
                }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
    }

    private var footer: some View {
        HStack {
            Button("Orgize öffnen") { openMain() }
                .buttonStyle(PrimaryButtonStyle())
            Spacer()
            SettingsLink { Image(systemName: "gearshape") }
                .buttonStyle(GhostButtonStyle())
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                .buttonStyle(GhostButtonStyle())
                .help("Beenden")
        }
    }

    private func openMain() {
        openWindow(id: "main")
        NSApp.activate()
    }

    private func open(_ id: UUID) {
        store.selection = id
        openMain()
        NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
    }
}

struct FocusCard: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let planner: Planner
    let open: () -> Void

    var body: some View {
        let accent = task.accent(in: planner)
        let kids = planner.kids(task.id)
        let progress = planner.progress(of: task.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: task.isFocus ? "star.fill" : "scope").font(.system(size: 10)).foregroundStyle(.orange)
                Text(task.isFocus ? "FOKUS" : "WICHTIGSTE AUFGABE").font(.system(size: 10, weight: .semibold)).tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer()
                PriorityBadge(priority: task.priority)
            }
            Button(action: open) {
                Text(task.title.isEmpty ? "Ohne Titel" : task.title)
                    .font(.system(size: 15, weight: .semibold))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            HStack(spacing: 6) {
                if let i = task.interval {
                    Badge(text: Fmt.range(i), systemImage: "calendar")
                    Text(Fmt.due(i.end)).font(.system(size: 11)).foregroundStyle(i.end < Cal.day(Date()) ? .red : .secondary)
                }
                Spacer()
                AvatarStack(task.people.compactMap(planner.person), size: 18)
            }
            if !kids.isEmpty {
                ProgressLine(done: progress.done, total: progress.total, color: accent)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(kids.prefix(6)) { k in
                        Button { store.toggleDone(k.id) } label: {
                            HStack(spacing: 8) {
                                CheckCircle(done: k.isDone, color: Color(hex: "#22C55E"), size: 14)
                                Text(k.title.isEmpty ? "Ohne Titel" : k.title)
                                    .font(.system(size: 12))
                                    .strikethrough(k.isDone, color: .secondary)
                                    .foregroundStyle(k.isDone ? .secondary : .primary)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack {
                Button { store.toggleDone(task.id) } label: { Label("Erledigt", systemImage: "checkmark") }
                    .buttonStyle(OutlineButtonStyle())
                if task.status != .doing {
                    Button { store.edit(task.id, "Status") { $0.status = .doing } } label: { Label("Starten", systemImage: "play.fill") }
                        .buttonStyle(OutlineButtonStyle())
                }
            }
        }
        .padding(12)
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: 12).fill(accent.opacity(0.08))
        }
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(accent.opacity(0.35)))
    }
}

struct TaskLine: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let planner: Planner
    let open: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button { store.toggleDone(task.id) } label: { CheckCircle(done: task.isDone, color: Color(hex: "#22C55E"), size: 14) }
                .buttonStyle(.plain)
            KindGlyph(kind: task.kind, color: task.accent(in: planner), size: 8)
            Button(action: open) {
                Text(task.title.isEmpty ? "Ohne Titel" : task.title)
                    .font(.system(size: 12))
                    .strikethrough(task.isDone, color: .secondary)
                    .foregroundStyle(task.isDone ? .secondary : .primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            if planner.isBlocked(task.id) { Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(.secondary) }
            if task.priority == .urgent { Image(systemName: "flame.fill").font(.system(size: 9)).foregroundStyle(.red) }
            if let i = task.interval {
                Text(Fmt.dayMonth.string(from: i.end)).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }
}
