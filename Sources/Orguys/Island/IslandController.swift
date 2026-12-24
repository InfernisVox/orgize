import AppKit
import SwiftUI
import OrguysCore

/// Dynamic-Island-style panel. By default it sits over the notch (or the top centre of the menu bar on Macs
/// without one) and is as big as the notch; on hover (or click) it grows and shows tasks and quick notes.
/// Everything about it is adjustable (IslandSettings): docked anywhere along the top edge or floating freely,
/// moved and resized directly with its grips, size, wings, content, trigger, screen and look.
@MainActor
@Observable
final class IslandModel {
    var expanded = false
    var editing = false
    var notchSize = CGSize(width: 200, height: 32)
    /// Transparent space around the island inside its window, for the shadow.
    static let shadowMargin: CGFloat = 30
    var shadowTop: CGFloat = 0
    var hasNotch = false
    /// Sits exactly over a physical notch (then the middle of the collapsed island stays empty).
    var atNotch = false
    var floating = false
    /// Actual width of each wing: the setting, or more when its text needs it.
    var wingWidth: CGFloat = 30
    /// Part of the closed island (from its left / right edge) that lies behind the camera housing.
    var coveredLeft: CGFloat = 0
    var coveredRight: CGFloat = 0
    var collapsedSize = CGSize(width: 260, height: 32)
    var expandedSize = CGSize(width: 640, height: 250)
    /// Height of the band at the top that belongs to the menu bar / notch.
    var topInset: CGFloat = 32
    var dragging = false
    var resizing = false
}

@MainActor
final class IslandController {
    static let shared = IslandController()

    private var panel: IslandPanel?
    private var host: IslandHostingView?
    private let model = IslandModel()
    private weak var store: AppStore?
    private var collapseWork: DispatchWorkItem?
    private var expandWork: DispatchWorkItem?
    private var fullscreenWork: DispatchWorkItem?
    /// What the island should become; the window and the SwiftUI state follow in two steps.
    private var wantsExpanded = false
    private var observers: [NSObjectProtocol] = []
    private var hiddenForFullscreen = false

    // Live values while the user drags or resizes (saved to the settings when the gesture ends).
    private var dragStartMouse: NSPoint = .zero
    private var dragStartAnchor: NSPoint = .zero
    private var dragAnchor: NSPoint?
    private var dragFloating = false
    private var resizeStartSize: CGSize = .zero
    private var liveSize: CGSize?

    enum Gesture { case began, changed, ended }

    /// Where the pointer is; the snapshot driver sets its own position.
    static var testMouse: NSPoint?
    private var mouse: NSPoint { Self.testMouse ?? NSEvent.mouseLocation }

    private var settings: IslandSettings { store?.data.island ?? IslandSettings() }

