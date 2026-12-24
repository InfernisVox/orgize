import AppKit
import SwiftUI
import OrguysCore

/// Tasks for the day next to the hour grid: drag one onto a time to plan it.
struct DayTaskColumn: View {
    @Environment(AppStore.self) private var store
    let day: Date
    var scrolls = true
    var body: some View {
        let open = DayPlan.unscheduled(store.data, on: day)
        let late = Cal.shared.isDateInToday(day) ? DayPlan.overdue(store.data) : []
        let booked = DayPlan.bookedMinutes(store.data, on: day)
        VStack(alignment: .leading, spacing: Theme.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tag planen").font(.ui(16, .semibold))
                Text(booked == 0 ? "Noch nichts verplant" : "\((Double(booked) / 60).formatted(.number.precision(.fractionLength(0...1)))) Std. verplant")
                    .font(.ui(12)).foregroundStyle(Theme.mutedText)
            }
            MaybeScroll(scrolls: scrolls) {
                VStack(alignment: .leading, spacing: Theme.s) {
                    if !late.isEmpty {
                        HStack {
                            SectionLabel("Überfällig")
                            Spacer()
                            Button("Alle auf heute") { store.reschedule(Set(late.map(\.id)), to: day, name: "Überfällige verschieben") }
                                .buttonStyle(GhostButtonStyle(padding: 4)).font(.ui(12, .medium))
                        }
                        ForEach(late) { card($0) }
                    }
                    SectionLabel("Ohne Uhrzeit")
                    if open.isEmpty { Text("Nichts offen für diesen Tag.").font(.ui(13)).foregroundStyle(Theme.mutedText) }
                    ForEach(open) { card($0) }
                    Text("Zieh eine Aufgabe auf eine Uhrzeit.").font(.ui(12)).foregroundStyle(Theme.mutedText).padding(.top, Theme.s)
                }
            }
        }
        .padding(Theme.l)
        .frame(width: 280, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1) }
        // Dropping a planned task back here takes its time away.
        .dropDestination(for: String.self) { items, _ in
            let ids = items.compactMap(UUID.init(uuidString:)).filter { store.task($0)?.slot != nil }
            ids.forEach { store.setSlot(nil, for: $0) }
            return !ids.isEmpty
        }
    }
    private func card(_ t: TaskItem) -> some View {
        HStack(spacing: Theme.s) {
            Button { store.toggleDone(t.id) } label: { CheckCircle(done: t.isDone, size: 16) }.buttonStyle(.plain).accessibilityLabel(checkLabel(t))
            VStack(alignment: .leading, spacing: 1) {
                Text(t.title.isEmpty ? "Ohne Titel" : t.title).font(.ui(13, .medium)).lineLimit(2)
                if let p = store.project(t.projectID) { Text(p.name).font(.ui(11)).foregroundStyle(Theme.mutedText) }
            }
            Spacer(minLength: 0)
            if t.priority != .normal { PriorityBadge(priority: t.priority) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.cardColor))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border))
        .contentShape(Rectangle())
        .draggable(t.id.uuidString)
        .onTapGesture(count: 2) { store.reveal(t.id) }
        .contextMenu { NodeContextMenu(task: t, onAddSubtask: { store.addTask(at: Point(x: t.position.x, y: t.position.y + 200), parent: t.id, select: true, editTitle: false) }) }
    }
}

