import SwiftUI
import OrgizeCore

/// All projects at once: project cards, then one big cluster of every task and how they connect.
struct OverviewView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("cluster.today") private var todayOnly = false

    var body: some View {
        let planner = store.planner
        let running = planner.runningToday
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.l) {
                PageHeader(title: "Übersicht",
                           subtitle: "\(store.data.projects.count) Projekte · \(store.data.tasks.filter { !$0.isDone }.count) offen · \(running.count) laufen heute parallel") {
                    SegmentedTabs(items: [(false, "Alle Aufgaben"), (true, "Läuft heute")], selection: $todayOnly, fill: false)
                        .fixedSize()
                }
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.m) {
                        ForEach(Array(store.data.projects.enumerated()), id: \.element.id) { i, p in
                            ProjectCard(project: p, planner: planner, running: running.filter { $0.projectID == p.id }.count)
                                .appear(i)
                        }
                        Button { store.addProject() } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "plus").font(.system(size: 16, weight: .medium))
                                Text("Neues Projekt").font(.ui(13, .medium))
                            }
                            .foregroundStyle(Theme.mutedText)
                            .frame(width: 150, height: 112)
                            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                                .strokeBorder(Theme.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverLift()
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }
                .scrollIndicators(.never)
            }
            .padding(.horizontal, Theme.xl)
            .padding(.top, Theme.xl)
            .padding(.bottom, Theme.l)

            ClusterView(todayOnly: todayOnly)
                .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
        }
    }
}

struct ProjectCard: View {
    @Environment(AppStore.self) private var store
    let project: Project
    let planner: Planner
    let running: Int

