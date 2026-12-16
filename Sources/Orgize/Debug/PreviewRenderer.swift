import SwiftUI
import OrgizeCore

/// `Orgize --render-previews <dir>` renders the main views to PNG files and exits.
/// Used for visual checks during development (no screen recording needed).
@MainActor
enum PreviewRenderer {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--render-previews"), args.count > i + 1 else { return }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let store = AppStore(sample: true)
        store.selection = store.data.tasks.first { $0.title == "UI Design" }?.id
        let sync = CalendarSync(store: store)
        store.addShopping("Milch"); store.addShopping("Eier"); store.addShopping("Holzschrauben")
        store.addShopping("Bananen"); store.addShopping("Akkus"); store.addShopping("Spülmittel")
        store.setQuickNote(0, text: "Onboarding: Fortschrittsbalken oben, Skip-Button größer")
        if let wcag = store.data.tasks.first(where: { $0.title.contains("WCAG") }), let ui = store.task(wcag.parentID),
           let end = ui.interval?.end {
            store.update(wcag.id) { $0.end = Cal.add(days: 3, to: end) } // demo conflict
        }
        let web = store.data.projects.first?.id
        let island = IslandModel()
        island.expanded = true
        island.notchSize = CGSize(width: 200, height: 32)

        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .light ? "light" : "dark"
            store.section = .projects
            store.currentProjectID = nil
            render(ContentView().environment(store).environment(sync), size: CGSize(width: 1440, height: 900),
                   scheme: scheme, to: dir.appendingPathComponent("shell-\(suffix).png"))
            render(ClusterPreview().environment(store), size: CGSize(width: 1100, height: 620),
                   scheme: scheme, to: dir.appendingPathComponent("cluster-\(suffix).png"))
            render(HStack(spacing: 12) {
                ForEach(store.data.projects) { p in ProjectCard(project: p, planner: store.planner, running: 1) }
            }.padding(16).environment(store), size: CGSize(width: 760, height: 150),
                   scheme: scheme, to: dir.appendingPathComponent("projectcards-\(suffix).png"))
            store.currentProjectID = web
            render(RecipesView(scrolls: false).environment(store), size: CGSize(width: 1100, height: 720),
                   scheme: scheme, to: dir.appendingPathComponent("recipes-\(suffix).png"))
            store.openRecipeID = store.data.recipes.first?.id
            render(RecipesView(scrolls: false).environment(store), size: CGSize(width: 1200, height: 900),
                   scheme: scheme, to: dir.appendingPathComponent("recipe-detail-\(suffix).png"))
            store.openRecipeID = nil
            render(BoardPreview().environment(store).environment(sync), size: CGSize(width: 1300, height: 640),
                   scheme: scheme, to: dir.appendingPathComponent("board-\(suffix).png"))
            render(GanttPreview().environment(store), size: CGSize(width: 1300, height: 360),
                   scheme: scheme, to: dir.appendingPathComponent("gantt-\(suffix).png"))
            render(MenuBarView().environment(store).environment(sync), size: CGSize(width: 368, height: 680),
                   scheme: scheme, to: dir.appendingPathComponent("menubar-\(suffix).png"))
            render(HomeView(scrolls: false).environment(store).environment(sync), size: CGSize(width: 1000, height: 980),
                   scheme: scheme, to: dir.appendingPathComponent("home-\(suffix).png"))
            render(ShoppingView(scrolls: false).environment(store), size: CGSize(width: 900, height: 560),
                   scheme: scheme, to: dir.appendingPathComponent("shopping-\(suffix).png"))
            if let note = store.data.notes.first {
                let a = store.suggestions(for: note)
                render(VStack(alignment: .leading, spacing: 8) {
                    ForEach(a.tasks) { TaskSuggestionCard(s: $0, noteID: note.id) }
                    ForEach(a.products) { ProductSuggestionCard(p: $0, noteID: note.id) }
                }.padding(14).environment(store), size: CGSize(width: 280, height: 560),
                       scheme: scheme, to: dir.appendingPathComponent("suggestions-\(suffix).png"))
            }
            if let t = store.selectedTask {
                render(InspectorStatic(task: t).environment(store).environment(sync), size: CGSize(width: 320, height: 900),
                       scheme: scheme, to: dir.appendingPathComponent("inspector-\(suffix).png"))
            }
        }
        render(IslandView(onOpen: { _ in }, onCollapse: {}).environment(store).environment(island),
               size: IslandController.expandedSize, scheme: .dark, to: dir.appendingPathComponent("island.png"))
        island.expanded = false
        render(IslandView(onOpen: { _ in }, onCollapse: {}).environment(store).environment(island),
               size: CGSize(width: 260, height: 32), scheme: .dark, to: dir.appendingPathComponent("island-collapsed.png"))
        exit(0)
    }

    private static func render<V: View>(_ view: V, size: CGSize, scheme: ColorScheme, to url: URL) {
        let content = view
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Theme.background)
            .environment(\.colorScheme, scheme)
        let r = ImageRenderer(content: content)
        r.scale = 2
        r.proposedSize = ProposedViewSize(size)
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
            print("could not render \(url.lastPathComponent)")
            return
        }
        try? png.write(to: url)
        print("wrote \(url.path)")
    }
}

