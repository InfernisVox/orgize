import SwiftUI
import OrgizeCore

/// Infinite node board: pan with two fingers, pinch or ⌘-scroll to zoom,
/// double-click to add a node, drag from a node's ports to connect.
struct BoardView: View {
    @Environment(AppStore.self) private var store

    @ViewState private var offset: CGSize = .zero
    @ViewState private var zoom: CGFloat = 1
    @ViewState private var boardSize: CGSize = .zero
    @ViewState private var sizes: [UUID: CGSize] = [:]
    @ViewState private var drag: NodeDrag?
    @ViewState private var link: LinkDrag?
    @ViewState private var panStart: CGSize?
    @ViewState private var input = BoardInput()
    @ViewState private var toast: String?
    @AppStorage("boardHideDone") private var hideDone = false
    @AppStorage("boardSnap") private var snapToGrid = true
    @AppStorage("board.lastProject") private var lastProject = ""
    @FocusState private var boardFocused: Bool

    static let nodeWidth: CGFloat = 264
    static let defaultSize = CGSize(width: nodeWidth, height: 136)

    struct NodeDrag { var ids: [UUID]; var delta: CGSize }
    struct LinkDrag { var source: UUID; var kind: PortKind; var point: CGPoint; var target: UUID? }

    var body: some View {
        let planner = store.planner
        // The base (Color.clear) alone decides the size; the board content is an overlay
        // so node positions can never feed back into window layout.
        Color.clear
            .frame(minWidth: 300, maxWidth: .infinity, minHeight: 300, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    background
                    EdgeLayer(planner: planner, frameOf: screenFrame, link: link)
                        .allowsHitTesting(false)
                    nodes(planner)
                    EdgeLayer(planner: planner, frameOf: screenFrame, link: nil, labelsOnly: true)
                        .allowsHitTesting(false)
                    edgeRemoveButtons(planner)
                }
                .frame(width: boardSize.width, height: boardSize.height, alignment: .topLeading)
            }
            .overlay { overlays }
        .coordinateSpace(.named("board"))
        .clipped()
        .background(WindowReader { input.window = $0 })
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { f in
            input.frameInWindow = f
            if boardSize != f.size { boardSize = f.size }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($boardFocused)
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard let s = store.selection, store.editingTitleID == nil else { return .ignored }
            store.delete(s)
            return .handled
        }
        .onKeyPress(.escape) {
            store.selection = nil
            return .handled
        }
        .onAppear {
            offset = CGSize(width: store.data.viewport.offsetX, height: store.data.viewport.offsetY)
            zoom = max(0.3, min(2, store.data.viewport.zoom))
            input.onPan = { d in offset.width += d.width; offset.height += d.height; persistViewport() }
            input.onZoom = { f, p in zoom(by: f, at: p) }
            input.start()
            boardFocused = true
            // Opening another project: frame its tasks once.
            let pid = store.currentProjectID?.uuidString ?? ""
            if pid != lastProject {
                lastProject = pid
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { fitAll() }
            }
        }
        .onDisappear { input.stop() }
        .onReceive(NotificationCenter.default.publisher(for: .orgizeNewNode)) { note in
            let asSubtask = (note.object as? Bool) ?? false
            addNodeFromCommand(asSubtask: asSubtask)
        }
        // ⌘V (see ClipboardKeys): a copied calendar event becomes a task with dates, time, place and notes.
        .onReceive(NotificationCenter.default.publisher(for: .orgizePasteOnBoard)) { _ in pasteHere() }
        .onReceive(NotificationCenter.default.publisher(for: .orgizeRevealTask)) { note in
            if let id = note.object as? UUID { reveal(id) }
        }
    }

    // MARK: - Layers

    private var background: some View {
        DotGrid(offset: offset, zoom: zoom)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .named("board"))
                    .onChanged { v in
                        if panStart == nil { panStart = offset }
                        offset = CGSize(width: panStart!.width + v.translation.width,
                                        height: panStart!.height + v.translation.height)
                    }
                    .onEnded { _ in panStart = nil; persistViewport() }
            )
            .gesture(
                SpatialTapGesture(count: 2, coordinateSpace: .named("board"))
                    .onEnded { v in
                        let w = toWorld(v.location)
                        store.addTask(at: Point(x: w.x - Self.nodeWidth / 2, y: w.y - 30))
                    }
                    .exclusively(before: SpatialTapGesture(count: 1).onEnded { _ in
                        store.selection = nil
                        store.editingTitleID = nil
                        boardFocused = true
                    })
            )
            .contextMenu { boardMenu }
    }

    private func nodes(_ planner: Planner) -> some View {
        ForEach(store.data.tasks.filter(isVisible)) { task in
            let origin = screenOrigin(task)
            NodeView(
                task: task,
                planner: planner,
                selected: store.selection == task.id,
                linkTarget: link?.target == task.id,
                onPortDrag: { kind, value in portDragChanged(task.id, kind, value) },
                onPortDragEnd: { kind, value in portDragEnded(task.id, kind, value) }
            )
            .frame(width: Self.nodeWidth)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { sizes[task.id] = $0 }
            .scaleEffect(zoom, anchor: .topLeading)
            .offset(x: origin.x, y: origin.y)
            .zIndex(store.selection == task.id ? 1 : 0) // keeps the floating toolbar above neighbours
            .gesture(nodeDrag(task))
            .onTapGesture(count: 2) { store.editingTitleID = task.id; store.selection = task.id }
            .simultaneousGesture(TapGesture().onEnded { store.selection = task.id; boardFocused = true })
            .contextMenu { NodeContextMenu(task: task, onAddSubtask: { addChild(of: task) },
                                           onArrangeChildren: { arrangeChildren(of: task.id) }) }
            .transition(.scale(scale: 0.85, anchor: .topLeading).combined(with: .opacity))
        }
        .animation(.spring(duration: 0.3, bounce: 0.2), value: store.data.tasks.count)
    }

    /// Small × handles on the edges of the selected node, to remove connections.
    @ViewBuilder
    private func edgeRemoveButtons(_ planner: Planner) -> some View {
        if let sel = store.selection, link == nil, drag == nil {
            ForEach(store.data.dependencies.filter { $0.from == sel || $0.to == sel }) { dep in
                if let a = screenFrame(dep.from), let b = screenFrame(dep.to) {
                    let p1 = CGPoint(x: a.maxX, y: a.midY), p2 = CGPoint(x: b.minX, y: b.midY)
                    removeButton(at: EdgeLayer.mid(p1, p2, vertical: false), help: "Abhängigkeit entfernen") {
                        store.disconnect(dep.id)
                    }
                }
            }
            ForEach(store.data.tasks.filter { ($0.parentID == sel || $0.id == sel) && $0.parentID != nil }) { child in
                if let pid = child.parentID, let a = screenFrame(pid), let b = screenFrame(child.id) {
                    let p1 = CGPoint(x: a.midX, y: a.maxY), p2 = CGPoint(x: b.midX, y: b.minY)
                    removeButton(at: EdgeLayer.mid(p1, p2, vertical: true), help: "Subtask lösen") {
                        store.setParent(child.id, nil)
                    }
                }
            }
        }
    }

    private func removeButton(at p: CGPoint, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.ui(9, .bold))
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.card))
                .overlay(Circle().strokeBorder(Theme.borderStrong))
                .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .help(help)
        .position(p)
        .transition(.opacity)
    }

    private var overlays: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if !store.data.tasks.contains(where: inProject) { hint.padding(.bottom, Theme.xxl) }
            HStack {
                Spacer()
                zoomControls
            }
            .padding(.horizontal, Theme.l)
            .padding(.bottom, Theme.l)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            if let toast {
                Text(toast)
                    .font(.ui(14, .medium))
                    .padding(.horizontal, Theme.l).padding(.vertical, Theme.s + 2)
                    .glassPanel(radius: 10)
                    .padding(.top, Theme.l)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: toast)
        .allowsHitTesting(true)
    }

    private var hint: some View {
        Label("Doppelklick oder ⌘N legt eine Aufgabe an", systemImage: "cursorarrow.click.2")
            .font(.ui(14))
            .foregroundStyle(.secondary)
            .padding(.horizontal, Theme.l).padding(.vertical, Theme.s + 2)
            .glassPanel(radius: 10)
            .allowsHitTesting(false)
    }

    private var zoomControls: some View {
        HStack(spacing: 2) {
            Button { zoom(by: 1 / 1.2, at: center) } label: { Image(systemName: "minus") }
            Button { withAnimation(.spring(duration: 0.3)) { zoom = 1 }; persistViewport() } label: {
                Text("\(Int(zoom * 100)) %").monospacedDigit().frame(width: 44)
            }
            Button { zoom(by: 1.2, at: center) } label: { Image(systemName: "plus") }
            Divider().frame(height: 14)
            Button { fitAll() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Alles zeigen")
        }
        .buttonStyle(GhostButtonStyle(padding: 8))
        .font(.ui(13, .medium))
        .padding(Theme.xs)
        .glassPanel(radius: 10)
    }

    // MARK: - Organise (right-click on the board)

    @ViewBuilder
    private var boardMenu: some View {
        Button("Neue Aufgabe") { store.addTask(at: freeSpot(near: toWorld(center))) }
        Divider()
        Button("Automatisch anordnen") { arrange("Automatisch anordnen") { d, sz, def in BoardLayout.flow(d, sizes: sz, defaultSize: def) } }
        Button("Nach Datum anordnen") { arrange("Nach Datum anordnen") { d, sz, def in BoardLayout.byDate(d, sizes: sz, defaultSize: def) } }
        Button("Am Raster ausrichten") { arrange("Am Raster ausrichten") { d, _, _ in BoardLayout.snapped(d) } }
        Divider()
        Toggle("Beim Ziehen einrasten", isOn: $snapToGrid)
        Toggle("Erledigte ausblenden", isOn: $hideDone)
        Divider()
        Button("Alles zeigen") { fitAll() }
    }

    private func arrange(_ name: String,
                         _ layout: (AppData, [UUID: BoardLayout.Size], BoardLayout.Size) -> [UUID: Point]) {
        let sz = sizes.mapValues { BoardLayout.Size(w: $0.width, h: $0.height) }
        let def = BoardLayout.Size(w: Self.defaultSize.width, h: Self.defaultSize.height)
        var d = store.data
        d.tasks = d.tasks.filter(inProject)
        let positions = layout(d, sz, def)
        withAnimation(.spring(duration: 0.5, bounce: 0.12)) { store.arrange(positions, name: name) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { fitAll() }
    }

    func arrangeChildren(of id: UUID) {
        arrange("Subtasks anordnen") { d, sz, def in BoardLayout.children(of: id, in: d, sizes: sz, defaultSize: def) }
    }

    private func inProject(_ t: TaskItem) -> Bool {
        store.currentProjectID == nil || t.projectID == store.currentProjectID
    }

    private func isVisible(_ t: TaskItem) -> Bool { inProject(t) && !(hideDone && t.isDone) }

    // MARK: - Geometry

    private var center: CGPoint { CGPoint(x: boardSize.width / 2, y: boardSize.height / 2) }

    private func toWorld(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - offset.width) / zoom, y: (p.y - offset.height) / zoom)
    }

    private func worldPosition(_ t: TaskItem) -> CGPoint {
        var p = CGPoint(x: t.position.x, y: t.position.y)
        if let drag, drag.ids.contains(t.id) {
            p.x += drag.delta.width
            p.y += drag.delta.height
        }
        return p
    }

    private func screenOrigin(_ t: TaskItem) -> CGPoint {
        let w = worldPosition(t)
        return CGPoint(x: w.x * zoom + offset.width, y: w.y * zoom + offset.height)
    }

    func screenFrame(_ id: UUID) -> CGRect? {
        guard let t = store.task(id), isVisible(t) else { return nil }
        let o = screenOrigin(t)
        let s = sizes[id] ?? Self.defaultSize
        return CGRect(x: o.x, y: o.y, width: s.width * zoom, height: s.height * zoom)
    }

    private func zoom(by factor: CGFloat, at p: CGPoint) {
        let newZoom = max(0.3, min(2.0, zoom * factor))
        let w = toWorld(p)
        zoom = newZoom
        offset = CGSize(width: p.x - w.x * newZoom, height: p.y - w.y * newZoom)
        persistViewport()
    }

    private func persistViewport() {
        var v = BoardViewport()
        v.offsetX = offset.width; v.offsetY = offset.height; v.zoom = zoom
        store.setViewport(v)
    }

    private func fitAll() {
        let tasks = store.data.tasks.filter(isVisible)
        guard !tasks.isEmpty, boardSize.width > 0 else { return }
        var r = CGRect.null
        for t in tasks {
            let s = sizes[t.id] ?? Self.defaultSize
            r = r.union(CGRect(x: t.position.x, y: t.position.y, width: s.width, height: s.height))
        }
        r = r.insetBy(dx: -60, dy: -60)
        let z = max(0.3, min(1.4, min(boardSize.width / r.width, boardSize.height / r.height)))
        withAnimation(.spring(duration: 0.45)) {
            zoom = z
            offset = CGSize(width: (boardSize.width - r.width * z) / 2 - r.minX * z,
                            height: (boardSize.height - r.height * z) / 2 - r.minY * z)
        }
        persistViewport()
    }

    private func reveal(_ id: UUID) {
        guard let t = store.task(id) else { return }
        let s = sizes[id] ?? Self.defaultSize
        withAnimation(.spring(duration: 0.45)) {
            offset = CGSize(width: boardSize.width / 2 - (t.position.x + s.width / 2) * zoom,
                            height: boardSize.height / 2 - (t.position.y + s.height / 2) * zoom)
        }
        store.selection = id
        persistViewport()
    }

    /// Free spot near the viewport center (avoids stacking new nodes exactly on top of each other).
    private func freeSpot(near w: CGPoint) -> Point {
        let size = CGSize(width: Self.nodeWidth + 32, height: 270) // tall enough for nodes with a conflict note
        let base = CGPoint(x: w.x - Self.nodeWidth / 2, y: w.y - 50)
        let others = store.data.tasks.filter(inProject).map {
            CGRect(origin: CGPoint(x: $0.position.x, y: $0.position.y), size: size)
        }
        func free(_ p: CGPoint) -> Bool { !others.contains { $0.intersects(CGRect(origin: p, size: size)) } }
        if free(base) { return Point(x: base.x, y: base.y) }
        // Rings around the center: the first spot that touches no node.
        for ring in 1...12 {
            let r = CGFloat(ring)
            for step in 0..<(ring * 8) {
                let a = Double(step) / Double(ring * 8) * 2 * .pi
                let p = CGPoint(x: base.x + cos(a) * r * size.width * 0.75, y: base.y + sin(a) * r * size.height * 0.75)
                if free(p) { return Point(x: p.x, y: p.y) }
            }
        }
        return Point(x: base.x + 28, y: base.y + 28)
    }

    private func pasteHere() {
        guard store.editingTitleID == nil else { return }
        let ids = store.pasteOnBoard(at: freeSpot(near: toWorld(center)))
        if let last = ids.last {
            store.selection = last
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { reveal(last) }
        }
    }

    private func addNodeFromCommand(asSubtask: Bool) {
        if asSubtask, let sel = store.selectedTask {
            addChild(of: sel)
        } else {
            store.addTask(at: freeSpot(near: toWorld(center)))
        }
    }

    private func addChild(of parent: TaskItem) {
        let siblings = store.planner.kids(parent.id)
        let x = parent.position.x + Double(siblings.count) * (Self.nodeWidth + 24)
        let y = parent.position.y + Double(sizes[parent.id]?.height ?? Self.defaultSize.height) + 70
        store.addTask(at: Point(x: x, y: y), parent: parent.id)
    }

    // MARK: - Gestures

    private func nodeDrag(_ task: TaskItem) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("board"))
            .onChanged { v in
                if drag == nil {
                    // ⌥-drag moves the node together with all of its subtasks.
                    var ids = [task.id]
                    if NSEvent.modifierFlags.contains(.option) {
                        ids += store.planner.descendants(of: task.id).map(\.id)
                    }
                    drag = NodeDrag(ids: ids, delta: .zero)
                    store.selection = task.id
                }
                drag?.delta = CGSize(width: v.translation.width / zoom, height: v.translation.height / zoom)
            }
            .onEnded { _ in
                guard let d = drag else { return }
                var moves: [UUID: Point] = [:]
                for id in d.ids {
                    if let t = store.task(id) {
                        let p = Point(x: t.position.x + d.delta.width, y: t.position.y + d.delta.height)
                        moves[id] = snapToGrid ? BoardLayout.snap(p) : p
                    }
                }
                drag = nil
                store.moveMany(moves)
            }
    }

    private func node(at p: CGPoint, excluding: UUID) -> UUID? {
        // Topmost first.
        for t in store.data.tasks.reversed() where t.id != excluding {
            if let f = screenFrame(t.id), f.contains(p) { return t.id }
        }
        return nil
    }

    private func portDragChanged(_ source: UUID, _ kind: PortKind, _ v: DragGesture.Value) {
        let target = node(at: v.location, excluding: source)
        link = LinkDrag(source: source, kind: kind, point: v.location, target: target)
    }

    private func portDragEnded(_ source: UUID, _ kind: PortKind, _ v: DragGesture.Value) {
        defer { link = nil }
        if let target = node(at: v.location, excluding: source) {
            switch kind {
            case .dependency:
                switch store.connect(from: source, to: target) {
                case .cycle: show("Das würde einen Kreis erzeugen.")
                case .duplicate: show("Diese Verbindung gibt es schon.")
                case .ok: break
                }
            case .subtask:
                if store.setParent(target, source) == .cycle { show("Eine Aufgabe kann nicht in sich selbst liegen.") }
            }
        } else {
            // Dropped on empty space: create the next step / a subtask right there.
            let w = toWorld(v.location)
            let pos = Point(x: w.x - (kind == .dependency ? 0 : Self.nodeWidth / 2), y: w.y - 24)
            switch kind {
            case .dependency:
                let id = store.addTask(at: pos)
                store.connect(from: source, to: id)
            case .subtask:
                store.addTask(at: pos, parent: source)
            }
        }
    }

    private func show(_ message: String) {
        toast = message
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            if toast == message { toast = nil }
        }
    }
}

enum PortKind { case dependency, subtask }

extension Notification.Name {
    static let orgizeNewNode = Notification.Name("orgize.newNode")
    static let orgizeRevealTask = Notification.Name("orgize.revealTask")
}

// MARK: - Dot grid

struct DotGrid: View {
    let offset: CGSize
    let zoom: CGFloat
    var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.canvas))
            let spacing = 24 * zoom
            guard spacing >= 9 else { return }
            let r = max(0.7, 1.1 * zoom)
            let startX = offset.width.truncatingRemainder(dividingBy: spacing)
            let startY = offset.height.truncatingRemainder(dividingBy: spacing)
            var path = Path()
            var y = startY - spacing
            while y < size.height + spacing {
                var x = startX - spacing
                while x < size.width + spacing {
                    path.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                    x += spacing
                }
                y += spacing
            }
            ctx.fill(path, with: .color(.primary.opacity(0.13)))
        }
    }
}
