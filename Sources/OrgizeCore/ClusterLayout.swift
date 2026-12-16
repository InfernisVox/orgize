import Foundation

/// Force-directed layout for the "Cluster" overview: every task is a dot, edges are subtask links
/// and dependencies, each project pulls its tasks into its own cluster.
/// Deterministic (no randomness) and computed once per data change.
public enum ClusterLayout {
    public struct Node: Sendable {
        public let id: UUID; public let group: Int
        public init(id: UUID, group: Int) { self.id = id; self.group = group }
    }

    public static func layout(nodes: [Node], edges: [(UUID, UUID)], groups: Int,
                              iterations: Int? = nil) -> [UUID: Point] {
        let n = nodes.count
        guard n > 0 else { return [:] }
        let index = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.id, $0) })
        let g = max(groups, 1)
        // Cluster centres on a circle.
        let ringR = g == 1 ? 0 : 140 * sqrt(Double(n)) / 2 + 120
        let centres = (0..<g).map { k -> (Double, Double) in
            let a = Double(k) / Double(g) * 2 * .pi - .pi / 2
            return (cos(a) * ringR, sin(a) * ringR)
        }
        // Start: golden-angle spiral around the cluster centre.
        var x = [Double](repeating: 0, count: n), y = [Double](repeating: 0, count: n)
        var perGroup = [Int](repeating: 0, count: g)
        for (i, node) in nodes.enumerated() {
            let k = perGroup[node.group % g]; perGroup[node.group % g] += 1
            let r = 22 * sqrt(Double(k) + 1), a = Double(k) * 2.399963
            x[i] = centres[node.group % g].0 + cos(a) * r
            y[i] = centres[node.group % g].1 + sin(a) * r
        }
        let links = edges.compactMap { e -> (Int, Int)? in
            guard let a = index[e.0], let b = index[e.1], a != b else { return nil }
            return (a, b)
        }
        let steps = iterations ?? (n > 300 ? 120 : 260)
        let repulsion = 3600.0, springLen = 62.0, spring = 0.05, gravity = 0.012
        var temp = 18.0
        for _ in 0..<steps {
            var dx = [Double](repeating: 0, count: n), dy = [Double](repeating: 0, count: n)
            for i in 0..<n {
                for j in (i + 1)..<n {
                    var ddx = x[i] - x[j], ddy = y[i] - y[j]
                    var d2 = ddx * ddx + ddy * ddy
                    if d2 < 0.01 { ddx = 0.1 * Double(i - j); ddy = 0.1; d2 = 0.02 }
                    guard d2 < 160_000 else { continue }
                    let f = repulsion / d2
                    let d = sqrt(d2)
                    dx[i] += ddx / d * f; dy[i] += ddy / d * f
                    dx[j] -= ddx / d * f; dy[j] -= ddy / d * f
                }
            }
            for (a, b) in links {
                let ddx = x[b] - x[a], ddy = y[b] - y[a]
                let d = max(sqrt(ddx * ddx + ddy * ddy), 0.01)
                let f = (d - springLen) * spring
                dx[a] += ddx / d * f; dy[a] += ddy / d * f
                dx[b] -= ddx / d * f; dy[b] -= ddy / d * f
            }
            for i in 0..<n {
                let c = centres[nodes[i].group % g]
                dx[i] += (c.0 - x[i]) * gravity
                dy[i] += (c.1 - y[i]) * gravity
                let len = sqrt(dx[i] * dx[i] + dy[i] * dy[i])
                if len > temp { dx[i] *= temp / len; dy[i] *= temp / len }
                x[i] += dx[i]; y[i] += dy[i]
            }
            temp = max(1.5, temp * 0.985)
        }
        var out: [UUID: Point] = [:]
        for (i, node) in nodes.enumerated() { out[node.id] = Point(x: x[i], y: y[i]) }
        return out
    }
}
