import SwiftUI
import OrguysCore

/// `Orguys --render-previews <dir>` renders the main views to PNG files and exits.
/// Used for visual checks during development (no screen recording needed).
@MainActor
enum PreviewRenderer {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--render-previews"), args.count > i + 1 else { return }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        if ProcessInfo.processInfo.environment["ORGIZE_REAL_RECIPE"] != nil, let real = DataFile.load() {
            let st = AppStore(sample: true)
            let stShare = CookShareSession(store: st) // never connects in previews
            for r in real.recipes.reversed() { st.addRecipe(r) }
            // ORGIZE_REAL_GALLERY: look for more photos on each source page first (use with a copied ORGIZE_DATA_DIR).
            var recipes = real.recipes
            if ProcessInfo.processInfo.environment["ORGIZE_REAL_GALLERY"] != nil {
                var net = NetworkSettings(); net.recipeImport = true; NetworkPolicy.update(net)
                var done = false
                Task { @MainActor in
                    for i in recipes.indices { recipes[i].galleryFiles = await RecipeImporter.loadGallery(for: recipes[i]) }
                    done = true
                }
                while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
                for r in recipes { print(r.title, r.galleryFiles ?? ["–"]) }
            }
            for r in recipes {
                st.openRecipeID = r.id
                RecipeExport.writePDF(r, servings: r.servings, to: dir.appendingPathComponent("real-\(r.id.uuidString.prefix(4)).pdf"))
                render(RecipesView(scrolls: false).environment(st).environment(stShare), size: CGSize(width: 1200, height: 900),
                       scheme: .dark, to: dir.appendingPathComponent("real-\(r.id.uuidString.prefix(4)).png"))
            }
            st.openRecipeID = nil
            render(RecipesView(scrolls: false).environment(st).environment(stShare), size: CGSize(width: 1100, height: 720),
                   scheme: .dark, to: dir.appendingPathComponent("real-grid.png"))
            exit(0)
        }
        let store = AppStore(sample: true)
        store.selection = store.data.tasks.first { $0.title == "UI Design" }?.id
        let sync = CalendarSync(store: store)
        let inbox = RemindersInbox(store: store) // never started in previews: no Reminders access
        let macCals = MacCalendarSync(store: store) // never started in previews: no Calendar access
        let share = CookShareSession(store: store) // never connects in previews
        store.addShopping("Milch"); store.addShopping("Eier"); store.addShopping("Holzschrauben")
        store.addShopping("Bananen"); store.addShopping("Akkus"); store.addShopping("Spülmittel")
        store.setQuickNote(0, text: "Onboarding: Fortschrittsbalken oben, Skip-Button größer")
        if let wcag = store.data.tasks.first(where: { $0.title.contains("WCAG") }), let ui = store.task(wcag.parentID),
           let end = ui.interval?.end {
            store.update(wcag.id) { $0.end = Cal.add(days: 3, to: end) } // demo conflict
        }
        let web = store.data.projects.first?.id
        var long = Recipe(title: "Bratapfel-Likör mit Apfelsaft, Zimt und Vanille", servings: 4, totalMinutes: 25,
                          ingredients: ["Apfelsaft", "brauner Zucker", "Zimt", "Vanilleschote", "Rum", "Sternanis", "Nelken"]
                              .map { RecipeIngredient(text: $0, name: $0) })
        long.category = .drink
        store.addRecipe(long)
        store.structureRecipes()
        for (k, v) in ["11": "Master", "6": "Arbeit", "2": "Leigh", "1": "Uni Work", "3": "Events"] { store.setColorName(k, v) }
        // Sample Google events for the calendar page (preview only, nothing is saved).
        let week = Cal.week(containing: Date()).start
        func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { Cal.shared.date(byAdding: .minute, value: h * 60 + m, to: Cal.add(days: d, to: week))! }
        if let web { store.setProjectGoogleColor(web, "9") }
        store.setEvents([
            CalendarEvent(id: "g1", calendarID: "primary", title: "Sprint Review", start: at(1, 10), end: at(1, 11, 30),
                          isAllDay: false, colorHex: GoogleEventColor.byID("9").hex, isFromOrgize: false, colorID: "9",
                          location: "Raum 2.14", details: "Demo der neuen Startseite"),
            CalendarEvent(id: "g2", calendarID: "primary", title: "Zahnarzt", start: at(2, 8, 30), end: at(2, 9, 15),
                          isAllDay: false, colorHex: GoogleEventColor.byID("11").hex, isFromOrgize: false, colorID: "11"),
            CalendarEvent(id: "g3", calendarID: "primary", title: "Design-Sync mit Anna", start: at(2, 14), end: at(2, 15),
                          isAllDay: false, colorHex: GoogleEventColor.byID("9").hex, isFromOrgize: false, colorID: "9"),
            CalendarEvent(id: "g4", calendarID: "primary", title: "Kundentermin", start: at(2, 14, 30), end: at(2, 16),
                          isAllDay: false, colorHex: "#039BE5", isFromOrgize: false),
            CalendarEvent(id: "g5", calendarID: "primary", title: "Konferenz Berlin", start: at(3, 0), end: at(5, 0),
                          isAllDay: true, colorHex: GoogleEventColor.byID("5").hex, isFromOrgize: false, colorID: "5"),
            CalendarEvent(id: "g6", calendarID: "primary", title: "Laufen", start: at(4, 18), end: at(4, 19),
                          isAllDay: false, colorHex: GoogleEventColor.byID("2").hex, isFromOrgize: false, colorID: "2"),
        ])
        store.calendarWeek = week
        store.selectedEventIDs = ["g1"]
        let island = IslandModel()
        island.expanded = true
        island.notchSize = CGSize(width: 200, height: 32)

        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .light ? "light" : "dark"
            store.section = .projects
            store.currentProjectID = nil
            render(ContentView().environment(store).environment(share).environment(sync), size: CGSize(width: 1440, height: 900),
                   scheme: scheme, to: dir.appendingPathComponent("shell-\(suffix).png"))
            render(ClusterPreview().environment(store).environment(share), size: CGSize(width: 1300, height: 520),
                   scheme: scheme, to: dir.appendingPathComponent("cluster-\(suffix).png"))
            render(HStack(spacing: 12) {
                ForEach(store.data.projects) { p in ProjectCard(project: p, planner: store.planner, running: 1) }
            }.padding(16).environment(store).environment(share), size: CGSize(width: 760, height: 150),
                   scheme: scheme, to: dir.appendingPathComponent("projectcards-\(suffix).png"))
            store.currentProjectID = web
            render(RecipesView(scrolls: false).environment(store).environment(share), size: CGSize(width: 1100, height: 720),
                   scheme: scheme, to: dir.appendingPathComponent("recipes-\(suffix).png"))
            store.openRecipeID = store.data.recipes.first { !$0.steps.isEmpty }?.id
            render(RecipesView(scrolls: false).environment(store).environment(share), size: CGSize(width: 1200, height: 900),
                   scheme: scheme, to: dir.appendingPathComponent("recipe-detail-\(suffix).png"))
            if let r = store.recipe(store.openRecipeID),
               let ing = r.ingredients.first(where: { !Substitutions.lookup($0.name).isEmpty }) {
                render(SwapSheet(request: SwapRequest(recipeID: r.id, ingredientID: ing.id), servings: r.servings).environment(store),
                       size: CGSize(width: 500, height: 560), scheme: scheme, to: dir.appendingPathComponent("swap-sheet-\(suffix).png"))
                store.swaps[ing.id] = Substitutions.lookup(ing.name)[0]
                render(RecipesView(scrolls: false).environment(store).environment(share), size: CGSize(width: 1200, height: 900),
                       scheme: scheme, to: dir.appendingPathComponent("recipe-swapped-\(suffix).png"))
                store.swaps = [:]
            }
            do {
                let pid = store.data.projects.first?.id
                let umzug = VoiceTasksSheet.Draft(text: "Umzug vorbereiten bis Ende des Monats")
                let drafts: [VoiceTasksSheet.Draft] = [
                    umzug,
                    .init(text: "Kartons besorgen", parentID: umzug.id),
                    .init(text: "Transporter mieten", parentID: umzug.id),
                    .init(text: "Müll rausbringen morgen"),
                    .init(text: "Hausarbeit für Statistik abgeben bis Freitag", projectID: pid),
                    .init(text: "Geschenk für Dominik kaufen vor Weihnachten"),
                    .init(text: "Wohnung putzen", include: false),
                ]
                let req = VoiceTasksRequest(text: "Also ich muss morgen den Müll rausbringen und dann noch bis Freitag die Hausarbeit für Statistik abgeben …")
                if scheme == .light {
                    // Check: subtasks land under their task and inherit its project (preview data only).
                    let before = Set(store.data.tasks.map(\.id))
                    let n = store.addDictatedTasks(drafts.filter(\.include).map { ($0.id, $0.text, $0.projectID ?? pid, $0.parentID) })
                    let new = store.data.tasks.filter { !before.contains($0.id) }
                    let top = new.filter { $0.parentID == nil }
                    print("DIKTAT-CHECK:", n, "angelegt;", top.map { t in "\(t.title) [\(store.data.projects.first { $0.id == t.projectID }?.name ?? "-")] ⟶ \(new.filter { $0.parentID == t.id }.map(\.title))" })
                }
                render(VoiceTasksSheet(request: req).environment(store), size: CGSize(width: 580, height: 400),
                       scheme: scheme, to: dir.appendingPathComponent("voice-speak-\(suffix).png"))
                render(VoiceTasksSheet(request: req, step: .review, drafts: Array(drafts.prefix(4))).environment(store), size: CGSize(width: 580, height: 720),
                       scheme: scheme, to: dir.appendingPathComponent("voice-review-\(suffix).png"))
                render(VoiceTasksSheet(request: req, step: .categories, drafts: drafts).environment(store), size: CGSize(width: 580, height: 520),
                       scheme: scheme, to: dir.appendingPathComponent("voice-categories-\(suffix).png"))
                let named: [VoiceTasksSheet.Draft] = [.init(text: "Kartons tragen mit Dominic"), .init(text: "Geschenk für Leonie kaufen")]
                render(VoiceTasksSheet(request: req, step: .people, drafts: named).environment(store), size: CGSize(width: 580, height: 420),
                       scheme: scheme, to: dir.appendingPathComponent("voice-people-\(suffix).png"))
                if scheme == .light {
                    let people = store.data.people.count
                    let before = Set(store.data.tasks.map(\.id))
                    store.addDictatedTasks(named.map { ($0.id, $0.text, pid, nil) }, names: ["leonie": .create])
                    let new = store.data.tasks.filter { !before.contains($0.id) }
                    print("PEOPLE-CHECK:", store.data.people.count - people, "neu;", new.map { "\($0.title) people=\($0.people.count) pending=\($0.pendingPeople ?? [])" })
                }
            }
            store.updateShare { $0.serverURL = "https://orgize-share.vercel.app" }
            render(RecipesView(scrolls: false).environment(store).environment(share), size: CGSize(width: 1200, height: 900),
                   scheme: scheme, to: dir.appendingPathComponent("recipe-detail-ready-\(suffix).png"))
            if let id = store.openRecipeID { store.setStep(id, index: 0, done: true); store.setStep(id, index: 1, done: true) }
            share.previewSet(.live, recipeID: store.openRecipeID, people: ["Hungrige Maus", "Lena"],
                             doneBy: [0: "Hungrige Maus", 1: "Gemütlicher Panda"])
            render(RecipesView(scrolls: false).environment(store).environment(share), size: CGSize(width: 1200, height: 900),
                   scheme: scheme, to: dir.appendingPathComponent("recipe-detail-live-\(suffix).png"))
            share.previewSet(.idle, recipeID: nil)
            if let id = store.openRecipeID { store.setStep(id, index: 0, done: false); store.setStep(id, index: 1, done: false) }
            store.updateShare { $0.serverURL = "" }
            store.openRecipeID = nil
            render(BoardPreview().environment(store).environment(share).environment(sync), size: CGSize(width: 1300, height: 640),
                   scheme: scheme, to: dir.appendingPathComponent("board-\(suffix).png"))
            render(GanttPreview().environment(store).environment(share), size: CGSize(width: 1300, height: 360),
                   scheme: scheme, to: dir.appendingPathComponent("gantt-\(suffix).png"))
            render(MenuBarView().environment(store).environment(share).environment(sync), size: CGSize(width: 368, height: 680),
                   scheme: scheme, to: dir.appendingPathComponent("menubar-\(suffix).png"))
            render(HStack(spacing: 6) {
                       Image(nsImage: Logo.menuBarImage).renderingMode(.template)
                       Text("Website Relaunch").font(.system(size: 13))
                   }.padding(.horizontal, 8).frame(height: 24).background(Theme.surface),
                   size: CGSize(width: 180, height: 24),
                   scheme: scheme, to: dir.appendingPathComponent("menubar-icon-\(suffix).png"))
            render(HomeView(scrolls: false).environment(store).environment(share).environment(sync), size: CGSize(width: 1000, height: 980),
                   scheme: scheme, to: dir.appendingPathComponent("home-\(suffix).png"))
            render(CalendarPage(scrolls: false).environment(store).environment(share).environment(sync), size: CGSize(width: 1100, height: 760),
                   scheme: scheme, to: dir.appendingPathComponent("calendar-\(suffix).png"))
            render(HStack(spacing: 0) { VStack(spacing: 0) { CalendarPanel() }.frame(width: 232) }
                .environment(store).environment(share).environment(sync), size: CGSize(width: 232, height: 760),
                   scheme: scheme, to: dir.appendingPathComponent("calendar-panel-\(suffix).png"))
            for tab in [SettingsTab.calendar, .phone, .share, .everywhere, .privacy] where ProcessInfo.processInfo.environment["ORGIZE_NO_SETTINGS"] == nil {
                store.settingsTab = tab
                render(SettingsPage(scrolls: false).environment(store).environment(share).environment(sync).environment(inbox).environment(macCals), size: CGSize(width: 900, height: 1100),
                       scheme: scheme, to: dir.appendingPathComponent("settings-\(tab.rawValue)-\(suffix).png"))
            }
            // Island settings with the gradient look: shows the strength slider at the bottom.
            store.settingsTab = .everywhere
            store.updateIsland { $0.look = .gradient }
            render(SettingsPage(scrolls: false).environment(store).environment(share).environment(sync).environment(inbox).environment(macCals),
                   size: CGSize(width: 900, height: 2600),
                   scheme: scheme, to: dir.appendingPathComponent("settings-island-gradient-\(suffix).png"))
            store.updateIsland { $0.look = .black }
            render(RecipesPanelPreview().environment(store).environment(share), size: CGSize(width: 232, height: 760),
                   scheme: scheme, to: dir.appendingPathComponent("recipes-panel-\(suffix).png"))
            render(ShoppingView(scrolls: false).environment(store).environment(share), size: CGSize(width: 900, height: 560),
                   scheme: scheme, to: dir.appendingPathComponent("shopping-\(suffix).png"))
            if let note = store.data.notes.first {
                let a = store.suggestions(for: note)
                render(VStack(alignment: .leading, spacing: 8) {
                    ForEach(a.tasks) { TaskSuggestionCard(s: $0, noteID: note.id) }
                    ForEach(a.products) { ProductSuggestionCard(p: $0, noteID: note.id) }
                }.padding(14).environment(store).environment(share), size: CGSize(width: 280, height: 560),
                       scheme: scheme, to: dir.appendingPathComponent("suggestions-\(suffix).png"))
            }
            if let t = store.selectedTask {
                render(InspectorStatic(task: t).environment(store).environment(share).environment(sync), size: CGSize(width: 320, height: 900),
                       scheme: scheme, to: dir.appendingPathComponent("inspector-\(suffix).png"))
            }
        }
        // Island at the notch (default), then a few customised variants.
        func islandShot(_ name: String, expanded: Bool, floating: Bool = false, atNotch: Bool = true,
                        _ change: (inout IslandSettings) -> Void = { _ in }) {
            store.updateIsland { $0 = IslandSettings(); change(&$0) }
            let s = store.data.island
            island.expanded = expanded
            island.floating = floating
            island.atNotch = atNotch
            island.hasNotch = true
            island.topInset = floating ? 8 : 32
            let wing = IslandView.wingWidth(s, store.planner)
            island.wingWidth = wing
            island.collapsedSize = atNotch ? CGSize(width: 200 + wing * 2, height: 32) : CGSize(width: 160 + wing * 2, height: floating ? 34 : 32)
            island.expandedSize = CGSize(width: s.width, height: s.height)
            render(IslandView(onOpen: { _ in }, onCollapse: {}).environment(store).environment(share).environment(island),
                   size: expanded ? island.expandedSize : island.collapsedSize, scheme: .dark, to: dir.appendingPathComponent("\(name).png"))
        }
        // Loading building blocks: spinner, shimmer text, skeleton card, hover icon.
        render(VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                LoadingSpinner(size: 22)
                Text("Cluster wird berechnet …").font(.ui(13)).foregroundStyle(Theme.mutedText).shimmer()
                HoverIcon(symbol: "checkmark.circle", hover: false, size: 16)
                HoverIcon(symbol: "checkmark.circle", hover: true, size: 16)
            }
            HStack(alignment: .top, spacing: 12) {
                SkeletonBlock(width: 112, height: 84, radius: 10)
                VStack(alignment: .leading, spacing: 10) {
                    SkeletonBlock(width: 200, height: 14)
                    HStack(spacing: 6) { ForEach(0..<3, id: \.self) { _ in SkeletonBlock(width: 54, height: 16, radius: 8) } }
                    SkeletonLines(count: 2, height: 9)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
        }.padding(20).background(AppBackdrop()), size: CGSize(width: 520, height: 220), scheme: .dark,
           to: dir.appendingPathComponent("loading.png"))
        islandShot("island", expanded: true)
        islandShot("island-gradient", expanded: true) { $0.look = .gradient }
        NowPlaying.shared.previewSet(.init(title: "Teardrop", artist: "Massive Attack", playing: true, player: .music))
        islandShot("island-music", expanded: true) { $0.showMusic = true; $0.height = 300; $0.rightWing = .music }
        islandShot("island-music-collapsed", expanded: false) { $0.rightWing = .music }
        NowPlaying.shared.previewSet(nil)
        islandShot("island-collapsed", expanded: false)
        islandShot("island-wings", expanded: false) { $0.leftWing = .todayProgress; $0.rightWing = .nextDue; $0.wingWidth = 54 }
        islandShot("island-floating", expanded: true, floating: true, atNotch: false) {
            $0.placement = .floating; $0.width = 520; $0.height = 220; $0.notesFirst = true; $0.look = .glass; $0.taskCount = 4
        }
        islandShot("island-floating-collapsed", expanded: false, floating: true, atNotch: false) { $0.placement = .floating; $0.rightWing = .nextDue }
        islandShot("island-notes-only", expanded: true, atNotch: false) { $0.showTasks = false; $0.width = 460; $0.height = 200; $0.topOffset = 0.6 }
        store.updateIsland { $0 = IslandSettings() }
        if let r = store.data.recipes.first(where: { $0.steps.count > 2 }) {
            RecipeExport.writePDF(r, servings: r.servings * 2, to: dir.appendingPathComponent("recipe.pdf"))
            print(RecipeExport.text(r, servings: r.servings * 2))
            render(RecipeTimelineView(recipe: r).padding(20).environment(store), size: CGSize(width: 900, height: 470),
                   scheme: .light, to: dir.appendingPathComponent("recipe-timeline.png"))
        }
        exit(0)
    }

    private static func render<V: View>(_ view: V, size: CGSize, scheme: ColorScheme, to url: URL) {
        let content = view
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Theme.background)
            .environment(\.colorScheme, scheme)
        let r = ImageRenderer(content: content)
        r.scale = 2
        r.proposedSize = ProposedViewSize(size)
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
            print("could not render \(url.lastPathComponent)")
            return
        }
        try? png.write(to: url)
        print("wrote \(url.path)")
    }
}

