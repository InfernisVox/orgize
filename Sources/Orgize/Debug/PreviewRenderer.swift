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

        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .light ? "light" : "dark"
            render(BoardPreview().environment(store).environment(sync), size: CGSize(width: 1300, height: 640),
                   scheme: scheme, to: dir.appendingPathComponent("board-\(suffix).png"))
            render(GanttPreview().environment(store), size: CGSize(width: 1300, height: 360),
                   scheme: scheme, to: dir.appendingPathComponent("gantt-\(suffix).png"))
            render(MenuBarView().environment(store).environment(sync), size: CGSize(width: 340, height: 640),
                   scheme: scheme, to: dir.appendingPathComponent("menubar-\(suffix).png"))
            if let t = store.selectedTask {
                render(InspectorStatic(task: t).environment(store).environment(sync), size: CGSize(width: 320, height: 900),
                       scheme: scheme, to: dir.appendingPathComponent("inspector-\(suffix).png"))
            }
        }
        exit(0)
    }

    private static func render<V: View>(_ view: V, size: CGSize, scheme: ColorScheme, to url: URL) {
        let content = view
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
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
            ForEach(store.data.tasks) { t in
                NodeView(task: t, planner: planner, selected: store.selection == t.id, linkTarget: false,
                         onPortDrag: { _, _ in }, onPortDragEnd: { _, _ in })
                    .frame(width: BoardView.nodeWidth)
                    .offset(x: t.position.x + offset.width, y: t.position.y + offset.height)
            }
        }
    }
}

private struct GanttPreview: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let planner = store.planner
        let start = Cal.week(containing: Cal.add(days: -7, to: Date())).start
        var rows: [GanttView.Row] = [.section("Aufgaben & Meilensteine")]
        func walk(_ t: TaskItem, _ d: Int) {
            rows.append(.task(t, depth: d, hasChildren: !planner.kids(t.id).isEmpty))
            planner.kids(t.id).forEach { walk($0, d + 1) }
        }
        planner.roots.forEach { walk($0, 0) }
        return VStack(spacing: 0) {
            GanttHeader(start: start, days: 42, dayW: 30, scrollX: 0).frame(height: GanttView.headerHeight)
            Divider()
            GanttCanvas(rows: rows, planner: planner, start: start, days: 42, dayW: 30,
                        selection: store.selection, preview: nil)
                .frame(height: CGFloat(rows.count) * GanttView.rowHeight)
        }
    }
}

/// Inspector content without the ScrollView (ImageRenderer cannot draw scroll views).
private struct InspectorStatic: View {
    let task: TaskItem
    var body: some View { InspectorView(task: task, scrolls: false) }
}
