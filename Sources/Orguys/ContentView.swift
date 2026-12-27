import SwiftUI
import OrguysCore

/// App shell in the shadcn dashboard style:
/// icon rail · section panel (tree, search) · top bar + content.
struct ContentView: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @ViewState private var showDetails = false
    @AppStorage("shell.panel") private var showPanel = true

    private var hasPanel: Bool { store.section != .home && store.section != .shopping && store.section != .receipts }


    var body: some View {
        HStack(spacing: 0) {
            IconRail()
            if showPanel && hasPanel {
                SidePanel()
                    .background(Theme.sidebarSurface)
                    .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1) }
                    .resizableWidth("sidepanel", default: 232, range: 190...420)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            VStack(spacing: 0) {
                TopBar(showPanel: $showPanel, hasPanel: hasPanel, showDetails: $showDetails)
                ProblemBanner()
                ZStack(alignment: .top) {
                    Theme.surface
                    page
                        .id(store.section)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                    if store.showQuickAdd {
                        // A click anywhere outside the field closes it.
                        Color.black.opacity(0.001)
                            .contentShape(Rectangle())
                            .onTapGesture { store.showQuickAdd = false }
                            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in store.showQuickAdd = false })
                        QuickAddPanel()
                            .padding(.top, Theme.l)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .overlay(alignment: .trailing) {
                    if showDetails && store.section == .projects, let t = store.selectedTask {
                        DetailsPanel(task: t) { showDetails = false }
                            .padding(Theme.m)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .overlay(alignment: .bottom) { ToastView() }
                .clipped()
            }
        }
        .overlay { if store.showPalette { CommandPalette() } }
        .background(AppBackdrop())
        .font(Typo.body)
        .animation(Theme.snappy, value: showPanel)
        .animation(Theme.snappy, value: hasPanel)
        .animation(.spring(duration: 0.3), value: store.showQuickAdd)
        .sheet(item: Binding(get: { store.voiceTasks }, set: { store.voiceTasks = $0 })) { req in
            VoiceTasksSheet(request: req).environment(store)
        }
        .sheet(item: Binding(get: { store.sheet }, set: { store.sheet = $0 })) { s in
            Group {
                switch s {
                case .review(let ids): ReviewSheet(projects: ids) { store.sheet = nil }
                case .saveTemplate(let id): if let p = store.project(id) { SaveTemplateSheet(project: p) { store.sheet = nil } }
                case .templates: TemplatesSheet { store.sheet = nil }
                case .newWheelList(let lines): NewWheelListSheet(lines: lines) { store.sheet = nil }
                case .movie(let id): MovieSheet(id: id) { store.sheet = nil }
                case .addMovie: AddMovieSheet { store.sheet = nil }
                }
            }
            .environment(store).tint(Theme.accent).foregroundStyle(Theme.foreground).preferredColorScheme(.dark)
        }
        .animation(.spring(duration: 0.3), value: showDetails)
        .animation(.easeOut(duration: 0.18), value: store.section)
        .tint(Theme.accent)
        .foregroundStyle(Theme.foreground)
        .onReceive(NotificationCenter.default.publisher(for: .orgizeShowDetails)) { note in
            if let id = note.object as? UUID {
                store.selection = id
                showDetails = true
            } else {
                showDetails = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .orgizeTogglePanel)) { _ in showPanel.toggle() }
        .onOpenURL(perform: open)
        .onReceive(NotificationCenter.default.publisher(for: .orgizeSetMode)) { note in
            if let m = note.object as? AppSection { store.section = m }
        }
    }

    @ViewBuilder
    private var page: some View {
        switch store.section {
        case .home: HomeView()
        case .projects: ProjectsPage()
        case .notes: NotesView()
        case .recipes: RecipesView()
        case .shopping: ShoppingView()
        case .receipts: ReceiptsView()
        case .wheel: WheelPage()
        case .movies: MoviesPage()
        case .calendar: CalendarPage()
        case .settings: SettingsPage()
        }
    }

    /// orgize://task/<uuid> · orgize://note/<uuid> · orgize://recipe/<uuid> · orgize://home · orgize://notes …
    /// orgize://capture?text=…
    /// The `text` parameter of an orgize:// link: control characters removed, at most `limit` characters.
    static func linkText(_ url: URL, limit: Int) -> String? {
        let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "text" }?.value ?? ""
        let clean = String(String.UnicodeScalarView(raw.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || !CharacterSet.controlCharacters.contains($0)
        }).prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private func open(_ url: URL) {
        switch url.host {
        case "task":
            guard let id = UUID(uuidString: url.lastPathComponent) else { return }
            store.selection = id
            store.goToBoard(id)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
            }
        case "note":
            store.openNoteID = UUID(uuidString: url.lastPathComponent)
            store.section = .notes
        case "recipe":
            store.openRecipeID = UUID(uuidString: url.lastPathComponent)
            store.section = .recipes
        case "aufgabe", "add-task":
            // orgize://aufgabe?text=Folien%20machen%20bis%20Fr%20!!%20mit%20Anna — for Shortcuts.
            // Any app or web page can open such a link, so it only fills the quick-add field: you confirm with ↩.
            store.quickAddPrefill = Self.linkText(url, limit: 500)
            store.section = .projects
            store.showQuickAdd = true
        case "capture":
            // Appends to the inbox note only (nothing else changes); long or binary text is cut.
            guard let text = Self.linkText(url, limit: 4000) else { return }
            store.capture(text)
            store.openNoteID = store.data.inboxNoteID
            store.section = .notes
        case "notes": store.section = .notes
        case "shopping": store.section = .shopping
        case "receipts", "belege": store.section = .receipts
        case "wheel", "gluecksrad": store.section = .wheel
        case "movies", "filme": store.section = .movies
        case "recipes": store.section = .recipes
        case "calendar": store.section = .calendar
        case "settings": store.section = .settings
        case "board", "timeline", "projects": store.section = .projects
        default: store.section = .home
        }
    }
}

