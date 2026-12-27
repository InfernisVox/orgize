import SwiftUI
import AppKit
import OrguysCore

/// "Glücksrad": choose a wheel → its list, pick or be asked → spin → result.
struct WheelPage: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Group {
            switch store.wheelRoute {
            case .all: WheelPicker()
            case .wheel(let s): WheelStage(source: s).id(s)
            case .edit(let id): if let l = store.wheelList(id) { WheelEditor(list: l).id(id) } else { WheelPicker() }
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
        .animation(Theme.snappy, value: store.wheelRoute)
    }
}

/// Side panel: all wheels and the lists behind them.
struct WheelPanel: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        PanelHeader(title: "Glücksrad") {
            Button { store.sheet = .newWheelList("") } label: { Image(systemName: "plus") }
                .buttonStyle(GhostButtonStyle(padding: 6)).foregroundStyle(Theme.mutedText)
                .help("Neue Liste").accessibilityLabel("Neue Liste")
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                PanelRow(title: "Alle Räder", selected: store.wheelRoute == .all) {
                    Image(systemName: "square.grid.2x2").font(.system(size: 13)).foregroundStyle(Theme.mutedText)
                } action: { store.wheelRoute = .all }
                row(.free)
                SectionLabel("Aus orguys").padding(.horizontal, 10).padding(.top, Theme.m).padding(.bottom, Theme.xs)
                row(.recipes)
                row(.movies)
                row(.tasks)
                if !store.data.wheel.lists.isEmpty {
                    SectionLabel("Listen").padding(.horizontal, 10).padding(.top, Theme.m).padding(.bottom, Theme.xs)
                    ForEach(store.data.wheel.lists) { l in
                        row(.list(l.id)).contextMenu {
                            Button("Bearbeiten") { store.wheelRoute = .edit(l.id) }
                            Button("Liste löschen", role: .destructive) { store.deleteWheelList(l.id) }
                        }
                    }
                }
            }
            .padding(Theme.m)
        }
        .scrollIndicators(.never)
    }

    private func row(_ s: WheelSource) -> some View {
        let n = store.wheelName(s)
        let on = store.wheelRoute == .wheel(s) || (store.wheelRoute.listID.map { .list($0) == s } ?? false)
        return PanelRow(title: n.name, count: WheelEntry.entries(s, in: store.data).count, selected: on) {
            Text(n.emoji).font(.system(size: 12))
        } action: { store.wheelRoute = .wheel(s) }
    }
}

// MARK: - Choice

struct WheelPicker: View {
    @Environment(AppStore.self) private var store
    var scrolls = true

    var body: some View {
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xl) {
                PageHeader(title: "Worüber soll das Rad entscheiden?", subtitle: "Liste wählen, drehen, machen.")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: Theme.gutter)], spacing: Theme.gutter) {
                    let sources = store.data.wheel.lists.map { WheelSource.list($0.id) } + [.recipes, .movies, .tasks, .free]
                    ForEach(Array(sources.enumerated()), id: \.element) { i, s in
                        WheelCard(source: s).appear(i)
                    }
                    NewListCard { store.sheet = .newWheelList("") }.appear(sources.count)
                }
            }
            .padding(Theme.page)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
    }
}

/// One wheel to choose; its small disc turns a little on hover.
private struct WheelCard: View {
    @Environment(AppStore.self) private var store
    let source: WheelSource
    @ViewState private var hover = false

    var body: some View {
        let n = store.wheelName(source), count = WheelEntry.entries(source, in: store.data).count
        Button { store.wheelRoute = .wheel(source) } label: {
            VStack(alignment: .leading, spacing: Theme.l) {
                ZStack {
                    WheelDisc(fields: Array(repeating: .init(emoji: "", title: ""), count: min(max(count, 2), 8)), labels: false, hub: 18)
                        .rotationEffect(.degrees(hover ? 135 : 0))
                        .opacity(count == 0 ? 0.35 : 1)
                        .animation(.spring(duration: 0.9, bounce: 0.25), value: hover)
                    Circle().fill(Theme.cardColor).frame(width: 46, height: 46)
                    Text(n.emoji).font(.system(size: 23))
                }
                .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text(n.name).font(.ui(17, .semibold)).lineLimit(1)
                    Text(subtitle(count)).font(.ui(13)).foregroundStyle(Theme.mutedText).lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                }
            }
            .pageCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverLift()
        .onHover { hover = $0 }
        .contextMenu {
            if case .list(let id) = source {
                Button("Bearbeiten") { store.wheelRoute = .edit(id) }
                Button("Liste löschen", role: .destructive) { store.deleteWheelList(id) }
            }
        }
    }

