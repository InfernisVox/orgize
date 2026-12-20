import Foundation

/// Arranges board nodes. All functions return new top-left positions in board coordinates,
/// snapped to the board's 24 pt grid.
public enum BoardLayout {
    public static let grid: Double = 24

    public struct Size: Sendable { public var w: Double; public var h: Double
        public init(w: Double, h: Double) { self.w = w; self.h = h }
    }

    public static func snap(_ v: Double) -> Double { (v / grid).rounded() * grid }
    public static func snap(_ p: Point) -> Point { Point(x: snap(p.x), y: snap(p.y)) }

    /// Snaps every node to the grid.
    public static func snapped(_ data: AppData) -> [UUID: Point] {
        Dictionary(uniqueKeysWithValues: data.tasks.map { ($0.id, snap($0.position)) })
    }

    /// Flow layout: root tasks in columns by dependency order (left → right),
    /// each task's subtasks in a row below it.
    public static func flow(_ data: AppData, sizes: [UUID: Size], defaultSize: Size,
                            origin: Point = Point(x: 48, y: 48),
                            columnGap: Double = 96, rowGap: Double = 72, siblingGap: Double = 24) -> [UUID: Point] {
        let p = Planner(data)
        func size(_ id: UUID) -> Size { sizes[id] ?? defaultSize }
        func root(_ id: UUID) -> UUID {
            var cur = id, guardCount = 0
            while let parent = p.byID[cur]?.parentID, p.byID[parent] != nil, guardCount < 64 { cur = parent; guardCount += 1 }
            return cur
        }

        // Rank roots by longest dependency path.
        let roots = p.roots
        var preds: [UUID: Set<UUID>] = [:]
        for d in data.dependencies {
            let a = root(d.from), b = root(d.to)
            if a != b { preds[b, default: []].insert(a) }
        }
        var rank: [UUID: Int] = [:]
        func rankOf(_ id: UUID, _ depth: Int = 0) -> Int {
            if let r = rank[id] { return r }
            guard depth < 256 else { return 0 }
            let r = (preds[id] ?? []).map { rankOf($0, depth + 1) + 1 }.max() ?? 0
            rank[id] = r
            return r
        }
        roots.forEach { _ = rankOf($0.id) }

        // Subtree extent: parent on top, children side by side below.
        var extent: [UUID: Size] = [:]
        func measure(_ id: UUID) -> Size {
            if let e = extent[id] { return e }
            let s = size(id)
            let kids = p.kids(id)
            var e = s
            if !kids.isEmpty {
                let ks = kids.map { measure($0.id) }
                let rowW = ks.map(\.w).reduce(0, +) + siblingGap * Double(ks.count - 1)
                e = Size(w: max(s.w, rowW), h: s.h + rowGap + (ks.map(\.h).max() ?? 0))
            }
            extent[id] = e
            return e
        }

        var out: [UUID: Point] = [:]
        func place(_ id: UUID, x: Double, y: Double) {
            out[id] = snap(Point(x: x, y: y))
            var cx = x
            let childY = y + size(id).h + rowGap
            for k in p.kids(id) {
                place(k.id, x: cx, y: childY)
                cx += measure(k.id).w + siblingGap
            }
        }

        let columns = Dictionary(grouping: roots) { rank[$0.id] ?? 0 }
        var x = origin.x
        for r in columns.keys.sorted() {
            let col = columns[r]!.sorted { a, b in
                let ad = a.interval?.start ?? .distantFuture, bd = b.interval?.start ?? .distantFuture
                return ad != bd ? ad < bd : a.sortIndex < b.sortIndex
            }
            var y = origin.y
            var width = 0.0
            for t in col {
                place(t.id, x: x, y: y)
                let e = measure(t.id)
                y += e.h + rowGap
                width = max(width, e.w)
            }
            x += width + columnGap
        }
        return out
    }

    /// Timeline layout: x follows the start date (one column per week), tasks without dates on the left.
    public static func byDate(_ data: AppData, sizes: [UUID: Size], defaultSize: Size,
                              origin: Point = Point(x: 48, y: 48), gap: Double = 24) -> [UUID: Point] {
        let dated = data.tasks.filter { $0.interval != nil }
            .sorted { $0.interval!.start < $1.interval!.start }
        let undated = data.tasks.filter { $0.interval == nil }.sorted { $0.sortIndex < $1.sortIndex }
        let colW = defaultSize.w + gap * 2
        var out: [UUID: Point] = [:]

        var y = origin.y
        for t in undated {
            out[t.id] = snap(Point(x: origin.x, y: y))
            y += (sizes[t.id] ?? defaultSize).h + gap
        }
        guard let first = dated.first?.interval?.start else { return out }
        let firstWeek = Cal.week(containing: first).start
        let x0 = origin.x + (undated.isEmpty ? 0 : colW + gap * 2)
        // Per week column, stack downward.
        var columnBottom: [Int: Double] = [:]
        for t in dated {
            let col = max(0, Cal.days(from: firstWeek, to: t.interval!.start) / 7)
            let cy = columnBottom[col] ?? origin.y
            out[t.id] = snap(Point(x: x0 + Double(col) * colW, y: cy))
            columnBottom[col] = cy + (sizes[t.id] ?? defaultSize).h + gap
        }
        return out
    }

    /// Re-arranges only the subtasks of one task in a row below it.
    public static func children(of id: UUID, in data: AppData, sizes: [UUID: Size], defaultSize: Size,
                                rowGap: Double = 72, siblingGap: Double = 24) -> [UUID: Point] {
        let p = Planner(data)
        guard let parent = p.byID[id] else { return [:] }
        var sub = AppData()
        let ids = Set([id] + p.descendants(of: id).map(\.id))
        sub.tasks = data.tasks.filter { ids.contains($0.id) }.map { t in
            var t = t
            if t.id == id { t.parentID = nil }
            return t
        }
        return flow(sub, sizes: sizes, defaultSize: defaultSize, origin: parent.position,
                    rowGap: rowGap, siblingGap: siblingGap)
    }
}
