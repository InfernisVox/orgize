import SwiftUI
import OrguysCore

/// Something in the rail that shows its name in a floating pill while the pointer is over it.
enum RailSpot: Hashable {
    case section(AppSection), add, voice
}

private struct RailSpots: PreferenceKey {
    static let defaultValue: [RailSpot: Anchor<CGRect>] = [:]
    static func reduce(value: inout [RailSpot: Anchor<CGRect>], nextValue: () -> [RailSpot: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Icon rail at the left edge. The sections can be dragged into any order; ⌘1 … ⌘9 follow that order.
struct IconRail: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var ns
    @ViewState private var hovered: RailSpot?
    /// Whose pill is shown: follows `hovered` with a short delay, so it does not flicker between two icons.
    @ViewState private var tip: RailSpot?
    @ViewState private var drag: Drag?
    /// Nine sections do not fit into the smallest window at full size.
    @ViewState private var low = false
    private var side: CGFloat { low ? 38 : 44 }
    private var gap: CGFloat { low ? 2 : Theme.xs }

    private struct Drag: Equatable {
        let section: AppSection
        let from: Int
        var target: Int
        var distance: CGFloat
    }

    var body: some View {
        VStack(spacing: gap) {
            Logo().padding(.top, 40).padding(.bottom, low ? Theme.s : Theme.l)
            ForEach(Array(store.rail.enumerated()), id: \.element) { i, s in
                movable(s, at: i)
            }
            Spacer()
            Button { tip = nil; store.showQuickAdd.toggle() } label: { Image(systemName: "plus") }
                .buttonStyle(IconButtonStyle(tint: Theme.accent, size: 36))
                .accessibilityLabel("Schnell hinzufügen")
                .modifier(spot(.add))
            Button { tip = nil; store.voiceTasks = VoiceTasksRequest() } label: { Image(systemName: "mic") }
                .buttonStyle(IconButtonStyle(tint: Theme.accent, size: 36))
                .accessibilityLabel("Aufgaben diktieren")
                .modifier(spot(.voice))
            item(.settings)
                .padding(.bottom, Theme.m)
        }
        .frame(width: 64)
        .frame(maxHeight: .infinity)
        .onGeometryChange(for: Bool.self) { $0.size.height < 690 } action: { low = $0 }
        .background(Theme.sidebarSurface)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1) }
        .overlayPreferenceValue(RailSpots.self) { spots in
            GeometryReader { geo in
                if let tip, let a = spots[tip] {
                    pill(tip)
                        .offset(x: geo.size.width + 8, y: geo[a].midY - RailPill.height / 2)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: -6)))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .animation(Theme.snappy, value: store.section)
        .task(id: hovered) {
            guard drag == nil, tip != hovered else { return }
            // Short wait before the first pill; moving on to the next icon while one is open is faster.
            try? await Task.sleep(for: .milliseconds(hovered == nil ? 90 : tip == nil ? 160 : 20))
            guard !Task.isCancelled, drag == nil else { return }
            withAnimation(reduceMotion ? Theme.quick : Theme.snappy) { tip = hovered }
        }
    }

    // MARK: Pill

    private func spot(_ s: RailSpot) -> RailSpotModifier {
        RailSpotModifier(spot: s, hovered: $hovered)
    }

    private func pill(_ s: RailSpot) -> RailPill {
        switch s {
        case .add: RailPill(name: "Schnell hinzufügen", keys: "⌥ Leertaste")
        case .voice: RailPill(name: "Aufgaben diktieren", keys: "⇧⌘D")
        case .section(.settings): RailPill(name: AppSection.settings.label, keys: "⌘,")
        case .section(let s):
            RailPill(name: s.label, detail: badgeText(s), keys: drag == nil ? store.rail.firstIndex(of: s).map { "⌘\($0 + 1)" } : nil)
        }
    }

    // MARK: Sections