    private func subtitle(_ n: Int) -> String {
        switch source {
        case .recipes: return n == 0 ? "Noch keine Rezepte" : "\(n) \(n == 1 ? "Rezept" : "Rezepte") aus deiner Sammlung"
        case .movies: return n == 0 ? "Noch keine Filme gemerkt" : "\(n) \(n == 1 ? "Film" : "Filme") von deiner Watchlist"
        case .tasks: return n == 0 ? "Gerade nichts offen" : "\(n) \(n == 1 ? "Aufgabe" : "Aufgaben"), die du jetzt anfangen kannst"
        case .free: return "Schnell etwas eintippen und losdrehen"
        case .list(let id):
            let done = (store.wheelList(id)?.items.count ?? n) - n
            return "\(n) \(n == 1 ? "Idee" : "Ideen")" + (done > 0 ? " · \(done) schon gemacht" : "")
        }
    }
}

private struct NewListCard: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: Theme.m) {
                Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.accent)
                    .frame(width: 46, height: 46).background(Circle().fill(Theme.accentSoft))
                Text("Eigene Liste").font(.ui(15, .medium))
                Text("Restaurants, Ausflüge, wer abwäscht …").font(.ui(13)).foregroundStyle(Theme.mutedText)
            }
            .frame(maxWidth: .infinity, minHeight: 210)
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [6, 5])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverLift()
    }
}

// MARK: - One wheel

