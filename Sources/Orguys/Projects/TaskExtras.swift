import AppKit
import SwiftUI
import OrguysCore

enum TaskViewMode: String, CaseIterable { case board, list, kanban }

// MARK: - Store actions

extension AppStore {
    /// Moves the end of tasks to a day; the length of the timebox stays, a time slot moves along.
    func reschedule(_ ids: Set<UUID>, to day: Date, name: String = "Datum ändern") {
        let day = Cal.day(day), targets = data.tasks.filter { ids.contains($0.id) }.map(\.id)
        guard !targets.isEmpty else { return }
        checkpoint(name)
        for id in targets {
            update(id) { t in
                let length = t.interval.map { Cal.days(from: $0.start, to: $0.end) } ?? 0
                let shift = t.interval.map { Cal.days(from: $0.end, to: day) } ?? 0
                t.end = day; t.start = Cal.add(days: -length, to: day)
                t.isSomeday = nil; t.snoozedUntil = nil
                if let s = t.slot { t.slot = TimeSlot(start: Cal.add(days: shift, to: s.start), minutes: s.minutes) }
            }
        }
    }
    func setSomeday(_ id: UUID, _ on: Bool) {
        edit(id, "Irgendwann") { t in
            t.isSomeday = on ? true : nil
            if on { t.start = nil; t.end = nil; t.slot = nil; t.snoozedUntil = nil }
        }
    }
    func setRecurrence(_ id: UUID, _ r: Recurrence?) {
        edit(id, "Wiederholung") { t in
            t.recurrence = r
            if let r, t.interval == nil { let d = r.first(from: Date()); t.start = d; t.end = d; t.isSomeday = nil }
        }
    }
    /// "Plan festhalten": today's dates become the plan to compare with (nil project = all).
    func saveBaseline(project: UUID?, clear: Bool = false) {
        checkpoint(clear ? "Plan verwerfen" : "Plan festhalten")
        mutate(tasks: false) { d in
            for i in d.tasks.indices where project == nil || d.tasks[i].projectID == project {
                d.tasks[i].baselineStart = clear ? nil : d.tasks[i].interval?.start
                d.tasks[i].baselineEnd = clear ? nil : d.tasks[i].interval?.end
            }
        }
        toast = Toast(text: clear ? "Plan verworfen" : "Plan festgehalten")
    }
    func trackMinutes(_ n: Int, on id: UUID) { if n > 0 { update(id) { $0.trackedMinutes = ($0.trackedMinutes ?? 0) + n } } }
}

// MARK: - Menus

struct DueMenu: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    var body: some View {
        let today = Cal.day(Date())
        Menu("Fällig") {
            Button("Heute") { store.reschedule([task.id], to: today) }
            Button("Morgen") { store.reschedule([task.id], to: Cal.add(days: 1, to: today)) }
            Button("Wochenende") { store.reschedule([task.id], to: Cal.add(days: 5, to: Cal.week(containing: today).start)) }
            Button("Nächste Woche") { store.reschedule([task.id], to: Cal.week(containing: today).end) }
            Divider()
            Button((task.isSomeday == true ? "✓ " : "") + "Irgendwann") { store.setSomeday(task.id, task.isSomeday != true) }
            if task.interval != nil {
                Button("Kein Datum") { store.edit(task.id, "Datum entfernen") { $0.start = nil; $0.end = nil; $0.slot = nil; $0.recurrence = nil } }
            }
        }
        Menu("Wiederholen") { RecurrenceItems(task: task) }
        Button("Fokus-Timer starten (25 Min.)") { FocusTimer.shared.start(task.id, store: store) }
    }
}

struct RecurrenceItems: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    var body: some View {
        let weekday = Cal.shared.component(.weekday, from: task.interval?.end ?? Date())
        let choices: [Recurrence?] = [nil, .init(unit: .day), .init(unit: .week, weekdays: [2, 3, 4, 5, 6]), .init(unit: .week, weekdays: [weekday]),
                                      .init(unit: .week, every: 2), .init(unit: .month), .init(unit: .year),
                                      .init(unit: .day, every: 3, afterCompletion: true), .init(unit: .week, every: 1, afterCompletion: true)]
        ForEach(Array(choices.enumerated()), id: \.offset) { _, r in
            Button((task.recurrence == r ? "✓ " : "") + (r?.label ?? "Nie")) { store.setRecurrence(task.id, r) }
        }
    }
}

