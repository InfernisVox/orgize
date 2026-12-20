import AppKit
import SwiftUI

/// Button that opens the macOS share menu. SwiftUI's `ShareLink` does not react to clicks with our own button
/// styles, so this shows the system picker itself, anchored to the button.
struct ShareButton<Label: View>: View {
    /// Evaluated on click: text (String) and files (URL).
    let items: () -> [Any]
    @ViewBuilder var label: () -> Label
    @ViewState private var anchor = ShareAnchor()

    var body: some View {
        Button { anchor.share(items()) } label: { label() }
            .background(AnchorView(anchor: anchor))
    }
}

/// The view the share menu points at; hidden behind the button that opens it.
@MainActor
final class ShareAnchor {
    weak var view: NSView?
    private var picker: NSSharingServicePicker?

    func share(_ items: [Any]) {
        guard !items.isEmpty, let view, view.window != nil else { return }
        let p = NSSharingServicePicker(items: items)
        picker = p // the picker has to outlive the menu
        // Next run-loop turn: opening a menu inside the click handler would leave the button pressed.
        DispatchQueue.main.async { p.show(relativeTo: view.bounds, of: view, preferredEdge: .minY) }
    }
}

struct AnchorView: NSViewRepresentable {
    let anchor: ShareAnchor
    func makeNSView(context: Context) -> NSView { let v = NSView(); anchor.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { anchor.view = v }
}
