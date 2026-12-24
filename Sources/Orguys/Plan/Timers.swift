import SwiftUI
import OrguysCore

/// One 25-minute round of work on a task. Time worked counts even when stopped early.
@MainActor @Observable
final class FocusTimer {
    static let shared = FocusTimer()
    static let minutes = 25
    private(set) var taskID: UUID?
    private(set) var end: Date?
    private(set) var pausedLeft: TimeInterval?
    @ObservationIgnored private var worked: TimeInterval = 0
    @ObservationIgnored private var since: Date?
    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private var job: Task<Void, Never>?

    var isActive: Bool { taskID != nil }
    var isPaused: Bool { pausedLeft != nil }
    func left(_ now: Date = Date()) -> TimeInterval { max(0, pausedLeft ?? end?.timeIntervalSince(now) ?? 0) }

    func start(_ id: UUID, store: AppStore) {
        stop()
        self.store = store
        taskID = id; worked = 0
        run(Double(Self.minutes) * 60)
        if store.task(id)?.status == .todo { store.update(id) { $0.status = .doing } }
    }
    func togglePause() {
        if let left = pausedLeft { pausedLeft = nil; run(left) } else {
            pausedLeft = left(); bank(); job?.cancel(); end = nil
        }
    }
    func stop() { bank(); book(); clear() }

    private func run(_ seconds: TimeInterval) {
        since = Date(); end = Date().addingTimeInterval(seconds)
        job?.cancel()
        job = Task { [weak self] in
            // Sleeps through to the end (the clock keeps counting while the Mac sleeps), then checks once more.
            while let self, !Task.isCancelled, let end = self.end {
                let left = end.timeIntervalSinceNow
                if left <= 0 { self.finish(); return }
                try? await Task.sleep(for: .seconds(left))
            }
        }
    }
    private func finish() {
        let title = store?.task(taskID)?.title ?? ""
        if let s = since, let e = end { worked += max(0, e.timeIntervalSince(s)); since = nil }
        book(); clear()
        NotificationService.shared.alert("Fokus-Runde geschafft", title.isEmpty ? "Zeit für eine Pause." : "\(title): Zeit für eine Pause.")
    }
    private func bank() { if let s = since { worked += Date().timeIntervalSince(s); since = nil } }
    private func book() { if let id = taskID { store?.trackMinutes(Int((worked / 60).rounded()), on: id) }; worked = 0 }
    private func clear() { job?.cancel(); job = nil; taskID = nil; end = nil; pausedLeft = nil; since = nil }
}

func clockText(_ s: TimeInterval) -> String {
    let n = Int(s.rounded(.up))
    return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
}

struct FocusTimerButton: View {
    @Environment(AppStore.self) private var store
    let taskID: UUID
    private var timer: FocusTimer { .shared }
    var body: some View {
        if timer.taskID == taskID { FocusTimerControls() } else {
            Button { timer.start(taskID, store: store) } label: { Label("25 Min.", systemImage: "play.fill") }.buttonStyle(OutlineButtonStyle(height: 28))
        }
    }
}

struct FocusTimerControls: View {
    private var timer: FocusTimer { .shared }
    var body: some View {
        HStack(spacing: 6) {
            TimelineView(.periodic(from: .now, by: 1)) { t in Text(clockText(timer.left(t.date))).font(.ui(14, .semibold)).monospacedDigit() }
            Button { timer.togglePause() } label: { Image(systemName: timer.isPaused ? "play.fill" : "pause.fill") }
                .help(timer.isPaused ? "Weiter" : "Pause").accessibilityLabel(timer.isPaused ? "Weiter" : "Pause")
            Button { timer.stop() } label: { Image(systemName: "stop.fill") }.help("Beenden").accessibilityLabel("Timer beenden")
        }
        .buttonStyle(GhostButtonStyle(padding: 5))
    }
}

/// Timers started from a cooking step. They run on while you look at other pages.
@MainActor @Observable
final class CookTimers {
    static let shared = CookTimers()
    struct Item: Identifiable { let id = UUID(); var title: String; var end: Date; var stepID: UUID?; var rang = false }
    private(set) var items: [Item] = []
    @ObservationIgnored private var jobs: [UUID: Task<Void, Never>] = [:]

    func start(_ title: String, minutes: Int, step: UUID? = nil) {
        let item = Item(title: title, end: Date().addingTimeInterval(Double(minutes) * 60), stepID: step)
        items.append(item)
        jobs[item.id] = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let i = self.items.firstIndex(where: { $0.id == item.id }) else { return }
                let left = self.items[i].end.timeIntervalSinceNow
                if left <= 0 {
                    self.items[i].rang = true
                    NotificationService.shared.alert("Timer abgelaufen", title)
                    return
                }
                try? await Task.sleep(for: .seconds(left))
            }
        }
    }
    func timer(for step: UUID) -> Item? { items.first { $0.stepID == step } }
    func remove(_ id: UUID) { jobs.removeValue(forKey: id)?.cancel(); items.removeAll { $0.id == id } }
}

struct CookTimerChips: View {
    private var timers: CookTimers { .shared }
    var body: some View {
        ForEach(timers.items) { t in
            HStack(spacing: 6) {
                Image(systemName: t.rang ? "bell.fill" : "timer")
                Text(t.title).lineLimit(1).frame(maxWidth: 160)
                if t.rang { Text("fertig") } else { TimelineView(.periodic(from: .now, by: 1)) { c in Text(clockText(max(0, t.end.timeIntervalSince(c.date)))).monospacedDigit() } }
                Button { timers.remove(t.id) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }.buttonStyle(.plain).accessibilityLabel("Timer entfernen")
            }
            .font(.ui(13, .medium)).padding(.horizontal, 12).frame(height: 32)
            .background(Capsule().fill(t.rang ? Theme.accent.opacity(0.35) : Theme.muted))
        }
    }
}