// MARK: - Details panel

/// Repetition, checklist, files, links and focus timer in the details panel.
struct TaskExtrasSection: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    @ViewState private var custom = false
    @ViewState private var newStep = ""
    @FocusState private var stepFocused: Bool

    var body: some View {
        links
        checklist
        repetition
        focus
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Dateien")
            AttachmentsView(items: task.attachments ?? []) { v in store.edit(task.id, "Dateien") { $0.attachments = v.isEmpty ? nil : v } }
        }
    }

    @ViewBuilder private var links: some View {
        let kept = Set((task.links ?? []).map(\.url))
        let urls = Self.urls(in: task.notes).filter { !kept.contains($0.absoluteString) }
        if !urls.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(urls, id: \.self) { u in
                    Button { NSWorkspace.shared.open(u) } label: {
                        Label(u.scheme == "mailto" ? u.absoluteString.replacingOccurrences(of: "mailto:", with: "") : (u.host ?? u.absoluteString), systemImage: "link").lineLimit(1)
                    }
                    .buttonStyle(ChipStyle(on: false)).help(u.absoluteString)
                }
            }
        }
    }

    /// Web and mail addresses only; other schemes could start programs.
    static func urls(in text: String) -> [URL] {
        guard !text.isEmpty, let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        var seen: Set<URL> = []
        return d.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
            .filter { ["http", "https", "mailto"].contains($0.scheme?.lowercased() ?? "") && seen.insert($0).inserted }.prefix(12).map { $0 }
    }

    private var checklist: some View {
        let items = task.checklist ?? []
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionLabel("Checkliste")
                Spacer()
                if !items.isEmpty { Text("\(items.filter(\.done).count)/\(items.count)").font(.ui(12)).foregroundStyle(Theme.mutedText).monospacedDigit() }
            }
            ForEach(items) { item in
                HStack(spacing: 8) {
                    Button { change { l in if let i = l.firstIndex(where: { $0.id == item.id }) { l[i].done.toggle() } } } label: { CheckCircle(done: item.done, size: 16) }
                        .buttonStyle(.plain).accessibilityLabel(item.done ? "Wieder öffnen" : "Abhaken")
                    TextField("Schritt", text: Binding(get: { store.task(task.id)?.checklist?.first { $0.id == item.id }?.title ?? "" }, set: { v in
                        store.update(task.id) { t in if let i = t.checklist?.firstIndex(where: { $0.id == item.id }) { t.checklist![i].title = v } }
                    }))
                    .textFieldStyle(.plain).font(.ui(13)).strikethrough(item.done).foregroundStyle(item.done ? Theme.mutedText : Theme.foreground)
                    Button { change { $0.removeAll { $0.id == item.id } } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                        .buttonStyle(.plain).foregroundStyle(Theme.mutedText).accessibilityLabel("Schritt entfernen")
                }
                .frame(minHeight: 24)
            }
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mutedText).frame(width: 16)
                TextField("Schritt hinzufügen", text: $newStep).textFieldStyle(.plain).font(.ui(13)).focused($stepFocused)
                    .onSubmit {
                        let t = newStep.trimmingCharacters(in: .whitespaces)
                        guard !t.isEmpty else { return }
                        change { $0.append(ChecklistItem(title: t)) }
                        newStep = ""; stepFocused = true
                    }
            }
            .frame(minHeight: 24)
        }
    }
    private func change(_ f: @escaping (inout [ChecklistItem]) -> Void) {
        store.edit(task.id, "Checkliste") { t in var l = t.checklist ?? []; f(&l); t.checklist = l.isEmpty ? nil : l }
    }

    private var repetition: some View {
        HStack {
            Label("Wiederholen", systemImage: "repeat").font(.ui(13)).foregroundStyle(.secondary)
            Spacer()
            Menu(task.recurrence?.label ?? "Nie") {
                RecurrenceItems(task: task)
                Divider()
                Button("Eigene …") { custom = true }
            }
            .menuStyle(.button).fixedSize()
            .popover(isPresented: $custom, arrowEdge: .leading) { RecurrenceEditor(rule: task.recurrence ?? .init(unit: .week)) { store.setRecurrence(task.id, $0); custom = false } }
        }
    }

    private var focus: some View {
        HStack {
            Label(task.trackedMinutes.map { "Fokuszeit: \($0 / 60 > 0 ? "\($0 / 60) Std. " : "")\($0 % 60) Min." } ?? "Fokus-Timer", systemImage: "timer").font(.ui(13)).foregroundStyle(.secondary)
            Spacer()
            FocusTimerButton(taskID: task.id)
        }
    }
}

