import AppKit
import Darwin
import OrguysCore

/// Two jobs: tells animations when they may rest, and records what orguys itself consumes.
/// Recording reads a counter macOS keeps anyway (`proc_pid_rusage`), once a minute with a generous tolerance,
/// so it does not wake the Mac on its own account.
@MainActor
@Observable
final class EnergyMonitor {
    static let shared = EnergyMonitor()

    /// Decorative motion is allowed: the app is in front, a window can be seen, no low power mode, no "Bewegung reduzieren".
    private(set) var animate = true
    private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    private(set) var history = PowerHistory()
    /// Latest values, for „gerade eben“.
    private(set) var memoryMB = 0.0

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var last: (usage: Usage, at: UInt64)?
    @ObservationIgnored private var background = true
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var lastWrite = Date()
    /// Own file: these numbers have nothing to do with the user's data and are never synced or backed up with it.
    private static var file: URL { DataFile.folder.appendingPathComponent("power.json") }

    func start() {
        guard timer == nil else { return }
        if let d = try? Data(contentsOf: Self.file), let h = try? JSONDecoder().decode(PowerHistory.self, from: d) { history = h }
        background = !NSApp.isActive
        last = Self.read().map { ($0, mach_continuous_time()) }
        let t = Timer(timeInterval: 60, repeats: true) { _ in MainActor.assumeIsolated { EnergyMonitor.shared.sample() } }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        timer = t
        let nc = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                // Close the running stretch first, so it counts for the state it was measured in.
                MainActor.assumeIsolated { EnergyMonitor.shared.sample(); EnergyMonitor.shared.background = !NSApp.isActive; EnergyMonitor.shared.refresh() }
            })
        }
        for name in [NSApplication.didChangeOcclusionStateNotification, .NSProcessInfoPowerStateDidChange] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { EnergyMonitor.shared.refresh() } })
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil,
            queue: .main) { _ in MainActor.assumeIsolated { EnergyMonitor.shared.refresh() } })
        refresh()
    }

    private func refresh() {
        let low = ProcessInfo.processInfo.isLowPowerModeEnabled
        if low != lowPower { lowPower = low }
        let on = NSApp.isActive && NSApp.occlusionState.contains(.visible) && !low && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if on != animate { animate = on }
    }

    func sample() {
        guard let now = Self.read() else { return }
        let at = mach_continuous_time() // keeps counting while the Mac sleeps
        defer { last = (now, at) }
        guard let last else { return }
        let energy = now.nanojoules >= last.usage.nanojoules ? now.nanojoules - last.usage.nanojoules : 0
        let cpu = now.cpu >= last.usage.cpu ? now.cpu - last.usage.cpu : 0
        memoryMB = Double(now.memory) / 1_048_576
        history.add(PowerSample(end: Date(), seconds: Self.seconds(at - last.at), millijoules: Double(energy) / 1e6,
                                cpuSeconds: Self.seconds(cpu), memoryMB: memoryMB, background: background))
        if Date().timeIntervalSince(lastWrite) > 3600 { save() }
    }

    func save() {
        lastWrite = Date()
        guard timer != nil, let d = try? JSONEncoder().encode(history) else { return }
        try? d.write(to: Self.file, options: .atomic)
        DataFile.protect(Self.file)
    }

    func previewSet(_ h: PowerHistory, memoryMB: Double) { history = h; self.memoryMB = memoryMB }

    // MARK: Counters

    private struct Usage { var nanojoules: UInt64; var cpu: UInt64; var memory: UInt64 }

    private static func read() -> Usage? {
        var info = rusage_info_v6()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0) }
        }
        guard ok == 0 else { return nil }
        return Usage(nanojoules: info.ri_energy_nj, cpu: info.ri_user_time + info.ri_system_time, memory: info.ri_phys_footprint)
    }

    private static let timebase: Double = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return Double(t.numer) / Double(t.denom) / 1e9
    }()
    private static func seconds(_ ticks: UInt64) -> Double { Double(ticks) * timebase }
}
