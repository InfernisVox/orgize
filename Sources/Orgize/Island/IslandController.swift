import AppKit
import SwiftUI
import OrgizeCore

/// Dynamic-Island-style panel at the notch (or the top centre of the menu bar on Macs without one).
/// Collapsed it is exactly as big as the notch; on hover it grows and shows upcoming tasks and quick notes.
@MainActor
@Observable
final class IslandModel {
    var expanded = false
    var editing = false
    var notchSize = CGSize(width: 200, height: 32)
    var hasNotch = false
}

@MainActor
final class IslandController {
    static let shared = IslandController()

    private var panel: IslandPanel?
    private let model = IslandModel()
    private weak var store: AppStore?
    private var collapseWork: DispatchWorkItem?
    /// What the island should become; the window and the SwiftUI state follow in two steps.
    private var wantsExpanded = false
    private var observers: [NSObjectProtocol] = []

    static let expandedSize = CGSize(width: 640, height: 250)

    func start(store: AppStore) {
        self.store = store
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { IslandController.shared.layout() }
        })
        observers.append(center.addObserver(forName: .orgizeIslandSettingChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { IslandController.shared.apply() }
        })
        apply()
    }

    private func apply() {
        guard let store else { return }
        if store.data.islandEnabled { show() } else { hide() }
    }

    private func show() {
        guard panel == nil, let store else { return }
        let panel = IslandPanel()
        let root = IslandView(
            onOpen: { [weak self] action in self?.openApp(action) },
            onCollapse: { [weak self] in self?.setExpanded(false) }
        )
        .environment(store)
        .environment(model)
        let host = IslandHostingView(rootView: AnyView(root))
        host.sizingOptions = [] // the controller alone sizes the window
        host.onHover = { [weak self] inside in self?.hover(inside) }
        panel.contentView = host
        panel.onResignKey = { [weak self] in
            self?.model.editing = false
            self?.setExpanded(false)
        }
        self.panel = panel
        layout()
        panel.orderFrontRegardless()
    }

    private func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    private var screen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    /// Positions the panel: collapsed = notch rect, expanded = wider rect hanging from the top edge.
    func layout() { layout(large: model.expanded) }

    private func layout(large: Bool) {
        guard let panel, let screen else { return }
        let f = screen.frame
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.hasNotch = true
            model.notchSize = CGSize(width: f.width - left.width - right.width, height: screen.safeAreaInsets.top)
        } else {
            model.hasNotch = false
            model.notchSize = CGSize(width: 120, height: NSStatusBar.system.thickness)
        }
        let size = large
            ? IslandController.expandedSize
            : CGSize(width: model.notchSize.width + 60, height: model.notchSize.height)
        let frame = NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height)
        guard panel.frame != frame else { return }
        // Window resizes are never animated: the island stays pinned to the top centre, only its shape moves.
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            ctx.allowsImplicitAnimation = false
            panel.setFrame(frame, display: true)
        }
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    private func hover(_ inside: Bool) {
        collapseWork?.cancel()
        if inside {
            setExpanded(true)
        } else if !model.editing {
            let work = DispatchWorkItem { [weak self] in self?.setExpanded(false) }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    /// Opening: 1) grow the (invisible) window while the island is still notch-sized and pinned to the top,
    /// 2) on the next run-loop turn animate the shape downwards. Closing runs the other way round.
    private func setExpanded(_ on: Bool) {
        guard wantsExpanded != on else { return }
        wantsExpanded = on
        if on {
            layout(large: true)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.wantsExpanded, !self.model.expanded else { return }
                withAnimation(IslandMotion.open) { self.model.expanded = true }
            }
        } else {
            withAnimation(IslandMotion.close) { model.expanded = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + IslandMotion.closeDuration) { [weak self] in
                guard let self, !self.wantsExpanded else { return }
                self.layout(large: false)
            }
            if panel?.isKeyWindow == true { panel?.resignKey() }
        }
    }

    enum OpenAction { case task(UUID), note(UUID), home }

    func openApp(_ action: OpenAction) {
        guard let store else { return }
        switch action {
        case .task(let id):
            store.selection = id
            store.goToBoard(store.selection)
        case .note(let id):
            store.openNoteID = id
            store.section = .notes
        case .home:
            store.section = .home
        }
        setExpanded(false)
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            // No window open: let SwiftUI create one via the URL scheme.
            let url: String
            switch action {
            case .task(let id): url = "orgize://task/\(id.uuidString)"
            case .note(let id): url = "orgize://note/\(id.uuidString)"
            case .home: url = "orgize://home"
            }
            NSWorkspace.shared.open(URL(string: url)!)
        }
        if case .task(let id) = action {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
            }
        }
    }
}

extension Notification.Name {
    static let orgizeIslandSettingChanged = Notification.Name("orgize.islandSettingChanged")
}

/// Borderless, non-activating panel above the menu bar. Can become key so quick notes accept typing.
final class IslandPanel: NSPanel {
    var onResignKey: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar + 1
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}

/// Hosting view with an always-active tracking area (works while another app is frontmost).
final class IslandHostingView: NSHostingView<AnyView> {
    var onHover: ((Bool) -> Void)?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