private struct RecurrenceEditor: View {
    @ViewState var rule: Recurrence
    let save: (Recurrence) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Alle")
                Stepper(value: $rule.every, in: 1...99) { Text("\(rule.every)").monospacedDigit() }
                Picker("", selection: $rule.unit) { ForEach(Recurrence.Unit.allCases) { Text($0.label(rule.every)).tag($0) } }.labelsHidden().fixedSize()
            }
            if rule.unit == .week && !rule.afterCompletion {
                HStack(spacing: 4) {
                    ForEach(Recurrence.weekdayOrder, id: \.self) { w in
                        Button(Recurrence.shortName(w)) { if rule.weekdays.contains(w) { rule.weekdays.removeAll { $0 == w } } else { rule.weekdays.append(w) } }
                            .buttonStyle(ChipStyle(on: rule.weekdays.contains(w)))
                    }
                }
            }
            Toggle("Ab Erledigung zählen statt ab der Frist", isOn: $rule.afterCompletion)
            Button("Übernehmen") {
                var r = rule
                r.monthDay = nil
                if r.unit != .week || r.afterCompletion { r.weekdays = [] }
                save(r)
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .font(.ui(13)).padding(16).frame(width: 330)
    }
}

// MARK: - Overdue tasks

/// "5 überfällig": moves them together.
struct OverdueBar: View {
    @Environment(AppStore.self) private var store
    var projectID: UUID?
    var body: some View {
        let late = DayPlan.overdue(store.data).filter { projectID == nil || $0.projectID == projectID }
        if !late.isEmpty {
            HStack(spacing: Theme.s) {
                Image(systemName: "clock.badge.exclamationmark").foregroundStyle(Theme.red)
                Text(late.count == 1 ? "1 Aufgabe überfällig" : "\(late.count) Aufgaben überfällig").font(.ui(13, .medium))
                Spacer()
                let ids = Set(late.map(\.id)), today = Cal.day(Date())
                Button("Auf heute") { store.reschedule(ids, to: today, name: "Überfällige verschieben") }
                Button("Morgen") { store.reschedule(ids, to: Cal.add(days: 1, to: today), name: "Überfällige verschieben") }
                Button("Nächste Woche") { store.reschedule(ids, to: Cal.week(containing: today).end, name: "Überfällige verschieben") }
            }
            .buttonStyle(OutlineButtonStyle(height: 28))
            .padding(.horizontal, Theme.m).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.red.opacity(0.10)))
            .padding(.top, Theme.m)
        }
    }
}

// MARK: - Saved filters

struct SavedFilterRow: View {
    @Environment(AppStore.self) private var store
    @ViewState private var naming = false
    @ViewState private var name = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Gespeicherte Filter")
            FlowLayout(spacing: 6) {
                ForEach(store.data.savedFilters) { f in
                    Button(f.name) { store.taskFilter = f.filter }
                        .buttonStyle(ChipStyle(on: store.taskFilter == f.filter))
                        .contextMenu { Button("Löschen", role: .destructive) { store.mutate { $0.savedFilters.removeAll { $0.id == f.id } } } }
                }
                if naming {
                    TextField("Name", text: $name).textFieldStyle(.roundedBorder).frame(width: 130).onSubmit(save)
                    Button("Sichern", action: save).buttonStyle(ChipStyle(on: true))
                } else {
                    Button { naming = true } label: { Label("Diesen Filter merken", systemImage: "plus") }
                        .buttonStyle(ChipStyle(on: false)).disabled(!store.taskFilter.isActive)
                }
            }
        }
    }
    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { let f = SavedFilter(name: n, filter: store.taskFilter); store.mutate { $0.savedFilters.append(f) } }
        name = ""; naming = false
    }
}

// MARK: - Kanban