struct WheelStage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(WheelAudio.key) private var sound = true
    let source: WheelSource

    /// The list comes first; questions fill in the choice; then it turns.
    enum Phase: Equatable { case list, ask(Int), wheel }
    @ViewState private var phase = Phase.list
    @ViewState private var answers = WheelAnswers()
    @ViewState private var onlyPicked = false
    /// Drawn since the wheel was opened with this choice.
    @ViewState private var drawn: [UUID] = []
    @ViewState private var fields: [WheelEntry] = []
    /// Where the wheel rests between spins.
    @ViewState private var rest = 0.0
    @ViewState private var spin: WheelSpin?
    /// Films: the highlight instead of a wheel.
    @ViewState private var run: WheelRun?
    @ViewState private var started = Date()
    @ViewState private var winner: Int?
    @ViewState private var party: Date?
    @ViewState private var finish: Task<Void, Never>?
    @ViewState private var grab: (last: CGVector, moved: Double)?

    private var entries: [WheelEntry] { WheelEntry.entries(source, in: store.data) }
    private var picked: Binding<Set<UUID>> {
        Binding(get: { store.wheelPicks[source.key] ?? [] }, set: { store.wheelPicks[source.key] = $0 })
    }
    private var pool: [WheelEntry] {
        WheelDraw.pool(entries, picked: picked.wrappedValue, recent: store.data.wheel.recent[source.key] ?? [], drawn: drawn)
    }
    private var turning: Bool { spin != nil || run != nil }

    var body: some View {
        let entries = self.entries, questions = WheelQuestion.all(for: source, entries)
        GeometryReader { g in
            let side: CGFloat = g.size.width < 860 ? 264 : 340
            VStack(spacing: Theme.l) {
                header.padding(.horizontal, Theme.xl)
                switch phase {
                case .list:
                    if entries.isEmpty, source != .free {
                        empty.frame(maxWidth: 420, maxHeight: .infinity).padding(Theme.xl)
                    } else {
                        WheelChoice(source: source, entries: entries, picked: picked, onlyPicked: $onlyPicked,
                                    help: questions.isEmpty ? nil : { answers = WheelAnswers(); phase = .ask(0) }) { open() }
                            .transition(.offset(y: 16).combined(with: .opacity))
                    }
                case .ask(let step):
                    if questions.indices.contains(step) {
                        WheelQuestionCard(question: questions[step], number: step, total: questions.count, entries: entries, answers: answers,
                                          back: { phase = step > 0 ? .ask(step - 1) : .list }) { a in
                            answers = a
                            if step + 1 < questions.count { phase = .ask(step + 1) } else { choose() }
                        } skip: { choose() }
                            .id(step)
                            .transition(.asymmetric(insertion: .offset(x: 40).combined(with: .opacity), removal: .offset(x: -40).combined(with: .opacity)))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.horizontal, Theme.xl)
                    }
                case .wheel:
                    HStack(alignment: .center, spacing: Theme.xl) {
                        VStack(spacing: Theme.m) {
                            if source == .movies {
                                FilmWall(films: fields.compactMap { store.movie($0.id) }, run: run, started: started, winner: winner,
                                         size: CGSize(width: max(200, g.size.width - side - 3 * Theme.xl - 24), height: max(200, g.size.height - 170))) { calm in
                                    WheelAudio.shared.tick(calm: calm)
                                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                }
                            } else {
                                wheel(max(240, min(g.size.width - side - 3 * Theme.xl, g.size.height - 150, 640)))
                            }
                            note
                        }
                        .frame(maxWidth: .infinity)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                        aside.frame(width: side).frame(maxHeight: .infinity)
                    }
                    .frame(maxHeight: .infinity)
                    .padding(.horizontal, Theme.xl)
                }
            }
            .padding(.vertical, phase == .list ? 0 : Theme.xl).padding(.top, phase == .list ? Theme.xl : 0)
            .overlay {
                if let party { WheelConfetti(start: party, origin: UnitPoint(x: (g.size.width - side - Theme.xl) / 2 / max(g.size.width, 1), y: 0.45)) }
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0.2), value: phase)
        .onAppear { WheelAudio.shared.prepare() }
        .onDisappear { finish?.cancel() }
        // Ticked off, edited, synced from elsewhere …
        .onChange(of: entries) { old, now in
            let ids = Set(now.map(\.id)), had = !picked.wrappedValue.isEmpty
            picked.wrappedValue.formIntersection(ids)
            guard phase == .wheel, !turning, winner == nil || !ids.contains(winnerEntry?.id ?? UUID()) else { return }
            // The last chosen one is done: back to the list, not on with everything.
            if now.isEmpty || had && picked.wrappedValue.isEmpty { toList() } else { refill() }
        }
    }

    private var winnerEntry: WheelEntry? { winner.flatMap { fields.indices.contains($0) ? fields[$0] : nil } }

    // MARK: Between list, questions and wheel

    private func toList() { finish?.cancel(); spin = nil; run = nil; winner = nil; party = nil; phase = .list }

    /// The answers become a choice in the list, where it can still be changed.
    private func choose() {
        picked.wrappedValue = answers.isEmpty ? [] : Set(entries.filter(answers.fits).map(\.id))
        onlyPicked = !answers.isEmpty
        phase = .list
    }

    /// Shows the wheel and sets it off as soon as it is there.
    private func open() {
        drawn = []
        refill(fresh: true)
        guard !fields.isEmpty else { return }
        phase = .wheel
        finish?.cancel()
        finish = Task { @MainActor in
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.05 : 0.5))
            if !Task.isCancelled { turn() }
        }
    }

    // MARK: Header

    private var header: some View {
        let n = store.wheelName(source)
        return HStack(spacing: Theme.m) {
            Button { if phase == .list { store.wheelRoute = .all } else { toList() } } label: { Image(systemName: "chevron.left") }
                .buttonStyle(IconButtonStyle()).help(phase == .list ? "Alle Räder" : "Zur Liste").accessibilityLabel(phase == .list ? "Alle Räder" : "Zur Liste")
            Text("\(n.emoji) \(n.name)").font(Typo.title).lineLimit(1)
            Spacer(minLength: 0)
            Button { sound.toggle(); if sound { WheelAudio.shared.tick(calm: 1) } } label: {
                Image(systemName: sound ? "speaker.wave.2" : "speaker.slash").contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(IconButtonStyle()).help(sound ? "Ton ausschalten" : "Ton einschalten").accessibilityLabel(sound ? "Ton ausschalten" : "Ton einschalten")
            if case .list(let id) = source {
                Button("Bearbeiten") { store.wheelRoute = .edit(id) }.buttonStyle(OutlineButtonStyle())
            } else if source == .movies {
                Button("Zur Watchlist") { store.section = .movies }.buttonStyle(OutlineButtonStyle())
            }
        }
        .frame(height: 34)
    }

    // MARK: Wheel

    private func wheel(_ size: CGFloat) -> some View {
        let hub = max(38, size * 0.105), disc = size - 40, spinning = spin != nil
        return TimelineView(.animation(paused: !spinning && party == nil)) { tl in
            let t = tl.date.timeIntervalSince(started)
            let angle = spin?.angle(at: t) ?? rest
            let field = WheelSpin.field(at: angle, of: fields.count)
            ZStack {
                WheelRim(mode: spinning ? .spinning : party != nil ? .won : .rest,
                         phase: Int((spinning ? t * 14 : party.map { tl.date.timeIntervalSince($0) * 6 } ?? 0)))
                    .equatable()
                ZStack {
                    WheelDisc(fields: fields.map { .init(emoji: $0.emoji, title: $0.title) }, hub: hub + 8).equatable()
                    // Everything but the winner steps back.
                    if let winner, fields.count > 1 {
                        let s = 360 / Double(fields.count), a = Double(winner) * s - 90
                        WheelSector(from: a + s, to: a + 360).fill(.black.opacity(0.72)).transition(.opacity)
                        WheelSector(from: a, to: a + s).stroke(Theme.Beige.s50, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                            .shadow(color: Theme.lime.opacity(0.8), radius: 10).transition(.opacity)
                    }
                }
                .frame(width: disc, height: disc)
                .rotationEffect(.degrees(angle))
                .contentShape(Circle())
                .gesture(fling(disc))
                hubButton(hub)
                WheelPointer()
                    .fill(LinearGradient(colors: [Theme.Beige.s50, Theme.Beige.s300], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) { Circle().fill(Theme.Green.s900).frame(width: 8, height: 8).padding(.top, 9) }
                    .frame(width: 26, height: 44)
                    .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                    .rotationEffect(.degrees(spin?.pointer(at: t) ?? 0), anchor: UnitPoint(x: 0.5, y: 0.3))
                    .offset(y: -size / 2 + 14)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .onChange(of: field) {
                guard let spin else { return }
                WheelAudio.shared.tick(calm: 1 - min(1, abs(spin.speed(at: t)) / 500))
                // A click on the trackpad for every peg.
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Theme.lime.opacity(spinning ? 0.22 : winner != nil ? 0.16 : 0.05), radius: spinning ? 50 : 30)
        .animation(.easeInOut(duration: 0.5), value: spinning)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Glücksrad mit \(fields.count) Feldern")
    }

    private func hubButton(_ r: CGFloat) -> some View {
        Button { turn() } label: {
            ZStack {
                Circle().fill(Theme.Green.s900)
                Circle().fill(RadialGradient(colors: [Theme.Green.s200, Theme.lime], center: .init(x: 0.4, y: 0.3), startRadius: 0, endRadius: r * 1.4)).padding(5)
                Text(spin != nil ? "…" : winner != nil ? "Nochmal" : "Drehen")
                    .font(.ui(max(12, r * 0.29), .bold)).foregroundStyle(Theme.Green.s900)
            }
            .frame(width: 2 * r, height: 2 * r)
            .contentShape(Circle())
        }
        .buttonStyle(HubStyle())
        .disabled(spin != nil || fields.isEmpty)
        .modifier(WheelDefaultAction(on: !store.showQuickAdd && !store.showPalette))
        .help("Drehen – oder das Rad mit der Maus anschubsen")
    }

    private struct HubStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Inner(c: configuration) }
        struct Inner: View {
            let c: Configuration
            @ViewState private var hover = false
            var body: some View {
                c.label.scaleEffect(c.isPressed ? 0.92 : hover ? 1.06 : 1)
                    .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                    .onHover { hover = $0 }
                    .animation(.spring(duration: 0.3, bounce: 0.4), value: hover)
                    .animation(.spring(duration: 0.2, bounce: 0.4), value: c.isPressed)
            }
        }
    }

    /// Turn the wheel by hand; let go with a push and it spins that way.
    private func fling(_ disc: CGFloat) -> some Gesture {
        let c = disc / 2
        func at(_ p: CGPoint) -> CGVector { CGVector(dx: p.x - c, dy: p.y - c) }
        return DragGesture(minimumDistance: 3, coordinateSpace: .local)
            .onChanged { d in
                guard spin == nil, !fields.isEmpty else { return }
                let now = at(d.location), delta = WheelPush.turned(from: grab?.last ?? at(d.startLocation), to: now)
                grab = (now, (grab?.moved ?? 0) + delta)
                rest += delta
            }
            .onEnded { d in
                guard let g = grab else { return }
                grab = nil
                if let clockwise = WheelPush.direction(at: at(d.location), velocity: d.velocity, moved: g.moved) { turn(clockwise: clockwise, thrown: true) }
            }
    }

    /// What is on the wheel, if that is not simply everything.
    private var note: some View {
        let chosen = picked.wrappedValue.count, total = chosen > 0 ? chosen : entries.count, n = pool.count
        let notes = [chosen > 0 ? "Deine Auswahl" : nil, n > fields.count ? "\(fields.count) von \(n) auf dem Rad" : nil,
                     total > n ? "\(total - n) \(total - n == 1 ? "setzt" : "setzen") aus" : nil].compactMap { $0 }
        return Text(turning || notes.isEmpty ? " " : notes.joined(separator: " · ")).font(.ui(12.5)).foregroundStyle(Theme.mutedText).lineLimit(1)
            .help(total > n ? "Was gerade gezogen wurde, pausiert ein paar Runden" : "")
    }

    // MARK: Turning

    private func refill(fresh: Bool = false) {
        var g = SystemRandomNumberGenerator()
        winner = nil; party = nil
        fields = WheelDraw.fields(pool, keeping: fresh ? [] : fields, using: &g)
    }

    private func turn(clockwise: Bool = true, thrown: Bool = false) {
        guard !turning, phase == .wheel else { return }
        if winner != nil { refill() }
        guard !fields.isEmpty else { return }
        party = nil
        let target = Int.random(in: fields.indices), length: Double
        started = Date()
        if source == .movies {
            let r = WheelRun(to: target, of: fields.count, from: .random(in: fields.indices))
            length = reduceMotion ? 0.02 : r.duration
            if !reduceMotion { run = r }
        } else {
            let s = WheelSpin(from: rest, to: target, of: fields.count, offset: .random(in: 0...1), turns: .random(in: 5...7),
                              clockwise: clockwise, duration: reduceMotion ? 0.02 : .random(in: 4.8...5.6), windUp: thrown || reduceMotion ? 0 : 0.35)
            length = s.duration + 0.15
            spin = s
        }
        WheelAudio.shared.play(.start)
        finish?.cancel()
        finish = Task { @MainActor in
            try? await Task.sleep(for: .seconds(length))
            if !Task.isCancelled { land(on: target) }
        }
    }

    private func land(on target: Int) {
        // Not reduced to 0 … 360: the change below is animated and would turn the wheel back.
        if let spin { rest = spin.end }
        guard fields.indices.contains(target) else { spin = nil; run = nil; return }
        let e = fields[target]
        // In one step, otherwise the list of fields flashes up in between.
        withAnimation(.spring(duration: 0.55, bounce: 0.35)) { spin = nil; run = nil; winner = target }
        WheelAudio.shared.play(.win)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        AccessibilityNotification.Announcement("Gezogen: \(e.title)").post()
        drawn.append(e.id)
        store.wheelDrew(e.id, from: source)
        guard !reduceMotion else { return }
        let now = Date()
        party = now
        finish = Task { @MainActor in
            try? await Task.sleep(for: .seconds(WheelConfetti.length))
            if !Task.isCancelled, party == now { party = nil }
        }
    }

    // MARK: Beside the wheel

    @ViewBuilder
    private var aside: some View {
        if let e = winnerEntry {
            ViewThatFits(in: .vertical) {
                WheelResult(entry: e, source: source) { turn() }
                WheelResult(entry: e, source: source, compact: true) { turn() }
                ScrollView { WheelResult(entry: e, source: source) { turn() } }.scrollIndicators(.never)
            }
            .transition(.asymmetric(insertion: .scale(scale: 0.7).combined(with: .opacity).combined(with: .offset(x: -40)), removal: .opacity))
        } else if turning {
            ticker.transition(.opacity)
        } else {
            VStack(alignment: .leading, spacing: Theme.s) {
                SectionLabel(source == .movies ? "Zur Wahl" : "Auf dem Rad")
                ViewThatFits(in: .vertical) {
                    rows
                    ScrollView { rows }.scrollIndicators(.never)
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
    }

    /// What is under the pointer right now, large.
    private var ticker: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(started)
            let i = run?.index(at: t) ?? WheelSpin.field(at: spin?.angle(at: t) ?? rest, of: fields.count)
            if fields.indices.contains(i) {
                let e = fields[i]
                VStack(alignment: .leading, spacing: Theme.m) {
                    if let m = store.movie(e.id) { MoviePoster(m).equatable().frame(width: 150) }
                    else if !e.emoji.isEmpty { Text(e.emoji).font(.system(size: 54)) }
                    Text(e.title).font(.ui(24, .semibold)).tracking(-0.3).lineLimit(3, reservesSpace: true).foregroundStyle(Theme.foreground.opacity(0.9))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .accessibilityHidden(true)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(fields.enumerated()), id: \.element.id) { i, e in
                HStack(spacing: Theme.s) {
                    if source != .movies { ProjectDot(color: WheelColors.fill(i, of: fields.count)) }
                    Text(e.title).font(.ui(13.5)).lineLimit(1).help(e.title)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Theme.s).frame(height: 30)
            }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            switch source {
            case .recipes:
                Text("Noch keine Rezepte").font(Typo.headline)
                Text("Sobald du welche gespeichert hast, landen sie hier auf dem Rad.").font(.ui(13.5)).foregroundStyle(Theme.mutedText)
                Button("Zu den Rezepten") { store.section = .recipes }.buttonStyle(PrimaryButtonStyle(height: 34))
            case .movies:
                Text("Noch keine Filme gemerkt").font(Typo.headline)
                Text("Filme von deiner Watchlist, die du noch nicht gesehen hast, stehen hier zur Wahl.").font(.ui(13.5)).foregroundStyle(Theme.mutedText)
                Button("Film hinzufügen") { store.section = .movies; store.sheet = .addMovie }.buttonStyle(PrimaryButtonStyle(height: 34))
            case .tasks:
                Text("Nichts zu verteilen").font(Typo.headline)
                Text("Es gibt gerade keine offene Aufgabe, die du sofort anfangen könntest.").font(.ui(13.5)).foregroundStyle(Theme.mutedText)
            case .list(let id) where store.wheelList(id)?.items.isEmpty == false:
                Text("Alles gemacht!").font(Typo.headline)
                Text("Jede Idee dieser Liste ist abgehakt. Hol sie zurück oder trag neue ein.").font(.ui(13.5)).foregroundStyle(Theme.mutedText)
                Button("Alle zurückholen") { store.setWheelItemsDone(in: id, false) }.buttonStyle(PrimaryButtonStyle(height: 34))
            case .list(let id):
                Text("Die Liste ist noch leer").font(Typo.headline)
                Button("Ideen eintragen") { store.wheelRoute = .edit(id) }.buttonStyle(PrimaryButtonStyle(height: 34))
            case .free: EmptyView()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Questions

/// One question at a time. Every answer says how much it leaves; answers that leave nothing cannot be chosen.
struct WheelQuestionCard: View {
    let question: WheelQuestion
    let number: Int
    let total: Int
    let entries: [WheelEntry]
    let answers: WheelAnswers
    let back: () -> Void
    let choose: (WheelAnswers) -> Void
    let skip: () -> Void

    var body: some View {
        VStack(spacing: Theme.xl) {
            HStack(spacing: 6) {
                ForEach(0..<total, id: \.self) { i in
                    Capsule().fill(i <= number ? Theme.accent : Theme.borderStrong).frame(width: i == number ? 26 : 10, height: 5)
                }
            }
            .accessibilityElement().accessibilityLabel("Frage \(number + 1) von \(total)")
            Text(question.title).font(.ui(28, .semibold)).tracking(-0.4).multilineTextAlignment(.center)
            ViewThatFits(in: .vertical) {
                options
                ScrollView { options }.scrollIndicators(.never)
            }
            .frame(maxWidth: width)
            HStack {
                Button(number > 0 ? "Zurück" : "Zur Liste", action: back).buttonStyle(GhostButtonStyle())
                Spacer()
                if number > 0 { Button("Rest überspringen", action: skip).buttonStyle(GhostButtonStyle()) }
            }
            .font(.ui(13)).foregroundStyle(Theme.mutedText).frame(maxWidth: width)
        }
    }

    /// Many answers (categories, projects) go into two columns.
    private var columns: Int { question.options.count > 6 ? 2 : 1 }
    private var width: CGFloat { columns == 2 ? 620 : 420 }

    private var options: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.s), count: columns), spacing: Theme.s) {
            ForEach(Array(question.options.enumerated()), id: \.element.id) { i, o in
                let a = question.apply(o.answer, to: answers), n = entries.filter(a.fits).count
                OptionRow(label: o.label, count: n, muted: o.answer == .any) { choose(a) }.disabled(n == 0).appear(i)
            }
        }
    }

    private struct OptionRow: View {
        let label: String
        let count: Int
        let muted: Bool
        let action: () -> Void
        @Environment(\.isEnabled) private var enabled
        @ViewState private var hover = false
        var body: some View {
            Button(action: action) {
                HStack {
                    Text(label).font(.ui(15.5, .medium)).lineLimit(1).foregroundStyle(muted && !hover ? Theme.mutedText : Theme.foreground)
                    Spacer()
                    Text(count == 0 ? "nichts dabei" : "\(count)").font(.ui(13)).monospacedDigit().foregroundStyle(Theme.mutedText)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(hover ? Theme.accent : Theme.mutedText).offset(x: hover ? 3 : 0)
                }
                .padding(.horizontal, Theme.l).frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover ? Theme.accentSoft : Theme.cardColor))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(hover ? Theme.accent.opacity(0.6) : Theme.border))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(enabled ? 1 : 0.45)
            .onHover { hover = $0 && enabled }
            .animation(Theme.quick, value: hover)
        }
    }
}

// MARK: - Result

struct WheelResult: View {
    @Environment(AppStore.self) private var store
    let entry: WheelEntry
    let source: WheelSource
    /// Low windows: no picture, less text, so the buttons stay in view.
    var compact = false
    let again: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.l) {
            if compact {
                if let m = store.movie(entry.id) { IMDbBadge(movie: m, large: true) }
            } else if let m = store.movie(entry.id) {
                HStack(alignment: .bottom, spacing: Theme.l) { MoviePoster(m).equatable().frame(width: 120); IMDbBadge(movie: m, large: true) }
            } else if let r = store.recipe(entry.id), r.imageFile != nil {
                RecipeImage(recipe: r, height: 150, corner: 10).frame(maxWidth: .infinity)
            } else if !entry.emoji.isEmpty {
                Text(entry.emoji).font(.system(size: 46))
            }
            VStack(alignment: .leading, spacing: 6) {
                if !entry.groups.isEmpty { Text(entry.groups.joined(separator: ", ")).font(.ui(12.5, .medium)).foregroundStyle(Theme.accent) }
                Text(entry.title).font(.ui(24, .semibold)).tracking(-0.3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if !entry.detail.isEmpty {
                Text(entry.detail).lineLimit(compact ? 3 : source == .movies ? 4 : 8).font(.ui(14.5)).lineSpacing(3).foregroundStyle(Theme.foreground.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
            if entry.timeLabel != nil || entry.cost != nil {
                HStack(spacing: 6) {
                    if let t = entry.timeLabel { Badge(text: t, systemImage: "clock") }
                    if let c = entry.cost { Badge(text: c.label, systemImage: "eurosign") }
                }
            }
            VStack(spacing: Theme.s) {
                switch source {
                case .recipes:
                    primary("Rezept öffnen") { store.openRecipeID = entry.id; store.section = .recipes }
                    secondary("Als gekocht markieren")
                case .movies:
                    primary("Details ansehen") { store.sheet = .movie(entry.id) }
                    secondary("Als gesehen markieren")
                case .tasks:
                    primary("Aufgabe öffnen") { store.reveal(entry.id) }
                    secondary("Erledigt")
                case .list:
                    primary("Als gemacht abhaken") { store.finishWheelResult(entry.id, from: source) }
                case .free:
                    primary("Vom Rad nehmen") { store.finishWheelResult(entry.id, from: source) }
                }
                Button(action: again) { Label("Nochmal drehen", systemImage: "arrow.clockwise").frame(maxWidth: .infinity) }
                    .buttonStyle(OutlineButtonStyle(height: 38))
                    // The wheel has ↩ on its hub; films have no hub.
                    .modifier(WheelDefaultAction(on: source == .movies && store.sheet == nil && !store.showQuickAdd && !store.showPalette))
            }
        }
        .padding(compact ? Theme.l : Theme.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.cardColor))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.accent.opacity(0.45)))
        .shadow(color: Theme.lime.opacity(0.12), radius: 24)
    }

    private func primary(_ t: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Text(t).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle(height: 40))
    }
    private func secondary(_ t: String) -> some View {
        Button { store.finishWheelResult(entry.id, from: source) } label: { Text(t).frame(maxWidth: .infinity) }.buttonStyle(OutlineButtonStyle(height: 38))
    }
}
