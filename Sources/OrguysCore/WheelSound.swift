import Foundation

/// Sounds of the Glücksrad, computed instead of shipped as files.
public enum WheelSound: String, CaseIterable, Sendable {
    /// A peg passing the pointer.
    case tick
    /// Setting off.
    case start
    /// The result.
    case win

    public static let rate = 44_100.0

    public func samples() -> [Float] {
        let r = Self.rate
        func render(_ seconds: Double, _ f: (Double) -> Double) -> [Float] {
            let n = Int(seconds * r), fade = 0.004
            return (0..<n).map { i in
                let t = Double(i) / r
                // Both ends fade within milliseconds, so nothing cracks.
                let edge = min(1, t / 0.0008, (seconds - t) / fade)
                return Float(max(-0.95, min(0.95, f(t) * edge)))
            }
        }
        switch self {
        case .tick:
            // Wood on wood: two short tones and a bit of noise.
            var noise = Noise()
            return render(0.045) { t in
                0.55 * sin(2 * .pi * 1350 * t) * exp(-t / 0.007) + 0.28 * sin(2 * .pi * 2700 * t) * exp(-t / 0.004) + 0.22 * noise.next() * exp(-t / 0.002)
            }
        case .start:
            // Air: noise through a filter that opens and closes again.
            var noise = Noise(), a = 0.0, b = 0.0
            return render(0.55) { t in
                let p = t / 0.55, env = pow(sin(.pi * p), 2)
                let k = min(0.5, 2 * .pi * (350 + 2600 * env) / r)
                a += k * (noise.next() - a); b += k * (a - b)
                return 1.7 * b * env
            }
        case .win:
            // C major upwards, bell-like.
            let notes: [(Double, Double)] = [(0, 523.25), (0.10, 659.25), (0.20, 783.99), (0.32, 1046.5)]
            return render(1.6) { t in
                notes.reduce(0) { sum, n in
                    let s = t - n.0
                    guard s > 0 else { return sum }
                    let env = min(1, s / 0.004) * exp(-s / (n.1 > 1000 ? 0.42 : 0.26))
                    return sum + 0.24 * env * (sin(2 * .pi * n.1 * s) + 0.35 * sin(2 * .pi * 2 * n.1 * s) * exp(-s / 0.15) + 0.12 * sin(2 * .pi * 3.01 * n.1 * s) * exp(-s / 0.08))
                }
            }
        }
    }

    /// 16-bit mono WAV.
    public func wav() -> Data {
        let x = samples(), bytes = UInt32(x.count * 2), rate = UInt32(Self.rate)
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(Data("RIFF".utf8)); u32(36 + bytes); d.append(Data("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        d.append(Data("data".utf8)); u32(bytes)
        for s in x { u16(UInt16(bitPattern: Int16(s * 32_767))) }
        return d
    }

    private struct Noise {
        var s: UInt64 = 0x9E3779B97F4A7C15
        mutating func next() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double(s >> 11) / Double(1 << 52) - 1 }
    }
}
