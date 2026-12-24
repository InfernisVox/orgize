import SwiftUI
import AppKit
import OrguysCore

/// "Projekte": a project's board, or the overview cluster of all projects,
/// each with the timeline docked at the bottom.
struct ProjectsPage: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        if let pid = store.currentProjectID, store.project(pid) != nil {
            TimelineDock(projectID: pid) {
                VStack(spacing: 0) {
                    TaskViewBar()
                    if store.taskView == .kanban { KanbanView() } else if store.taskViewIsList {
                        // Own column, so the card never covers dates and people of the rows.
                        HStack(alignment: .top, spacing: 0) { TaskListView(); slotCard(pid) }
                    } else {
                        BoardView().id(pid).overlay(alignment: .topTrailing) { slotCard(pid) }
                    }
                }
            }
        } else {
            TimelineDock(projectID: nil) {
                VStack(spacing: 0) {
                    TaskViewBar()
                    if store.taskView == .kanban { KanbanView() } else if store.taskViewIsList {
                        HStack(alignment: .top, spacing: 0) { TaskListView(); slotCard(nil) }
                    } else {
                        OverviewView()
                    }
                }
            }
        }
    }

    /// Time suggestions appear by themselves in hobby projects (DIY …).
    @ViewBuilder
    private func slotCard(_ pid: UUID?) -> some View {
        if pid.map({ store.hobbyProjectIDs.contains($0) }) ?? !store.hobbyProjectIDs.isEmpty {
            SlotSuggestionsCard(projectID: pid).padding(Theme.l)
        }
    }
}

// MARK: - Timeline dock (Lightroom-style bottom panel)

/// Content on top, the Gantt below. The divider drags the height; dragging it down
/// past the minimum hides the panel. Hidden, a small nudge at the bottom pulls it back up.
struct TimelineDock<Content: View>: View {
    let projectID: UUID?
    @ViewBuilder let content: () -> Content

    @AppStorage("dock.height") private var height: Double = 300
    @AppStorage("dock.visible") private var visible = true
    @ViewState private var dragStart: Double?
    @ViewState private var live: Double?
    @ViewState private var nudgeDrag: CGFloat = 0

    private static var minHeight: Double { 140 }
    private static var collapseBelow: Double { 90 }

    var body: some View {
        GeometryReader { g in
            let maxH = max(Self.minHeight, g.size.height - 160)
            let h = min(max(live ?? height, 0), maxH)
            VStack(spacing: 0) {
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if visible {
                    handle(maxH: maxH)
                    GanttView(projectID: projectID, onHide: hide)
                        .frame(height: max(h, 1))
                        .opacity(h < Self.collapseBelow ? 0.4 : 1)
                        .clipped()
                        .transition(.move(edge: .bottom))
                }
            }
            .overlay(alignment: .bottom) {
                if !visible {
                    nudge(maxH: maxH).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(duration: 0.32, bounce: 0.12), value: visible)
        .onReceive(NotificationCenter.default.publisher(for: .orgizeToggleTimeline)) { _ in
            visible.toggle()
        }
    }

    private func hide() { visible = false }

    private func handle(maxH: Double) -> some View {
        DockHandle()
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { v in
                        if dragStart == nil { dragStart = min(height, maxH) }
                        live = max(0, dragStart! - v.translation.height)
                    }
                    .onEnded { _ in
                        let final = live ?? height
                        dragStart = nil
                        live = nil
                        if final < Self.collapseBelow {
                            visible = false
                        } else {
                            withAnimation(Theme.snappy) { height = min(max(final, Self.minHeight), maxH) }
                        }
                    }
            )
            .onTapGesture(count: 2) { visible = false }
    }

    private func nudge(maxH: Double) -> some View {
        let pull = max(0, -nudgeDrag)
        return VStack(spacing: 0) {
            Capsule().fill(Theme.borderStrong).frame(width: 32, height: 4).padding(.top, 6)
            HStack(spacing: 6) {
                Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold))
                Text("Zeitplan").font(.ui(12, .medium))
            }
            .foregroundStyle(Theme.mutedText)
            .padding(.horizontal, Theme.m)
            .frame(height: 22)
        }
        .padding(.bottom, 4)
        .frame(minWidth: 120)
        .background(UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10, style: .continuous).fill(Theme.cardColor))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10, style: .continuous).strokeBorder(Theme.border))
        .shadow(color: .black.opacity(0.08), radius: 8, y: -2)
        .frame(height: 36 + pull, alignment: .top)
        .contentShape(Rectangle())
        .pointerStyle(.rowResize)
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { v in nudgeDrag = v.translation.height }
                .onEnded { v in
                    let pulled = -v.translation.height
                    nudgeDrag = 0
                    if pulled > 30 {
                        height = min(max(pulled + 40, Self.minHeight), maxH)
                        visible = true
                    }
                }
        )
        .onTapGesture { visible = true }
        .help("Zeitplan hochziehen oder klicken (⌘J)")
        .animation(.interactiveSpring, value: nudgeDrag)
    }
}

/// 8 pt drag strip with a grabber; shows the vertical resize cursor.
struct DockHandle: View {
    @ViewState private var hover = false
    var body: some View {
        ZStack {
            Rectangle().fill(Theme.background)
            Rectangle().fill(hover ? Theme.accent.opacity(0.6) : Theme.border).frame(height: hover ? 2 : 1)
            Capsule().fill(hover ? Theme.accent : Theme.borderStrong).frame(width: 36, height: 4)
        }
        .frame(height: 9)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .pointerStyle(.rowResize)
        .animation(Theme.quick, value: hover)
        .help("Ziehen ändert die Höhe · ganz nach unten ziehen oder Doppelklick blendet aus")
    }
}
