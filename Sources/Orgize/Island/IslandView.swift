import SwiftUI
import OrgizeCore

struct IslandView: View {
    @Environment(AppStore.self) private var store
    @Environment(IslandModel.self) private var model
    let onOpen: (IslandController.OpenAction) -> Void
    let onCollapse: () -> Void

    @AppStorage("islandQuickNote") private var selectedNote = 0
    @ViewState private var converted: UUID?
    @ViewState private var converting = false
    @FocusState private var editorFocused: Bool

    var body: some View {
        let expanded = model.expanded
        let notch = model.notchSize
        let wing: CGFloat = 30
        ZStack(alignment: .top) {
            IslandShape(bottomRadius: expanded ? 26 : notch.height / 2.2, topRadius: expanded ? 12 : 6)
                .fill(Color.black)
                .frame(width: expanded ? IslandController.expandedSize.width : notch.width + wing * 2,
                       height: expanded ? IslandController.expandedSize.height : notch.height)
                .shadow(color: .black.opacity(expanded ? 0.35 : 0), radius: 16, y: 6)

            if expanded {
                expandedContent
                    .frame(width: IslandController.expandedSize.width - 36,
                           height: IslandController.expandedSize.height - notch.height - 14)
                    .padding(.top, notch.height + 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else {
                collapsedContent(width: notch.width, wing: wing, height: notch.height)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .animation(.spring(duration: 0.32, bounce: 0.18), value: expanded)
        .onChange(of: editorFocused) { _, f in model.editing = f }
    }

    // MARK: Collapsed: two tiny "live activity" wings beside the notch

    private func collapsedContent(width: CGFloat, wing: CGFloat, height: CGFloat) -> some View {
        let planner = store.planner
        let upcoming = planner.upcoming(limit: 9)
        return HStack(spacing: 0) {
            Group {
                if let f = planner.focus ?? upcoming.first {
                    KindGlyph(kind: f.kind, color: f.accent(in: planner), size: 8)
                } else {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.green)
                }
            }
            .frame(width: wing)
            Spacer().frame(width: width)
            Text(upcoming.isEmpty ? "" : "\(upcoming.count)")
                .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: wing)
        }
        .frame(height: height)
    }

    // MARK: Expanded

    private var expandedContent: some View {
        HStack(alignment: .top, spacing: 18) {
            tasksColumn.frame(maxWidth: .infinity)
            Rectangle().fill(.white.opacity(0.1)).frame(width: 1)
            notesColumn.frame(width: 250)
        }
        .foregroundStyle(.white)
    }

    private var tasksColumn: some View {
        let planner = store.planner
        let tasks = planner.upcoming(limit: 5)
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
            ForEach(tasks) { t in IslandTaskRow(task: t, planner: planner) { onOpen(.task(t.id)) } }
            Spacer(minLength: 0)
        }
    }

    private var notesColumn: some View {
        let notes = store.data.quickNotes
        let current = notes.first { $0.id == selectedNote } ?? notes[0]
        return VStack(alignment: .leading, spacing: 7) {
            // Hotbar
            HStack(spacing: 4) {
                ForEach(notes) { q in
                    Button { selectedNote = q.id; converted = nil } label: {
                        Image(systemName: q.symbol)
                            .font(.system(size: 12))
                            .frame(width: 30, height: 24)
                            .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(q.id == current.id ? 0.18 : 0.06)))
                            .overlay(alignment: .topTrailing) {
                                if !q.text.isEmpty && q.id != current.id {
                                    Circle().fill(Color.orange).frame(width: 5, height: 5).offset(x: -3, y: 3)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .help(q.label)
                }
                Spacer()
                Text(current.label).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5))
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: Binding(get: { store.data.quickNotes.first { $0.id == current.id }?.text ?? "" },
                                         set: { store.setQuickNote(current.id, text: $0) }))
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .focused($editorFocused)
                if current.text.isEmpty {
                    Text("Schnellnotiz …").font(.system(size: 12)).foregroundStyle(.white.opacity(0.35))
                        .padding(.leading, 5).allowsHitTesting(false)
                }
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.07)))
            HStack {
                if let id = converted {
                    Button { onOpen(.note(id)) } label: {
                        Label("Notiz erstellt · öffnen", systemImage: "checkmark.circle.fill").font(.system(size: 10.5))
                    }
                    .buttonStyle(.plain).foregroundStyle(.green)
                }
                Spacer()
                Button { convert(current) } label: {
                    HStack(spacing: 4) {
                        if converting { ProgressView().controlSize(.mini) } else { Image(systemName: "list.bullet.rectangle") }
                        Text("Als Notiz mit Stichpunkten")
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .disabled(current.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || converting)
            }
        }
    }

    private func convert(_ q: QuickNote) {
        let title = "\(q.label) · \(Date().formatted(.dateTime.day().month(.abbreviated).hour().minute()))"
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
    let open: () -> Void
    @ViewState private var hover = false

    var body: some View {
        HStack(spacing: 9) {
            Button { store.toggleDone(task.id) } label: {
                CheckCircle(done: task.isDone, color: .green, size: 15)
            }
            .buttonStyle(.plain)
            Button(action: open) {
                HStack(spacing: 8) {
                    KindGlyph(kind: task.kind, color: task.accent(in: planner), size: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(task.title.isEmpty ? "Ohne Titel" : task.title)
                            .font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                        if let p = task.parentID.flatMap({ planner.byID[$0] }) {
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
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(hover ? 0.1 : 0)))
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Notch-like shape: tiny concave "ears" at the top, rounded bottom.
struct IslandShape: Shape {
    var bottomRadius: CGFloat
    var topRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, topRadius) }
        set { bottomRadius = newValue.first; topRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let t = topRadius, b = min(bottomRadius, r.height / 2)
        p.move(to: CGPoint(x: r.minX, y: r.minY))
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
