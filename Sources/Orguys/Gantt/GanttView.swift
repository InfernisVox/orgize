import SwiftUI
import OrguysCore

/// Timeline ("Zeitplan") in the style of the Figma Gantt reference:
/// level-1 tasks purple, subtasks yellow, milestones as red diamonds,
/// appointments green, reviews orange, deadlines red, weekends and BW holidays shaded.
struct GanttView: View {
    @Environment(AppStore.self) private var store
    /// nil = all projects, grouped and coloured by project.
    var projectID: UUID? = nil
    var onHide: (() -> Void)? = nil

    enum Scale: String, CaseIterable, Identifiable {
        case day = "Tage", week = "Wochen", month = "Monate"
        var id: String { rawValue }
        var dayWidth: CGFloat { switch self { case .day: 36; case .week: 18; case .month: 6 } }
    }

    @AppStorage("gantt.critical") private var showCritical = false
    @AppStorage("gantt.scale") private var scale: Scale = .week
    @ViewState private var collapsed: Set<UUID> = []
    @ViewState private var scroll = GanttScroll()
    @ViewState private var hpos = ScrollPosition(edge: .leading)
    @ViewState private var preview: BarDrag?
    @ViewState private var showLegend = false
    @ViewState private var didInitialScroll = false

    static let rowHeight: CGFloat = 36
    static let headerHeight: CGFloat = 44
    static let leftWidth: CGFloat = 272
    @AppStorage("width.ganttTasks") private var storedLeftW: Double = 272
    @ViewState private var dragBase: CGFloat?
    private var leftW: CGFloat { CGFloat(storedLeftW) }

    struct BarDrag: Equatable {
        enum Mode { case move, resizeEnd, create }
        var id: UUID
        var mode: Mode
        var startDay: Int
        var deltaDays: Int
    }

