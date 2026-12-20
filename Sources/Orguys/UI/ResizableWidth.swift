import SwiftUI

/// Makes a panel's width draggable at one edge (like Finder's sidebar). The width is remembered per key;
/// a double-click on the edge goes back to the default.
struct ResizableWidth: ViewModifier {
    @AppStorage private var width: Double
    let defaultWidth: Double
    let range: ClosedRange<Double>
    let edge: HorizontalEdge
    @ViewState private var start: Double?
    @ViewState private var hover = false

    init(key: String, default d: Double, range: ClosedRange<Double>, edge: HorizontalEdge) {
        _width = AppStorage(wrappedValue: d, "width." + key)
        defaultWidth = d
        self.range = range
        self.edge = edge
    }

    func body(content: Content) -> some View {
        content
            .frame(width: min(max(width, range.lowerBound), range.upperBound))
            .overlay(alignment: edge == .leading ? .leading : .trailing) {
                Rectangle()
                    .fill(Theme.accent.opacity(hover || start != nil ? 0.5 : 0))
                    .frame(width: 2)
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .offset(x: edge == .leading ? -4 : 4)
                    .pointerStyle(.columnResize)
                    .onHover { h in withAnimation(Theme.quick) { hover = h } }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { v in
                            if start == nil { start = width }
                            let delta = Double(v.translation.width) * (edge == .leading ? -1 : 1)
                            width = min(max(start! + delta, range.lowerBound), range.upperBound)
                        }
                        .onEnded { _ in start = nil })
                    .onTapGesture(count: 2) { withAnimation(Theme.snappy) { width = defaultWidth } }
                    .help("Ziehen ändert die Breite · Doppelklick: Standard")
            }
    }
}

extension View {
    func resizableWidth(_ key: String, default d: Double, range: ClosedRange<Double>, edge: HorizontalEdge = .trailing) -> some View {
        modifier(ResizableWidth(key: key, default: d, range: range, edge: edge))
    }
}