struct KanbanView: View {
    @Environment(AppStore.self) private var store
    var scrolls = true
    var body: some View {
        let pid = store.currentProjectID
        let scope = store.data.tasks.filter { $0.archivedAt == nil && $0.kind != .phase && (pid == nil || $0.projectID == pid) && store.taskFilter.matches($0) }
        HStack(alignment: .top, spacing: Theme.m) {
            ForEach(TaskStatus.allCases) { s in KanbanColumn(status: s, tasks: sorted(scope.filter { $0.status == s }, s), scrolls: scrolls) }
        }
        .padding(Theme.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.background)
    }
    private func sorted(_ t: [TaskItem], _ s: TaskStatus) -> [TaskItem] {
        if s == .done { return t.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) } }
        return t.sorted { a, b in
            if (a.isSomeday == true) != (b.isSomeday == true) { return b.isSomeday == true }
            if a.priority != b.priority { return a.priority > b.priority }
            return (a.interval?.end ?? .distantFuture) < (b.interval?.end ?? .distantFuture)
        }
    }
}

private struct KanbanColumn: View {
    @Environment(AppStore.self) private var store
    let status: TaskStatus
    let tasks: [TaskItem]
    let scrolls: Bool
    @ViewState private var over = false
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            HStack { Text(status.label).font(.ui(14, .semibold)); CountPill(n: tasks.count); Spacer() }.padding(.horizontal, 4)
            MaybeScroll(scrolls: scrolls) {
                LazyVStack(spacing: Theme.s) { ForEach(tasks.prefix(200)) { KanbanCard(task: $0) } }.padding(.bottom, Theme.l)
            }
        }
        .padding(Theme.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(over ? Theme.accentSoft : Theme.muted.opacity(0.5)))
        .dropDestination(for: String.self) { items, _ in
            let ids = Set(items.compactMap(UUID.init(uuidString:))).filter { store.task($0).map { $0.status != status } ?? false }
            guard !ids.isEmpty else { return false }
            store.editMany(ids, .status(status))
            return true
        } isTargeted: { over = $0 }
        .animation(Theme.quick, value: over)
    }
}

private struct KanbanCard: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    var body: some View {
        let planner = store.planner
        let late = !task.isDone && (task.interval.map { $0.end < Cal.day(Date()) } ?? false)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                KindGlyph(kind: task.kind, color: task.accent(in: planner), size: 9)
                Text(task.title.isEmpty ? "Ohne Titel" : task.title).font(.ui(14, .medium)).strikethrough(task.isDone)
                    .foregroundStyle(task.isDone ? Theme.mutedText : Theme.foreground).lineLimit(3)
                Spacer(minLength: 0)
            }
            if let s = task.summary { Text(s).font(.ui(12)).foregroundStyle(Theme.mutedText).lineLimit(2) }
            FlowLayout(spacing: 5) {
                if store.currentProjectID == nil, let p = store.project(task.projectID) { Badge(text: p.name) }
                if task.priority != .normal { PriorityBadge(priority: task.priority) }
                if let i = task.interval { Badge(text: late ? Fmt.due(i.end) : Fmt.range(i), systemImage: "calendar", style: late ? .soft(.red) : .outline) }
                TaskExtraBadges(task: task)
                TaskLinkChips(task: task, limit: 3)
            }
            if !task.people.isEmpty { AvatarStack(task.people.compactMap(planner.person), size: 20) }
        }
        .padding(Theme.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.cardColor))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(store.selection == task.id ? Theme.accent : Theme.border))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { NotificationCenter.default.post(name: .orgizeShowDetails, object: task.id) }
        .simultaneousGesture(TapGesture().onEnded { store.selection = task.id; store.selectedIDs = [task.id] })
        .draggable(task.id.uuidString)
        .contextMenu {
            Button("Details") { NotificationCenter.default.post(name: .orgizeShowDetails, object: task.id) }
            NodeContextMenu(task: task, onAddSubtask: {
                store.addTask(at: Point(x: task.position.x, y: task.position.y + 200), parent: task.id, select: true, editTitle: false)
                NotificationCenter.default.post(name: .orgizeShowDetails, object: store.selection)
            })
        }
    }
}

/// Repetition, checklist and files, on node, row and card.
struct TaskExtraBadges: View {
    let task: TaskItem
    var body: some View {
        if let r = task.recurrence { Badge(text: r.label, systemImage: "repeat") }
        if task.isSomeday == true { Badge(text: "Irgendwann", systemImage: "moon.zzz") }
        if let c = task.checklist, !c.isEmpty { Badge(text: "\(c.filter(\.done).count)/\(c.count)", systemImage: "checkmark.square") }
        if let a = task.attachments, !a.isEmpty { Badge(text: "\(a.count)", systemImage: "paperclip") }
    }
}