    private func movable(_ s: AppSection, at i: Int) -> some View {
        let lifted = drag?.section == s
        return item(s)
            .background {
                if lifted {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.cardColor)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.borderStrong))
                        .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
                }
            }
            .scaleEffect(lifted && !reduceMotion ? 1.08 : 1)
            .offset(y: offset(at: i))
            .zIndex(lifted ? 1 : 0)
            .highPriorityGesture(reorder(s))
            .contextMenu {
                Button("Nach oben", systemImage: "arrow.up") { move(s, by: -1) }.disabled(i == 0)
                Button("Nach unten", systemImage: "arrow.down") { move(s, by: 1) }.disabled(i == store.rail.count - 1)
                Divider()
                Button("Standard-Reihenfolge", systemImage: "arrow.counterclockwise") { withAnimation(Theme.snappy) { store.rail = AppSection.standardRail } }
                    .disabled(store.rail == AppSection.standardRail)
            }
            .accessibilityAction(named: "Nach oben") { move(s, by: -1) }
            .accessibilityAction(named: "Nach unten") { move(s, by: 1) }
    }

    private func move(_ s: AppSection, by step: Int) {
        guard let i = store.rail.firstIndex(of: s) else { return }
        withAnimation(Theme.snappy) { store.moveSection(s, to: i + step) }
    }

    /// While dragging, the order itself stays as it is; the others only step aside.
    private func offset(at i: Int) -> CGFloat {
        guard let drag else { return 0 }
        let pitch = side + gap
        if i == drag.from {
            return min(max(drag.distance, -CGFloat(drag.from) * pitch), CGFloat(store.rail.count - 1 - drag.from) * pitch)
        }
        return CGFloat(RailOrder.shift(index: i, from: drag.from, target: drag.target)) * pitch
    }

    private func reorder(_ s: AppSection) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .global)
            .onChanged { v in
                if drag == nil {
                    guard let from = store.rail.firstIndex(of: s) else { return }
                    withAnimation(Theme.snappy) {
                        drag = Drag(section: s, from: from, target: from, distance: v.translation.height)
                        tip = .section(s)
                    }
                }
                guard var d = drag, d.section == s else { return }
                d.distance = v.translation.height
                drag = d
                let t = RailOrder.target(from: d.from, distance: d.distance, pitch: side + gap, count: store.rail.count)
                if t != d.target {
                    withAnimation(Theme.snappy) { drag?.target = t }
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                }
            }
            .onEnded { _ in
                guard let d = drag else { return }
                // Order and offsets change in one step, so every icon glides from where it is now.
                withAnimation(Theme.snappy) {
                    store.moveSection(d.section, to: d.target)
                    drag = nil
                    tip = nil
                }
            }
    }

    private func item(_ s: AppSection) -> some View {
        let on = store.section == s
        return Button { tip = nil; store.section = s } label: {
            RailIcon(symbol: s.symbol, on: on, hover: hovered == .section(s))
                .frame(width: 44, height: side)
                .background {
                    if on {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.fill)
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
                            .matchedGeometryEffect(id: "rail", in: ns)
                    }
                }
                .overlay(alignment: .leading) {
                    if on {
                        Capsule().fill(Theme.accent).frame(width: 3, height: 18)
                            .shadow(color: Theme.accent.opacity(0.7), radius: 6)
                            .offset(x: -10)
                            .matchedGeometryEffect(id: "rail-bar", in: ns)
                    }
                }
                .overlay(alignment: .topTrailing) { badge(s) }
                .contentShape(Rectangle())
                .modifier(HoverHighlight(enabled: !on))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(s.label)
        .accessibilityValue(badgeText(s) ?? "")
        .accessibilityAddTraits(on ? .isSelected : [])
        .modifier(spot(.section(s)))
    }

    // MARK: Badges

    private func count(_ s: AppSection) -> Int {
        switch s {
        case .projects: store.planner.allConflicts.count
        case .shopping: store.data.shopping.filter { !$0.done }.count
        default: 0
        }
    }

    private func badgeText(_ s: AppSection) -> String? {
        let n = count(s)
        guard n > 0 else { return nil }
        return s == .projects ? (n == 1 ? "1 Terminkonflikt" : "\(n) Terminkonflikte") : "\(n) offen"
    }

    @ViewBuilder
    private func badge(_ s: AppSection) -> some View {
        let n = count(s)
        if n > 0 {
            Text("\(n)")
                .font(.ui(10, .semibold)).monospacedDigit()
                .foregroundStyle(s == .projects ? Theme.beige : Theme.onAccent)
                .padding(.horizontal, 4)
                .frame(minWidth: 16, minHeight: 16)
                .background(Capsule().fill(s == .projects ? Theme.conflict : Theme.accent))
                .offset(x: 2, y: -2)
                .transition(.scale.combined(with: .opacity))
        }
    }
}

private struct RailSpotModifier: ViewModifier {
    let spot: RailSpot
    @Binding var hovered: RailSpot?
    func body(content: Content) -> some View {
        content
            .anchorPreference(key: RailSpots.self, value: .bounds) { [spot: $0] }
            .onHover { h in
                if h { hovered = spot } else if hovered == spot { hovered = nil }
            }
    }
}

/// Name of a rail icon, floating next to it.
private struct RailPill: View {
    static let height: CGFloat = 32
    let name: String
    var detail: String?
    var keys: String?

    var body: some View {
        HStack(spacing: Theme.s) {
            Text(name).font(.ui(13, .medium)).foregroundStyle(Theme.foreground)
            if let detail { Text(detail).font(.ui(12)).foregroundStyle(Theme.mutedText) }
            if let keys {
                Text(keys).font(.ui(11, .medium)).foregroundStyle(Theme.mutedText)
                    .padding(.horizontal, 6).frame(height: 18)
                    .background(Capsule().fill(Theme.fill))
            }
        }
        .padding(.leading, 13).padding(.trailing, keys == nil ? 13 : 7)
        .frame(height: Self.height)
        .fixedSize()
        .background(Capsule().fill(Theme.cardColor))
        .overlay(Capsule().strokeBorder(Theme.borderStrong))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
    }
}