    var body: some View {
        let tasks = store.data.tasks.filter { $0.projectID == project.id }
        let done = tasks.filter(\.isDone).count
        let color = Color(hex: project.colorHex)
        let next = tasks.filter { !$0.isDone }.compactMap { $0.interval?.end }.filter { $0 >= Cal.day(Date()) }.min()
        Button { store.openProject(project.id) } label: {
            VStack(alignment: .leading, spacing: Theme.s) {
                HStack(spacing: Theme.s) {
                    ProjectDot(color: color, size: 12)
                    Text(project.name).font(.ui(14, .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if running > 0 {
                        HStack(spacing: 4) {
                            Circle().fill(Theme.green).frame(width: 6, height: 6)
                            Text("\(running)").font(.ui(12, .medium)).monospacedDigit()
                        }
                        .help("\(running) laufen heute")
                    }
                }
                Text("\(tasks.count - done) offen · \(done) erledigt").font(.ui(12)).foregroundStyle(Theme.mutedText)
                ProgressLine(done: done, total: tasks.count, color: color, height: 4)
                Text(next.map { "Nächste Frist \(Fmt.dayMonth.string(from: $0))" } ?? "Keine Frist")
                    .font(.ui(12)).foregroundStyle(Theme.mutedText)
            }
            .padding(Theme.m + 2)
            .frame(width: 220, height: 112, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardColor))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverLift()
        .contextMenu {
            Button("Öffnen") { store.openProject(project.id) }
            Divider()
            Button("Projekt löschen", role: .destructive) { store.deleteProject(project.id) }
        }
    }
}

// MARK: - Cluster

/// Every task as a dot, coloured by project. Lines: grey = subtask, coloured = dependency,
/// dashed orange = dependency across projects. Hover shows a task and its neighbours.
struct ClusterView: View {
    @Environment(AppStore.self) private var store
    let todayOnly: Bool

    @ViewState private var positions: [UUID: CGPoint] = [:]
    @ViewState private var offset: CGSize = .zero
    @ViewState private var zoom: CGFloat = 1
    @ViewState private var panStart: CGSize?
    @ViewState private var zoomStart: CGFloat?
    @ViewState private var hover: UUID?
    @ViewState private var hoverPoint: CGPoint = .zero
    @ViewState private var size: CGSize = .zero
    @ViewState private var computing = false

    init(todayOnly: Bool, preset: [UUID: CGPoint]? = nil, presetSize: CGSize? = nil) {
        self.todayOnly = todayOnly
        if let preset, let presetSize {
            _positions = State(initialValue: preset)
            _size = State(initialValue: presetSize)
            let f = Self.fitting(preset, in: presetSize)
            _zoom = State(initialValue: f.zoom)
            _offset = State(initialValue: f.offset)
        }
    }

    static func fitting(_ positions: [UUID: CGPoint], in size: CGSize) -> (zoom: CGFloat, offset: CGSize) {
        var r = CGRect.null
        for p in positions.values { r = r.union(CGRect(x: p.x, y: p.y, width: 1, height: 1)) }
        r = r.insetBy(dx: -110, dy: -120)
        let z = max(0.25, min(1.6, min(size.width / r.width, size.height / r.height)))
        return (z, CGSize(width: (size.width - r.width * z) / 2 - r.minX * z,
                          height: (size.height - r.height * z) / 2 - r.minY * z))
    }

    private var signature: Int {
        var h = Hasher()
        for t in store.data.tasks { h.combine(t.id); h.combine(t.parentID); h.combine(t.projectID) }
        for d in store.data.dependencies { h.combine(d.from); h.combine(d.to) }
        h.combine(store.data.projects.map(\.id))
        return h.finalize()
    }

    var body: some View {
        let planner = store.planner
        let running = Set(planner.runningToday.map(\.id))
        let projectIndex = Dictionary(uniqueKeysWithValues: store.data.projects.enumerated().map { ($1.id, $0) })
        let colors = Dictionary(uniqueKeysWithValues: store.data.projects.map { ($0.id, Color(hex: $0.colorHex)) })
        let neighbours = hover.map { neighbourSet(of: $0) } ?? []

        Canvas { ctx, sz in
            draw(ctx, sz, planner: planner, running: running, colors: colors, neighbours: neighbours)
        }
        .background(DotGrid(offset: offset, zoom: zoom))
        .overlay(alignment: .topLeading) {
            if let id = hover, let t = store.task(id) {
                ClusterTip(task: t, project: store.project(t.projectID), planner: planner)
                    .offset(x: min(hoverPoint.x + 14, max(0, size.width - 260)), y: hoverPoint.y + 14)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomLeading) { legend.padding(Theme.l) }
        .overlay(alignment: .bottomTrailing) { controls.padding(Theme.l) }
        .overlay {
            if computing && positions.isEmpty { ProgressView().controlSize(.small) }
            if store.data.tasks.isEmpty {
                EmptyState(symbol: "circle.hexagongrid", title: "Noch keine Aufgaben",
                           text: "Lege ein Projekt an und füge Aufgaben hinzu. Hier siehst du dann alle Projekte als Cluster.") { EmptyView() }
            }
        }
        .contentShape(Rectangle())
        .onGeometryChange(for: CGSize.self) { $0.size } action: { s in
            let first = size == .zero
            size = s
            if first { fit(animated: false) }
        }
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if panStart == nil { panStart = offset }
                    offset = CGSize(width: panStart!.width + v.translation.width, height: panStart!.height + v.translation.height)
                }
                .onEnded { _ in panStart = nil }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { v in
                    if zoomStart == nil { zoomStart = zoom }
                    zoom(to: zoomStart! * v.magnification, around: CGPoint(x: size.width / 2, y: size.height / 2))
                }
                .onEnded { _ in zoomStart = nil }
        )
        .onTapGesture { p in
            if let id = nearest(to: p) { open(id) }
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                hoverPoint = p
                let id = nearest(to: p)
                if id != hover { withAnimation(Theme.quick) { hover = id } }
            case .ended:
                withAnimation(Theme.quick) { hover = nil }
            }
        }
        .task(id: signature) { await relayout(projectIndex: projectIndex) }
        .clipped()
    }

    // MARK: Drawing

