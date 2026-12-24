import SwiftUI
import OrguysCore

/// 25-minute rounds of work, one per task; several can run side by side. Time worked counts even when stopped early.
@MainActor @Observable
final class FocusTimer {
    static let shared = FocusTimer()
    static let minutes = 25
    struct Round: Identifiable {
        let id: UUID // the task
        var end: Date?
        var pausedLeft: TimeInterval?
        fileprivate var worked: TimeInterval = 0
        fileprivate var since: Date?
        var isPaused: Bool { pausedLeft != nil }
        func left(_ now: Date = Date()) -> TimeInterval { max(0, pausedLeft ?? end?.timeIntervalSince(now) ?? 0) }
        fileprivate mutating func bank(until now: Date = Date()) { if let s = since { worked += max(0, now.timeIntervalSince(s)); since = nil } }
    }
    private(set) var rounds: [Round] = []
    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private var jobs: [UUID: Task<Void, Never>] = [:]

    func round(_ task: UUID) -> Round? { rounds.first { $0.id == task } }

    /// Starts a round next to those already running; a task has one at a time.
    func start(_ id: UUID, store: AppStore) {
        guard round(id) == nil else { return }
        self.store = store
        rounds.append(Round(id: id))
        run(id, Double(Self.minutes) * 60)
        if store.task(id)?.status == .todo { store.update(id) { $0.status = .doing } }
    }
    func togglePause(_ id: UUID) {
        guard let i = rounds.firstIndex(where: { $0.id == id }) else { return }
        if let left = rounds[i].pausedLeft { rounds[i].pausedLeft = nil; run(id, left) } else {
            rounds[i].pausedLeft = rounds[i].left(); rounds[i].bank(); rounds[i].end = nil
            jobs.removeValue(forKey: id)?.cancel()
        }
    }
    func stop(_ id: UUID) { close(id, until: Date()) }
    func stopAll() { rounds.map(\.id).forEach(stop) }

    private func run(_ id: UUID, _ seconds: TimeInterval) {
        guard let i = rounds.firstIndex(where: { $0.id == id }) else { return }
        rounds[i].since = Date(); rounds[i].end = Date().addingTimeInterval(seconds)
        jobs[id]?.cancel()
        jobs[id] = Task { [weak self] in
            // Sleeps through to the end (the clock keeps counting while the Mac sleeps), then checks once more.
            while let self, !Task.isCancelled, let end = self.round(id)?.end {
                let left = end.timeIntervalSinceNow
                if left <= 0 { self.finish(id, end); return }
                try? await Task.sleep(for: .seconds(left))
            }
        }
    }
    private func finish(_ id: UUID, _ end: Date) {
        let title = store?.task(id)?.title ?? ""
        close(id, until: end)
        NotificationService.shared.alert("Fokus-Runde geschafft", title.isEmpty ? "Zeit für eine Pause." : "\(title): Zeit für eine Pause.")
    }
    private func close(_ id: UUID, until: Date) {
        jobs.removeValue(forKey: id)?.cancel()
        guard let i = rounds.firstIndex(where: { $0.id == id }) else { return }
        var r = rounds.remove(at: i)
        r.bank(until: until)
        store?.trackMinutes(Int((r.worked / 60).rounded()), on: id)
    }
}

func clockText(_ s: TimeInterval) -> String {
    let n = Int(s.rounded(.up))
    return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
}

struct FocusTimerButton: View {
    @Environment(AppStore.self) private var store
    let taskID: UUID
    var body: some View {
        if let r = FocusTimer.shared.round(taskID) { FocusTimerControls(round: r) } else {
            Button { FocusTimer.shared.start(taskID, store: store) } label: { Label("25 Min.", systemImage: "play.fill") }.buttonStyle(OutlineButtonStyle(height: 28))
        }
    }
}

struct FocusTimerControls: View {
    let round: FocusTimer.Round
    var body: some View {
        HStack(spacing: 6) {
            Group {
                if round.isPaused { Text(clockText(round.left())) } else {
                    TimelineView(.periodic(from: .now, by: 1)) { t in Text(clockText(round.left(t.date))) }
                }
            }
            .font(.ui(14, .semibold)).monospacedDigit()
            Button { FocusTimer.shared.togglePause(round.id) } label: { Image(systemName: round.isPaused ? "play.fill" : "pause.fill") }
                .help(round.isPaused ? "Weiter" : "Pause").accessibilityLabel(round.isPaused ? "Weiter" : "Pause")
            Button { FocusTimer.shared.stop(round.id) } label: { Image(systemName: "stop.fill") }.help("Beenden").accessibilityLabel("Timer beenden")
        }
        .buttonStyle(GhostButtonStyle(padding: 5))
    }
}