    var body: some View {
        let planner = store.planner
        let range = timeRange(planner)
        let rows = buildRows(planner)
        let dayW = scale.dayWidth
        let totalDays = Cal.days(from: range.start, to: range.end)
        let width = CGFloat(totalDays) * dayW

        VStack(spacing: 0) {
            controls(range: range, dayW: dayW)
            Divider()
            HStack(spacing: 0) {
                HStack {
                    Text("Aufgabe").font(.ui(12, .semibold)).foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, Theme.l)
                .frame(width: leftW, height: Self.headerHeight)
                // Drag the line to widen or narrow the task column; double-click resets it.
                Rectangle().fill(Theme.border).frame(width: 1)
                    .overlay(Color.clear.frame(width: 9).contentShape(Rectangle())
                        .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
                        .gesture(DragGesture(minimumDistance: 1)
                            .onChanged { v in
                                if dragBase == nil { dragBase = leftW }
                                storedLeftW = min(max(Double((dragBase ?? leftW) + v.translation.width), 180), 560)
                            }
                            .onEnded { _ in dragBase = nil })
                        .onTapGesture(count: 2) { storedLeftW = Double(Self.leftWidth) })
                GanttHeader(start: range.start, days: totalDays, dayW: dayW, scroll: scroll)
                    .frame(height: Self.headerHeight)
                    .clipped()
            }
            // The vertical Divider would otherwise grow the row: keep the header hugging its two lines.
            .frame(height: Self.headerHeight)
            Divider()
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    leftColumn(rows, planner: planner)
                        .frame(width: leftW)
                    Divider()
                    ScrollView(.horizontal) {
                        GanttCanvas(rows: rows, planner: planner, start: range.start, days: totalDays, dayW: dayW,
                                    selection: store.selection, preview: preview, projectColors: projectColors, taskColors: taskColors, critical: showCritical ? critical : [])
                            .frame(width: width, height: max(CGFloat(rows.count) * Self.rowHeight, 200))
                            .contentShape(Rectangle())
                            .gesture(barDrag(rows: rows, planner: planner, start: range.start, dayW: dayW))
                            .simultaneousGesture(SpatialTapGesture().onEnded { v in
                                tap(at: v.location, rows: rows, planner: planner, start: range.start, dayW: dayW)
                            })
                    }
                    .scrollPosition($hpos)
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, x in scroll.x = x }
                }
            }
        }
        .background(Theme.surface)
        .onAppear {
            guard !didInitialScroll else { return }
            didInitialScroll = true
            scrollToToday(range: range, dayW: dayW, animated: false)
        }
        .onChange(of: scale) { _, s in scrollToToday(range: range, dayW: s.dayWidth, animated: true) }
    }

    // MARK: Controls

    private func controls(range: (start: Date, end: Date), dayW: CGFloat) -> some View {
        HStack(spacing: Theme.s) {
            Image(systemName: "chart.bar.xaxis").font(.system(size: 13)).foregroundStyle(Theme.mutedText)
            Text("Zeitplan").font(.ui(14, .semibold))
            Text("KW \(Cal.weekNumber(Date()))").font(.ui(13)).foregroundStyle(Theme.mutedText)
            if projectID == nil && !store.data.projects.isEmpty {
                Text("· \(store.planner.runningToday.count) laufen heute parallel")
                    .font(.ui(13)).foregroundStyle(Theme.mutedText)
            }
            Spacer()
            SegmentedTabs(items: Scale.allCases.map { ($0, $0.rawValue) }, selection: $scale, fill: false)
                .fixedSize()
            Button("Heute") { scrollToToday(range: range, dayW: dayW, animated: true) }
                .buttonStyle(OutlineButtonStyle())
            Menu {
                Toggle("Kritischen Pfad zeigen", isOn: $showCritical)
                Divider()
                Button("Plan festhalten") { store.saveBaseline(project: projectID) }
                Button("Plan verwerfen") { store.saveBaseline(project: projectID, clear: true) }.disabled(!hasBaseline)
            } label: { Image(systemName: showCritical || hasBaseline ? "point.topleft.down.to.point.bottomright.curvepath.fill" : "point.topleft.down.to.point.bottomright.curvepath") }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(IconButtonStyle()).fixedSize()
                .help("Kritischer Pfad und Planvergleich").accessibilityLabel("Kritischer Pfad und Planvergleich")
            Button { showLegend.toggle() } label: { Image(systemName: "info") }
                .buttonStyle(IconButtonStyle())
                .help("Legende · Balken ziehen verschiebt, rechte Kante ändert die Dauer").accessibilityLabel("Legende · Balken ziehen verschiebt, rechte Kante ändert die Dauer")
                .popover(isPresented: $showLegend, arrowEdge: .top) { LegendView().padding(Theme.l) }
            if let onHide {
                Button(action: onHide) { Image(systemName: "chevron.down") }
                    .buttonStyle(IconButtonStyle())
                    .help("Zeitplan ausblenden (⌘J)")
            }
        }
        .padding(.horizontal, Theme.l)
        .frame(height: 48)
    }

    private var hasBaseline: Bool {
        store.data.tasks.contains { $0.baselineStart != nil && (projectID == nil || $0.projectID == projectID) }
    }
    /// Per project: every plan has its own end.
    private var critical: Set<UUID> {
        var out: Set<UUID> = []
        for p in Set(store.data.tasks.map(\.projectID)) where projectID == nil || p == projectID {
            var d = AppData()
            d.tasks = store.data.tasks.filter { $0.projectID == p }
            d.dependencies = store.data.dependencies
            out.formUnion(CriticalPath.compute(d))
        }
        return out
    }

    private var taskColors: [UUID: Color] {
        var out: [UUID: Color] = [:]
        for t in store.data.tasks where t.googleColorID != nil || t.parentID != nil {
            // Only own or parent colours here; plain project colours stay with `projectColors`.
            var cur: TaskItem? = t
            var n = 0
            while let c = cur, n < 20 {
                if let id = c.googleColorID { out[t.id] = Color(hex: GoogleEventColor.byID(id).hex); break }
                cur = c.parentID.flatMap { p in store.task(p) }; n += 1
            }
        }
        return out
    }

    private var projectColors: [UUID: Color]? {
        guard projectID == nil else { return nil }
        return Dictionary(uniqueKeysWithValues: store.data.projects.map { ($0.id, Color(hex: $0.colorHex)) })
    }

    private func scrollToToday(range: (start: Date, end: Date), dayW: CGFloat, animated: Bool) {
        let x = max(0, CGFloat(Cal.days(from: range.start, to: Date()) - 5) * dayW)
        if animated {
            withAnimation(.spring(duration: 0.4)) { hpos.scrollTo(x: x) }
        } else {
            hpos.scrollTo(x: x)
        }
    }

    // MARK: Rows

    enum Row: Identifiable {
        case section(String)
        case project(Project, open: Int)
        case task(TaskItem, depth: Int, hasChildren: Bool)
        case event(CalendarEvent)

        var id: String {
            switch self {
            case .section(let s): "s-\(s)"
            case .project(let p, _): "p-\(p.id)"
            case .task(let t, _, _): t.id.uuidString
            case .event(let e): "e-\(e.id)"
            }
        }
    }

    private func buildRows(_ planner: Planner) -> [Row] {
        var rows: [Row] = []
        func walk(_ t: TaskItem, depth: Int) {
            let kids = planner.kids(t.id)
            rows.append(.task(t, depth: depth, hasChildren: !kids.isEmpty))
            if !collapsed.contains(t.id) { kids.forEach { walk($0, depth: depth + 1) } }
        }
        // Calendar events appear only when picked in the calendar („Im Gantt zeigen“). Those already turned
        // into tasks show as the task; the rest go to the project whose colour they carry, or to "Kalender".
        let linked = Set(planner.data.tasks.compactMap(\.sourceEventID))
        let picked = Set(planner.data.ganttEventIDs)
        let events = planner.data.events
            .filter { picked.contains($0.id) && !$0.isFromOrgize && !linked.contains($0.id) }
            .sorted { $0.start < $1.start }
        let byProject = Dictionary(grouping: events) { planner.data.project(forEvent: $0)?.id }
        if let projectID {
            planner.roots.filter { $0.projectID == projectID }.forEach { walk($0, depth: 0) }
            if let own = byProject[projectID], !own.isEmpty {
                rows.append(.section("Termine aus dem Kalender"))
                rows += own.map(Row.event)
            }
            return rows
        }
        if let loose = byProject[nil], !loose.isEmpty {
            rows.append(.section("Kalender"))
            rows += loose.map(Row.event)
        }
        for p in store.data.projects {
            let roots = planner.roots.filter { $0.projectID == p.id }
            rows.append(.project(p, open: store.data.tasks.filter { $0.projectID == p.id && !$0.isDone }.count))
            if !collapsed.contains(p.id) {
                roots.forEach { walk($0, depth: 0) }
                rows += (byProject[p.id] ?? []).map(Row.event)
            }
        }
        return rows
    }

    private func timeRange(_ planner: Planner) -> (start: Date, end: Date) {
        let today = Cal.day(Date())
        var lo = Cal.add(days: -21, to: today), hi = Cal.add(days: 120, to: today)
        for t in planner.data.tasks where projectID == nil || t.projectID == projectID {
            if let i = t.interval { lo = min(lo, Cal.add(days: -14, to: i.start)); hi = max(hi, Cal.add(days: 30, to: i.end)) }
        }
        let picked = Set(planner.data.ganttEventIDs)
        for e in planner.data.events where picked.contains(e.id) { lo = min(lo, Cal.day(e.start)); hi = max(hi, Cal.add(days: 7, to: e.end)) }
        return (Cal.week(containing: lo).start, Cal.week(containing: hi).end)
    }

    // MARK: Left column

    private func leftColumn(_ rows: [Row], planner: Planner) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(rows) { row in
                Group {
                    switch row {
                    case .section(let title):
                        HStack {
                            SectionLabel(title)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                    case .project(let p, let open):
                        Button {
                            withAnimation(Theme.snappy) {
                                if collapsed.contains(p.id) { collapsed.remove(p.id) } else { collapsed.insert(p.id) }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .rotationEffect(.degrees(collapsed.contains(p.id) ? 0 : 90))
                                    .foregroundStyle(Theme.mutedText)
                                    .frame(width: 12)
                                ProjectDot(color: Color(hex: p.colorHex))
                                Text(p.name).font(.ui(13, .semibold)).lineLimit(1)
                                Spacer()
                                CountPill(n: open)
                            }
                            .padding(.horizontal, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu { Button("Projekt öffnen") { store.openProject(p.id) } }
                    case .event(let e):
                        HStack(spacing: 8) {
                            Circle().fill(Palette.appointment).frame(width: 8, height: 8)
                            Text(e.title).font(.ui(13)).lineLimit(1)
                            Spacer()
                            Text(e.isAllDay ? Fmt.dayMonth.string(from: e.start) : "\(Fmt.weekdayDay.string(from: e.start)) \(Fmt.time.string(from: e.start))")
                                .font(.ui(12)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .padding(.leading, 30).padding(.trailing, 12)
                    case .task(let t, let depth, let hasChildren):
                        taskRowLabel(t, depth: depth, hasChildren: hasChildren, planner: planner)
                    }
                }
                .frame(height: Self.rowHeight)
                .background(isSelected(row) ? Theme.accent.opacity(0.10) : .clear)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.border.opacity(0.5)).frame(height: 0.5) }
            }
        }
    }

    private func isSelected(_ row: Row) -> Bool {
        if case .task(let t, _, _) = row { return t.id == store.selection }
        return false
    }

    private func taskRowLabel(_ t: TaskItem, depth: Int, hasChildren: Bool, planner: Planner) -> some View {
        HStack(spacing: 6) {
            Group {
                if hasChildren {
                    Button {
                        withAnimation(.spring(duration: 0.25)) {
                            if collapsed.contains(t.id) { collapsed.remove(t.id) } else { collapsed.insert(t.id) }
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.ui(10, .bold))
                            .rotationEffect(.degrees(collapsed.contains(t.id) ? 0 : 90))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear
                }
            }
            .frame(width: 12)
            KindGlyph(kind: t.kind, color: t.accent(in: planner), size: 9)
            Text(t.title.isEmpty ? "Ohne Titel" : t.title)
                .font(.system(size: 13, weight: depth == 0 ? .semibold : .regular))
                .strikethrough(t.isDone, color: .secondary)
                .foregroundStyle(t.isDone ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if t.priority == .urgent {
                Image(systemName: "flame.fill").font(.ui(10)).foregroundStyle(Palette.priority[.urgent]!)
            }
            AvatarStack(t.people.compactMap(planner.person), size: 16, max: 3)
        }
        .padding(.leading, 10 + CGFloat(depth) * 16)
        .padding(.trailing, 10)
        .contentShape(Rectangle())
        .onTapGesture { store.selection = t.id }
        .contextMenu { NodeContextMenu(task: t, onAddSubtask: {
            store.addTask(at: Point(x: t.position.x, y: t.position.y + 180), parent: t.id)
        }) }
    }

    // MARK: Interaction

    private func row(at y: CGFloat, _ rows: [Row]) -> Row? {
        let i = Int(y / Self.rowHeight)
        return rows.indices.contains(i) ? rows[i] : nil
    }

    private func barRect(_ t: TaskItem, planner: Planner, start: Date, dayW: CGFloat) -> CGRect? {
        guard let i = t.interval ?? (planner.kids(t.id).isEmpty ? nil : planner.span(of: t.id)) else { return nil }
        let x0 = CGFloat(Cal.days(from: start, to: i.start)) * dayW
        let x1 = CGFloat(Cal.days(from: start, to: i.end) + 1) * dayW
        if t.kind.isMarker { return CGRect(x: x0 + dayW / 2 - 10, y: 0, width: 20, height: 1) }
        return CGRect(x: x0, y: 0, width: max(x1 - x0, 4), height: 1)
    }

    private func tap(at p: CGPoint, rows: [Row], planner: Planner, start: Date, dayW: CGFloat) {
        guard let r = row(at: p.y, rows) else { return }
        if case .task(let t, _, _) = r { store.selection = t.id }
    }

    private func barDrag(rows: [Row], planner: Planner, start: Date, dayW: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { v in
                if preview == nil {
                    guard let r = row(at: v.startLocation.y, rows), case .task(let t, _, _) = r else { return }
                    let day = Int(floor(v.startLocation.x / dayW))
                    if let rect = barRect(t, planner: planner, start: start, dayW: dayW),
                       v.startLocation.x >= rect.minX - 4, v.startLocation.x <= rect.maxX + 4 {
                        let nearEnd = !t.kind.isMarker && t.interval != nil && v.startLocation.x > rect.maxX - 8
                        preview = BarDrag(id: t.id, mode: nearEnd ? .resizeEnd : .move, startDay: day, deltaDays: 0)
                    } else if t.interval == nil {
                        preview = BarDrag(id: t.id, mode: .create, startDay: day, deltaDays: 0)
                    } else {
                        return
                    }
                    store.selection = t.id
                }
                preview?.deltaDays = Int((v.translation.width / dayW).rounded())
            }
            .onEnded { _ in
                guard let p = preview else { return }
                preview = nil
                apply(p, planner: planner, start: start)
            }
    }

    private func apply(_ p: BarDrag, planner: Planner, start: Date) {
        switch p.mode {
        case .create:
            let a = Cal.add(days: min(p.startDay, p.startDay + p.deltaDays), to: start)
            let b = Cal.add(days: max(p.startDay, p.startDay + p.deltaDays), to: start)
            store.edit(p.id, "Zeitraum") { t in t.start = a; t.end = t.kind.isMarker ? a : b }
        case .resizeEnd:
            guard p.deltaDays != 0 else { return }
            store.edit(p.id, "Dauer") { t in
                guard let i = t.interval else { return }
                t.end = max(i.start, Cal.add(days: p.deltaDays, to: i.end))
            }
        case .move:
            guard p.deltaDays != 0 else { return }
            // Moving a parent moves its whole subtree.
            let ids = [p.id] + planner.descendants(of: p.id).map(\.id)
            store.edit(p.id, "Verschieben") { _ in }
            for id in ids {
                store.update(id) { t in
                    if let s = t.start { t.start = Cal.add(days: p.deltaDays, to: s) }
                    if let e = t.end { t.end = Cal.add(days: p.deltaDays, to: e) }
                }
            }
        }
    }
}

// MARK: - Header

/// How far the bars are scrolled. Only the header reads it, so scrolling does not rebuild the whole plan.
@MainActor @Observable
final class GanttScroll { var x: CGFloat = 0 }

struct GanttHeader: View {
    let start: Date
    let days: Int
    let dayW: CGFloat
    let scroll: GanttScroll
    private var scrollX: CGFloat { scroll.x }

    var body: some View {
        let scrollX = scroll.x
        Canvas { ctx, size in
            ctx.translateBy(x: -scrollX, y: 0)
            let first = max(0, Int(scrollX / dayW) - 1)
            let last = min(days, Int((scrollX + size.width) / dayW) + 2)
            let cal = Cal.shared
            let todayIndex = Cal.days(from: start, to: Date())
            guard first < last else { return }

            // Month labels (top line)
            var monthStart = first
            for i in first...last {
                let d = Cal.add(days: i, to: start)
                let isNewMonth = cal.component(.day, from: d) == 1
                if (isNewMonth && i > first) || i == last {
                    drawMonth(ctx, from: monthStart, to: i)
                    monthStart = i
                }
            }
            ctx.fill(Path(CGRect(x: CGFloat(first) * dayW, y: 22, width: CGFloat(last - first) * dayW, height: 0.5)),
                     with: .color(Theme.border))

            // Day / week line
            for i in first..<last {
                let d = Cal.add(days: i, to: start)
                let x = CGFloat(i) * dayW
                if Cal.isWeekend(d) || Holidays.name(for: d) != nil {
                    ctx.fill(Path(CGRect(x: x, y: 22, width: dayW, height: size.height - 22)),
                             with: .color(Holidays.name(for: d) != nil ? Palette.holiday : Palette.weekendHeader))
                }
                if dayW >= 18 {
                    let isToday = i == todayIndex
                    // Only the number; Saturday/Sunday are recognisable by their lighter column.
                    let label = "\(cal.component(.day, from: d))"
                    if isToday {
                        ctx.fill(Path(roundedRect: CGRect(x: x + 2, y: 26, width: dayW - 4, height: 16), cornerRadius: 4),
                                 with: .color(Palette.today))
                    }
                    ctx.draw(Text(label).font(.system(size: 11, weight: isToday ? .bold : .regular))
                                .foregroundStyle(isToday ? Theme.beige : Color.secondary),
                             at: CGPoint(x: x + dayW / 2, y: 34))
                } else if cal.component(.weekday, from: d) == 2 {
                    ctx.draw(Text("KW \(Cal.weekNumber(d))").font(.ui(10)).foregroundStyle(.secondary),
                             at: CGPoint(x: x + 3, y: 34), anchor: .leading)
                    ctx.fill(Path(CGRect(x: x, y: 26, width: 0.5, height: 16)), with: .color(Theme.border))
                }
            }
            if todayIndex >= first && todayIndex < last && dayW < 18 {
                let x = CGFloat(todayIndex) * dayW + dayW / 2
                ctx.fill(Path(ellipseIn: CGRect(x: x - 3, y: 39, width: 6, height: 6)), with: .color(Palette.today))
            }
        }
    }

    private func drawMonth(_ ctx: GraphicsContext, from a: Int, to b: Int) {
        let d = Cal.add(days: a, to: start)
        let x = CGFloat(a) * dayW
        ctx.fill(Path(CGRect(x: x, y: 4, width: 0.5, height: 14)), with: .color(Theme.borderStrong))
        let w = CGFloat(b - a) * dayW
        guard w > 40 else { return }
        ctx.draw(Text(Fmt.monthYear.string(from: d)).font(.ui(12, .semibold)),
                 at: CGPoint(x: max(x + 8, scrollX + 8), y: 11), anchor: .leading)
    }

}

// MARK: - Body canvas

struct GanttCanvas: View {
    let rows: [GanttView.Row]
    let planner: Planner
    let start: Date
    let days: Int
    let dayW: CGFloat
    let selection: UUID?
    let preview: GanttView.BarDrag?
    /// Overview mode: bars take the project colour.
    var projectColors: [UUID: Color]? = nil
    /// Tasks with their own (or inherited) Google colour.
    var taskColors: [UUID: Color] = [:]
    /// The chain that decides when the project ends.
    var critical: Set<UUID> = []

    var body: some View {
        Canvas { ctx, size in
            let rh = GanttView.rowHeight
            let todayIndex = Cal.days(from: start, to: Date())

            // Day columns
            for i in 0..<days {
                let d = Cal.add(days: i, to: start)
                let x = CGFloat(i) * dayW
                if Holidays.name(for: d) != nil {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: dayW, height: size.height)), with: .color(Palette.holiday))
                } else if Cal.isWeekend(d) {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: dayW, height: size.height)), with: .color(Palette.weekend))
                }
                if dayW >= 18 || Cal.shared.component(.weekday, from: d) == 2 {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 0.5, height: size.height)), with: .color(Theme.border.opacity(0.6)))
                }
            }

            // Phases: tinted band across all rows
            for t in planner.data.tasks where t.kind == .phase && rows.contains(where: { $0.id == t.id.uuidString }) {
                guard let r = rect(for: t) else { continue }
                ctx.fill(Path(CGRect(x: r.minX, y: 0, width: r.width, height: size.height)), with: .color(Palette.phase))
            }

            // Row backgrounds & separators
            var rowIndex: [UUID: Int] = [:]
            for (i, row) in rows.enumerated() {
                let y = CGFloat(i) * rh
                switch row {
                case .section, .project:
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: rh)), with: .color(Theme.muted))
                default: break
                }
                if case .task(let t, _, _) = row {
                    rowIndex[t.id] = i
                    if t.id == selection {
                        ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: rh)), with: .color(Theme.accent.opacity(0.10)))
                    }
                }
                ctx.fill(Path(CGRect(x: 0, y: y + rh - 0.5, width: size.width, height: 0.5)), with: .color(Theme.border.opacity(0.5)))
            }

            // Dependency connectors (end of A -> start of B)
            for d in planner.data.dependencies {
                guard let ia = rowIndex[d.from], let ib = rowIndex[d.to],
                      let a = planner.byID[d.from], let b = planner.byID[d.to],
                      let ra = rect(for: a), let rb = rect(for: b) else { continue }
                let p1 = CGPoint(x: ra.maxX, y: CGFloat(ia) * rh + rh / 2)
                let p2 = CGPoint(x: rb.minX, y: CGFloat(ib) * rh + rh / 2)
                var path = Path()
                path.move(to: p1)
                let midX = max(p1.x + 6, min(p2.x - 6, (p1.x + p2.x) / 2))
                path.addLine(to: CGPoint(x: midX, y: p1.y))
                path.addLine(to: CGPoint(x: midX, y: p2.y))
                path.addLine(to: p2)
                let hot = critical.contains(d.from) && critical.contains(d.to)
                ctx.stroke(path, with: .color(hot ? Theme.red : .primary.opacity(0.28)), style: StrokeStyle(lineWidth: hot ? 2 : 1, lineJoin: .round))
                ctx.fill(EdgeLayer.arrowHead(at: p2, from: CGPoint(x: p2.x - 10, y: p2.y)), with: .color(.primary.opacity(0.35)))
            }

            // Bars & markers
            for (i, row) in rows.enumerated() {
                let midY = CGFloat(i) * rh + rh / 2
                switch row {
                case .section, .project:
                    continue
                case .event(let e):
                    let s = CGFloat(Cal.days(from: start, to: e.start)) * dayW
                    let endDay = e.isAllDay ? Cal.add(days: -1, to: e.end) : e.end
                    let multi = Cal.days(from: e.start, to: endDay) >= 1
                    if multi {
                        let w = CGFloat(Cal.days(from: e.start, to: endDay) + 1) * dayW
                        bar(ctx, CGRect(x: s, y: midY - 9, width: w, height: 18), color: Palette.appointment, label: e.title, labelOn: .black)
                    } else {
                        let c = CGPoint(x: s + dayW / 2, y: midY)
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)), with: .color(Palette.appointment))
                        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)), with: .color(Theme.beige), lineWidth: 1.5)
                        label(ctx, e.title, at: CGPoint(x: c.x + 12, y: midY))
                    }
                case .task(let t, let depth, let hasChildren):
                    // The plan held on to: a thin line below the bar.
                    if let a = t.baselineStart, let b = t.baselineEnd {
                        let x = CGFloat(Cal.days(from: start, to: a)) * dayW
                        let w = CGFloat(Cal.days(from: a, to: b) + 1) * dayW
                        ctx.fill(Path(roundedRect: CGRect(x: x, y: midY + 12, width: w, height: 3), cornerRadius: 1.5), with: .color(Theme.beige.opacity(0.45)))
                    }
                    guard let r = rect(for: t) else { continue }
                    var color = Palette.color(kind: t.kind, depth: depth, hasChildren: hasChildren)
                    if let own = taskColors[t.id], !t.kind.isMarker, t.kind != .deadline {
                        color = depth == 0 ? own : own.opacity(depth == 1 ? 0.75 : 0.55)
                    } else if let pc = projectColors, let pid = t.projectID, let c = pc[pid], !t.kind.isMarker, t.kind != .deadline {
                        color = depth == 0 ? c : c.opacity(depth == 1 ? 0.7 : 0.5)
                    }
                    var layer = ctx
                    if t.isDone { layer.opacity = 0.45 }
                    if t.kind.isMarker {
                        let c = CGPoint(x: r.minX + dayW / 2, y: midY)
                        let d = CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18)
                        layer.fill(Diamond().path(in: d), with: .color(color))
                        layer.stroke(Diamond().path(in: d), with: .color(Theme.beige), lineWidth: 1.5)
                        label(layer, t.title, at: CGPoint(x: c.x + 14, y: midY))
                    } else if t.kind == .appointment, let iv = t.interval, Cal.days(from: iv.start, to: iv.end) == 0 {
                        let c = CGPoint(x: r.minX + dayW / 2, y: midY)
                        layer.fill(Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)), with: .color(color))
                        label(layer, t.title, at: CGPoint(x: c.x + 12, y: midY))
                    } else if t.kind == .phase {
                        bar(layer, CGRect(x: r.minX, y: midY - 7, width: r.width, height: 14), color: color.opacity(0.7), label: t.title, labelOn: .black)
                    } else {
                        let h: CGFloat = (depth == 0 && hasChildren && t.kind == .task) ? 12 : (depth >= 2 ? 14 : 18)
                        let rr = CGRect(x: r.minX, y: midY - h / 2, width: r.width, height: h)
                        let textColor: Color = (depth == 0 && hasChildren && t.kind == .task) || t.kind == .deadline || (projectColors != nil && depth == 0) ? Theme.beige : .black
                        bar(layer, rr, color: color, label: h >= 14 ? t.title : nil, labelOn: textColor,
                            gloss: depth == 0 && hasChildren)
                        if h < 14 { label(layer, t.title, at: CGPoint(x: rr.maxX + 6, y: midY)) }
                        if !planner.conflicts(of: t.id).isEmpty {
                            ctx.stroke(Path(roundedRect: rr.insetBy(dx: -2, dy: -2), cornerRadius: 6),
                                       with: .color(Theme.conflict), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                            ctx.draw(Text(Image(systemName: "exclamationmark.triangle.fill")).font(.ui(11)).foregroundStyle(Theme.conflict),
                                     at: CGPoint(x: rr.minX - 9, y: midY))
                        }
                        if critical.contains(t.id) {
                            ctx.stroke(Path(roundedRect: rr.insetBy(dx: -1, dy: -1), cornerRadius: 6), with: .color(Theme.red), lineWidth: 2)
                        }
                        if t.isDone {
                            layer.draw(Text(Image(systemName: "checkmark")).font(.ui(10, .bold)),
                                       at: CGPoint(x: rr.maxX + (h < 14 ? -8 : 8), y: midY))
                        }
                        // Resize handle hint on the selected bar
                        if t.id == selection && t.interval != nil {
                            ctx.fill(Path(roundedRect: CGRect(x: rr.maxX - 3, y: midY - 6, width: 2, height: 12), cornerRadius: 1),
                                     with: .color(.primary.opacity(0.5)))
                        }
                    }
                }
            }

            // Today line
            if todayIndex >= 0 && todayIndex < days {
                let x = CGFloat(todayIndex) * dayW + dayW / 2
                ctx.fill(Path(CGRect(x: x - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(Palette.today.opacity(0.8)))
            }
        }
    }

    /// Bar rectangle in canvas coordinates (with drag preview applied).
    private func rect(for t: TaskItem) -> CGRect? {
        var interval = t.interval
        if interval == nil && !planner.kids(t.id).isEmpty { interval = planner.span(of: t.id) }
        var s = interval.map { Cal.days(from: start, to: $0.start) }
        var e = interval.map { Cal.days(from: start, to: $0.end) }
        if let p = preview {
            let movesWithParent = p.mode == .move && (p.id == t.id || planner.isSelfOrDescendant(t.id, of: p.id))
            if movesWithParent, s != nil {
                s! += p.deltaDays; e! += p.deltaDays
            } else if p.id == t.id && p.mode == .resizeEnd, let ss = s, let ee = e {
                e = max(ss, ee + p.deltaDays)
            } else if p.id == t.id && p.mode == .create {
                s = min(p.startDay, p.startDay + p.deltaDays)
                e = t.kind.isMarker ? s : max(p.startDay, p.startDay + p.deltaDays)
            }
        }
        guard let s, let e else { return nil }
        return CGRect(x: CGFloat(s) * dayW, y: 0, width: CGFloat(e - s + 1) * dayW, height: 1)
    }

    private func bar(_ ctx: GraphicsContext, _ r: CGRect, color: Color, label text: String?, labelOn: Color, gloss: Bool = false) {
        let path = Path(roundedRect: r, cornerRadius: min(5, r.height / 2.5))
        ctx.fill(path, with: .color(color))
        if gloss {
            ctx.fill(path, with: .linearGradient(Gradient(colors: [Theme.beige.opacity(0), Theme.beige.opacity(0.3)]),
                                                 startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.maxX, y: r.maxY)))
        }
        if let text, !text.isEmpty {
            let resolved = ctx.resolve(Text(text).font(.ui(12, .medium)).foregroundStyle(labelOn.opacity(0.85)))
            let size = resolved.measure(in: CGSize(width: 1000, height: 20))
            if size.width + 12 <= r.width {
                ctx.draw(resolved, at: CGPoint(x: r.minX + 6, y: r.midY), anchor: .leading)
            } else {
                label(ctx, text, at: CGPoint(x: r.maxX + 6, y: r.midY))
            }
        }
    }

    private func label(_ ctx: GraphicsContext, _ text: String, at p: CGPoint) {
        guard !text.isEmpty else { return }
        ctx.draw(Text(text).font(.ui(12)).foregroundStyle(.secondary), at: p, anchor: .leading)
    }
}

