import SwiftUI
import OrguysCore

/// All projects at once: project cards, and the 3D cluster of every task in a sidebar on the right
/// that can be closed (and reopened from the header).
struct OverviewView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("cluster.today") private var todayOnly = false
    @AppStorage("cluster.sidebar") private var showCluster = true
    /// Previews only: a precomputed cluster layout.
    var clusterPreset: [UUID: Point3]? = nil

    static let sidebarWidth: CGFloat = 340
    static let clusterSize = CGSize(width: 340, height: 380)

    var body: some View {
        let planner = store.planner
        let running = planner.runningToday
        let late = DayPlan.overdue(store.data)
        let overdue = Dictionary(grouping: late.filter { $0.projectID != nil }, by: { $0.projectID! })
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.s) {
                // One line only: the title already stands in the header above, and the timeline leaves little height.
                HStack(spacing: Theme.s) {
                    Text("\(store.data.projects.count) \(store.data.projects.count == 1 ? "Projekt" : "Projekte") · \(store.data.tasks.filter { !$0.isDone }.count) offen")
                        .foregroundStyle(Theme.mutedText)
                    if !late.isEmpty {
                        Label("\(late.count) überfällig", systemImage: "clock.badge.exclamationmark").foregroundStyle(Theme.red)
                    }
                    Spacer(minLength: Theme.s)
                    if !showCluster {
                        Button { withAnimation(Theme.snappy) { showCluster = true } } label: {
                            Label("3D-Cluster", systemImage: "sidebar.right")
                        }
                        .buttonStyle(OutlineButtonStyle(height: 28))
                        .transition(.opacity)
                    }
                }
                .font(Typo.callout).lineLimit(1).frame(height: 28)
                if store.data.projects.isEmpty {
                    EmptyState(symbol: "square.stack.3d.up", title: "Noch keine Projekte",
                               text: "Ein Projekt sammelt Aufgaben, die zusammengehören, mit Fristen, Board und Zeitplan.") {
                        HStack(spacing: Theme.s) {
                            Button("Projekt anlegen") { store.openProject(store.addProject()) }.buttonStyle(PrimaryButtonStyle(height: 32))
                            Button("Aus Vorlage …") { store.sheet = .templates }.buttonStyle(OutlineButtonStyle(height: 32))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else { MaybeScroll(scrolls: clusterPreset == nil) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: Theme.m, alignment: .topLeading)],
                              alignment: .leading, spacing: Theme.m) {
                        ForEach(Array(DayPlan.attentionFirst(store.data.projects, overdue: overdue).enumerated()), id: \.element.id) { i, p in
                            ProjectCard(project: p, running: running.filter { $0.projectID == p.id }.count, overdue: overdue[p.id]?.count ?? 0)
                                .appear(i)
                        }
                        Button { store.addProject() } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "plus").font(.system(size: 16, weight: .medium))
                                Text("Neues Projekt").font(.ui(13, .medium))
                            }
                            .foregroundStyle(Theme.mutedText)
                            .frame(maxWidth: .infinity, minHeight: ProjectCard.height)
                            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                                .strokeBorder(Theme.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverLift()
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } }
            }
            .padding(.horizontal, Theme.xl)
            .padding(.top, Theme.m)
            .padding(.bottom, Theme.s)
            .frame(maxWidth: .infinity, alignment: .leading)

            if showCluster {
                clusterSidebar
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(1)
            }
        }
    }

    /// The 3D cluster as a full-height sidebar: drag to rotate, scroll to zoom, hover for details, ✕ to close.
    private var clusterSidebar: some View {
        let planner = store.planner
        return VStack(alignment: .leading, spacing: Theme.m) {
            HStack(spacing: Theme.s) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("3D-Cluster").font(.ui(15, .semibold))
                    Text("Alle Aufgaben und ihre Abhängigkeiten").font(.ui(12)).foregroundStyle(Theme.mutedText)
                }
                Spacer()
                Button { withAnimation(Theme.snappy) { showCluster = false } } label: {
                    Image(systemName: "sidebar.right").font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(GhostButtonStyle(padding: 6)).foregroundStyle(Theme.mutedText)
                .help("Seitenleiste schließen").accessibilityLabel("3D-Cluster schließen")
            }
            SegmentedTabs(items: [(false, "Alle"), (true, "Heute")], selection: $todayOnly)
            Group {
                if let clusterPreset {
                    ClusterView(todayOnly: todayOnly, compact: true, preset: clusterPreset, presetSize: Self.clusterSize)
                } else {
                    ClusterView(todayOnly: todayOnly, compact: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 260, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.background.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.border))
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            // Projects as legend: colour, name, open tasks.
            VStack(alignment: .leading, spacing: 7) {
                ForEach(store.data.projects) { p in
                    let open = store.data.tasks.filter { $0.projectID == p.id && !$0.isDone }.count
                    HStack(spacing: 8) {
                        Circle().fill(Color(hex: p.colorHex)).frame(width: 8, height: 8)
                        Text(p.name).font(.ui(12.5)).lineLimit(1)
                        Spacer()
                        Text("\(open)").font(.ui(12)).monospacedDigit().foregroundStyle(Theme.mutedText)
                    }
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(p.name), \(open) offen")
                }
                HStack(spacing: 6) {
                    Circle().strokeBorder(Theme.green, lineWidth: 1.5).frame(width: 10, height: 10)
                    Text("läuft heute · \(planner.runningToday.count)").font(.ui(12)).foregroundStyle(Theme.mutedText)
                    Spacer()
                    Text("Ziehen dreht · ⌥ verschiebt").font(.ui(11)).foregroundStyle(Theme.mutedText)
                }
                .padding(.top, 2)
            }
        }
        .padding(Theme.l)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.cardColor)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.border).frame(width: 1) }
        .resizableWidth("cluster", default: Self.sidebarWidth, range: 280...720, edge: .leading)
    }
}

