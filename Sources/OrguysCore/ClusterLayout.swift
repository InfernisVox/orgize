import Foundation

/// A point in the 3D cluster space.
public struct Point3: Hashable, Sendable {
    public var x: Double, y: Double, z: Double
    public init(x: Double, y: Double, z: Double) { self.x = x; self.y = y; self.z = z }
}

/// Force-directed 3D layout for the cluster overview: every task is a node, edges are subtask links
/// and dependencies, each project pulls its tasks towards its own centre on a ring.
/// Deterministic (no randomness); the result is centred on the origin.
public enum ClusterLayout {
    public struct Node: Sendable {
        public let id: UUID; public let group: Int
        public init(id: UUID, group: Int) { self.id = id; self.group = group }
    }

    public static func layout(nodes: [Node], edges: [(UUID, UUID)], groups: Int,
                              iterations: Int? = nil) -> [UUID: Point3] {
        let n = nodes.count
        guard n > 0 else { return [:] }
        let index = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.id, $0) })
        let g = max(groups, 1)
        // Project centres on a horizontal ring, gently waving up and down so the ring reads as 3D.
        let ringR = g == 1 ? 0 : 120 * cbrt(Double(n)) + 150
        let centres = (0..<g).map { k -> (Double, Double, Double) in
            let a = Double(k) / Double(g) * 2 * .pi
            return (cos(a) * ringR, (k % 2 == 0 ? -1 : 1) * ringR * 0.12, sin(a) * ringR)
        }
        // Start: points on a growing golden spiral sphere around each centre.
        var x = [Double](repeating: 0, count: n), y = x, z = x
        var perGroup = [Int](repeating: 0, count: g)
        for (i, node) in nodes.enumerated() {
            let gi = node.group % g
            let k = Double(perGroup[gi]); perGroup[gi] += 1
            let r = 26 * cbrt(k + 1)
            let theta = k * 2.399963
            let cz = 1 - 2 * ((k * 0.618034).truncatingRemainder(dividingBy: 1))
            let s = sqrt(max(0, 1 - cz * cz))
            x[i] = centres[gi].0 + cos(theta) * s * r
            y[i] = centres[gi].1 + cz * r
            z[i] = centres[gi].2 + sin(theta) * s * r
        }
        let links = edges.compactMap { e -> (Int, Int)? in
            guard let a = index[e.0], let b = index[e.1], a != b else { return nil }
            return (a, b)
        }
        let steps = iterations ?? (n > 300 ? 120 : 240)
        let repulsion = 3200.0, springLen = 58.0, spring = 0.05, gravity = 0.014
        var temp = 18.0
        for _ in 0..<steps {
            var dx = [Double](repeating: 0, count: n), dy = dx, dz = dx
            for i in 0..<n {
                for j in (i + 1)..<n {
                    var ex = x[i] - x[j], ey = y[i] - y[j], ez = z[i] - z[j]
                    var d2 = ex * ex + ey * ey + ez * ez
                    if d2 < 0.01 { ex = 0.1 * Double(i - j); ey = 0.1; ez = 0.05; d2 = 0.03 }
                    guard d2 < 160_000 else { continue }
                    let d = sqrt(d2), f = repulsion / d2
                    dx[i] += ex / d * f; dy[i] += ey / d * f; dz[i] += ez / d * f
                    dx[j] -= ex / d * f; dy[j] -= ey / d * f; dz[j] -= ez / d * f
                }
            }
            for (a, b) in links {
                let ex = x[b] - x[a], ey = y[b] - y[a], ez = z[b] - z[a]
                let d = max(sqrt(ex * ex + ey * ey + ez * ez), 0.01)
                let f = (d - springLen) * spring
                dx[a] += ex / d * f; dy[a] += ey / d * f; dz[a] += ez / d * f
                dx[b] -= ex / d * f; dy[b] -= ey / d * f; dz[b] -= ez / d * f
            }
            for i in 0..<n {
                let c = centres[nodes[i].group % g]
                dx[i] += (c.0 - x[i]) * gravity
                dy[i] += (c.1 - y[i]) * gravity
                dz[i] += (c.2 - z[i]) * gravity
                let len = sqrt(dx[i] * dx[i] + dy[i] * dy[i] + dz[i] * dz[i])
                if len > temp { let s = temp / len; dx[i] *= s; dy[i] *= s; dz[i] *= s }
                x[i] += dx[i]; y[i] += dy[i]; z[i] += dz[i]
            }
            temp = max(1.5, temp * 0.985)
        }
        // Centre on the origin so rotation spins around the middle of everything.
        let mx = x.reduce(0, +) / Double(n), my = y.reduce(0, +) / Double(n), mz = z.reduce(0, +) / Double(n)
        var out: [UUID: Point3] = [:]
        for (i, node) in nodes.enumerated() { out[node.id] = Point3(x: x[i] - mx, y: y[i] - my, z: z[i] - mz) }
        return out
    }
}