extension Notification.Name {
    static let orgizeSetMode = Notification.Name("orgize.setMode")
    static let orgizeToggleTimeline = Notification.Name("orgize.toggleTimeline")
    static let orgizeTogglePanel = Notification.Name("orgize.togglePanel")
}

// MARK: - Icon rail

struct IconRail: View {
    @Environment(AppStore.self) private var store
    @Namespace private var ns
    @ViewState private var hovered: AppSection?
    /// Nine sections do not fit into the smallest window at full size.
    @ViewState private var low = false
    private var side: CGFloat { low ? 38 : 44 }

    var body: some View {
        VStack(spacing: low ? 2 : Theme.xs) {
            Logo().padding(.top, 40).padding(.bottom, low ? Theme.s : Theme.l)
            ForEach(AppSection.rail) { s in
                item(s)
            }
            Spacer()
            Button { store.showQuickAdd.toggle() } label: { Image(systemName: "plus") }
                .buttonStyle(IconButtonStyle(tint: Theme.accent, size: 36))
                .help("Schnell hinzufügen (⌥ Leertaste)").accessibilityLabel("Schnell hinzufügen")
            Button { store.voiceTasks = VoiceTasksRequest() } label: { Image(systemName: "mic") }
                .buttonStyle(IconButtonStyle(tint: Theme.accent, size: 36))
                .help("Aufgaben diktieren (⇧⌘D)").accessibilityLabel("Aufgaben diktieren")
            item(.settings)
                .help("Einstellungen (⌘,)")
                .padding(.bottom, Theme.m)
        }
        .frame(width: 64)
        .frame(maxHeight: .infinity)
        .onGeometryChange(for: Bool.self) { $0.size.height < 690 } action: { low = $0 }
        .background(Theme.sidebarSurface)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1) }
        .animation(Theme.snappy, value: store.section)
    }

    private func item(_ s: AppSection) -> some View {
        let on = store.section == s
        return Button { store.section = s } label: {
            RailIcon(symbol: s.symbol, on: on, hover: hovered == s)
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
                .onHover { h in
                    if h { hovered = s } else if hovered == s { hovered = nil }
                }
        }
        .buttonStyle(.plain)
        .help(AppSection.rail.firstIndex(of: s).map { "\(s.label) (⌘\($0 + 1))" } ?? s.label)
    }

    @ViewBuilder
    private func badge(_ s: AppSection) -> some View {
        let n: Int = switch s {
        case .projects: store.planner.allConflicts.count
        case .shopping: store.data.shopping.filter { !$0.done }.count
        default: 0
        }
        if n > 0 {
            Text("\(n)")
                .font(.ui(10, .semibold)).monospacedDigit()
                .foregroundStyle(s == .projects ? Theme.beige : Theme.onAccent)
                .padding(.horizontal, 4)
                .frame(minWidth: 16, minHeight: 16)
                .background(Capsule().fill(s == .projects ? Theme.conflict : Theme.accent))
                .offset(x: 2, y: -2)
                .transition(.scale.combined(with: .opacity))
                .help(s == .projects ? "\(n) Terminkonflikte" : "\(n) offen")
        }
    }
}