/// Kitchen timers: from a cooking step or free, as many at once as needed. They run on while you look at other pages.
/// While cooking together, those of the shared recipe are the same on every device (`onChange` sends, `receive` takes in).
@MainActor @Observable
final class CookTimers {
    static let shared = CookTimers()
    struct Item: Identifiable {
        let id = UUID()
        /// The same on every device that cooks along.
        var key = UUID().uuidString
        var title: String
        var minutes: Double
        var end: Date
        var recipeID: UUID?
        var stepID: UUID?
        /// Who started it, when that was somebody else.
        var by: String?
        var rang = false
    }
    private(set) var items: [Item] = []
    /// Called when a timer starts or goes away here (not for changes that came from others).
    @ObservationIgnored var onChange: ((Item, _ running: Bool) -> Void)?
    @ObservationIgnored private var jobs: [UUID: Task<Void, Never>] = [:]
    /// Stopped ones: a start that arrives after its stop must not bring them back.
    @ObservationIgnored private var gone: Set<String> = []

    /// What needs attention first: finished ones, then the next to finish.
    var ordered: [Item] { items.sorted { $0.end < $1.end } }
    func timer(for step: UUID) -> Item? { ordered.first { $0.stepID == step } }

    func start(_ title: String, minutes: Double, recipe: UUID? = nil) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        begin(Item(title: name.isEmpty ? "Timer \(RecipeFormat.duration(max(1, Int(minutes.rounded()))))" : String(name.prefix(60)),
                   minutes: minutes, end: Date().addingTimeInterval(minutes * 60), recipeID: recipe))
    }
    func start(step i: Int, of recipe: Recipe?, minutes: Double) {
        guard let recipe, recipe.steps.indices.contains(i) else { return }
        begin(Item(title: Self.title(recipe, i), minutes: minutes, end: Date().addingTimeInterval(minutes * 60), recipeID: recipe.id, stepID: recipe.steps[i].id))
    }
    private func begin(_ item: Item) { add(item); onChange?(item, true) }

    func remove(_ id: UUID) {
        guard let t = items.first(where: { $0.id == id }) else { return }
        drop(t); onChange?(t, false)
    }

    /// A timer somebody else started or stopped.
    func receive(_ t: SharedTimer, recipe: Recipe?, by: String) {
        guard let end = t.end else {
            gone.insert(t.id)
            if let mine = items.first(where: { $0.key == t.id && $0.recipeID == recipe?.id }) { drop(mine) }
            return
        }
        guard let recipe, !gone.contains(t.id), !items.contains(where: { $0.key == t.id }), items.count < SharedTimer.maxCount else { return }
        let step = t.step.flatMap { recipe.steps.indices.contains($0) ? $0 : nil }
        var item = Item(title: step.map { Self.title(recipe, $0) } ?? (t.title.isEmpty ? "Timer" : t.title), minutes: t.minutes, end: end,
                        recipeID: recipe.id, stepID: step.map { recipe.steps[$0].id }, by: by.isEmpty ? nil : by)
        item.key = t.id
        // Ended while this Mac was away: shown as finished, without ringing now.
        item.rang = end.timeIntervalSinceNow < -120
        add(item)
    }

    private static func title(_ r: Recipe, _ i: Int) -> String { "Schritt \(i + 1) · \(RecipeStructure.keywords(r.steps[i].text).first ?? r.title)" }

    private func add(_ item: Item) {
        items.append(item)
        guard !item.rang else { return }
        jobs[item.id] = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let i = self.items.firstIndex(where: { $0.id == item.id }) else { return }
                let left = self.items[i].end.timeIntervalSinceNow
                if left <= 0 {
                    self.items[i].rang = true
                    NotificationService.shared.alert("Timer abgelaufen", item.title)
                    return
                }
                try? await Task.sleep(for: .seconds(left))
            }
        }
    }
    private func drop(_ t: Item) {
        gone.insert(t.key)
        jobs.removeValue(forKey: t.id)?.cancel()
        items.removeAll { $0.id == t.id }
    }
}

struct CookCountdown: View {
    let timer: CookTimers.Item
    var body: some View {
        if timer.rang { Text("fertig") } else {
            TimelineView(.periodic(from: .now, by: 1)) { c in Text(clockText(max(0, timer.end.timeIntervalSince(c.date)))).monospacedDigit() }
        }
    }
}

/// Everything that runs, in the bar at the top: as many as fit, the rest behind "+2".
struct RunningTimers: View {
    @Environment(AppStore.self) private var store
    @ViewState private var showAll = false

    var body: some View {
        let focus = FocusTimer.shared.rounds, cook = CookTimers.shared.ordered
        let count = focus.count + cook.count
        if count > 0 {
            ViewThatFits(in: .horizontal) {
                ForEach(Array(stride(from: min(count, 4), through: 0, by: -1)), id: \.self) { row(focus, cook, shown: $0) }
            }
            .popover(isPresented: $showAll, arrowEdge: .bottom) { TimerList().environment(store) }
        }
    }