    func start(store: AppStore) {
        self.store = store
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { IslandController.shared.layout() }
        })
        // "heute" becomes "−1 T" at midnight even when nothing else changes.
        observers.append(center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { IslandController.shared.layout() }
        })
        observers.append(center.addObserver(forName: .orgizeIslandSettingChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { IslandController.shared.apply() }
        })
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { IslandController.shared.scheduleFullscreenCheck() }
            })
        }
        apply()
    }

    private func apply() {
        guard let store else { return }
        if store.data.islandEnabled { show(); layout(); updateFullscreen() } else { hide() }
        let s = store.data.island
        if store.data.islandEnabled && s.showEvent { EventClock.shared.start(store: store) } else { EventClock.shared.stop() }
        if store.data.islandEnabled && (s.showMusic || s.leftWing == .music || s.rightWing == .music) {
            NowPlaying.shared.start()
        } else {
            NowPlaying.shared.stop()
        }
    }

    private func show() {
        guard panel == nil, let store else { return }
        let panel = IslandPanel()
        let root = IslandView(
            onOpen: { [weak self] action in self?.openApp(action) },
            onCollapse: { [weak self] in self?.setExpanded(false) },
            onMove: { [weak self] g in self?.move(g) },
            onResize: { [weak self] g in self?.resize(g) },
            // After the current view update: resizing the window from inside it would re-enter the layout.
            onWings: { DispatchQueue.main.async { IslandController.shared.layout() } },
            onDragOver: { [weak self] inside in self?.dragOver(inside) }
        )
        .environment(store)
        .environment(model)
        let host = IslandHostingView(rootView: AnyView(root))
        host.sizingOptions = [] // the controller alone sizes the window
        host.onHover = { [weak self] inside in self?.hover(inside) }
        host.onClick = { [weak self] in self?.click() }
        // The hosting view is not the window's content view: as content view SwiftUI keeps resizing the window
        // from inside AppKit's constraint pass, which crashed when the placement (and so the frame) changed.
        let container = IslandContainerView()
        container.addSubview(host)
        host.frame = container.bounds
        panel.contentView = container
        self.host = host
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
        host = nil
        wantsExpanded = false
        model.expanded = false
    }

    private var screen: NSScreen? {
        let screens = NSScreen.screens
        switch settings.display {
        case .automatic:
            return screens.first { $0.safeAreaInsets.top > 0 } ?? screens.first
        case .main:
            return screens.first
        case .builtIn:
            return screens.first { s in
                (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) != 0 } ?? false
            } ?? screens.first
        }
    }

    /// Positions the panel: collapsed = small shape at its anchor, expanded = the full island hanging from it.
    func layout() { layout(large: wantsExpanded || model.expanded) }

    private func layout(large: Bool) {
        guard let panel, let screen else { return }
        let s = settings
        let f = screen.frame
        let vf = screen.visibleFrame
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.hasNotch = true
            model.notchSize = CGSize(width: f.width - left.width - right.width, height: screen.safeAreaInsets.top)
        } else {
            model.hasNotch = false
            model.notchSize = CGSize(width: 120, height: NSStatusBar.system.thickness)
        }
        let floating = dragAnchor != nil ? dragFloating : s.placement == .floating
        let anchor = dragAnchor ?? self.anchor(s, screen: screen)
        model.floating = floating
        model.atNotch = model.hasNotch && !floating && abs(anchor.x - f.midX) < 0.5
        model.topInset = floating ? 8 : model.notchSize.height

        let wing = store.map { IslandView.wingWidth(s, $0.planner) } ?? CGFloat(s.wingWidth)
        model.wingWidth = wing
        let collapsed: CGSize
        if model.atNotch {
            collapsed = CGSize(width: model.notchSize.width + wing * 2, height: model.notchSize.height)
        } else {
            collapsed = CGSize(width: 160 + wing * 2, height: floating ? 34 : model.notchSize.height)
        }
        let wanted = liveSize ?? CGSize(width: s.width, height: s.height)
        let expanded = CGSize(width: min(wanted.width, f.width - 16), height: min(wanted.height, vf.height - 16))
        model.collapsedSize = collapsed
        // Docked just beside the middle: the content moves to the part that can be seen.
        let left = anchor.x - collapsed.width / 2, right = anchor.x + collapsed.width / 2
        let notchLeft = f.midX - model.notchSize.width / 2, notchRight = f.midX + model.notchSize.width / 2
        let overlaps = model.hasNotch && !floating && !model.atNotch && right > notchLeft && left < notchRight
        model.coveredLeft = overlaps && anchor.x > f.midX ? notchRight - left : 0
        model.coveredRight = overlaps && anchor.x < f.midX ? right - notchLeft : 0
        model.expandedSize = expanded

        let size = large ? expanded : collapsed
        // Room around the island for its shadow; without it the window edge cuts the shadow into a square box.
        // Closed and docked there is no shadow: the window is exactly the island (notch + wings), so nothing
        // around it catches the pointer or clicks.
        let m = (large || floating) ? IslandModel.shadowMargin : 0
        let top = floating ? m : 0
        model.shadowTop = top
        let frame = NSRect(x: anchor.x - size.width / 2 - m, y: anchor.y - size.height - m,
                           width: size.width + 2 * m, height: size.height + m + top).integral
        // Hover area: exactly the island's shape, never the margin around it.
        host?.hotInsets = NSEdgeInsets(top: top, left: m, bottom: m, right: m)
        guard panel.frame != frame else { return }
        // Window resizes are never animated: the island stays pinned at its anchor, only its shape moves.
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            ctx.allowsImplicitAnimation = false
            panel.setFrame(frame, display: true)
        }
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    /// Centre of the island's top edge in screen coordinates.
    private func anchor(_ s: IslandSettings, screen: NSScreen) -> NSPoint {
        let f = screen.frame, vf = screen.visibleFrame
        let w = min(CGFloat(s.width), f.width - 16), h = min(CGFloat(s.height), vf.height - 16)
        switch s.placement {
        case .top:
            let maxShift = max(0, (f.width - w) / 2 - 8)
            return NSPoint(x: f.midX + CGFloat(s.topOffset) * maxShift, y: f.maxY)
        case .floating:
            let x = vf.minX + CGFloat(s.floatX) * vf.width
            let y = vf.minY + CGFloat(s.floatY) * vf.height
            return NSPoint(x: min(max(x, vf.minX + w / 2 + 8), vf.maxX - w / 2 - 8),
                           y: min(max(y, vf.minY + h + 8), vf.maxY - 4))
        }
    }

    // MARK: Moving and resizing (grips in the expanded island)

    /// Drag the island: along the top edge it stays docked (snapping to the notch in the middle);
    /// pulled down more than a little it floats; brought back up to the edge it docks again.
    private func move(_ g: Gesture) {
        guard let screen else { return }
        let f = screen.frame, vf = screen.visibleFrame
        switch g {
        case .began:
            collapseWork?.cancel()
            model.dragging = true
            dragStartMouse = mouse
            dragStartAnchor = anchor(settings, screen: screen)
            dragFloating = settings.placement == .floating
        case .changed:
            let m = mouse
            var a = NSPoint(x: dragStartAnchor.x + m.x - dragStartMouse.x, y: dragStartAnchor.y + m.y - dragStartMouse.y)
            let w = model.expandedSize.width, h = model.expandedSize.height
            a.x = min(max(a.x, f.minX + w / 2 + 8), f.maxX - w / 2 - 8)
            dragFloating = a.y < f.maxY - 60
            if dragFloating {
                a.y = min(max(a.y, vf.minY + h + 8), vf.maxY - 4)
            } else {
                a.y = f.maxY
                if abs(a.x - f.midX) < 28 { a.x = f.midX } // snap back over the notch
            }
            dragAnchor = a
            layout(large: true)
        case .ended:
            guard let a = dragAnchor else { model.dragging = false; return }
            let floating = dragFloating
            let w = model.expandedSize.width
            dragAnchor = nil
            model.dragging = false
            store?.updateIsland { s in
                if floating {
                    s.placement = .floating
                    s.floatX = Double((a.x - vf.minX) / vf.width)
                    s.floatY = Double((a.y - vf.minY) / vf.height)
                } else {
                    s.placement = .top
                    let maxShift = max(1, (f.width - w) / 2 - 8)
                    s.topOffset = a.x == f.midX ? 0 : Double((a.x - f.midX) / maxShift)
                }
            }
            layout(large: true)
        }
    }

    /// Resize from the bottom-right corner; the island stays centred on its anchor.
    private func resize(_ g: Gesture) {
        switch g {
        case .began:
            collapseWork?.cancel()
            model.resizing = true
            dragStartMouse = mouse
            resizeStartSize = model.expandedSize
        case .changed:
            let m = mouse
            let w = resizeStartSize.width + (m.x - dragStartMouse.x) * 2
            let h = resizeStartSize.height - (m.y - dragStartMouse.y)
            liveSize = CGSize(width: min(max(w, IslandSettings.widthRange.lowerBound), IslandSettings.widthRange.upperBound),
                              height: min(max(h, IslandSettings.heightRange.lowerBound), IslandSettings.heightRange.upperBound))
            layout(large: true)
        case .ended:
            let size = liveSize ?? model.expandedSize
            liveSize = nil
            model.resizing = false
            store?.updateIsland { $0.width = Double(size.width.rounded()); $0.height = Double(size.height.rounded()) }
            layout(large: true)
        }
    }

    // MARK: Opening and closing

    private func hover(_ inside: Bool) {
        collapseWork?.cancel()
        expandWork?.cancel()
        if model.dragging || model.resizing { return }
        if inside {
            guard settings.trigger == .hover else { return }
            let delay = settings.hoverDelay
            if delay <= 0.01 {
                setExpanded(true)
            } else {
                let work = DispatchWorkItem { [weak self] in self?.setExpanded(true) }
                expandWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            }
        } else if !model.editing {
            let work = DispatchWorkItem { [weak self] in self?.setExpanded(false) }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    /// Files are dragged over the island: it opens and closes again some time after they are gone.
    private func dragOver(_ inside: Bool) {
        if inside { collapseWork?.cancel(); setExpanded(true) } else { peek() }
    }

    private func click() {
        guard !wantsExpanded else { return }
        expandWork?.cancel()
        setExpanded(true)
    }

    /// Opens the island for a few seconds (from the settings, to see changes).
    func peek() {
        guard panel != nil else { return }
        setExpanded(true)
        collapseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.model.editing, !self.model.dragging, !self.model.resizing else { return }
            if let p = self.panel, !p.frame.insetBy(dx: IslandModel.shadowMargin, dy: IslandModel.shadowMargin).contains(NSEvent.mouseLocation) { self.setExpanded(false) }
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    /// Opening: 1) grow the (invisible) window while the island is still small and pinned at its anchor,
    /// 2) on the next run-loop turn animate the shape. Closing runs the other way round.
    private func setExpanded(_ on: Bool) {
        guard wantsExpanded != on else { return }
        if !on && (model.dragging || model.resizing) { return }
        wantsExpanded = on
        if on {
            layout(large: true)
            if settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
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

    // MARK: Fullscreen

    private func scheduleFullscreenCheck() {
        fullscreenWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.updateFullscreen() }
        fullscreenWork = work
        // Spaces animate; check once the switch has settled.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func updateFullscreen() {
        guard let panel else { return }
        let hide = settings.hideInFullscreen && frontmostIsFullscreen()
        if hide && !hiddenForFullscreen {
            hiddenForFullscreen = true
            setExpanded(false)
            panel.orderOut(nil)
        } else if !hide && hiddenForFullscreen {
            hiddenForFullscreen = false
            layout()
            panel.orderFrontRegardless()
        }
    }

    /// True when the frontmost app has a window covering the island's whole screen (menu bar hidden).
    /// Uses only window sizes and owners from the window list, which needs no screen-recording permission.
    private func frontmostIsFullscreen() -> Bool {
        guard let screen, let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        let size = screen.frame.size
        for w in list {
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let bw = b["Width"], let bh = b["Height"] else { continue }
            if abs(bw - size.width) < 1 && abs(bh - size.height) < 1 { return true }
        }
        return false
    }

    // MARK: Opening orguys

    enum OpenAction { case task(UUID), note(UUID), event(String), home }

    func openApp(_ action: OpenAction) {
        guard let store else { return }
        switch action {
        case .task(let id):
            store.selection = id
            store.goToBoard(store.selection)
        case .note(let id):
            store.openNoteID = id
            store.section = .notes
        case .event(let id):
            if let e = store.data.events.first(where: { $0.id == id }) {
                store.calendarWeek = Cal.week(containing: e.start).start; store.calendarDay = Cal.day(e.start); store.selectedEventIDs = [id]
            }
            store.section = .calendar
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
            case .event: url = "orgize://calendar"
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
/// Keeps the hosting view exactly on the window's bounds. Autoresizing masks drift when the container starts
/// at zero size, which pushed the island's content up under the notch.
final class IslandContainerView: NSView {
    override func layout() {
        super.layout()
        for v in subviews where v.frame != bounds { v.frame = bounds }
    }
    override func resizeSubviews(withOldSize oldSize: NSSize) {
        for v in subviews { v.frame = bounds }
    }
}

final class IslandHostingView: NSHostingView<AnyView> {
    var onHover: ((Bool) -> Void)?
    var onClick: (() -> Void)?
    private var area: NSTrackingArea?
    /// Shadow margin around the island: hovering there does not count.
    var hotInsets = NSEdgeInsets() { didSet { updateTrackingAreas() } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        // Flipped coordinates aside: NSHostingView is flipped, so "top" is minY.
        let r = NSRect(x: bounds.minX + hotInsets.left, y: bounds.minY + (isFlipped ? hotInsets.top : hotInsets.bottom),
                       width: max(bounds.width - hotInsets.left - hotInsets.right, 1),
                       height: max(bounds.height - hotInsets.top - hotInsets.bottom, 1))
        let a = NSTrackingArea(rect: r, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(a)
        area = a
    }

    // Only our own area opens and closes the island. The other areas belong to SwiftUI (.onHover, .help):
    // they must get their events, and leaving one of them must not close the island.
    override func mouseEntered(with event: NSEvent) {
        if event.trackingArea === area { onHover?(true) } else { super.mouseEntered(with: event) }
    }
    override func mouseExited(with event: NSEvent) {
        if event.trackingArea === area { onHover?(false) } else { super.mouseExited(with: event) }
    }
    override func mouseDown(with event: NSEvent) {
        onClick?()
        super.mouseDown(with: event)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