/// The stroke of the mark in assets/Logo.svg (viewBox 130×130), scaled to `rect`.
struct LogoGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 130
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var g = Path()
        g.move(to: p(105.57, 32))
        g.addCurve(to: p(45.5, 32), control1: p(83.1187, 32), control2: p(60.3954, 32))
        g.addCurve(to: p(28.9239, 99.3838), control1: p(73, 66), control2: p(8.71889, 99.3838))
        g.addCurve(to: p(52.372, 99.3838), control1: p(36.7952, 99.3838), control2: p(47.4069, 99.3838))
        g.addCurve(to: p(70.8139, 82.3605), control1: p(67.2674, 99.3838), control2: p(70.8139, 95.1279))
        g.addCurve(to: p(70.8139, 70.3023), control1: p(70.8139, 75.9768), control2: p(70.8139, 75.0459))
        g.addCurve(to: p(96.3076, 70.4651), control1: p(70.8139, 53.2791), control2: p(96.3076, 53.4418))
        g.addLine(to: p(96.3076, 82.3605))
        return g.strokedPath(StrokeStyle(lineWidth: 15.6 * k, lineCap: .butt, lineJoin: .miter))
    }
    /// The lime dot.
    static func dot(in rect: CGRect) -> CGRect {
        let k = rect.width / 130, r = 7.8 * k
        return CGRect(x: rect.minX + 96.5209 * k - r, y: rect.minY + 99.2651 * k - r, width: 2 * r, height: 2 * r)
    }
}

/// The app mark from assets/Logo.svg, on the app icon's green → black gradient.
struct Logo: View {
    var size: CGFloat = 28
    var body: some View {
        Canvas { ctx, sz in
            let rect = CGRect(origin: .zero, size: sz)
            let box = Path(roundedRect: rect, cornerRadius: sz.width * 15.35 / 130, style: .continuous)
            ctx.fill(box, with: .linearGradient(
                Gradient(stops: [.init(color: Color(hex: "#082611"), location: 0),
                                 .init(color: Color(hex: "#041509"), location: 0.35),
                                 .init(color: .black, location: 0.85)]),
                startPoint: .zero, endPoint: CGPoint(x: sz.width, y: sz.height)))
            ctx.fill(LogoGlyph().path(in: rect), with: .color(Theme.brandBeige))
            ctx.fill(Path(ellipseIn: LogoGlyph.dot(in: rect)), with: .color(Theme.lime))
        }
        .frame(width: size, height: size)
        .overlay(RoundedRectangle(cornerRadius: size * 15.35 / 130, style: .continuous)
            .strokeBorder(Theme.brandBeige.opacity(0.08), lineWidth: 1))
        .help("orguys.")
    }

