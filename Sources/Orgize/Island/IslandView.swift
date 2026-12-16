import SwiftUI
import OrgizeCore

struct IslandView: View {
    @Environment(AppStore.self) private var store
    @Environment(IslandModel.self) private var model
    let onOpen: (IslandController.OpenAction) -> Void
    let onCollapse: () -> Void
    var onMove: (IslandController.Gesture) -> Void = { _ in }
    var onResize: (IslandController.Gesture) -> Void = { _ in }

    @AppStorage("islandQuickNote") private var selectedNote = 0
    @ViewState private var converted: UUID?
    @ViewState private var converting = false
    @ViewState private var moveActive = false
    @ViewState private var resizeActive = false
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
        islandFill(shape, look: s.look)
            .frame(width: expanded ? big.width : small.width, height: expanded ? big.height : small.height)
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    if expanded {
                        expandedContent(s)
                            .frame(width: big.width - 36, height: big.height - model.topInset - 14)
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
            .shadow(color: .black.opacity(expanded || floating ? 0.35 : 0), radius: expanded ? 16 : 8, y: expanded ? 6 : 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
        .onChange(of: editorFocused) { _, f in model.editing = f }
    }

    @ViewBuilder
    private func islandFill(_ shape: IslandShape, look: IslandSettings.Look) -> some View {
        switch look {
        case .black: shape.fill(Color.black)
        case .glass:
            shape.fill(.ultraThinMaterial)
                .overlay(shape.fill(Color.black.opacity(0.45)))
                .overlay(shape.stroke(.white.opacity(0.12), lineWidth: 1))
        }
    }

    // MARK: Grips to move and resize (like NotchNook / Boring Notch)

    /// Small handle at the top: drag along the edge, or down to let the island float.
    private var moveGrip: some View {
        Group {
            if model.atNotch {
                // Over the notch the middle is the camera: the handle sits left of it, in the menu-bar band.
                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(moveActive ? 0.9 : 0.4))
                    .frame(width: 30, height: max(18, model.topInset))
                    .offset(x: -model.notchSize.width / 2 - 26)
            } else {
                Capsule()
                    .fill(.white.opacity(moveActive ? 0.7 : 0.28))
                    .frame(width: 38, height: 4)
                    .frame(width: 90, height: 14)
                    .padding(.top, model.floating ? 3 : max(2, model.topInset - 14))
            }
        }
        .contentShape(Rectangle())
        .pointerStyle(moveActive ? .grabActive : .grabIdle)
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { _ in
                if !moveActive { moveActive = true; onMove(.began) }
                onMove(.changed)
            }
            .onEnded { _ in moveActive = false; onMove(.ended) })
        .help("Ziehen zum Verschieben: oben entlang oder nach unten frei platzieren")
    }

    /// Corner handle at the bottom right: drag to change width and height.
    private func resizeGrip(corner: CGFloat) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 11, y: 2)); p.addLine(to: CGPoint(x: 2, y: 11))
            p.move(to: CGPoint(x: 11, y: 7)); p.addLine(to: CGPoint(x: 7, y: 11))
        }
        .stroke(.white.opacity(resizeActive ? 0.8 : 0.35), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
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

    private func collapsedContent(_ s: IslandSettings, size: CGSize, middle: CGFloat?) -> some View {
        let wing = CGFloat(s.wingWidth)
        return HStack(spacing: 0) {
            wingView(s.leftWing).frame(width: wing)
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
                        Capsule().fill(.white.opacity(0.18)).frame(width: 26, height: 4)
                    }
                }
                .frame(width: max(0, size.width - wing * 2))
            }
            wingView(s.rightWing).frame(width: wing)
        }
        .frame(height: size.height)
        .clipped()
    }

    @ViewBuilder
    private func wingView(_ wing: IslandSettings.Wing) -> some View {
        let planner = store.planner
        switch wing {
        case .openCount:
            let open = planner.openCount
            Text(open == 0 ? "✓" : "\(open)")
                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                .foregroundStyle(open == 0 ? Color.green : .white.opacity(0.9))
                .help("\(open) offene Aufgaben diese Woche")
        case .nextDue:
            if let next = planner.upcoming(limit: 1).first, let i = next.interval {
                Text(IslandView.shortDue(i.end))
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(i.end < Cal.day(Date()) ? Color.red : .orange)
                    .help("Als Nächstes: \(next.title)")
            } else {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.green)
            }
        case .todayProgress:
            let today = store.data.tasks.filter { t in t.interval.map { Calendar.current.isDateInToday($0.end) } ?? false }
            let done = today.filter(\.isDone).count
            let part = today.isEmpty ? 1 : Double(done) / Double(today.count)
            ZStack {
                Circle().stroke(.white.opacity(0.2), lineWidth: 2.2)
                Circle().trim(from: 0, to: part).stroke(Color.green, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 13, height: 13)
            .help(today.isEmpty ? "Heute nichts fällig" : "Heute \(done) von \(today.count) erledigt")
        case .none:
            Color.clear
        }
    }

    // MARK: Expanded

    private func expandedContent(_ s: IslandSettings) -> some View {
        HStack(alignment: .top, spacing: 18) {
            let notesWidth = min(250, model.expandedSize.width * 0.38)
            if s.showNotes && s.notesFirst { notesColumn.frame(maxWidth: s.showTasks ? notesWidth : .infinity) }
            if s.showTasks && s.showNotes && s.notesFirst { divider }
            if s.showTasks { tasksColumn(limit: s.taskCount).frame(maxWidth: .infinity) }
            if s.showTasks && s.showNotes && !s.notesFirst { divider }
            if s.showNotes && !s.notesFirst { notesColumn.frame(maxWidth: s.showTasks ? notesWidth : .infinity) }
        }
        .foregroundStyle(.white)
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

    private var divider: some View { Rectangle().fill(.white.opacity(0.1)).frame(width: 1) }

    private func tasksColumn(limit: Int) -> some View {
        let planner = store.planner
        let tasks = IslandView.treeOrder(planner.upcoming(limit: limit), planner)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Als Nächstes").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                Spacer()
                Button { onOpen(.home) } label: {
                    Label("Orgize öffnen", systemImage: "arrow.up.forward.app").font(.system(size: 10.5))
                }
                .buttonStyle(.plain).foregroundStyle(.white.opacity(0.6))
            }
            if tasks.isEmpty {
                Text("Nichts geplant 🎉").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).padding(.top, 8)
            }
            ForEach(tasks, id: \.task.id) { item in
                IslandTaskRow(task: item.task, planner: planner, indent: item.indent) { onOpen(.task(item.task.id)) }
            }
            Spacer(minLength: 0)
        }
    }

    private var notesColumn: some View {
        let notes = store.data.quickNotes
        let current = notes.first { $0.id == selectedNote } ?? notes[0]
        let empty = current.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            // Hotbar: four plain shapes
            HStack(spacing: 4) {
                ForEach(notes) { q in
                    Button { selectedNote = q.id; converted = nil } label: {
                        QuickNoteShape(index: q.id, filled: q.id == current.id)
                            .frame(width: 14, height: 14)
                            .frame(width: 32, height: 26)
                            .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(q.id == current.id ? 0.16 : 0.05)))
                            .overlay(alignment: .topTrailing) {
                                if !q.text.isEmpty && q.id != current.id {
                                    Circle().fill(Color.orange).frame(width: 5, height: 5).offset(x: -3, y: 3)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .help(["Dreieck", "Kreis", "Raute", "Rechteck"][q.id % 4])
                }
                Spacer()
                if let id = converted {
                    Button { onOpen(.note(id)) } label: {
                        Label("Notiz öffnen", systemImage: "checkmark.circle.fill").font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.plain).foregroundStyle(.green)
                }
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: Binding(get: { store.data.quickNotes.first { $0.id == current.id }?.text ?? "" },
                                         set: { store.setQuickNote(current.id, text: $0) }))
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .focused($editorFocused)
                    .padding(.trailing, 30)
                if current.text.isEmpty {
                    Text("Schnellnotiz …").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.35))
                        .padding(.leading, 5).allowsHitTesting(false)
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08)))
            .overlay(alignment: .bottomTrailing) {
                // Send: turn the quick note into a full note with bullet points.
                Button { convert(current) } label: {
                    ZStack {
                        Circle().fill(Color.orange.opacity(empty ? 0.35 : 1))
                        if converting {
                            ProgressView().controlSize(.mini).tint(.white)
                        } else {
                            Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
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

    private func convert(_ q: QuickNote) {
        let title = "Schnellnotiz · \(Date().formatted(.dateTime.day().month(.abbreviated).hour().minute()))"
        if store.data.useAppleIntelligence && NoteAI.isAvailable {
            converting = true
            Task {
                let body = await NoteAI.bulletize(q.text, title: title)
                converted = store.convertQuickNote(q.id, body: body)
                converting = false
            }
        } else {
            converted = store.convertQuickNote(q.id)
        }
    }
}

struct IslandTaskRow: View {
    @Environment(AppStore.self) private var store
    let task: TaskItem
    let planner: Planner
    var indent: Int = 0
    let open: () -> Void
    @ViewState private var hover = false
    @ViewState private var checking = false

    var body: some View {
        let sub = indent > 0
        HStack(spacing: 9) {
            if sub {
                Path { p in p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 0, y: 9)); p.addLine(to: CGPoint(x: 9, y: 9)) }
                    .stroke(.white.opacity(0.35), lineWidth: 1.2)
                    .frame(width: 9, height: 9)
                    .offset(y: -4)
            }
            Button {
                // Show the tick first, then complete (the row then leaves the list).
                checking = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { store.toggleDone(task.id) }
            } label: {
                CheckCircle(done: checking || task.isDone, color: .orange, size: sub ? 15 : 17, ring: .white.opacity(0.45))
            }
            .buttonStyle(.plain)
            .help("Abhaken")
            Button(action: open) {
                HStack(spacing: 8) {
                    if !sub { KindGlyph(kind: task.kind, color: task.accent(in: planner), size: 8) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(task.title.isEmpty ? "Ohne Titel" : task.title)
                            .font(.system(size: sub ? 12 : 12.5, weight: sub ? .regular : .medium)).lineLimit(1)
                            .strikethrough(checking, color: .white.opacity(0.5))
                            .foregroundStyle(.white.opacity(checking ? 0.5 : (sub ? 0.85 : 1)))
                        if sub, indent == 1, let p = task.parentID.flatMap({ planner.byID[$0] }),
                           !store.planner.upcoming(limit: 6).contains(where: { $0.id == p.id }) {
                            Text(p.title).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if task.priority >= .high {
                        Image(systemName: task.priority == .urgent ? "flame.fill" : "exclamationmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Palette.priority[task.priority] ?? .orange)
                    }
                    if let i = task.interval {
                        Text(Fmt.due(i.end))
                            .font(.system(size: 10.5)).monospacedDigit()
                            .foregroundStyle(i.end < Cal.day(Date()) ? Color.red : .white.opacity(0.55))
                    }
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                        .opacity(hover ? 0.8 : 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("In Orgize öffnen")
        }
        .padding(.leading, CGFloat(indent) * 16)
        .padding(.horizontal, 8).padding(.vertical, sub ? 3 : 5)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(hover ? 0.1 : 0)))
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Quick-note markers: triangle, circle, diamond, rectangle.
struct QuickNoteShape: View {
    let index: Int
    let filled: Bool
    var body: some View {
        let style = Color.white.opacity(filled ? 1 : 0.6)
        Group {
            switch index % 4 {
            case 0: shape(Triangle(), style)
            case 1: shape(Circle(), style)
            case 2: shape(Diamond(), style)
            default: shape(Rectangle().inset(by: 1.5), style)
            }
        }
    }

    @ViewBuilder
    private func shape<S: Shape>(_ s: S, _ c: Color) -> some View {
        if filled { s.fill(c) } else { s.stroke(c, lineWidth: 1.5) }
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY + 1))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 1))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - 1))
        p.closeSubpath()
        return p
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
