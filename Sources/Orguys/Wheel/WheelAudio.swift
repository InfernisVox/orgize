import AVFoundation
import OrguysCore

/// Plays the wheel's sounds off the main thread, so turning never stutters. Can be switched off on every wheel.
final class WheelAudio: @unchecked Sendable {
    static let shared = WheelAudio()
    static let key = "wheel.sound"
    /// Everything below is only touched on this queue.
    private let queue = DispatchQueue(label: "wheel.audio", qos: .userInteractive)
    private var players: [WheelSound: [AVAudioPlayer]] = [:]
    private var next = 0
    private var lastTick = 0.0
    /// Snapshot runs stay silent and only count.
    private let silent = ProcessInfo.processInfo.environment["ORGIZE_SNAPSHOT"] != nil
    private var counts: [WheelSound: Int] = [:]
    var played: [WheelSound: Int] { queue.sync { counts } }

    private var isOn: Bool { UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true }

    /// Computes the sounds ahead, so the first tick comes in time.
    func prepare() { queue.async { self.load() } }

    private func load() {
        guard players.isEmpty else { return }
        for s in WheelSound.allCases {
            let d = s.wav()
            // Several ticks may still ring while the next one starts.
            players[s] = (0..<(s == .tick ? 6 : 1)).compactMap { _ in
                let p = try? AVAudioPlayer(data: d)
                p?.enableRate = s == .tick
                p?.prepareToPlay()
                return p
            }
        }
    }

    /// `calm` 0 … 1: the slower it turns, the louder and deeper each peg.
    func tick(calm: Double) {
        guard isOn else { return }
        queue.async {
            let now = ProcessInfo.processInfo.systemUptime
            guard now - self.lastTick > 0.03 else { return }
            self.lastTick = now
            self.next += 1
            self.play(.tick, self.next, volume: 0.22 + 0.4 * calm, rate: 1.25 - 0.3 * calm)
        }
    }

    func play(_ s: WheelSound) {
        guard isOn else { return }
        queue.async { self.play(s, 0, volume: s == .start ? 0.35 : 0.5, rate: 1) }
    }

    private func play(_ s: WheelSound, _ i: Int, volume: Double, rate: Double) {
        counts[s, default: 0] += 1
        guard !silent else { return }
        load()
        guard let all = players[s], !all.isEmpty else { return }
        let p = all[i % all.count]
        p.volume = Float(volume)
        if s == .tick { p.rate = Float(rate) }
        p.currentTime = 0
        p.play()
    }
}