    /// Monochrome template version for the menu bar (glyph and dot, no background).
    @MainActor static let menuBarImage: NSImage = {
        let pt: CGFloat = 18
        let img = NSImage(size: NSSize(width: pt, height: pt), flipped: true) { r in
            // Glyph and dot span x 17.1…105.6, y 24.2…107.2 of the 130 box: crop to a centred 88.5 square.
            let box = CGRect(x: r.minX - 17.1 / 88.5 * r.width, y: r.minY - 21.5 / 88.5 * r.height,
                             width: r.width * 130 / 88.5, height: r.height * 130 / 88.5)
            let path = NSBezierPath()
            let cg = LogoGlyph().path(in: box).cgPath
            path.append(NSBezierPath(cgPath: cg))
            path.appendOval(in: LogoGlyph.dot(in: box))
            NSColor.black.setFill(); path.fill()
            return true
        }
        img.isTemplate = true
        return img
    }()
}

/// Rail symbol: draws itself on, layer by layer, when hovered or selected (same effect as the home icons).
struct RailIcon: View {
    let symbol: String
    let on: Bool
    let hover: Bool
    @ViewState private var shown = true
    var body: some View {
        ZStack {
            if shown {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: on ? .semibold : .regular))
                    .foregroundStyle(on || hover ? Theme.foreground : Theme.mutedText)
                    .transition(.symbolEffect(.drawOn.individually, options: .speed(IconDraw.speed)))
            }
        }
        .animation(Theme.quick, value: hover)
        .onChange(of: hover) { _, h in if h && !on { IconDraw.redraw($shown) } }
        .onChange(of: on) { _, o in if o { IconDraw.redraw($shown) } }
    }
}

// MARK: - Top bar

struct TopBar: View {
    @Environment(AppStore.self) private var store
    @Environment(CalendarSync.self) private var sync
    @Binding var showPanel: Bool
    let hasPanel: Bool
    @Binding var showDetails: Bool

