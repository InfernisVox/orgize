import SwiftUI
import OrguysCore

struct IslandView: View {
    @Environment(AppStore.self) private var store
    @Environment(IslandModel.self) private var model
    let onOpen: (IslandController.OpenAction) -> Void
    let onCollapse: () -> Void
    var onMove: (IslandController.Gesture) -> Void = { _ in }
    var onResize: (IslandController.Gesture) -> Void = { _ in }
    var onWings: () -> Void = {}
    var onDragOver: (Bool) -> Void = { _ in }

    @AppStorage("islandQuickNote") private var selectedNote = 0
    @ViewState private var converted: UUID?
    @ViewState private var converting = false
    @ViewState private var moveActive = false
    @ViewState private var resizeActive = false
    @ViewState private var dropping = false
    @FocusState private var editorFocused: Bool

    var body: some View {
        let s = store.data.island
        let expanded = model.expanded
        let notch = model.notchSize
        let big = model.expandedSize
        let small = model.collapsedSize
        let floating = model.floating
        let corner = CGFloat(s.cornerRadius)
        let shape = IslandShape(bottomRadius: expanded ? corner : small.height / 2.2,
                                topRadius: floating ? 0 : (expanded ? 12 : 6),
                                topRound: floating ? (expanded ? corner : small.height / 2) : 0)
        // The body grows out of its anchor: top edge fixed, bottom edge drops down, sides widen.
        islandFill(shape, look: s.look, strength: s.gradientStrength, expanded: expanded)
            .frame(width: expanded ? big.width : small.width, height: expanded ? big.height : small.height)
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    if expanded {
                        // Fixed box below the notch band, aligned to its top: content taller than the box is
                        // cut off at the bottom instead of being centred, which pushed it up into the notch.
                        expandedContent(s)
                            .frame(width: big.width - 36, height: max(0, big.height - model.topInset - 14), alignment: .top)
                            .clipped()
                            .padding(.top, model.topInset + 2)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .offset(y: -14))
                                    .animation(.easeOut(duration: 0.24).delay(0.08)),
                                removal: .opacity.animation(.easeIn(duration: 0.1))))
                    } else {
                        collapsedContent(s, size: small, middle: model.atNotch ? notch.width : nil)
                            .transition(.opacity.animation(.easeOut(duration: 0.12)))
                    }
                }
                .frame(width: max(big.width, small.width), alignment: .top)
            }
            .overlay(alignment: .top) { if expanded { moveGrip } }
            .overlay(alignment: .bottomTrailing) { if expanded { resizeGrip(corner: corner) } }
            // Content is revealed by the growing shape, like a curtain from the top.
            .clipShape(shape)
            .contentShape(shape)
            .modifier(ShelfDrop(on: s.showShelf, over: $dropping, changed: onDragOver))
            // Soft shadow in two layers; the window has room for it (IslandModel.shadowMargin).
            .shadow(color: .black.opacity(expanded || floating ? 0.22 : 0), radius: expanded ? 18 : 9, y: expanded ? 8 : 4)
            .shadow(color: .black.opacity(expanded || floating ? 0.18 : 0), radius: 2, y: 1)
            .padding(.top, model.shadowTop)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
        .onChange(of: editorFocused) { _, f in model.editing = f }
        .onChange(of: store.data.events) { EventClock.shared.refresh() }
        // A longer date or count needs wider wings.
        .onChange(of: IslandView.wingWidth(s, store.planner)) { _, _ in onWings() }
    }

    @ViewBuilder
    private func islandFill(_ shape: IslandShape, look: IslandSettings.Look, strength: Double, expanded: Bool) -> some View {
        switch look {
        case .black: shape.fill(Color.black)
        case .gradient:
            shape.fill(Color.black)
                .overlay(
                    ZStack {
                        LinearGradient(stops: [.init(color: Theme.Green.s800, location: 0),
                                               .init(color: Color(hex: "#05200C"), location: 0.4),
                                               .init(color: .black, location: 0.9)],
                                       startPoint: .bottomLeading, endPoint: .topTrailing)
                        Image(decorative: Grain.island, scale: 2).resizable(resizingMode: .tile)
                    }
                    .clipShape(shape)
                    .opacity(expanded ? strength : 0)
                    .animation(.easeOut(duration: 0.25), value: expanded))
        case .glass:
            shape.fill(.ultraThinMaterial)
                .overlay(shape.fill(Color.black.opacity(0.45)))
                .overlay(shape.stroke(Theme.beige.opacity(0.12), lineWidth: 1))
        }
    }

    // MARK: Grips to move and resize (like NotchNook / Boring Notch)

    /// Small handle at the top: drag along the edge, or down to let the island float.
    private var moveGrip: some View {
        // One view with one identity for both looks: while dragging, the island leaves the notch, and swapping
        // the view then would cut the gesture off in the middle (position lost, island stuck in "dragging").
        let notch = model.atNotch
        let band = max(18, model.topInset)
        return ZStack(alignment: .bottom) {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Theme.beige.opacity(moveActive ? 0.95 : 0.55))
                .frame(maxHeight: .infinity)
                .opacity(notch ? 1 : 0)
            Capsule()
                .fill(Theme.beige.opacity(moveActive ? 0.7 : 0.28))
                .frame(width: 38, height: 4)
                .padding(.bottom, model.floating ? 6 : 8)
                .opacity(notch ? 0 : 1)
        }
        .frame(width: notch ? 44 : 90, height: model.floating ? 18 : band)
        .contentShape(Rectangle())
        .pointerStyle(moveActive ? .grabActive : .grabIdle)
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { _ in
                if !moveActive { moveActive = true; onMove(.began) }
                onMove(.changed)
            }
            .onEnded { _ in moveActive = false; onMove(.ended) })
        .help("Ziehen zum Verschieben: oben entlang oder nach unten frei platzieren")
        // Over the notch the middle is the camera: the handle sits left of it, in the menu-bar band.
        // Last, so that the area to grab moves along with the symbol.
        .offset(x: notch ? -model.notchSize.width / 2 - 26 : 0)
    }

    /// Corner handle at the bottom right: drag to change width and height.
    private func resizeGrip(corner: CGFloat) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 11, y: 2)); p.addLine(to: CGPoint(x: 2, y: 11))
            p.move(to: CGPoint(x: 11, y: 7)); p.addLine(to: CGPoint(x: 7, y: 11))
        }
        .stroke(Theme.beige.opacity(resizeActive ? 0.8 : 0.35), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        .frame(width: 13, height: 13)
        .frame(width: 26, height: 26)
        .contentShape(Rectangle())
        .pointerStyle(.frameResize(position: .bottomTrailing))
        .padding(.trailing, max(4, corner * 0.3)).padding(.bottom, max(4, corner * 0.3))
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { _ in
                if !resizeActive { resizeActive = true; onResize(.began) }
                onResize(.changed)
            }
            .onEnded { _ in resizeActive = false; onResize(.ended) })
        .help("Ziehen, um die Größe zu ändern")
    }

    // MARK: Collapsed: two tiny "live activity" wings beside the notch

    @ViewBuilder
    private func collapsedContent(_ s: IslandSettings, size: CGSize, middle: CGFloat?) -> some View {
        if model.coveredLeft > 0 || model.coveredRight > 0 {
            let event = EventClock.shared.event
            let both = s.leftWing != .none && s.rightWing != .none && s.leftWing != s.rightWing
            ViewThatFits(in: .horizontal) {
                if let event { EventWing(event: event) }
                if both { HStack(spacing: 10) { wingView(s.leftWing); wingView(s.rightWing) }.fixedSize() }
                wingView(s.leftWing == .none ? s.rightWing : s.leftWing).fixedSize()
                Color.clear.frame(width: 1)
            }
            .padding(.horizontal, IslandView.wingInset)
            .frame(width: max(0, size.width - model.coveredLeft - model.coveredRight), height: size.height)
            .padding(.leading, model.coveredLeft).padding(.trailing, model.coveredRight)
        } else {
            wings(s, size: size, middle: middle)
        }
    }

    private func wings(_ s: IslandSettings, size: CGSize, middle: CGFloat?) -> some View {
        let wing = model.wingWidth
        let ear = IslandView.wingInset
        return HStack(spacing: 0) {
            wingView(s.leftWing).padding(.leading, ear).frame(width: wing)
            if let middle {
                Spacer().frame(width: middle)
            } else {
                // No notch to frame: a calm centre mark instead of an empty strip.
                ZStack {
                    if s.leftWing == .none && s.rightWing == .none || wing < 12 {
                        HStack(spacing: 6) {
                            wingView(s.leftWing == .none ? .openCount : s.leftWing)
                            if s.rightWing != .none && s.rightWing != s.leftWing { wingView(s.rightWing) }
                        }
                    } else {
                        Capsule().fill(Theme.beige.opacity(0.18)).frame(width: 26, height: 4)
                    }
                }
                .frame(width: max(0, size.width - wing * 2))
            }
            Group { if let e = EventClock.shared.event { EventWing(event: e) } else { wingView(s.rightWing) } }
                .padding(.trailing, ear).frame(width: wing)
        }
        .frame(height: size.height)
        .clipped()
    }

    /// The closed shape curves inwards at its outer edge; wing content keeps clear of that.
    static let wingInset: CGFloat = 8

    /// Width the wings need so nothing in them is cut off („−12 T“, „morgen“). Both sides get the same width,
    /// so the island stays centred on the notch. 0 = the user hid the wings.
    static func wingWidth(_ s: IslandSettings, _ planner: Planner) -> CGFloat {
        let wanted = CGFloat(s.wingWidth)
        // An appointment about to start shows even with the wings switched off.
        let event = EventClock.shared.event == nil ? 0
            : ceil((EventClock.shared.text as NSString).size(withAttributes: [.font: EventWing.font]).width) + wingInset + 8
        guard wanted >= 12 else { return max(wanted, event) }
        func need(_ wing: IslandSettings.Wing) -> CGFloat {
            let text: String, size: CGFloat
            switch wing {
            case .openCount: text = planner.openCount == 0 ? "✓" : "\(planner.openCount)"; size = 12
            case .nextDue:
                guard let end = planner.upcoming(limit: 1).first?.interval?.end else { return 0 }
                text = shortDue(end); size = 11
            default: return 0
            }
            let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
            return ceil((text as NSString).size(withAttributes: [.font: font]).width) + wingInset + 6
        }
        return max(wanted, need(s.leftWing), need(s.rightWing), event)
    }

    @ViewBuilder
    private func wingView(_ wing: IslandSettings.Wing) -> some View {
        let planner = store.planner
        switch wing {
        case .openCount:
            let open = planner.openCount
            Text(open == 0 ? "✓" : "\(open)")
                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                .foregroundStyle(open == 0 ? Color.green : Theme.beige.opacity(0.9))
                .help("\(open) offene Aufgaben diese Woche")
        case .nextDue:
            if let next = planner.upcoming(limit: 1).first, let i = next.interval {
                Text(IslandView.shortDue(i.end))
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).fixedSize()
                    .foregroundStyle(i.end < Cal.day(Date()) ? Color.red : Theme.lime)
                    .help("Als Nächstes: \(next.title)")
            } else {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.green)
            }
        case .todayProgress:
            let today = store.data.tasks.filter { t in t.interval.map { Calendar.current.isDateInToday($0.end) } ?? false }
            let done = today.filter(\.isDone).count
            let part = today.isEmpty ? 1 : Double(done) / Double(today.count)
            ZStack {
                Circle().stroke(Theme.beige.opacity(0.2), lineWidth: 2.2)
                Circle().trim(from: 0, to: part).stroke(Color.green, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 13, height: 13)
            .help(today.isEmpty ? "Heute nichts fällig" : "Heute \(done) von \(today.count) erledigt")
        case .music:
            if let t = NowPlaying.shared.track {
                MusicBars(playing: t.playing).frame(width: 14, height: 11).help("\(t.title) – \(t.artist)")
            } else {
                Image(systemName: "music.note").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.beige.opacity(0.35))
            }
        case .none:
            Color.clear
        }
    }

    // MARK: Expanded

    private func expandedContent(_ s: IslandSettings) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let e = EventClock.shared.event { EventStrip(event: e) { onOpen(.event(e.id)) } }
            if s.showMusic, let t = NowPlaying.shared.track { MusicStrip(track: t) }
            IslandTimers()
            if s.showShelf && (dropping || !IslandShelf.shared.files.isEmpty) { IslandShelfRow(over: dropping) }
            columns(s)
        }
        .foregroundStyle(Theme.beige)
    }

    private func columns(_ s: IslandSettings) -> some View {
        HStack(alignment: .top, spacing: 18) {
            let notesWidth = min(250, model.expandedSize.width * 0.38)
            if s.showNotes && s.notesFirst { notesColumn.frame(maxWidth: s.showTasks ? notesWidth : .infinity) }
            if s.showTasks && s.showNotes && s.notesFirst { divider }
            if s.showTasks { tasksColumn.frame(maxWidth: .infinity) }
            if s.showTasks && s.showNotes && !s.notesFirst { divider }
            if s.showNotes && !s.notesFirst { notesColumn.frame(maxWidth: s.showTasks ? notesWidth : .infinity) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Theme.beige)
    }

    /// Due date that fits a narrow wing: „heute“, „morgen“, „3 T“, „−2 T“.
    static func shortDue(_ date: Date, now: Date = Date()) -> String {
        let days = Calendar.current.dateComponents([.day], from: Cal.day(now), to: Cal.day(date)).day ?? 0
        switch days {
        case 0: return "heute"
        case 1: return "morgen"
        case ..<0: return "−\(-days) T"
        default: return "\(days) T"
        }
    }

    private var divider: some View { Rectangle().fill(Theme.beige.opacity(0.1)).frame(width: 1) }

    /// The list shows the next five days (today and the four after it), plus anything overdue; it scrolls.
    static let taskDays = 5

    static func nextDays(_ tasks: [TaskItem], now: Date = Date()) -> [TaskItem] {
        let today = Cal.day(now)
        guard let end = Calendar.current.date(byAdding: .day, value: taskDays, to: today) else { return tasks }
        return tasks.filter { t in
            guard let i = t.interval else { return false }
            return max(i.start, today) < end
        }
    }

    private var tasksColumn: some View {
        let planner = store.planner
        let tasks = IslandView.treeOrder(IslandView.nextDays(planner.upcoming(limit: 200)), planner)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Nächste 5 Tage").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.beige.opacity(0.6))
                Spacer()
                Button { onOpen(.home) } label: {
                    Label("orguys öffnen", systemImage: "arrow.up.forward.app").font(.system(size: 10.5))
                }
                .buttonStyle(.plain).foregroundStyle(Theme.beige.opacity(0.6))
            }
            if tasks.isEmpty {
                Text("In den nächsten 5 Tagen nichts geplant 🎉").font(.system(size: 13)).foregroundStyle(Theme.beige.opacity(0.7)).padding(.top, 8)
            }
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 4) {
                    let listed = Set(tasks.map(\.task.id))
                    ForEach(tasks, id: \.task.id) { item in
                        IslandTaskRow(task: item.task, planner: planner, indent: item.indent,
                                      showParent: !(item.task.parentID.map(listed.contains) ?? true)) { onOpen(.task(item.task.id)) }
                    }
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.automatic)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// One note pad with its category (Idee, To-do, Einkauf, Anruf) on top; each category keeps its own text.
    private var notesColumn: some View {
        let notes = store.data.quickNotes
        let current = notes.first { $0.id == selectedNote } ?? notes[0]
        let empty = current.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            NotePicker(notes: notes, current: current.id) { selectedNote = $0; converted = nil }
            pad(current, empty: empty)
        }
    }

    private func pad(_ current: QuickNote, empty: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: Binding(get: { store.data.quickNotes.first { $0.id == current.id }?.text ?? "" },
                                     set: { new in
                                         let old = store.data.quickNotes.first { $0.id == current.id }?.text ?? ""
                                         store.setQuickNote(current.id, text: QuickMarkdown.apply(old: old, new: new))
                                     }))
                .id(current.id)
                .font(.system(size: 12.5))
                .scrollContentBackground(.hidden)
                .focused($editorFocused)
                .padding(.trailing, 30)
            if current.text.isEmpty {
                Text("\(current.label) …  „- “ Liste, „[] “ Checkbox")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.beige.opacity(0.35))
                    .padding(.leading, 5).allowsHitTesting(false)
            }
        }
        .padding(8)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.beige.opacity(0.08)))
        .overlay(alignment: .topTrailing) {
            if let id = converted {
                Button { onOpen(.note(id)) } label: {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 14))
                }
                .buttonStyle(.plain).foregroundStyle(.green).padding(8).help("Notiz öffnen")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // Send: turn the quick note into a full note with bullet points.
            Button { convert(current) } label: {
                ZStack {
                    Circle().fill(Theme.lime.opacity(empty ? 0.35 : 1))
                    if converting {
                        LoadingSpinner(size: 12, color: Theme.brandGreen)
                    } else {
                        Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.brandGreen)
                    }
                }
                .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .disabled(empty || converting)
            .help("Als Notiz mit Stichpunkten speichern")
            .padding(6)
        }
    }

    /// Upcoming tasks in tree order: subtasks follow their parent when both are listed.
    static func treeOrder(_ tasks: [TaskItem], _ planner: Planner) -> [(task: TaskItem, indent: Int)] {
        let ids = Set(tasks.map(\.id))
        var out: [(TaskItem, Int)] = []
        func add(_ t: TaskItem, _ level: Int) {
            out.append((t, level))
            for k in tasks where k.parentID == t.id { add(k, level + 1) }
        }
        for t in tasks where !(t.parentID.map(ids.contains) ?? false) {
            // A subtask whose parent is not listed is still marked as subtask.
            add(t, t.parentID == nil ? 0 : 1)
        }
        return out.map { (task: $0.0, indent: min($0.1, 2)) }
    }

    /// The typed text goes into the note unchanged in content (no model summary that could drop parts).
    private func convert(_ q: QuickNote) {
        converted = store.convertQuickNote(q.id)
    }
}