/// Static composition of the board layers (BoardView itself depends on live window geometry).
private struct BoardPreview: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let planner = store.planner
        let offset = CGSize(width: 40, height: 20)
        let frames: (UUID) -> CGRect? = { id in
            guard let t = planner.byID[id] else { return nil }
            return CGRect(x: t.position.x + offset.width, y: t.position.y + offset.height,
                          width: BoardView.nodeWidth, height: 118)
        }
        ZStack(alignment: .topLeading) {
            DotGrid(offset: offset, zoom: 1)
            EdgeLayer(planner: planner, frameOf: frames, link: nil)
            ForEach(store.data.tasks.filter { $0.projectID == store.currentProjectID }) { t in
                NodeView(task: t, planner: planner, selected: store.selection == t.id, linkTarget: false,
                         onPortDrag: { _, _ in }, onPortDragEnd: { _, _ in })
                    .frame(width: BoardView.nodeWidth)
                    .offset(x: t.position.x + offset.width, y: t.position.y + offset.height)
                    .zIndex(store.selection == t.id ? 1 : 0)
            }
        }
    }
}

private struct GanttPreview: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let planner = store.planner
        let start = Cal.week(containing: Cal.add(days: -7, to: Date())).start
        var rows: [GanttView.Row] = []
        func walk(_ t: TaskItem, _ d: Int) {
            rows.append(.task(t, depth: d, hasChildren: !planner.kids(t.id).isEmpty))
            planner.kids(t.id).forEach { walk($0, d + 1) }
        }
        for p in store.data.projects {
            rows.append(.project(p, open: 0))
            planner.roots.filter { $0.projectID == p.id }.forEach { walk($0, 0) }
        }
        let colors = Dictionary(uniqueKeysWithValues: store.data.projects.map { ($0.id, Color(hex: $0.colorHex)) })
        return VStack(spacing: 0) {
            GanttHeader(start: start, days: 42, dayW: 30, scrollX: 0).frame(height: GanttView.headerHeight)
            Divider()
            GanttCanvas(rows: rows, planner: planner, start: start, days: 42, dayW: 30,
                        selection: store.selection, preview: nil, projectColors: colors)
                .frame(height: CGFloat(rows.count) * GanttView.rowHeight)
        }
    }
}

/// Inspector content without the ScrollView (ImageRenderer cannot draw scroll views).
private struct InspectorStatic: View {
    let task: TaskItem
    var body: some View { InspectorView(task: task, scrolls: false) }
}

/// Cluster with a synchronously computed layout (the live view lays out in the background).
private struct ClusterPreview: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let idx = Dictionary(uniqueKeysWithValues: store.data.projects.enumerated().map { ($1.id, $0) })
        let nodes = store.data.tasks.map { ClusterLayout.Node(id: $0.id, group: idx[$0.projectID ?? UUID()] ?? 0) }
        let edges = store.data.tasks.compactMap { t in t.parentID.map { ($0, t.id) } } + store.data.dependencies.map { ($0.from, $0.to) }
        let pos = ClusterLayout.layout(nodes: nodes, edges: edges, groups: idx.count).mapValues { CGPoint(x: $0.x, y: $0.y) }
        ClusterView(todayOnly: false, preset: pos, presetSize: CGSize(width: 1100, height: 620))
    }
}