    var body: some View {
        HStack(spacing: Theme.s) {
            if hasPanel {
                Button { showPanel.toggle() } label: { Image(systemName: "sidebar.left") }
                    .buttonStyle(GhostButtonStyle(padding: 6))
                    .foregroundStyle(Theme.mutedText)
                    .help("Seitenleiste (⌃⌘S)").accessibilityLabel("Seitenleiste")
                Rectangle().fill(Theme.border).frame(width: 1, height: 16).padding(.horizontal, 2)
            }
            breadcrumb
            RunningTimers()
            Spacer()
            trailing
        }
        .font(.ui(14))
        .padding(.leading, hasPanel ? Theme.m : Theme.l)
        .padding(.trailing, Theme.l)
        .padding(.top, 20)
        .frame(height: 76)
        .background(Theme.surface)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    @ViewBuilder
    private var breadcrumb: some View {
        switch store.section {
        case .projects:
            Menu {
                Button("Übersicht") { store.openProject(nil) }
                Divider()
                ForEach(store.data.projects) { p in Button(p.name) { store.openProject(p.id) } }
                Divider()
                Button("Neues Projekt") { store.addProject() }
                if !store.data.templates.isEmpty { Button("Neues Projekt aus Vorlage …") { store.sheet = .templates } }
                if let p = store.currentProject {
                    Divider()
                    Button("„\(p.name)“ durchsehen …") { store.sheet = .review([p.id]) }
                    Button("„\(p.name)“ als Vorlage sichern …") { store.sheet = .saveTemplate(p.id) }
                }
            } label: {
                HStack(spacing: 6) {
                    if let p = store.currentProject { ProjectDot(color: Color(hex: p.colorHex)) }
                    Text(store.currentProject?.name ?? "Übersicht").font(.ui(15, .medium))
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.mutedText)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(GhostButtonStyle(padding: 6))
            .fixedSize()
        case .calendar:
            let end = Cal.add(days: 6, to: store.calendarWeek)
            Text(store.calendarMode == .day ? store.calendarDay.formatted(.dateTime.weekday(.wide).day().month(.wide))
                 : store.calendarMode == .month ? store.calendarDay.formatted(.dateTime.month(.wide).year())
                 : "\(store.calendarWeek.formatted(.dateTime.day().month(.abbreviated))) – \(end.formatted(.dateTime.day().month(.abbreviated).year()))")
                .font(.ui(15, .medium)).monospacedDigit()
                .contentTransition(.numericText())
                .animation(Theme.snappy, value: store.calendarWeek)
        case .recipes:
            HStack(spacing: 6) {
                Button("Rezepte") { withAnimation(Theme.snappy) { store.openRecipeID = nil; store.showMealPlan = false } }
                    .buttonStyle(.plain)
                    .foregroundStyle(store.openRecipeID == nil ? Theme.foreground : Theme.mutedText)
                if let r = store.recipe(store.openRecipeID) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.mutedText)
                    Text(r.title).lineLimit(1)
                }
            }
            .font(.ui(15, .medium))
        default:
            Text(store.section.label).font(.ui(15, .medium))
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch store.section {
        case .projects:
            HStack(spacing: Theme.s) {
                if store.data.calendar.isConnected {
                    Button { Task { await sync.sync() } } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .rotationEffect(.degrees(sync.isBusy ? 360 : 0))
                            .animation(sync.isBusy ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: sync.isBusy)
                    }
                    .buttonStyle(IconButtonStyle())
                    .disabled(sync.isBusy)
                    .help(syncHelp)
                }
                Button { NotificationCenter.default.post(name: .orgizeToggleTimeline, object: nil) } label: {
                    Image(systemName: "rectangle.bottomthird.inset.filled")
                }
                .buttonStyle(IconButtonStyle())
                .help("Zeitplan ein-/ausblenden (⌘J)")
                if store.currentProjectID != nil {
                    Button { showDetails.toggle() } label: { Image(systemName: "sidebar.right") }
                        .buttonStyle(IconButtonStyle())
                        .disabled(store.selection == nil)
                        .help("Details zur Auswahl").accessibilityLabel("Details zur Auswahl")
                    Button { NotificationCenter.default.post(name: .orgizeNewNode, object: false) } label: {
                        Label("Aufgabe", systemImage: "plus")
                    }
                    .buttonStyle(PrimaryButtonStyle(height: 32))
                    .help("Neue Aufgabe (⌘N) – oder Doppelklick aufs Board")
                } else {
                    Button { store.addProject() } label: { Label("Projekt", systemImage: "plus") }
                        .buttonStyle(PrimaryButtonStyle(height: 32))
                }
            }
        case .notes:
            Button { store.newNote() } label: { Label("Notiz", systemImage: "plus") }
                .buttonStyle(PrimaryButtonStyle(height: 32))
                .help("Neue Notiz (⌥⌘N)")
        case .recipes:
            Button { NotificationCenter.default.post(name: .orgizeAddRecipe, object: nil) } label: {
                Label("Rezept", systemImage: "plus")
            }
            .buttonStyle(PrimaryButtonStyle(height: 32))
        case .movies:
            HStack(spacing: Theme.s) {
                if store.data.movies.contains(where: { !$0.isWatched }) {
                    Button { store.openWheel(.movies) } label: { Label("Was schauen wir?", systemImage: "dice") }
                        .buttonStyle(OutlineButtonStyle()).help("Das Glücksrad einen Film aussuchen lassen")
                }
                Button { store.sheet = .addMovie } label: { Label("Film", systemImage: "plus") }.buttonStyle(PrimaryButtonStyle(height: 32))
            }
        case .calendar:
            HStack(spacing: Theme.s) {
                if store.data.calendar.isConnected {
                    Button { Task { await sync.sync() } } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .rotationEffect(.degrees(sync.isBusy ? 360 : 0))
                            .animation(sync.isBusy ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: sync.isBusy)
                    }
                    .buttonStyle(IconButtonStyle()).disabled(sync.isBusy).help(syncHelp)
                }
                SegmentedTabs(items: AppStore.CalendarMode.allCases.map { ($0, $0.label) }, selection: Binding(get: { store.calendarMode }, set: { m in
                    if m == .week { store.calendarWeek = Cal.week(containing: store.calendarDay).start }
                    if m != .week, store.calendarMode == .week, Cal.week(containing: store.calendarDay).start != store.calendarWeek { store.calendarDay = store.calendarWeek }
                    store.calendarMode = m
                }), fill: false).fixedSize()
                if store.data.calendar.isConnected, store.calendarMode != .month {
                    Button { NotificationCenter.default.post(name: .orgizeEditEvent, object: nil) } label: { Label("Termin", systemImage: "plus") }
                        .buttonStyle(PrimaryButtonStyle(height: 32)).help("Neuer Termin – oder Doppelklick in den Kalender")
                }
                HStack(spacing: 0) {
                    Button { shiftWeek(-1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(GhostButtonStyle(padding: 7)).help("Zurück").accessibilityLabel("Zurück")
                    Button("Heute") { store.calendarWeek = Cal.week(containing: Date()).start; store.calendarDay = Cal.day(Date()) }
                        .buttonStyle(GhostButtonStyle(padding: 7)).font(.ui(13, .medium))
                    Button { shiftWeek(1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(GhostButtonStyle(padding: 7)).help("Weiter").accessibilityLabel("Weiter")
                }
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.border))
            }
        case .settings:
            EmptyView()
        default:
            Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)) + " · KW \(Cal.weekNumber(Date()))")
                .font(.ui(13)).foregroundStyle(Theme.mutedText)
        }
    }

    private func shiftWeek(_ n: Int) {
        switch store.calendarMode {
        case .week: store.calendarWeek = Cal.add(days: 7 * n, to: store.calendarWeek)
        case .day: store.calendarDay = Cal.add(days: n, to: store.calendarDay)
        case .month: store.calendarDay = Cal.shared.date(byAdding: .month, value: n, to: store.calendarDay) ?? store.calendarDay
        }
    }

    private var syncHelp: String {
        if case .error(let m) = sync.status { return m }
        if let d = store.data.calendar.lastSync { return "Zuletzt synchronisiert \(d.formatted(.relative(presentation: .named)))" }
        return "Google Kalender synchronisieren"
    }
}

