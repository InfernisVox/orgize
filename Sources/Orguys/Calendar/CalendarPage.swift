import SwiftUI
import AppKit
import OrguysCore

/// "Kalender": the Google Calendar week. Click an event to select it (⌘-click for more),
/// ⌘C copies it, ⌘V on the board turns it into a task (dates, time, place, description).
struct CalendarPage: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync

    var scrolls = true
    static let hourHeight: CGFloat = 48
    static let gutter: CGFloat = 56
    @ViewState private var copiedAt: Date?

    @ViewState private var draft: EventDraft?

    private var days: [Date] {
        store.calendarMode == .day ? [Cal.day(store.calendarDay)] : (0..<7).map { Cal.add(days: $0, to: store.calendarWeek) }
    }

    var body: some View {
        let s = store.data.calendar
        if store.calendarMode == .month {
            MonthGrid()
        } else if store.calendarMode == .day {
            HStack(spacing: 0) { DayTaskColumn(day: Cal.day(store.calendarDay), scrolls: scrolls); week }
        } else if !s.isConnected && store.data.events.isEmpty && !store.data.tasks.contains(where: { $0.slot != nil }) {
            EmptyState(symbol: "calendar", title: "Google Kalender verbinden",
                       text: "Melde dich einmal bei Google an. Dann siehst du hier deine Woche und kannst Termine mit ⌘C / ⌘V als Aufgaben ins Board holen.") {
                Button("Zu den Einstellungen") { store.settingsTab = .calendar; store.section = .settings }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            week
        }
    }

    private var week: some View {
        let events = store.data.events.filter { e in
            let d = e.days
            return d.end >= days[0] && d.start <= days[days.count - 1]
        }
        let allDay = events.filter { $0.isAllDay || Cal.days(from: $0.start, to: $0.end) >= 1 && !sameDay($0) }
        let timed = events.filter { !allDay.contains($0) }
        return VStack(spacing: 0) {
            dayHeader
            if !allDay.isEmpty { allDayLane(allDay) }
            if scrolls {
                ScrollViewReader { proxy in
                    ScrollView { grid(timed) }
                        .scrollIndicators(.never)
                        .onAppear { proxy.scrollTo(7, anchor: .top) }
                }
            } else {
                // Image previews: no ScrollView, start at 07:00.
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .top) { grid(timed).offset(y: -7 * Self.hourHeight + 10) }
                    .clipped()
            }
        }
        .overlay(alignment: .bottom) { selectionBar.padding(Theme.l) }
        .onReceive(NotificationCenter.default.publisher(for: .orgizeEventsCopied)) { _ in flashCopied() }
        .animation(Theme.snappy, value: store.selectedEventIDs)
        .animation(Theme.snappy, value: store.calendarWeek)
        .sheet(item: $draft) { EventEditor(draft: $0).environment(store).environment(sync) }
        .onReceive(NotificationCenter.default.publisher(for: .orgizeEditEvent)) { n in
            if let e = n.object as? CalendarEvent { draft = EventDraft(e) } else { newEvent() }
        }
    }

    private func newEvent(at date: Date? = nil) {
        guard let cal = sync.writableCalendarID else {
            store.toast = .init(text: "Dafür Google Kalender in den Einstellungen verbinden.", undo: false)
            return
        }
        let start = date ?? {
            let base = days.first { Cal.shared.isDateInToday($0) } ?? days[0]
            let h = Cal.shared.isDateInToday(base) ? min(Cal.shared.component(.hour, from: Date()) + 1, 23) : 9
            return Cal.shared.date(bySettingHour: h, minute: 0, second: 0, of: base) ?? base
        }()
        draft = EventDraft(at: start, calendarID: cal)
    }

    /// Time at a height in the grid, in quarter hours.
    private func time(_ y: CGFloat, on day: Date) -> Date {
        let m = min(max(Int((y / Self.hourHeight * 60 / 15).rounded(.down)) * 15, 0), 23 * 60 + 45)
        return Cal.shared.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day) ?? day
    }

    private func grid(_ timed: [CalendarEvent]) -> some View {
        ZStack(alignment: .topLeading) {
            hourGrid
            HStack(spacing: 0) {
                Color.clear.frame(width: Self.gutter)
                ForEach(Array(days.enumerated()), id: \.element) { i, day in
                    dayColumn(day, events: timed.filter { Cal.shared.isDate($0.start, inSameDayAs: day) })
                        .overlay(alignment: .topLeading) { if sync.isBusy && timed.isEmpty { skeletonDay(i) } }
                }
            }
            nowLine
        }
        .frame(height: Self.hourHeight * 24)
    }

    /// Placeholder events while the first sync is still loading (fixed pattern per weekday).
    private func skeletonDay(_ i: Int) -> some View {
        let slots: [(CGFloat, CGFloat)] = [[(9, 1), (13, 1.5)], [(10, 2)], [(8.5, 1), (15, 1)], [(11, 1.5)],
                                           [(9.5, 1), (14, 2)], [(12, 1)], [(10.5, 1.5)]][i % 7]
        return ZStack(alignment: .topLeading) {
            ForEach(Array(slots.enumerated()), id: \.offset) { _, s in
                SkeletonBlock(height: s.1 * Self.hourHeight - 4, radius: 6)
                    .padding(.horizontal, 4)
                    .offset(y: s.0 * Self.hourHeight + 2)
            }
        }
        .transition(.opacity)
    }

    private func sameDay(_ e: CalendarEvent) -> Bool {
        Cal.shared.isDate(e.start, inSameDayAs: e.end.addingTimeInterval(-1))
    }

    // MARK: Header

    private var dayHeader: some View {
        HStack(spacing: 0) {
            Text("KW \(Cal.weekNumber(days[0]))").font(.ui(11, .medium)).foregroundStyle(Theme.mutedText)
                .frame(width: Self.gutter)
            ForEach(days, id: \.self) { day in
                let today = Cal.shared.isDateInToday(day)
                let holiday = Holidays.name(for: day)
                VStack(spacing: 2) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.ui(11, .medium)).foregroundStyle(Theme.mutedText)
                    Text(day.formatted(.dateTime.day()))
                        .font(.ui(18, today ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(today ? Theme.onAccent : Theme.foreground)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(today ? Theme.accent : .clear))
                }
                .overlay(alignment: .trailing) {
                    if holiday != nil { Circle().fill(Theme.accent).frame(width: 5, height: 5).offset(x: 9) }
                }
                .help(holiday ?? "")
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.s)
                .contentShape(Rectangle())
                .onTapGesture { store.calendarDay = day; store.calendarMode = store.calendarMode == .day ? .week : .day }
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    private func allDayLane(_ events: [CalendarEvent]) -> some View {
        // One row per event, spanning its days within this week.
        VStack(alignment: .leading, spacing: 3) {
            ForEach(events.sorted { $0.start < $1.start }.prefix(6)) { e in
                GeometryReader { geo in
                    let colW = (geo.size.width - Self.gutter) / CGFloat(days.count)
                    let d = e.days
                    let first = max(0, Cal.days(from: days[0], to: d.start))
                    let last = min(days.count - 1, Cal.days(from: days[0], to: d.end))
                    EventChip(event: e, selected: store.selectedEventIDs.contains(e.id),
                              linked: store.data.task(linkedTo: e.id) != nil, compact: true) { select(e, $0) }
                        .frame(width: max(colW * CGFloat(last - first + 1) - 4, 20), height: 22)
                        .offset(x: Self.gutter + colW * CGFloat(first) + 2)
                }
                .frame(height: 22)
            }
        }
        .padding(.vertical, 6)
        .overlay(alignment: .leading) {
            Text("ganztägig").font(.ui(10)).foregroundStyle(Theme.mutedText).frame(width: Self.gutter)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    // MARK: Grid

    private var hourGrid: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { h in
                HStack(alignment: .top, spacing: 0) {
                    Text(h == 0 ? "" : String(format: "%02d:00", h)).font(.ui(10)).monospacedDigit()
                        .foregroundStyle(Theme.mutedText)
                        .frame(width: Self.gutter - 8, alignment: .trailing)
                        .offset(y: -6)
                        .padding(.trailing, 8)
                    Rectangle().fill(Theme.border).frame(height: 1).frame(maxWidth: .infinity, alignment: .top)
                }
                .frame(height: Self.hourHeight, alignment: .top)
                .id(h)
            }
        }
        .overlay {
            HStack(spacing: 0) {
                Color.clear.frame(width: Self.gutter)
                ForEach(days.indices, id: \.self) { i in
                    Rectangle().fill(Theme.border).frame(width: 1).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Cal.shared.isDateInWeekend(days[i]) ? Theme.muted.opacity(0.5) : .clear)
                }
            }
        }
    }

    private func dayColumn(_ day: Date, events: [CalendarEvent]) -> some View {
        let lanes = Self.lanes(events)
        return GeometryReader { geo in
            ForEach(events) { e in
                let (lane, count) = lanes[e.id] ?? (0, 1)
                let w = (geo.size.width - 6) / CGFloat(count)
                let startMin = CGFloat(Cal.shared.dateComponents([.minute], from: Cal.day(day), to: e.start).minute ?? 0)
                let dur = max(CGFloat(e.end.timeIntervalSince(e.start) / 60), 22)
                EventChip(event: e, selected: store.selectedEventIDs.contains(e.id),
                          linked: store.data.task(linkedTo: e.id) != nil, compact: dur < 45) { select(e, $0) }
                    .frame(width: w - 2, height: dur / 60 * Self.hourHeight - 2)
                    .modifier(MovableEvent(event: e, enabled: sync.canEdit(e), hourHeight: Self.hourHeight, dayWidth: days.count > 1 ? geo.size.width : nil) { sync.move(e, to: $0) })
                    .offset(x: 3 + w * CGFloat(lane), y: startMin / 60 * Self.hourHeight + 1)
            }
            // Planned tasks sit on the right half where an event is at the same time.
            ForEach(DayPlan.scheduled(store.data, on: day)) { t in
                if let s = t.slot {
                    let clash = events.contains { $0.start < s.end && $0.end > s.start }
                    let m = CGFloat(Cal.shared.dateComponents([.minute], from: Cal.day(day), to: s.start).minute ?? 0)
                    SlotBlock(task: t, slot: s, hourHeight: Self.hourHeight)
                        .frame(width: clash ? geo.size.width / 2 - 4 : geo.size.width - 8)
                        .offset(x: clash ? geo.size.width / 2 : 3, y: m / 60 * Self.hourHeight + 1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, coordinateSpace: .local) { p in newEvent(at: time(p.y, on: day)) }
        .simultaneousGesture(TapGesture().onEnded { if !NSEvent.modifierFlags.contains(.command) { store.selectedEventIDs = [] } }, including: .gesture)
        .dropDestination(for: String.self) { items, p in
            guard let id = items.compactMap(UUID.init(uuidString:)).first, let t = store.task(id) else { return false }
            let minutes = t.slot?.minutes ?? t.estimateHours.map { min(max(Int($0 * 60), 15), 480) } ?? 60
            store.setSlot(TimeSlot(start: time(p.y, on: day), minutes: minutes), for: id)
            return true
        }
    }

    /// Side-by-side columns for overlapping events.
    static func lanes(_ events: [CalendarEvent]) -> [String: (Int, Int)] {
        let sorted = events.sorted { $0.start < $1.start }
        var out: [String: (Int, Int)] = [:]
        var group: [CalendarEvent] = []
        var laneEnds: [Date] = []
        var groupEnd = Date.distantPast
        func flush() {
            for e in group { out[e.id] = (out[e.id]?.0 ?? 0, laneEnds.count) }
            group = []; laneEnds = []
        }
        for e in sorted {
            if e.start >= groupEnd { flush() }
            let lane = laneEnds.firstIndex { $0 <= e.start } ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(e.end) } else { laneEnds[lane] = e.end }
            out[e.id] = (lane, 1)
            group.append(e)
            groupEnd = max(groupEnd, e.end)
        }
        flush()
        return out
    }

    @ViewBuilder
    private var nowLine: some View {
        if let i = days.firstIndex(where: { Cal.shared.isDateInToday($0) }) {
            TimelineView(.periodic(from: .now, by: 60)) { tl in
                GeometryReader { geo in
                    let colW = (geo.size.width - Self.gutter) / CGFloat(days.count)
                    let mins = CGFloat(Cal.shared.dateComponents([.minute], from: Cal.day(tl.date), to: tl.date).minute ?? 0)
                    HStack(spacing: 0) {
                        Circle().fill(Theme.accent).frame(width: 8, height: 8)
                        Rectangle().fill(Theme.accent).frame(height: 1.5)
                    }
                    .frame(width: colW + 4)
                    .offset(x: Self.gutter + colW * CGFloat(i) - 4, y: mins / 60 * Self.hourHeight - 4)
                }
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: Selection, copy, "als Aufgabe"

    private func select(_ e: CalendarEvent, _ additive: Bool) {
        if additive {
            if store.selectedEventIDs.contains(e.id) { store.selectedEventIDs.remove(e.id) } else { store.selectedEventIDs.insert(e.id) }
        } else {
            store.selectedEventIDs = [e.id]
        }
    }

    private func copy() {
        store.copyEvents(store.selectedEventIDs)
        flashCopied()
    }

    private func flashCopied() {
        withAnimation(Theme.snappy) { copiedAt = Date() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { withAnimation(Theme.snappy) { copiedAt = nil } }
    }

    @ViewBuilder
    private var selectionBar: some View {
        let selected = store.data.events.filter { store.selectedEventIDs.contains($0.id) }
        if !selected.isEmpty {
            HStack(spacing: Theme.m) {
                Text(selected.count == 1 ? selected[0].title : "\(selected.count) Termine")
                    .font(.ui(13, .medium)).lineLimit(1).frame(maxWidth: 220, alignment: .leading)
                Rectangle().fill(Theme.border).frame(width: 1, height: 18)
                Button { copy() } label: {
                    Label(copiedAt != nil ? "Kopiert – im Board ⌘V" : "Kopieren  ⌘C",
                          systemImage: copiedAt != nil ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(OutlineButtonStyle(height: 30))
                Menu {
                    ForEach(store.data.projects) { p in
                        Button(p.name) { makeTasks(selected, in: p.id) }
                    }
                } label: { Label("Als Aufgabe in …", systemImage: "square.stack.3d.up") }
                    .menuStyle(.button).buttonStyle(PrimaryButtonStyle(height: 30)).fixedSize()
                if selected.count == 1, let u = selected[0].meetingURL {
                    Button { NSWorkspace.shared.open(u) } label: { Label("Beitreten", systemImage: "video") }.buttonStyle(PrimaryButtonStyle(height: 30))
                }
                if selected.count == 1, sync.canEdit(selected[0]) {
                    Button { draft = EventDraft(selected[0]) } label: { Label("Bearbeiten", systemImage: "pencil") }.buttonStyle(OutlineButtonStyle(height: 30))
                }
                let ids = Set(selected.map(\.id))
                let inGantt = ids.isSubset(of: Set(store.data.ganttEventIDs))
                Button { store.setInGantt(ids, !inGantt) } label: {
                    Label(inGantt ? "Aus Gantt entfernen" : "Im Gantt zeigen", systemImage: inGantt ? "chart.bar.xaxis" : "chart.bar.doc.horizontal")
                }
                .buttonStyle(OutlineButtonStyle(height: 30))
                if selected.count == 1, let t = store.data.task(linkedTo: selected[0].id) {
                    Button { reveal(t.id) } label: { Label("Zur Aufgabe", systemImage: "arrow.right") }
                        .buttonStyle(OutlineButtonStyle(height: 30))
                }
            }
            .padding(.horizontal, Theme.m).padding(.vertical, Theme.s)
            .glassPanel(radius: 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func makeTasks(_ events: [CalendarEvent], in project: UUID) {
        var last: UUID?
        for e in events { last = store.addTask(fromEvent: e, projectID: project) }
        if let last { reveal(last) }
    }

    private func reveal(_ id: UUID) {
        store.selection = id
        store.goToBoard(id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
        }
    }
}

extension Notification.Name {
    /// Object: the CalendarEvent to edit, nil = new event.
    static let orgizeEditEvent = Notification.Name("orgizeEditEvent")
}

/// Dragging an event to another time (and in the week view another day).
private struct MovableEvent: ViewModifier {
    let event: CalendarEvent
    let enabled: Bool
    let hourHeight: CGFloat
    let dayWidth: CGFloat?
    let move: (Date) -> Void
    @ViewState private var shift: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .offset(shift)
            .opacity(shift == .zero ? 1 : 0.8)
            .zIndex(shift == .zero ? 0 : 1)
            .gesture(DragGesture(minimumDistance: 6).onChanged { v in shift = CGSize(width: dayWidth == nil ? 0 : v.translation.width, height: v.translation.height) }
                .onEnded { _ in
                    let quarters = Int((shift.height / hourHeight * 4).rounded()), days = dayWidth.map { Int((shift.width / $0).rounded()) } ?? 0
                    shift = .zero
                    if quarters != 0 || days != 0 { move(Cal.shared.date(byAdding: .day, value: days, to: event.start.addingTimeInterval(Double(quarters) * 900)) ?? event.start) }
                }, including: enabled ? .all : .subviews)
    }
}

/// One event in the week grid.
struct EventChip: View {
    /// White text on dark/saturated colours, near-black on light ones (yellow, light green …).
    static func textColor(on hex: String) -> Color {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard h.count >= 6, let v = UInt32(h.prefix(6), radix: 16) else { return Theme.beige }
        func lin(_ c: UInt32) -> Double { let x = Double(c) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * lin(v >> 16 & 0xFF) + 0.7152 * lin(v >> 8 & 0xFF) + 0.0722 * lin(v & 0xFF)
        return l > 0.45 ? Color.black.opacity(0.85) : Theme.beige
    }

    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    let event: CalendarEvent
    let selected: Bool
    let linked: Bool
    var compact = false
    let tap: (Bool) -> Void
    @ViewState private var hover = false

    var body: some View {
        let c = Color(hex: event.colorHex ?? "#3B82F6")
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if linked { Image(systemName: "link").font(.system(size: 9, weight: .semibold)) }
                Text(event.title).font(.ui(12, .medium)).lineLimit(compact ? 1 : 2)
            }
            if !compact && !event.isAllDay {
                Text(event.timeText).font(.ui(11)).monospacedDigit().opacity(0.75)
            }
        }
        .foregroundStyle(Theme.foreground)
        .padding(.leading, 9).padding(.trailing, 5).padding(.vertical, compact ? 2 : 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Calm and flat: a light tint of the calendar colour, a solid bar on the left, no gradient or glow.
        .background {
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            ZStack {
                shape.fill(Theme.cardColor)
                shape.fill(c.opacity(selected ? 0.30 : hover ? 0.22 : 0.15))
            }
        }
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5).fill(c).frame(width: 3).padding(.vertical, 3).padding(.leading, 3)
        }
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(selected ? c : Theme.border.opacity(0.6), lineWidth: selected ? 1.5 : 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { tap(NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift)) }
        .onHover { hover = $0 }
        .animation(Theme.quick, value: hover)
        .animation(Theme.snappy, value: selected)
        .help(event.clipboardText)
        .contextMenu {
            if let u = event.meetingURL { Button("Beitreten") { NSWorkspace.shared.open(u) } }
            if sync.canEdit(event) { Button("Bearbeiten …") { NotificationCenter.default.post(name: .orgizeEditEvent, object: event) } }
            Button("Kopieren") { store.copyEvents([event.id]) }
            let inGantt = store.data.ganttEventIDs.contains(event.id)
            Button(inGantt ? "Aus Gantt entfernen" : "Im Gantt zeigen") { store.setInGantt([event.id], !inGantt) }
            Menu("Als Aufgabe in") {
                ForEach(store.data.projects) { p in
                    Button(p.name) { store.addTask(fromEvent: event, projectID: p.id) }
                }
            }
            if let t = store.data.task(linkedTo: event.id) {
                Button("Zur Aufgabe „\(t.title)“") {
                    store.selection = t.id
                    store.goToBoard(t.id)
                }
            }
        }
    }
}

/// Side panel for "Kalender": week jump, calendars, project ↔ colour.
struct CalendarPanel: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync

    var body: some View {
        let s = store.data.calendar
        PanelHeader(title: "Kalender") {
            if s.isConnected {
                Button { Task { await sync.sync() } } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                    .buttonStyle(GhostButtonStyle(padding: 6)).foregroundStyle(Theme.mutedText)
                    .disabled(sync.isBusy).help("Synchronisieren").accessibilityLabel("Synchronisieren")
            }
        }
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.l) {
                MiniMonth()
                if !s.calendars.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        SectionLabel("Kalender").padding(.horizontal, 10).padding(.bottom, Theme.xs)
                        ForEach(s.calendars.filter { s.readCalendarIDs.contains($0.id) }) { c in
                            HStack(spacing: 10) {
                                Circle().fill(Color(hex: c.colorHex ?? "#888")).frame(width: 9, height: 9)
                                Text(c.name).font(.ui(13)).lineLimit(1)
                            }
                            .padding(.horizontal, 10).frame(height: 28)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel("Farben → Projekte").padding(.horizontal, 10).padding(.bottom, Theme.xs)
                    ForEach(store.data.projects) { p in
                        Menu {
                            GoogleColorMenuItems(project: p)
                        } label: {
                            HStack(spacing: 10) {
                                ProjectDot(color: Color(hex: p.colorHex))
                                Text(p.name).font(.ui(13)).lineLimit(1)
                                Spacer()
                                Text(p.googleColorID.map { store.data.colorName($0) } ?? "–")
                                    .font(.ui(12)).foregroundStyle(Theme.mutedText)
                            }
                            .padding(.horizontal, 10).frame(height: 30).contentShape(Rectangle())
                        }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                    }
                    Text("Termine in der Farbe eines Projekts landen in dessen Zeitplan und beim Einfügen im Projekt.")
                        .font(.ui(12)).foregroundStyle(Theme.mutedText).padding(.horizontal, 10).padding(.top, Theme.xs)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel("So geht's")
                    Text("Termin anklicken, ⌘C, dann im Board ⌘V: Der Termin wird zur Aufgabe mit Datum, Uhrzeit, Ort und Beschreibung. Verschiebst du ihn in Google, wandert die Aufgabe mit.")
                        .font(.ui(12)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
            }
            .padding(.horizontal, Theme.m)
            .padding(.vertical, Theme.m)
        }
        .scrollIndicators(.never)
    }
}

/// The same items as `GoogleColorMenu`, for use inside another Menu.
struct GoogleColorMenuItems: View {
    @Environment(AppStore.self) private var store
    let project: Project
    var body: some View {
        Button("Keine") { store.setProjectGoogleColor(project.id, nil) }
        ForEach([store.data.namedColors, store.data.otherColors].filter { !$0.isEmpty }, id: \.self) { group in
            Divider()
            ForEach(group) { c in
                let name = store.data.colorName(c.id)
                Button { store.setProjectGoogleColor(project.id, c.id) } label: {
                    if project.googleColorID == c.id { Label(name, systemImage: "checkmark") } else { Text(name) }
                }
            }
        }
    }
}

/// Small month grid; clicking a day shows its week.
struct MiniMonth: View {
    @Environment(AppStore.self) private var store
    @ViewState private var month = Date()

    var body: some View {
        let start = Cal.shared.dateInterval(of: .month, for: month)?.start ?? month
        let gridStart = Cal.week(containing: start).start
        let cells = (0..<42).map { Cal.add(days: $0, to: gridStart) }
        VStack(spacing: 6) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year())).font(.ui(13, .semibold))
                Spacer()
                Button { month = Cal.shared.date(byAdding: .month, value: -1, to: month) ?? month } label: { Image(systemName: "chevron.left") }
                Button { month = Cal.shared.date(byAdding: .month, value: 1, to: month) ?? month } label: { Image(systemName: "chevron.right") }
            }
            .buttonStyle(GhostButtonStyle(padding: 4)).font(.system(size: 11, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                ForEach(["M", "D", "M", "D", "F", "S", "S"].indices, id: \.self) { i in
                    Text(["M", "D", "M", "D", "F", "S", "S"][i]).font(.ui(10, .medium)).foregroundStyle(Theme.mutedText)
                }
                ForEach(cells, id: \.self) { d in
                    let inMonth = Cal.shared.isDate(d, equalTo: month, toGranularity: .month)
                    let inWeek = store.calendarMode == .day ? d == Cal.day(store.calendarDay) : Cal.week(containing: d).start == store.calendarWeek
                    let today = Cal.shared.isDateInToday(d)
                    let hasEvents = store.planner.events(on: d).isEmpty == false
                    Button { store.calendarWeek = Cal.week(containing: d).start; store.calendarDay = d } label: {
                        Text(d.formatted(.dateTime.day())).font(.ui(11, today ? .semibold : .regular)).monospacedDigit()
                            .foregroundStyle(today ? Theme.onAccent : inMonth ? Theme.foreground : Theme.mutedText.opacity(0.6))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(today ? Theme.accent : .clear))
                            .overlay(alignment: .bottom) {
                                if hasEvents && !today { Circle().fill(Theme.mutedText).frame(width: 3, height: 3).offset(y: 1) }
                            }
                            .frame(maxWidth: .infinity)
                            .background(inWeek ? Theme.fill : .clear)
                    }
                    .buttonStyle(.plain)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(Theme.s)
        .onAppear { month = store.calendarWeek }
    }
}