struct IslandTaskRow: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let planner: Planner
    var indent: Int = 0
    /// The parent is not in the list: name it under the title.
    var showParent = false
    let open: () -> Void
    @ViewState private var hover = false
    @ViewState private var checking = false

    var body: some View {
        let sub = indent > 0
        HStack(spacing: 9) {
            if sub {
                Path { p in p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 0, y: 9)); p.addLine(to: CGPoint(x: 9, y: 9)) }
                    .stroke(Theme.beige.opacity(0.35), lineWidth: 1.2)
                    .frame(width: 9, height: 9)
                    .offset(y: -4)
            }
            Button {
                // Show the tick first, then complete (the row then leaves the list).
                checking = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { store.toggleDone(task.id) }
            } label: {
                CheckCircle(done: checking || task.isDone, color: Theme.lime, size: sub ? 15 : 17, ring: Theme.beige.opacity(0.45), tick: Theme.brandGreen)
            }
            .buttonStyle(.plain)
            .help("Abhaken")
            Button(action: open) {
                HStack(spacing: 8) {
                    if !sub { KindGlyph(kind: task.kind, color: task.accent(in: planner), size: 8) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(task.title.isEmpty ? "Ohne Titel" : task.title)
                            .font(.system(size: sub ? 12 : 12.5, weight: sub ? .regular : .medium)).lineLimit(1)
                            .strikethrough(checking, color: Theme.beige.opacity(0.5))
                            .foregroundStyle(Theme.beige.opacity(checking ? 0.5 : (sub ? 0.85 : 1)))
                        if sub, showParent, let p = task.parentID.flatMap({ planner.byID[$0] }) {
                            Text(p.title).font(.system(size: 10)).foregroundStyle(Theme.beige.opacity(0.45)).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if task.priority >= .high {
                        Image(systemName: task.priority == .urgent ? "flame.fill" : "exclamationmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Palette.priority[task.priority] ?? Theme.lime)
                    }
                    if let i = task.interval {
                        Text(Fmt.due(i.end))
                            .font(.system(size: 10.5)).monospacedDigit()
                            .foregroundStyle(i.end < Cal.day(Date()) ? Color.red : Theme.beige.opacity(0.55))
                    }
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                        .opacity(hover ? 0.8 : 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("In orguys öffnen")
        }
        .padding(.leading, CGFloat(indent) * 16)
        .padding(.horizontal, 8).padding(.vertical, sub ? 3 : 5)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.beige.opacity(hover ? 0.1 : 0)))
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Notch-like shape: tiny concave "ears" at the top, rounded bottom.
/// Motion for the island: opening drops down with a little overshoot, closing is quicker and settles flat.
enum IslandMotion {
    static let open = Animation.spring(response: 0.42, dampingFraction: 0.74)
    static let close = Animation.spring(response: 0.3, dampingFraction: 0.95)
    static let closeDuration = 0.34
}

struct IslandShape: Shape {
    var bottomRadius: CGFloat
    /// Concave "ears" where the docked island meets the top edge.
    var topRadius: CGFloat
    /// Convex top corners for the floating pill (0 when docked).
    var topRound: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(bottomRadius, topRadius), topRound) }
        set { bottomRadius = newValue.first.first; topRadius = newValue.first.second; topRound = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let t = topRadius, b = min(bottomRadius, r.height / 2)
        let u = min(topRound, r.height / 2, r.width / 2)
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        if u > 0 {
            p.move(to: CGPoint(x: r.minX, y: r.minY + u))
            p.addQuadCurve(to: CGPoint(x: r.minX + u, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - u, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + u), control: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - b))
            p.addQuadCurve(to: CGPoint(x: r.maxX - b, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + b, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - b), control: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
            return p
        }
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// The four quick-note categories, always visible. The chosen one shows its name; a dot marks others with text.
struct NotePicker: View {
    let notes: [QuickNote]
    let current: Int
    let pick: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(notes) { q in
                let on = q.id == current
                Button { withAnimation(.easeOut(duration: 0.16)) { pick(q.id) } } label: {
                    HStack(spacing: 5) {
                        Image(systemName: q.symbol).font(.system(size: 10.5, weight: .semibold))
                        if on { Text(q.label).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize() }
                    }
                    .foregroundStyle(on ? Theme.brandGreen : Theme.beige.opacity(0.7))
                    .frame(maxWidth: on ? nil : .infinity)
                    .padding(.horizontal, on ? 10 : 0)
                    .frame(height: 24)
                    .background(Capsule().fill(on ? Theme.lime : Theme.beige.opacity(0.1)))
                    .overlay(alignment: .topTrailing) {
                        if !on && !q.text.isEmpty { Circle().fill(Theme.lime).frame(width: 5, height: 5) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(q.label)
                .accessibilityLabel(q.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// Now-playing strip at the top of the open island.
struct MusicStrip: View {
    let track: NowPlaying.Track
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(Theme.beige.opacity(0.1))
                MusicBars(playing: track.playing).frame(width: 14, height: 12)
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Text(track.artist.isEmpty ? track.player.rawValue : "\(track.artist) · \(track.player.rawValue)")
                    .font(.system(size: 10.5)).foregroundStyle(Theme.beige.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 14) {
                control("backward.fill") { NowPlaying.shared.previous() }
                control(track.playing ? "pause.fill" : "play.fill", size: 15) { NowPlaying.shared.playPause() }
                control("forward.fill") { NowPlaying.shared.next() }
            }
            .padding(.trailing, 6)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.beige.opacity(0.06)))
    }

    private func control(_ symbol: String, size: CGFloat = 12, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(width: 18, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(Theme.beige.opacity(0.85))
    }
}

/// Three small bars that bounce while music plays. The island is visible all day, so the movement is handed to the
/// window server as an animation: orguys itself sleeps while the bars move.
struct MusicBars: NSViewRepresentable {
    let playing: Bool

    func makeNSView(context: Context) -> Bars { Bars() }
    func updateNSView(_ v: Bars, context: Context) { v.moving = playing && !EnergyMonitor.shared.lowPower }

    final class Bars: NSView {
        private let bars = (0..<3).map { _ in CALayer() }
        var moving = false { didSet { if moving != oldValue { animate() } } }

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            for b in bars {
                b.cornerRadius = 1.5
                b.anchorPoint = CGPoint(x: 0.5, y: 0)
                layer?.addSublayer(b)
            }
        }
        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let left = (bounds.width - 13) / 2 // 3 bars of 3 pt, 2 pt apart
            var green = NSColor.systemGreen.cgColor
            effectiveAppearance.performAsCurrentDrawingAppearance { green = NSColor.systemGreen.cgColor }
            for (i, b) in bars.enumerated() {
                b.backgroundColor = green
                b.bounds = CGRect(x: 0, y: 0, width: 3, height: bounds.height)
                b.position = CGPoint(x: left + CGFloat(i) * 5 + 1.5, y: 0)
                b.transform = CATransform3DMakeScale(1, 0.3, 1)
            }
            CATransaction.commit()
        }

        /// Layers lose their animations when the view leaves its window.
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { animate() } }

        private func animate() {
            for (i, b) in bars.enumerated() {
                b.removeAnimation(forKey: "bounce")
                guard moving, window != nil else { continue }
                let a = CABasicAnimation(keyPath: "transform.scale.y")
                a.fromValue = 0.35; a.toValue = 1
                a.duration = [0.51, 0.36, 0.28][i]
                a.autoreverses = true
                a.repeatCount = .infinity
                a.timeOffset = Double(i) * 0.17
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10)
                b.add(a, forKey: "bounce")
            }
        }
    }
}