// MARK: - Details panel (floating sheet on the right)

struct DetailsPanel: View {
    let task: TaskItem
    let close: () -> Void

    var body: some View {
        InspectorView(task: task)
            .resizableWidth("inspector", default: 340, range: 300...560, edge: .leading)
            .frame(maxHeight: .infinity)
            .glassPanel(radius: Theme.cardRadius)
    }
}

// MARK: - Quick add

struct QuickAddPanel: View {
    @Environment(AppStore.self) private var store
    /// Set by the floating window; inside the main window the store closes the field.
    var onClose: (() -> Void)?
    private func close() { if let onClose { onClose() } else { store.showQuickAdd = false } }
    @ViewState private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let parsed = TypedTaskParser.parse(text, knownPeople: store.data.people.map(\.name), projects: store.data.projects.map(\.name))
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent)
                TextField("Aufgabe … z. B. „Kekse einpacken für Dominik bis Weihnachten“", text: $text)
                    .textFieldStyle(.plain)
                    .font(.ui(17))
                    .focused($focused)
                    .onSubmit(submit)
                    .onKeyPress(.escape) { close(); return .handled }
                if onClose == nil {
                Button {
                    let t = text
                    store.showQuickAdd = false
                    store.voiceTasks = VoiceTasksRequest(text: t)
                } label: { Image(systemName: "mic.fill").font(.system(size: 14)) }
                .buttonStyle(.plain).foregroundStyle(Theme.accent)
                .help("Mehrere Aufgaben diktieren (⇧⌘D)").accessibilityLabel("Mehrere Aufgaben diktieren")
                }
                if onClose == nil, let sel = store.selectedTask {
                    Text("unter „\(sel.title.prefix(18))“ mit ⇧↩").font(.ui(12)).foregroundStyle(.secondary)
                }
                Button { close() } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.mutedText)
                        .frame(width: 22, height: 22).background(Circle().fill(Theme.muted.opacity(0.7)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Schließen (esc)")
                .accessibilityLabel("Schließen")
            }
            HStack(spacing: 6) {
                let empty = text.trimmingCharacters(in: .whitespaces).isEmpty
                if !empty && parsed.title != text.trimmingCharacters(in: .whitespaces) {
                    Badge(text: parsed.title.isEmpty ? "–" : parsed.title, systemImage: "checkmark.circle")
                }
                if let w = QuickAddPanel.when(parsed) { Badge(text: w, systemImage: "calendar") }
                if let p = parsed.priority { PriorityBadge(priority: p) }
                if let k = parsed.kind { Badge(text: k.label) }
                if let r = parsed.recurrence { Badge(text: r.label, systemImage: "repeat") }
                if parsed.someday == true { Badge(text: "Irgendwann", systemImage: "moon.zzz") }
                ForEach(parsed.people, id: \.self) { Badge(text: $0, systemImage: "person") }
                if let pr = parsed.projectName { Badge(text: pr, systemImage: "folder") }
                ForEach(parsed.notes, id: \.self) { Badge(text: $0, systemImage: "clock") }
                if empty {
                    Text("bis Freitag · vor Weihnachten · jeden Montag · um 15 Uhr · für Anna · ! wichtig · irgendwann")
                        .font(.ui(12)).foregroundStyle(.secondary)
                }
            }
            .animation(.spring(duration: 0.2), value: parsed.title + "\(parsed.due as Any)\(parsed.people)")
        }
        .padding(14)
        .frame(width: 560)
        .glassPanel(radius: Theme.cardRadius)
        .shadow(color: .black.opacity(0.12), radius: 20, y: 8)
        .onAppear {
            if let p = store.quickAddPrefill { text = p; store.quickAddPrefill = nil }
            focused = true
        }
        .onChange(of: store.quickAddPrefill) { _, p in
            if let p { text = p; store.quickAddPrefill = nil; focused = true }
        }
        // Focus went elsewhere (other field, other window, other app): close when nothing was typed.
        .onChange(of: focused) { _, f in
            if !f && onClose == nil && text.trimmingCharacters(in: .whitespaces).isEmpty { store.showQuickAdd = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if onClose == nil, text.trimmingCharacters(in: .whitespaces).isEmpty { store.showQuickAdd = false }
        }
        .background {
            // ⇧↩ adds as subtask of the selection.
            Button("") { submit(asSubtask: true) }
                .keyboardShortcut(.return, modifiers: .shift)
                .opacity(0)
        }
    }

    private func submit() { submit(asSubtask: false) }

    static func when(_ v: VoiceTask) -> String? {
        let f = Date.FormatStyle().day().month(.abbreviated).weekday(.abbreviated)
        switch (v.start, v.due) {
        case let (s?, d?) where s != d: return "\(s.formatted(f)) – \(d.formatted(f))"
        case let (_, d?): return "bis \(d.formatted(f))"
        case let (s?, nil): return "ab \(s.formatted(f))"
        default: return nil
        }
    }

    private func submit(asSubtask: Bool) {
        let parent = asSubtask ? store.selection : nil
        var pos = Point(x: 120, y: 120)
        if let p = store.task(parent) {
            pos = Point(x: p.position.x + Double(store.planner.kids(p.id).count) * 260, y: p.position.y + 190)
        } else {
            let v = store.data.viewport
            pos = Point(x: (400 - v.offsetX) / v.zoom + Double.random(in: -40...40),
                        y: (220 - v.offsetY) / v.zoom + Double.random(in: -40...40))
        }
        if let id = store.quickAdd(text, at: pos, parent: parent) {
            NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
        }
        text = ""
        if onClose != nil { store.toast = nil }
        close()
    }
}