// MARK: - Legend

struct LegendView: View {
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow { swatch(Palette.level1, h: 8); Text("Ebene 1 · Gesamtaufgabe") }
            GridRow { swatch(Palette.level2, h: 12); Text("Ebene 2 · Subtask") }
            GridRow { swatch(Palette.level3, h: 10); Text("Ebene 3 · Subtask") }
            Divider()
            GridRow { swatch(Palette.appointment, h: 12); Text("Termin (mehrtägig)") }
            GridRow { swatch(Palette.review, h: 12); Text("Review") }
            GridRow { swatch(Palette.deadline, h: 12); Text("Abgabe (mehrtägig)") }
            Divider()
            GridRow { KindGlyph(kind: .milestone, color: Palette.deadline, size: 14).frame(width: 34); Text("Meilenstein / Abgabe") }
            GridRow { KindGlyph(kind: .presentation, color: Palette.presentation, size: 14).frame(width: 34); Text("Präsentation") }
            GridRow { KindGlyph(kind: .appointment, color: Palette.appointment, size: 12).frame(width: 34); Text("Termin") }
            Divider()
            GridRow { swatch(Palette.weekend, h: 14, border: true); Text("Wochenende") }
            GridRow { swatch(Palette.holiday, h: 14); Text("Feiertag") }
            GridRow { swatch(Palette.phase, h: 14); Text("Phase") }
            Divider()
            GridRow { RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.red, lineWidth: 2).frame(width: 34, height: 12); Text("Kritischer Pfad: diese Kette bestimmt das Ende") }
            GridRow { swatch(Theme.beige.opacity(0.45), h: 3); Text("Festgehaltener Plan") }
        }
        .font(.ui(13))
    }

    private func swatch(_ c: Color, h: CGFloat, border: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(c)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(border ? Theme.border : .clear))
            .frame(width: 34, height: h)
    }
}
