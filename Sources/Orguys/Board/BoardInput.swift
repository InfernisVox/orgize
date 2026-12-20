import AppKit
import SwiftUI

/// Captures trackpad scroll (pan) and pinch / ⌘-scroll (zoom) for the board.
/// A local event monitor is used because SwiftUI has no scroll-wheel gesture on macOS
/// and nodes on top of the background would otherwise swallow the events.
@MainActor
final class BoardInput {
    var frameInWindow: CGRect = .zero
    weak var window: NSWindow?
    var onPan: ((CGSize) -> Void)?
    var onZoom: ((_ factor: CGFloat, _ at: CGPoint) -> Void)?
    private var monitor: Any?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in
            guard let self else { return event }
            nonisolated(unsafe) let e = event
            let consumed = MainActor.assumeIsolated { self.handle(e) }
            return consumed ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Returns true when the event was consumed.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, let content = window.contentView else { return false }
        // Window coordinates (bottom-left origin) -> SwiftUI global (top-left origin).
        let p = CGPoint(x: event.locationInWindow.x, y: content.bounds.height - event.locationInWindow.y)
        guard frameInWindow.contains(p) else { return false }
        let local = CGPoint(x: p.x - frameInWindow.minX, y: p.y - frameInWindow.minY)

        switch event.type {
        case .magnify:
            onZoom?(1 + event.magnification, local)
            return true
        case .scrollWheel:
            if event.modifierFlags.contains(.command) || !event.hasPreciseScrollingDeltas {
                let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.05
                onZoom?(1 + dy, local)
            } else {
                onPan?(CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
            }
            return true
        default:
            return false
        }
    }
}

/// Reports the hosting NSWindow of a SwiftUI view.
struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { onWindow(v.window) }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { onWindow(nsView.window) }
    }
}