/// A planned task in the hour grid: drag to move, pull the lower edge to change the length.
struct SlotBlock: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let slot: TimeSlot
    let hourHeight: CGFloat
    @ViewState private var stretch: CGFloat = 0
    var body: some View {
        let c = task.accent(in: store.planner)
        let height = max(CGFloat(slot.minutes) / 60 * hourHeight + stretch, 14)
        HStack(alignment: .top, spacing: 5) {
            Button { store.toggleDone(task.id) } label: { CheckCircle(done: task.isDone, size: 13) }.buttonStyle(.plain).accessibilityLabel(checkLabel(task))
            VStack(alignment: .leading, spacing: 1) {
                Text(task.title.isEmpty ? "Ohne Titel" : task.title).font(.ui(12, .medium)).strikethrough(task.isDone).lineLimit(height < 40 ? 1 : 2)
                if height >= 36 { Text("\(Fmt.time.string(from: slot.start))–\(Fmt.time.string(from: slot.start.addingTimeInterval(minutes * 60)))").font(.ui(11)).monospacedDigit().opacity(0.75) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .topLeading).frame(height: height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.cardColor))
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(c.opacity(0.2)))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(c.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .draggable(task.id.uuidString)
        .overlay(alignment: .bottom) {
            Color.clear.frame(height: 7).contentShape(Rectangle())
                .onHover { if $0 { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
                .gesture(DragGesture(minimumDistance: 1).onChanged { stretch = $0.translation.height }.onEnded { _ in
                    let m = Int(minutes); stretch = 0
                    if m != slot.minutes { store.setSlot(TimeSlot(start: slot.start, minutes: m), for: task.id) }
                })
        }
        .onTapGesture(count: 2) { store.reveal(task.id) }
        .contextMenu {
            Button("Uhrzeit entfernen") { store.setSlot(nil, for: task.id) }
            Button("Fokus-Timer starten") { FocusTimer.shared.start(task.id, store: store) }
            Button("Zur Aufgabe") { store.reveal(task.id) }
        }
        .help("Aufgabe aus orguys · \(slot.label)")
    }
    private var minutes: Double { max(15, ((Double(slot.minutes) + Double(stretch / hourHeight) * 60) / 15).rounded() * 15) }
}

// MARK: - Month

struct MonthGrid: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let first = Cal.shared.dateInterval(of: .month, for: store.calendarDay)?.start ?? store.calendarDay
        let start = Cal.week(containing: first).start
        let next = Cal.shared.date(byAdding: .month, value: 1, to: first) ?? first
        let rows = (Cal.days(from: start, to: next) + 6) / 7
        let planner = store.planner
        let due = Dictionary(grouping: store.data.tasks.filter { $0.archivedAt == nil && $0.sourceEventID == nil && $0.interval != nil }) { Cal.day($0.interval!.end) }
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { Text($0).font(.ui(11, .medium)).foregroundStyle(Theme.mutedText).frame(maxWidth: .infinity) }
            }
            .padding(.vertical, Theme.s)
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        let d = Cal.add(days: r * 7 + i, to: start)
                        cell(d, events: planner.events(on: d), tasks: due[d] ?? [], inMonth: d >= first && d < next)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func cell(_ d: Date, events: [CalendarEvent], tasks: [TaskItem], inMonth: Bool) -> some View {
        let today = Cal.shared.isDateInToday(d)
        return GeometryReader { geo in
            let fit = max(1, Int((geo.size.height - 34) / 20)), total = events.count + tasks.count
            let shown = total > fit ? fit - 1 : fit
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(d.formatted(.dateTime.day())).font(.ui(12, today ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(today ? Theme.onAccent : inMonth ? Theme.foreground : Theme.mutedText.opacity(0.5))
                        .frame(width: 24, height: 24).background(Circle().fill(today ? Theme.accent : .clear))
                    if let h = Holidays.name(for: d) { Text(h).font(.ui(10)).foregroundStyle(Theme.mutedText).lineLimit(1) }
                }
                ForEach(events.prefix(max(shown, 0))) { e in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1).fill(Color(hex: e.colorHex ?? "#3B82F6")).frame(width: 3, height: 12)
                        Text((e.isAllDay ? "" : Fmt.time.string(from: e.start) + " ") + e.title).font(.ui(11)).lineLimit(1)
                    }
                    .frame(height: 18)
                }
                ForEach(tasks.prefix(max(shown - events.count, 0))) { t in
                    HStack(spacing: 4) {
                        Image(systemName: t.isDone ? "checkmark.circle.fill" : "circle").font(.system(size: 9)).foregroundStyle(t.accent(in: store.planner))
                        Text(t.title).font(.ui(11)).lineLimit(1).strikethrough(t.isDone)
                    }
                    .frame(height: 18)
                }
                if total > fit { Text("+\(total - max(shown, 0)) weitere").font(.ui(10.5)).foregroundStyle(Theme.mutedText) }
            }
            .padding(4).opacity(inMonth ? 1 : 0.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Cal.isWeekend(d) ? Theme.muted.opacity(0.4) : .clear)
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
        .overlay(alignment: .leading) { Rectangle().fill(Theme.border).frame(width: 1) }
        .contentShape(Rectangle())
        .onTapGesture { store.calendarDay = d; store.calendarMode = .day }
        .dropDestination(for: String.self) { items, _ in
            let ids = Set(items.compactMap(UUID.init(uuidString:)))
            store.reschedule(ids, to: d)
            return !ids.isEmpty
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}

// MARK: - New and edited events

/// What the event form works on. `original` nil = a new event.
struct EventDraft: Identifiable, Equatable {
    let id = UUID()
    var original: CalendarEvent?
    var calendarID: String
    var title = ""
    var start: Date
    var end: Date
    var allDay = false
    var location = ""
    var details = ""
    init(at start: Date, minutes: Int = 60, calendarID: String) {
        self.start = start; end = start.addingTimeInterval(Double(minutes) * 60); self.calendarID = calendarID
    }
    init(_ e: CalendarEvent) {
        original = e; calendarID = e.calendarID; title = e.title; start = e.start; allDay = e.isAllDay
        end = e.isAllDay ? Cal.add(days: -1, to: e.end) : e.end // the form shows the last day
        location = e.location ?? ""; details = e.details ?? ""
    }
    /// Exclusive end as Google wants it.
    var realEnd: Date { allDay ? Cal.add(days: 1, to: Cal.day(max(end, start))) : max(end, start.addingTimeInterval(60)) }
    var realStart: Date { allDay ? Cal.day(start) : start }
}

struct EventEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @ViewState var draft: EventDraft
    @ViewState private var busy = false
    @ViewState private var problem: String?
    @ViewState private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            Text(draft.original == nil ? "Neuer Termin" : "Termin bearbeiten").font(.ui(18, .semibold))
            TextField("Titel", text: $draft.title).textFieldStyle(.roundedBorder)
            Toggle("Ganztägig", isOn: $draft.allDay)
            HStack {
                DatePicker("Von", selection: $draft.start, displayedComponents: draft.allDay ? .date : [.date, .hourAndMinute])
                DatePicker("Bis", selection: $draft.end, in: draft.start..., displayedComponents: draft.allDay ? .date : [.date, .hourAndMinute])
            }
            if draft.original == nil {
                Picker("Kalender", selection: $draft.calendarID) { ForEach(store.data.calendar.calendars.filter(\.canWrite)) { Text($0.name).tag($0.id) } }
            }
            TextField("Ort", text: $draft.location).textFieldStyle(.roundedBorder)
            TextField("Beschreibung", text: $draft.details, axis: .vertical).lineLimit(3...6).textFieldStyle(.roundedBorder)
            Text("Wird in Google Kalender gespeichert. Eingeladene bekommen keine E-Mail von orguys.").font(.ui(12)).foregroundStyle(Theme.mutedText)
            if let problem { Text(problem).font(.ui(12)).foregroundStyle(Theme.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if draft.original != nil { Button("Löschen", role: .destructive) { confirmDelete = true }.buttonStyle(GhostButtonStyle()) }
                Spacer()
                Button("Abbrechen") { dismiss() }.buttonStyle(OutlineButtonStyle()).keyboardShortcut(.cancelAction)
                Button(busy ? "Speichert …" : "Speichern") { run { try await sync.save(draft) } }
                    .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                    .disabled(busy || draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .font(.ui(13)).padding(Theme.xl).frame(width: 520)
        .onChange(of: draft.start) { old, new in draft.end = draft.end.addingTimeInterval(new.timeIntervalSince(old)) }
        .confirmationDialog("„\(draft.title)“ aus Google Kalender löschen?", isPresented: $confirmDelete) {
            Button("Löschen", role: .destructive) { run { if let e = draft.original { try await sync.delete(e) } } }
        } message: { Text("Das lässt sich in orguys nicht rückgängig machen.") }
    }
    private func run(_ f: @escaping () async throws -> Void) {
        busy = true; problem = nil
        Task {
            do { try await f(); dismiss() } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}

extension CalendarSync {
    func canEdit(_ e: CalendarEvent) -> Bool {
        settings.isConnected && isAllowed && !e.isFromOrgize && settings.calendars.contains { $0.id == e.calendarID && $0.canWrite }
    }
    var writableCalendarID: String? {
        guard settings.isConnected, isAllowed else { return nil }
        let w = settings.calendars.filter(\.canWrite)
        return (w.first(where: \.isPrimary) ?? w.first)?.id
    }
    func save(_ d: EventDraft) async throws {
        let api = try await api()
        let event = try await api.saveEvent(d, color: settings.calendars.first { $0.id == d.calendarID }?.colorHex)
        store.setEvents(store.data.events.filter { $0.id != event.id || $0.calendarID != event.calendarID } + [event])
    }
    func delete(_ e: CalendarEvent) async throws {
        try await api().deleteEvent(calendarID: e.calendarID, eventID: e.id)
        store.setEvents(store.data.events.filter { $0.id != e.id || $0.calendarID != e.calendarID })
        store.selectedEventIDs.remove(e.id)
    }
    /// Dragged in the grid: shown at once, taken back if Google refuses.
    func move(_ e: CalendarEvent, to start: Date) {
        let length = e.end.timeIntervalSince(e.start)
        var moved = e; moved.start = start; moved.end = start.addingTimeInterval(length)
        func put(_ x: CalendarEvent) { store.setEvents(store.data.events.map { $0.id == x.id && $0.calendarID == x.calendarID ? x : $0 }) }
        put(moved)
        Task {
            do { try await save(EventDraft(moved)); store.toast = .init(text: "Termin verschoben auf \(Fmt.time.string(from: start))", undo: false) }
            catch { put(e); store.toast = .init(text: "Termin nicht verschoben: \(error.localizedDescription)", undo: false) }
        }
    }
}