/// Static composition of the board layers (BoardView itself depends on live window geometry).
private struct BoardPreview: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let planner = store.planner
        let offset = CGSize(width: 40, height: 20)
        let frames: (UUID) -> CGRect? = { id in
            guard let t = planner.byID[id] else { return nil }
            return CGRect(x: t.position.x + offset.width, y: t.position.y + offset.height,
                          width: BoardView.nodeWidth, height: 118)
        }
        ZStack(alignment: .topLeading) {
            DotGrid(offset: offset, zoom: 1)
            EdgeLayer(planner: planner, frameOf: frames, link: nil)
            ForEach(store.data.tasks.filter { $0.projectID == store.currentProjectID }) { t in
                NodeView(task: t, planner: planner, selected: store.selection == t.id, linkTarget: false,
                         onPortDrag: { _, _ in }, onPortDragEnd: { _, _ in })
                    .frame(width: BoardView.nodeWidth)
                    .offset(x: t.position.x + offset.width, y: t.position.y + offset.height)
                    .zIndex(store.selection == t.id ? 1 : 0)
            }
            EdgeLayer(planner: planner, frameOf: frames, link: nil, labelsOnly: true).zIndex(2)
        }
    }
}

private struct GanttPreview: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let planner = store.planner
        let start = Cal.week(containing: Cal.add(days: -7, to: Date())).start
        var rows: [GanttView.Row] = []
        func walk(_ t: TaskItem, _ d: Int) {
            rows.append(.task(t, depth: d, hasChildren: !planner.kids(t.id).isEmpty))
            planner.kids(t.id).forEach { walk($0, d + 1) }
        }
        for p in store.data.projects {
            rows.append(.project(p, open: 0))
            planner.roots.filter { $0.projectID == p.id }.forEach { walk($0, 0) }
        }
        let colors = Dictionary(uniqueKeysWithValues: store.data.projects.map { ($0.id, Color(hex: $0.colorHex)) })
        return VStack(spacing: 0) {
            GanttHeader(start: start, days: 42, dayW: 30, scrollX: 0).frame(height: GanttView.headerHeight)
            Divider()
            GanttCanvas(rows: rows, planner: planner, start: start, days: 42, dayW: 30,
                        selection: store.selection, preview: nil, projectColors: colors)
                .frame(height: CGFloat(rows.count) * GanttView.rowHeight)
        }
    }
}

/// Inspector content without the ScrollView (ImageRenderer cannot draw scroll views).
private struct InspectorStatic: View {
    let task: TaskItem
    var body: some View { InspectorView(task: task, scrolls: false) }
}

/// Cluster with a synchronously computed layout (the live view lays out in the background).
private struct ClusterPreview: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let idx = Dictionary(uniqueKeysWithValues: store.data.projects.enumerated().map { ($1.id, $0) })
        let nodes = store.data.tasks.map { ClusterLayout.Node(id: $0.id, group: idx[$0.projectID ?? UUID()] ?? 0) }
        let edges = store.data.tasks.compactMap { t in t.parentID.map { ($0, t.id) } } + store.data.dependencies.map { ($0.from, $0.to) }
        let pos = ClusterLayout.layout(nodes: nodes, edges: edges, groups: idx.count)
        OverviewView(clusterPreset: pos)
    }
}

private struct RecipesPanelPreview: View {
    var body: some View { VStack(spacing: 0) { RecipesPanel() }.frame(width: 232).background(Theme.sidebar) }
}