struct ProjectCard: View {
    @Environment(AppStore.self) private var store
    /// Smallest height; the content sets the real one, so nothing touches the edge.
    static let height: CGFloat = 106
    let project: Project
    let running: Int
    let overdue: Int
    @ViewState private var renaming = false
    @ViewState private var draft = ""

    var body: some View {
        let tasks = store.data.tasks.filter { $0.projectID == project.id }
        let done = tasks.filter(\.isDone).count
        let color = Color(hex: project.colorHex)
        let next = tasks.filter { !$0.isDone }.compactMap { $0.interval?.end }.filter { $0 >= Cal.day(Date()) }.min()
        Button { store.openProject(project.id) } label: {
            VStack(alignment: .leading, spacing: Theme.s) {
                HStack(spacing: Theme.s) {
                    ProjectDot(color: color, size: 12)
                    Text(project.name).font(.ui(14, .semibold)).lineLimit(1).help(project.name)
                    Spacer(minLength: 0)
                    if running > 0 {
                        // Same sign and word as the tile "Läuft heute" on the home page.
                        HStack(spacing: 4) {
                            Image(systemName: "play.circle").font(.system(size: 11, weight: .medium))
                            Text("\(running) heute").font(.ui(12)).monospacedDigit()
                        }
                        .foregroundStyle(Theme.mutedText).fixedSize()
                        .help(running == 1 ? "1 Aufgabe läuft heute" : "\(running) Aufgaben laufen heute")
                    }
                }
                Text("\(tasks.count - done) offen · \(done) erledigt").font(.ui(12)).foregroundStyle(Theme.mutedText)
                ProgressLine(done: done, total: tasks.count, color: color, height: 4)
                HStack(spacing: Theme.s) {
                    if overdue > 0 {
                        Label("\(overdue) überfällig", systemImage: "clock.badge.exclamationmark").labelStyle(.titleAndIcon)
                            .font(.ui(12, .medium)).foregroundStyle(Theme.red).fixedSize()
                        Spacer(minLength: 0)
                    }
                    Text(deadline(next)).font(.ui(12)).foregroundStyle(Theme.mutedText)
                }
                .lineLimit(1)
            }
            .padding(Theme.m + 2)
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardColor))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverLift()
        .contextMenu {
            ProjectMenu(project: project) { draft = project.name; renaming = true }
        }
        .alert("Projekt umbenennen", isPresented: $renaming) {
            TextField("Name", text: $draft)
            Button("Umbenennen") {
                let n = draft.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { store.renameProject(project.id, n) }
            }
            Button("Abbrechen", role: .cancel) {}
        }
        .accessibilityLabel([project.name, "\(tasks.count - done) offen", "\(done) erledigt", overdue > 0 ? "\(overdue) überfällig" : nil,
                             running > 0 ? "\(running) laufen heute" : nil, deadline(next)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private func deadline(_ next: Date?) -> String {
        guard let next else { return overdue > 0 ? "" : "Keine Frist" }
        let day = Cal.shared.isDateInToday(next) ? "heute" : Fmt.dayMonth.string(from: next)
        return overdue > 0 ? "Frist \(day)" : "Nächste Frist \(day)"
    }
}

// MARK: - Cluster (3D)

/// Every task as a sphere in 3D space, coloured by project. Lines: grey = subtask, coloured = dependency,
/// dashed orange = dependency across projects. Drag rotates, ⌥-drag pans, pinch / scroll zooms.
/// Slowly spins on its own until the pointer rests on it.
struct ClusterView: View {
    @Environment(AppStore.self) private var store
    let todayOnly: Bool

    @ViewState private var positions: [UUID: Point3] = [:]
    @ViewState private var yaw: Double = -0.6
    @ViewState private var pitch: Double = 0.42
    @ViewState private var zoom: CGFloat = 1
    @ViewState private var pan: CGSize = .zero
    @ViewState private var dragStart: (yaw: Double, pitch: Double, pan: CGSize)?
    @ViewState private var zoomStart: CGFloat?
    @ViewState private var hover: UUID?
    @ViewState private var hoverPoint: CGPoint = .zero
    @ViewState private var size: CGSize = .zero
    @ViewState private var computing = false
    @ViewState private var spinAnchor = Date()
    /// Zoomed or moved by hand: from then on the view no longer fits itself to a new size.
    @ViewState private var adjusted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("cluster.spin") private var spin = true
    private let staticRender: Bool

    /// Radians per second of the idle spin.
    private static let spinSpeed = 0.07

    /// Small card version: no legend, only spin and reset.
    let compact: Bool

    init(todayOnly: Bool, compact: Bool = false, preset: [UUID: Point3]? = nil, presetSize: CGSize? = nil) {
        self.todayOnly = todayOnly
        self.compact = compact
        staticRender = preset != nil
        if let preset, let presetSize {
            _positions = State(initialValue: preset)
            _size = State(initialValue: presetSize)
            _zoom = State(initialValue: Self.fittingZoom(preset, groups: [], in: presetSize))
        }
    }

    // MARK: Camera

    private struct Camera {
        var yaw: Double, pitch: Double, zoom: CGFloat, pan: CGSize, size: CGSize, distance: Double

        /// Screen point, perspective scale (≈1 at the centre plane) and depth (bigger = further away).
        func project(_ p: Point3) -> (CGPoint, CGFloat, Double) {
            let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch)
            let x1 = p.x * cy + p.z * sy
            let z1 = -p.x * sy + p.z * cy
            let y2 = p.y * cp - z1 * sp
            let z2 = p.y * sp + z1 * cp
            let f = CGFloat(distance / max(distance + z2, distance * 0.2))
            return (CGPoint(x: size.width / 2 + pan.width + CGFloat(x1) * f * zoom,
                            y: size.height / 2 + pan.height + CGFloat(y2) * f * zoom), f, z2)
        }
    }

    private static func radius(_ positions: [UUID: Point3]) -> Double {
        max(120, positions.values.map { sqrt($0.x * $0.x + $0.y * $0.y + $0.z * $0.z) }.max() ?? 120)
    }

    /// The zoom at which every task, every project sphere and its name stays inside the view during a whole turn.
    private static func fittingZoom(_ positions: [UUID: Point3], groups: [Halo], in size: CGSize, pitch: Double = 0.42) -> CGFloat {
        let balls = groups.map { ($0.centre, $0.radius) } + positions.values.map { ($0, 12) }
        var w: CGFloat = 1, h: CGFloat = 1
        let distance = radius(positions) * 3.2
        for k in 0..<36 {
            let cam = Camera(yaw: Double(k) / 36 * 2 * .pi, pitch: pitch, zoom: 1, pan: .zero, size: .zero, distance: distance)
            for (c, r) in balls {
                let (p, f, _) = cam.project(c)
                w = max(w, abs(p.x) + CGFloat(r) * f)
                h = max(h, abs(p.y) + CGFloat(r) * f)
            }
        }
        // Names stand above the spheres, the buttons below: a margin for them.
        return max(minZoom, min(1.6, min((size.width / 2 - 10) / w, (size.height / 2 - 28) / h)))
    }
    private static let minZoom: CGFloat = 0.12

    /// Soft sphere around the tasks of one project.
    private struct Halo { let project: Project; let centre: Point3; let radius: Double }

    private func halos() -> [Halo] {
        let members = Dictionary(grouping: store.data.tasks, by: \.projectID)
        return store.data.projects.compactMap { p in
            let pts = (members[p.id] ?? []).compactMap { positions[$0.id] }
            guard !pts.isEmpty else { return nil }
            let n = Double(pts.count)
            let c = Point3(x: pts.map(\.x).reduce(0, +) / n, y: pts.map(\.y).reduce(0, +) / n, z: pts.map(\.z).reduce(0, +) / n)
            return Halo(project: p, centre: c, radius: (pts.map { sqrt(pow($0.x - c.x, 2) + pow($0.y - c.y, 2) + pow($0.z - c.z, 2)) }.max() ?? 0) + 30)
        }
    }

    @ViewState private var resting = false

    private var spinning: Bool { spin && !reduceMotion && !staticRender && hover == nil && dragStart == nil && resting == false }

    private func currentYaw(_ now: Date) -> Double {
        spinning ? yaw + now.timeIntervalSince(spinAnchor) * Self.spinSpeed : yaw
    }

    private func camera(_ now: Date = Date()) -> Camera {
        Camera(yaw: currentYaw(now), pitch: pitch, zoom: zoom, pan: pan, size: size,
               distance: Self.radius(positions) * 3.2)
    }

    /// Bakes the running spin into `yaw` before anything pauses or resumes it.
    private func freeze() {
        yaw = currentYaw(Date())
        spinAnchor = Date()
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
        let spheres = halos()

        // The spin is slow (half a point per frame at most): 20 pictures a second look the same as 30.
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !spinning)) { tl in
            let cam = camera(tl.date)
            Canvas { ctx, sz in
                draw(ctx, sz, cam: cam, planner: planner, running: running, colors: colors, neighbours: neighbours, halos: spheres)
            }
        }
        // The picture as a list for VoiceOver: projects with their open tasks, each opens its board.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("3D-Cluster, \(store.data.projects.count) Projekte, \(store.data.tasks.count) Aufgaben")
        .accessibilityChildren {
            ForEach(store.data.projects) { p in
                Text(p.name).accessibilityAddTraits(.isHeader)
                ForEach(store.data.tasks.filter { $0.projectID == p.id && !$0.isDone && (!todayOnly || running.contains($0.id)) }) { t in
                    Button(t.title.isEmpty ? "Ohne Titel" : t.title) { open(t.id) }
                        .accessibilityValue([running.contains(t.id) ? "läuft heute" : nil, planner.conflicts(of: t.id).isEmpty ? nil : "Terminkonflikt"]
                            .compactMap { $0 }.joined(separator: ", "))
                }
            }
        }
        .background(
            RadialGradient(colors: [Theme.fill.opacity(0.9), Theme.background.opacity(0)],
                           center: .center, startRadius: 0, endRadius: max(size.width, size.height) * 0.6)
        )
        .overlay(alignment: .topLeading) {
            if let id = hover, let t = store.task(id) {
                ClusterTip(task: t, project: store.project(t.projectID), planner: planner)
                    .offset(x: min(hoverPoint.x + 14, max(0, size.width - 260)), y: hoverPoint.y + 14)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomLeading) { if !compact { legend.padding(Theme.l) } }
        .overlay(alignment: .bottomTrailing) { (compact ? AnyView(compactControls) : AnyView(controls)).padding(compact ? Theme.s : Theme.l) }
        .overlay {
            if computing && positions.isEmpty {
                VStack(spacing: Theme.s) {
                    LoadingSpinner(size: 22)
                    Text("Cluster wird berechnet …").font(.ui(12)).foregroundStyle(Theme.mutedText).shimmer()
                }
                .transition(.opacity)
            }
            if store.data.tasks.isEmpty {
                EmptyState(symbol: "circle.hexagongrid", title: "Noch keine Aufgaben",
                           text: "Lege ein Projekt an und füge Aufgaben hinzu. Hier siehst du dann alle Projekte als Cluster.") { EmptyView() }
            }
        }
        // The slow spin is decoration: it stops while nobody looks (other app in front, window covered) or power is low.
        .onChange(of: EnergyMonitor.shared.animate, initial: true) { _, on in
            if !on && !resting { freeze() }
            resting = !on
            if on { spinAnchor = Date() }
        }
        .contentShape(Rectangle())
        .onGeometryChange(for: CGSize.self) { $0.size } action: { s in
            size = s
            if !adjusted { fit(animated: false) }
        }
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if dragStart == nil { freeze(); dragStart = (yaw, pitch, pan) }
                    guard let s = dragStart else { return }
                    if NSEvent.modifierFlags.contains(.option) {
                        adjusted = true
                        pan = CGSize(width: s.pan.width + v.translation.width, height: s.pan.height + v.translation.height)
                    } else {
                        yaw = s.yaw + Double(v.translation.width) * 0.008
                        pitch = max(-1.3, min(1.3, s.pitch + Double(v.translation.height) * 0.006))
                    }
                }
                .onEnded { _ in dragStart = nil; spinAnchor = Date() }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { v in
                    if zoomStart == nil { zoomStart = zoom }
                    adjusted = true
                    zoom = max(Self.minZoom, min(3, zoomStart! * v.magnification))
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
                if id != hover {
                    if hover == nil || id == nil { freeze() }
                    withAnimation(Theme.quick) { hover = id }
                }
            case .ended:
                if hover != nil { freeze() }
                withAnimation(Theme.quick) { hover = nil }
            }
        }
        .task(id: signature) { await relayout(projectIndex: projectIndex) }
        .clipped()
    }

    // MARK: Drawing

    private func draw(_ ctx: GraphicsContext, _ sz: CGSize, cam: Camera, planner: Planner, running: Set<UUID>,
                      colors: [UUID: Color], neighbours: Set<UUID>, halos: [Halo]) {
        let tasks = store.data.tasks
        guard !positions.isEmpty else { return }
        func dimmed(_ id: UUID) -> Bool {
            if hover != nil { return !neighbours.contains(id) }
            if todayOnly { return !running.contains(id) }
            return false
        }
        var proj: [UUID: (p: CGPoint, f: CGFloat, z: Double)] = [:]
        for (id, w) in positions { let r = cam.project(w); proj[id] = (r.0, r.1, r.2) }
        let R = Self.radius(positions)
        /// 1 near the viewer, ~0.35 at the back: simple depth fog.
        func fog(_ z: Double) -> Double { max(0.35, min(1, 0.68 - z / (R * 2.4))) }

        // Floor: concentric rings + spokes below the cluster, in perspective.
        let floorY = (positions.values.map(\.y).max() ?? 0) + 70
        for ring in [0.45, 0.8, 1.15] {
            var path = Path()
            for k in 0...64 {
                let a = Double(k) / 64 * 2 * .pi
                let pt = cam.project(Point3(x: cos(a) * R * ring, y: floorY, z: sin(a) * R * ring)).0
                if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            ctx.stroke(path, with: .color(Theme.borderStrong.opacity(0.55)), lineWidth: 1)
        }
        for k in 0..<12 {
            let a = Double(k) / 12 * 2 * .pi
            var path = Path()
            path.move(to: cam.project(Point3(x: cos(a) * R * 0.2, y: floorY, z: sin(a) * R * 0.2)).0)
            path.addLine(to: cam.project(Point3(x: cos(a) * R * 1.15, y: floorY, z: sin(a) * R * 1.15)).0)
            ctx.stroke(path, with: .color(Theme.border.opacity(0.8)), lineWidth: 1)
        }

        // Project halos: soft spheres and a shadow on the floor. Their names come last, on top of everything.
        var names: [(name: String, color: Color, at: CGPoint)] = []
        for h in halos {
            let p = h.project, c = h.centre, r = h.radius
            let (sc, f, z) = cam.project(c)
            let rr = CGFloat(r) * f * cam.zoom
            let color = colors[p.id] ?? .gray
            // floor shadow
            let shadowC = cam.project(Point3(x: c.x, y: floorY, z: c.z))
            let sw = rr * 1.1, sh = rr * 1.1 * CGFloat(max(0.12, abs(sin(cam.pitch))))
            ctx.fill(Path(ellipseIn: CGRect(x: shadowC.0.x - sw, y: shadowC.0.y - sh, width: sw * 2, height: sh * 2)),
                     with: .color(color.opacity(0.08)))
            let circle = Path(ellipseIn: CGRect(x: sc.x - rr, y: sc.y - rr, width: rr * 2, height: rr * 2))
            ctx.fill(circle, with: .radialGradient(Gradient(colors: [color.opacity(0.10), color.opacity(0.02)]),
                                                   center: CGPoint(x: sc.x - rr * 0.3, y: sc.y - rr * 0.35),
                                                   startRadius: 0, endRadius: rr * 1.3))
            ctx.stroke(circle, with: .color(color.opacity(0.3 * fog(z))), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
            names.append((p.name, color, CGPoint(x: sc.x, y: sc.y - rr - 10)))
        }

        // Edges, far ones first.
        struct Edge { let a: UUID; let b: UUID; let kind: Int } // 0 subtask, 1 dependency
        var edges: [Edge] = tasks.compactMap { t in t.parentID.map { Edge(a: $0, b: t.id, kind: 0) } }
        edges += store.data.dependencies.map { Edge(a: $0.from, b: $0.to, kind: 1) }
        edges.sort { ((proj[$0.a]?.z ?? 0) + (proj[$0.b]?.z ?? 0)) > ((proj[$1.a]?.z ?? 0) + (proj[$1.b]?.z ?? 0)) }
        for e in edges {
            guard let a = proj[e.a], let b = proj[e.b] else { continue }
            let faint = dimmed(e.a) || dimmed(e.b)
            let depth = fog((a.z + b.z) / 2)
            if e.kind == 0 {
                var path = Path(); path.move(to: a.p); path.addLine(to: b.p)
                ctx.stroke(path, with: .color(Theme.mutedText.opacity((faint ? 0.12 : 0.55) * depth)), lineWidth: 1)
            } else {
                guard let ta = planner.byID[e.a], let tb = planner.byID[e.b] else { continue }
                let cross = ta.projectID != tb.projectID
                var path = Path()
                path.move(to: a.p)
                let mid = CGPoint(x: (a.p.x + b.p.x) / 2 + (b.p.y - a.p.y) * 0.12, y: (a.p.y + b.p.y) / 2 - (b.p.x - a.p.x) * 0.12)
                path.addQuadCurve(to: b.p, control: mid)
                let color = cross ? Theme.accent : (colors[ta.projectID ?? UUID()] ?? .gray)
                ctx.stroke(path, with: .color(color.opacity((faint ? 0.12 : 0.8) * depth)),
                           style: StrokeStyle(lineWidth: (cross ? 1.6 : 1.3) * min(1.3, b.f), lineCap: .round, dash: cross ? [5, 4] : []))
                if !faint { ctx.fill(EdgeLayer.arrowHead(at: b.p, from: mid), with: .color(color.opacity(0.85 * depth))) }
            }
        }

        // Nodes as shaded spheres, back to front.
        let order = tasks.compactMap { t in proj[t.id].map { (t, $0) } }.sorted { $0.1.z > $1.1.z }
        for (t, pr) in order {
            let p = pr.p
            guard p.x > -40, p.y > -40, p.x < sz.width + 40, p.y < sz.height + 40 else { continue }
            let kids = planner.kids(t.id).count
            let base: CGFloat = t.parentID == nil ? 7.5 + min(CGFloat(kids), 6) * 0.9 : 4.8
            let r = base * max(0.6, min(cam.zoom, 1.6)) * pr.f
            let color = colors[t.projectID ?? UUID()] ?? .gray
            var layer = ctx
            layer.opacity = (dimmed(t.id) ? 0.16 : 1) * fog(pr.z)
            let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
            if t.isDone {
                layer.fill(Path(ellipseIn: rect), with: .color(Theme.cardColor))
                layer.stroke(Path(ellipseIn: rect), with: .color(color.opacity(0.7)), lineWidth: 1.5)
            } else {
                // Sphere shading: light from the top left.
                layer.fill(Path(ellipseIn: rect), with: .radialGradient(
                    Gradient(colors: [Theme.beige.opacity(0.85), color, color.opacity(0.75)]),
                    center: CGPoint(x: p.x - r * 0.35, y: p.y - r * 0.4), startRadius: 0, endRadius: r * 1.5))
                layer.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.35)))
            }
            if running.contains(t.id) && !dimmed(t.id) {
                layer.stroke(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(Theme.green.opacity(0.85)), lineWidth: 1.5)
            }
            if t.id == hover {
                layer.stroke(Path(ellipseIn: rect.insetBy(dx: -3, dy: -3)), with: .color(Theme.foreground), lineWidth: 2)
            }
            if !planner.conflicts(of: t.id).isEmpty {
                layer.fill(Path(ellipseIn: CGRect(x: rect.maxX - 3, y: rect.minY - 3, width: 6, height: 6)), with: .color(Theme.conflict))
            }
            let near = pr.z < 0
            let showLabel = (t.parentID == nil && cam.zoom > 0.5 && (near || cam.zoom > 0.9)) || cam.zoom * pr.f > 1.4 || neighbours.contains(t.id)
            if showLabel && !t.title.isEmpty {
                // Names stay readable at the back too; only the sphere fades with the distance.
                if !dimmed(t.id) { layer.opacity = max(layer.opacity, 0.85) }
                layer.draw(Text(t.title).font(.ui(t.parentID == nil ? 12 : 11, t.parentID == nil ? .medium : .regular))
                    .foregroundStyle(t.parentID == nil ? Theme.foreground : Theme.mutedText),
                           at: CGPoint(x: p.x, y: p.y + r + 9))
            }
        }

        // Project names on small plates, from top to bottom; one that would cover another moves below it.
        var placed: [CGRect] = []
        for n in names.sorted(by: { $0.at.y < $1.at.y }) {
            let text = ctx.resolve(Text(n.name).font(.ui(12, .semibold)).foregroundStyle(Theme.foreground))
            let t = text.measure(in: CGSize(width: min(180, sz.width - 40), height: 16))
            let w = t.width + 26, h = t.height + 6
            var rect = CGRect(x: max(4, min(sz.width - w - 4, n.at.x - w / 2)), y: max(4, min(sz.height - h - 4, n.at.y - h / 2)), width: w, height: h)
            for other in placed.sorted(by: { $0.minY < $1.minY }) where other.insetBy(dx: -3, dy: -2).intersects(rect) { rect.origin.y = other.maxY + 3 }
            placed.append(rect)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(Theme.cardColor.opacity(0.88)))
            ctx.fill(Path(ellipseIn: CGRect(x: rect.minX + 7, y: rect.midY - 3.5, width: 7, height: 7)), with: .color(n.color))
            ctx.draw(text, in: CGRect(x: rect.minX + 19, y: rect.minY + 3, width: t.width, height: t.height))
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

    /// Nearest node under the pointer; nodes in front win.
    private func nearest(to p: CGPoint) -> UUID? {
        let cam = camera()
        var best: (UUID, Double)?
        for (id, w) in positions {
            let (s, _, z) = cam.project(w)
            let d = hypot(s.x - p.x, s.y - p.y)
            guard d < 16 else { continue }
            let score = Double(d) + z * 0.01
            if score < (best?.1 ?? .infinity) { best = (id, score) }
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
        positions = result
        computing = false
        if firstLayout || !adjusted { fit(animated: false) }
    }

    private func fit(animated: Bool) {
        guard !positions.isEmpty, size.width > 0 else { return }
        let z = Self.fittingZoom(positions, groups: halos(), in: size)
        adjusted = false
        let apply = { zoom = z; pan = .zero }
        if animated { withAnimation(.spring(duration: 0.45)) { apply() } } else { apply() }
    }

    private var controls: some View {
        HStack(spacing: 2) {
            Button { withAnimation(Theme.snappy) { freeze(); spin.toggle() } } label: {
                Image(systemName: spin && !reduceMotion ? "pause.fill" : "rotate.3d")
                    .contentTransition(.symbolEffect(.replace))
            }
            .help(reduceMotion ? "Aus, solange „Bewegung reduzieren“ in macOS an ist" : spin ? "Drehung anhalten" : "Langsam drehen")
            .accessibilityLabel(spin ? "Drehung anhalten" : "Langsam drehen").disabled(reduceMotion)
            Rectangle().fill(Theme.border).frame(width: 1, height: 14)
            Button { adjusted = true; zoom = max(Self.minZoom, zoom / 1.25) } label: { Image(systemName: "minus") }.accessibilityLabel("Verkleinern")
            Text("\(Int(zoom * 100)) %").monospacedDigit().frame(width: 48)
            Button { adjusted = true; zoom = min(3, zoom * 1.25) } label: { Image(systemName: "plus") }.accessibilityLabel("Vergrößern")
            Rectangle().fill(Theme.border).frame(width: 1, height: 14)
            Button {
                freeze()
                withAnimation(.spring(duration: 0.5)) { yaw = -0.6; pitch = 0.42 }
                fit(animated: true)
            } label: { Image(systemName: "scope") }.help("Ansicht zurücksetzen").accessibilityLabel("Ansicht zurücksetzen")
        }
        .buttonStyle(GhostButtonStyle(padding: 8))
        .font(.ui(13, .medium))
        .padding(Theme.xs)
        .glassPanel(radius: 10)
    }

    private var compactControls: some View {
        HStack(spacing: 0) {
            Button { withAnimation(Theme.snappy) { freeze(); spin.toggle() } } label: {
                Image(systemName: spin && !reduceMotion ? "pause.fill" : "rotate.3d").contentTransition(.symbolEffect(.replace))
            }
            .help(reduceMotion ? "Aus, solange „Bewegung reduzieren“ in macOS an ist" : spin ? "Drehung anhalten" : "Langsam drehen")
            .accessibilityLabel(spin ? "Drehung anhalten" : "Langsam drehen").disabled(reduceMotion)
            Button {
                freeze()
                withAnimation(.spring(duration: 0.5)) { yaw = -0.6; pitch = 0.42 }
                fit(animated: true)
            } label: { Image(systemName: "scope") }.help("Ansicht zurücksetzen").accessibilityLabel("Ansicht zurücksetzen")
        }
        .buttonStyle(GhostButtonStyle(padding: 5))
        .font(.ui(11, .medium))
        .padding(2)
        .glassPanel(radius: 8)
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
            Text("Ziehen dreht · ⌥ verschiebt").foregroundStyle(Theme.mutedText.opacity(0.8))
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