    private func screen(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * zoom + offset.width, y: p.y * zoom + offset.height)
    }

    private func draw(_ ctx: GraphicsContext, _ sz: CGSize, planner: Planner, running: Set<UUID>,
                      colors: [UUID: Color], neighbours: Set<UUID>) {
        let tasks = store.data.tasks
        func dimmed(_ id: UUID) -> Bool {
            if hover != nil { return !neighbours.contains(id) }
            if todayOnly { return !running.contains(id) }
            return false
        }

        // Project halos
        for p in store.data.projects {
            let pts = tasks.filter { $0.projectID == p.id }.compactMap { positions[$0.id] }
            guard !pts.isEmpty else { continue }
            let cx = pts.map(\.x).reduce(0, +) / Double(pts.count)
            let cy = pts.map(\.y).reduce(0, +) / Double(pts.count)
            let r = (pts.map { hypot($0.x - cx, $0.y - cy) }.max() ?? 0) + 34
            let c = screen(CGPoint(x: cx, y: cy))
            let rr = r * zoom
            let color = colors[p.id] ?? .gray
            let circle = Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2))
            ctx.fill(circle, with: .color(color.opacity(0.05)))
            ctx.stroke(circle, with: .color(color.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
            ctx.draw(Text(p.name).font(.ui(13, .semibold)).foregroundStyle(color),
                     at: CGPoint(x: c.x, y: c.y - rr - 10))
        }

        // Subtask links
        for t in tasks {
            guard let pid = t.parentID, let a = positions[pid], let b = positions[t.id] else { continue }
            var path = Path(); path.move(to: screen(a)); path.addLine(to: screen(b))
            let faint = dimmed(t.id) || dimmed(pid)
            ctx.stroke(path, with: .color(Theme.borderStrong.opacity(faint ? 0.3 : 1)), lineWidth: 1)
        }

        // Dependencies
        for d in store.data.dependencies {
            guard let a = positions[d.from], let b = positions[d.to],
                  let ta = planner.byID[d.from], let tb = planner.byID[d.to] else { continue }
            let p1 = screen(a), p2 = screen(b)
            let cross = ta.projectID != tb.projectID
            let faint = dimmed(d.from) || dimmed(d.to)
            var path = Path()
            path.move(to: p1)
            let mid = CGPoint(x: (p1.x + p2.x) / 2 + (p2.y - p1.y) * 0.12, y: (p1.y + p2.y) / 2 - (p2.x - p1.x) * 0.12)
            path.addQuadCurve(to: p2, control: mid)
            let color = cross ? Theme.accent : (colors[ta.projectID ?? UUID()] ?? .gray)
            ctx.stroke(path, with: .color(color.opacity(faint ? 0.15 : 0.75)),
                       style: StrokeStyle(lineWidth: cross ? 1.5 : 1.2, lineCap: .round, dash: cross ? [5, 4] : []))
            if !faint {
                ctx.fill(EdgeLayer.arrowHead(at: p2, from: mid), with: .color(color.opacity(0.8)))
            }
        }

        // Nodes
        for t in tasks {
            guard let w = positions[t.id] else { continue }
            let p = screen(w)
            guard p.x > -40, p.y > -40, p.x < sz.width + 40, p.y < sz.height + 40 else { continue }
            let kids = planner.kids(t.id).count
            let base: CGFloat = t.parentID == nil ? 7 + min(CGFloat(kids), 6) * 0.9 : 4.5
            let r = base * max(0.7, min(zoom, 1.6))
            let color = colors[t.projectID ?? UUID()] ?? .gray
            var layer = ctx
            if dimmed(t.id) { layer.opacity = 0.18 }
            let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
            if t.isDone {
                layer.fill(Path(ellipseIn: rect), with: .color(Theme.cardColor))
                layer.stroke(Path(ellipseIn: rect), with: .color(color.opacity(0.6)), lineWidth: 1.5)
            } else {
                layer.fill(Path(ellipseIn: rect), with: .color(color))
            }
            if running.contains(t.id) && !dimmed(t.id) {
                layer.stroke(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(Theme.green.opacity(0.8)), lineWidth: 1.5)
            }
            if t.id == hover {
                layer.stroke(Path(ellipseIn: rect.insetBy(dx: -3, dy: -3)), with: .color(Theme.foreground), lineWidth: 2)
            }
            if !planner.conflicts(of: t.id).isEmpty {
                layer.fill(Path(ellipseIn: CGRect(x: rect.maxX - 3, y: rect.minY - 3, width: 6, height: 6)), with: .color(Theme.accent))
            }
            let showLabel = (t.parentID == nil && zoom > 0.55) || zoom > 1.3 || neighbours.contains(t.id)
            if showLabel && !t.title.isEmpty {
                layer.draw(Text(t.title).font(.ui(t.parentID == nil ? 12 : 11, t.parentID == nil ? .medium : .regular))
                    .foregroundStyle(t.parentID == nil ? Theme.foreground.opacity(0.85) : Theme.mutedText),
                           at: CGPoint(x: p.x, y: p.y + r + 9))
            }
        }
    }

    // MARK: Interaction

    private func neighbourSet(of id: UUID) -> Set<UUID> {
        var s: Set<UUID> = [id]
        for t in store.data.tasks where t.parentID == id { s.insert(t.id) }
        if let p = store.task(id)?.parentID { s.insert(p) }
        for d in store.data.dependencies where d.from == id || d.to == id { s.insert(d.from); s.insert(d.to) }
        return s
    }

    private func nearest(to p: CGPoint) -> UUID? {
        var best: (UUID, CGFloat)?
        for (id, w) in positions {
            let s = screen(w)
            let d = hypot(s.x - p.x, s.y - p.y)
            if d < 16, d < (best?.1 ?? .infinity) { best = (id, d) }
        }
        return best?.0
    }

    private func open(_ id: UUID) {
        store.selection = id
        store.goToBoard(id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
        }
    }

    private func zoom(to z: CGFloat, around p: CGPoint) {
        let nz = max(0.25, min(3, z))
        let w = CGPoint(x: (p.x - offset.width) / zoom, y: (p.y - offset.height) / zoom)
        zoom = nz
        offset = CGSize(width: p.x - w.x * nz, height: p.y - w.y * nz)
    }

    private func relayout(projectIndex: [UUID: Int]) async {
        computing = true
        let nodes = store.data.tasks.map { ClusterLayout.Node(id: $0.id, group: projectIndex[$0.projectID ?? UUID()] ?? 0) }
        var edges = store.data.tasks.compactMap { t in t.parentID.map { ($0, t.id) } }
        edges += store.data.dependencies.map { ($0.from, $0.to) }
        let groups = max(1, projectIndex.count)
        let sendableEdges = edges
        let result = await Task.detached(priority: .userInitiated) {
            ClusterLayout.layout(nodes: nodes, edges: sendableEdges, groups: groups)
        }.value
        guard !Task.isCancelled else { return }
        let firstLayout = positions.isEmpty
        withAnimation(.spring(duration: 0.6, bounce: 0.1)) {
            positions = result.mapValues { CGPoint(x: $0.x, y: $0.y) }
        }
        computing = false
        if firstLayout { fit(animated: false) }
    }

    private func fit(animated: Bool) {
        guard !positions.isEmpty, size.width > 0 else { return }
        let f = Self.fitting(positions, in: size)
        let apply = {
            zoom = f.zoom
            offset = f.offset
        }
        if animated { withAnimation(.spring(duration: 0.45)) { apply() } } else { apply() }
    }

    private var controls: some View {
        HStack(spacing: 2) {
            Button { zoom(to: zoom / 1.25, around: CGPoint(x: size.width / 2, y: size.height / 2)) } label: { Image(systemName: "minus") }
            Text("\(Int(zoom * 100)) %").monospacedDigit().frame(width: 48)
            Button { zoom(to: zoom * 1.25, around: CGPoint(x: size.width / 2, y: size.height / 2)) } label: { Image(systemName: "plus") }
            Rectangle().fill(Theme.border).frame(width: 1, height: 14)
            Button { fit(animated: true) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Alles zeigen")
        }
        .buttonStyle(GhostButtonStyle(padding: 8))
        .font(.ui(13, .medium))
        .padding(Theme.xs)
        .glassPanel(radius: 10)
    }

    private var legend: some View {
        HStack(spacing: Theme.l) {
            legendItem("Aufgabe") { Circle().fill(Theme.mutedText).frame(width: 10, height: 10) }
            legendItem("Subtask") { Circle().fill(Theme.mutedText).frame(width: 6, height: 6) }
            legendItem("Abhängigkeit") { Rectangle().fill(Theme.mutedText).frame(width: 16, height: 1.5) }
            legendItem("über Projekte") {
                Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 16, y: 0)) }
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])).frame(width: 16, height: 1.5)
            }
            legendItem("läuft heute") { Circle().strokeBorder(Theme.green, lineWidth: 1.5).frame(width: 12, height: 12) }
        }
        .font(.ui(12))
        .foregroundStyle(Theme.mutedText)
        .padding(.horizontal, Theme.m)
        .frame(height: 32)
        .glassPanel(radius: 10)
    }

    private func legendItem<V: View>(_ text: String, @ViewBuilder _ icon: () -> V) -> some View {
        HStack(spacing: 6) { icon().frame(width: 16); Text(text) }
    }
}

struct ClusterTip: View {
    let task: TaskItem
    let project: Project?
    let planner: Planner
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let project { ProjectDot(color: Color(hex: project.colorHex), size: 8) }
                Text(project?.name ?? "").font(.ui(11, .medium)).foregroundStyle(Theme.mutedText)
            }
            Text(task.title.isEmpty ? "Ohne Titel" : task.title).font(.ui(14, .semibold)).lineLimit(2)
            HStack(spacing: 6) {
                if let i = task.interval {
                    Badge(text: "\(Fmt.dayMonth.string(from: i.start)) – \(Fmt.dayMonth.string(from: i.end))", systemImage: "calendar")
                }
                if task.isDone { Badge(text: "Erledigt", style: .soft(Theme.green)) }
                let p = planner.progress(of: task.id)
                if p.total > 0 { Badge(text: "\(p.done)/\(p.total)") }
            }
            Text("Klicken öffnet das Board").font(.ui(11)).foregroundStyle(Theme.mutedText)
        }
        .padding(Theme.m)
        .frame(width: 240, alignment: .leading)
        .glassPanel(radius: 10)
    }
}