    private func row(_ focus: [FocusTimer.Round], _ cook: [CookTimers.Item], shown: Int) -> some View {
        let f = Array(focus.prefix(shown)), c = Array(cook.prefix(shown - f.count)), rest = focus.count + cook.count - f.count - c.count
        return HStack(spacing: 6) {
            ForEach(f) { r in
                chip {
                    Image(systemName: "timer").foregroundStyle(Theme.accent)
                    if let t = store.task(r.id) { Text(t.title).lineLimit(1).frame(maxWidth: 140) }
                    FocusTimerControls(round: r)
                }
            }
            ForEach(c) { t in CookTimerChip(timer: t) }
            if rest > 0 {
                Button { showAll = true } label: {
                    chip { Image(systemName: "timer"); Text(shown == 0 ? "\(rest) Timer" : "+\(rest)").monospacedDigit() }
                }
                .buttonStyle(.plain).help("Alle Timer zeigen").accessibilityLabel("\(rest) weitere Timer")
            }
        }
        .fixedSize()
    }

    private func chip<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        HStack(spacing: 6, content: content).font(.ui(13, .medium)).padding(.horizontal, 12).frame(height: 32).background(Capsule().fill(Theme.muted))
    }
}

struct CookTimerChip: View {
    let timer: CookTimers.Item
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: timer.rang ? "bell.fill" : "frying.pan")
            Text(timer.title).lineLimit(1).frame(maxWidth: 140).help(timer.by.map { "\(timer.title) · gestartet von \($0)" } ?? timer.title)
            CookCountdown(timer: timer)
            CookTimerStop(timer: timer)
        }
        .font(.ui(13, .medium)).padding(.horizontal, 12).frame(height: 32)
        .background(Capsule().fill(timer.rang ? Theme.accent.opacity(0.35) : Theme.muted))
    }
}

struct CookTimerStop: View {
    let timer: CookTimers.Item
    var body: some View {
        Button { CookTimers.shared.remove(timer.id) } label: {
            Image(systemName: timer.rang ? "checkmark" : "xmark").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(timer.rang ? "Bestätigen" : "Timer beenden").accessibilityLabel("\(timer.title): \(timer.rang ? "bestätigen" : "beenden")")
    }
}

/// All running timers under each other.
struct TimerList: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            Text("Timer").font(Typo.headline)
            ForEach(FocusTimer.shared.rounds) { r in
                line("timer", store.task(r.id)?.title ?? "Fokus", nil) { FocusTimerControls(round: r) }
            }
            ForEach(CookTimers.shared.ordered) { t in
                line(t.rang ? "bell.fill" : "frying.pan", t.title, t.by.map { "von \($0)" }) {
                    CookCountdown(timer: t).font(.ui(14, .semibold))
                    CookTimerStop(timer: t)
                }
            }
        }
        .padding(Theme.l).frame(width: 340, alignment: .leading)
    }

    private func line<V: View>(_ symbol: String, _ title: String, _ note: String?, @ViewBuilder _ trailing: () -> V) -> some View {
        HStack(spacing: Theme.s) {
            Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.ui(14)).lineLimit(1).help(title)
                if let note { Text(note).font(.ui(12)).foregroundStyle(Theme.mutedText) }
            }
            Spacer(minLength: Theme.s)
            trailing()
        }
        .frame(minHeight: 34)
    }
}

/// A timer of its own next to those of the steps: name if wanted, then a time.
struct NewTimerButton: View {
    let recipe: Recipe
    @ViewState private var open = false
    var body: some View {
        Button { open = true } label: { Label("Timer", systemImage: "timer") }
            .buttonStyle(OutlineButtonStyle())
            .help("Eigenen Timer stellen, so viele du brauchst")
            .popover(isPresented: $open, arrowEdge: .bottom) { NewTimerForm(recipeID: recipe.id) { open = false } }
    }
}

struct NewTimerForm: View {
    let recipeID: UUID
    let close: () -> Void
    @ViewState private var name = ""
    @ViewState private var minutes = ""
    private static let presets = [1, 3, 5, 8, 10, 15, 20, 30]

    var body: some View {
        let own = Double(minutes.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 0 && $0 <= 24 * 60 ? $0 : nil }
        VStack(alignment: .leading, spacing: Theme.m) {
            Text("Neuer Timer").font(Typo.headline)
            TextField("Wofür? (optional)", text: $name).fieldBox()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(Self.presets, id: \.self) { m in
                    Button { start(Double(m)) } label: { Text("\(m) min").fixedSize().frame(maxWidth: .infinity) }.buttonStyle(OutlineButtonStyle(height: 32))
                }
            }
            HStack(spacing: Theme.s) {
                TextField("Minuten", text: $minutes).fieldBox().onSubmit { if let own { start(own) } }
                Button("Starten") { if let own { start(own) } }.buttonStyle(PrimaryButtonStyle(height: 36)).disabled(own == nil)
            }
        }
        .padding(Theme.l).frame(width: 340)
    }

    private func start(_ m: Double) { CookTimers.shared.start(name, minutes: m, recipe: recipeID); close() }
}
