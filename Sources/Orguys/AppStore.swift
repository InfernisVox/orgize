import SwiftUI
import WidgetKit
import OrguysCore

/// Single source of truth for the app. All mutations go through here so that
/// saving, undo, widget refresh and calendar export stay consistent.
enum AppSection: String, CaseIterable, Identifiable {
    case home, projects, calendar, notes, recipes, shopping, receipts, wheel, movies, settings
    var id: String { rawValue }
    /// Sections in the icon rail as delivered (settings sits at the bottom); the user's order is `AppStore.rail`.
    static let standardRail: [AppSection] = [.home, .projects, .calendar, .notes, .recipes, .shopping, .receipts, .wheel, .movies]
    var label: String {
        switch self {
        case .home: "Start"
        case .projects: "Projekte"
        case .calendar: "Kalender"
        case .settings: "Einstellungen"
        case .notes: "Notizen"
        case .recipes: "Rezepte"
        case .shopping: "Einkaufsliste"
        case .receipts: "Belege"
        case .wheel: "Glücksrad"
        case .movies: "Filme"
        }
    }
    var symbol: String {
        switch self {
        case .home: "house"
        case .projects: "square.stack.3d.up"
        case .calendar: "calendar"
        case .settings: "gearshape"
        case .notes: "note.text"
        case .recipes: "fork.knife"
        case .shopping: "cart"
        case .receipts: "doc.text.viewfinder"
        case .wheel: "dice"
        case .movies: "popcorn"
        }
    }
    var selectedSymbol: String { symbol }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case calendar, phone, share, everywhere, general, people, privacy, power, shortcuts
    var id: String { rawValue }
    var label: String {
        switch self {
        case .calendar: "Google Kalender"
        case .phone: "iPhone"
        case .share: "Teilen"
        case .everywhere: "Island, Siri & Widgets"
        case .general: "Allgemein"
        case .people: "Personen"
        case .privacy: "Datenschutz"
        case .power: "Leistung"
        case .shortcuts: "Tastenkürzel"
        }
    }
    var symbol: String {
        switch self {
        case .calendar: "calendar"
        case .phone: "iphone"
        case .share: "person.2.wave.2"
        case .everywhere: "capsule"
        case .general: "slider.horizontal.3"
        case .people: "person.2"
        case .privacy: "lock.shield"
        case .power: "bolt"
        case .shortcuts: "command"
        }
    }
}

enum RecipeFilter: Hashable {
    case all, favorites, quick, source(String), category(RecipeCategory), diet(RecipeDiet)
    /// What can be cooked with the pantry (its own page).
    case pantry
}

@MainActor
@Observable
final class AppStore {
    private(set) var data: AppData {
        didSet {
            // Only what the planner reads: typing in a note must not replan every task. (Unchanged arrays
            // share their storage, so these comparisons cost next to nothing.)
            if data.tasks != oldValue.tasks || data.dependencies != oldValue.dependencies || data.projects != oldValue.projects
                || data.people != oldValue.people || data.events != oldValue.events
                || data.ganttEventIDs != oldValue.ganttEventIDs { plannerCache = nil; filterCache = nil }
            if data.network != oldValue.network { NetworkPolicy.update(data.network) }
            if data.holidayState != oldValue.holidayState { Holidays.use(data.holidayState) }
        }
    }
    var selection: UUID?
    /// Several nodes picked on the board (drag a frame or ⇧-click); `selection` is one of them.
    var selectedIDs: Set<UUID> = []
    /// Task whose title field should grab focus (set right after creating a node).
    var editingTitleID: UUID?
    var showQuickAdd = false
    /// Rückblick, Vorlagen: dialogs of the main window.
    var sheet: MainSheet?
    /// ⌘K: search across everything and commands.
    var showPalette = false
    /// Text for the quick-add field from an orgize://aufgabe link: shown for confirmation, never saved directly.
    var quickAddPrefill: String?
    /// The dictation dialog; the string is what was already typed into quick-add.
    var voiceTasks: VoiceTasksRequest?
    var section: AppSection = .home
    /// Sections in the icon rail in the user's order (drag to change); ⌘1 … ⌘9 follow it.
    var rail: [AppSection] = AppStore.loadRail() {
        didSet { UserDefaults.standard.set(rail.map(\.rawValue).joined(separator: " "), forKey: "rail.order") }
    }
    var wheelRoute: WheelRoute = .all
    /// Entries chosen for the wheel, per `WheelSource.key`; none = all. Kept until orguys quits.
    var wheelPicks: [String: Set<UUID>] = [:]
    var movieRoute: MovieRoute = .start
    var movieSearch = ""
    /// Films whose missing pictures were already asked for since the start.
    @ObservationIgnored var moviesTried: Set<UUID> = []
    var openNoteID: UUID?
    /// Project shown in "Projekte"; nil = Übersicht (all projects).
    var currentProjectID: UUID?
    /// Filter for the task list and the board (kept between launches).
    var taskFilter: TaskFilter = AppStore.loadFilter() {
        didSet { if let d = try? JSONEncoder().encode(taskFilter) { UserDefaults.standard.set(d, forKey: "tasks.filter") } }
    }
    /// "Projekte" shows the node board or the task list.
    var taskView: TaskViewMode = TaskViewMode(rawValue: UserDefaults.standard.string(forKey: "tasks.view") ?? "")
        ?? (UserDefaults.standard.bool(forKey: "tasks.listView") ? .list : .board) {
        didSet { UserDefaults.standard.set(taskView.rawValue, forKey: "tasks.view") }
    }
    var taskViewIsList: Bool {
        get { taskView == .list }
        set { taskView = newValue ? .list : .board }
    }
    var openRecipeID: UUID?
    /// "Habe ich nicht": replacements just for this cooking (ingredient id → swap). Not saved.
    var swaps: [UUID: IngredientSwap] = [:]
    /// Ingredient whose replacement sheet is open.
    var swapRequest: SwapRequest?
    var notesSearch = ""
    /// Notes list shows only notes with this tag.
    var notesTag: String?
    var recipeSearch = ""
    var recipeFilter: RecipeFilter = .all { didSet { showMealPlan = false } }
    /// Ingredient names the recipe grid is filtered by (all must be in a recipe).
    /// Recipe filters on the recipe page (nil = no limit).
    var recipeMaxKcal: Int?
    var recipeIngredients: Set<String> = []
    var recipeMaxMinutes: Int?
    var settingsTab: SettingsTab = .calendar
    /// First day of the week shown in "Kalender".
    var calendarWeek: Date = Cal.week(containing: Date()).start
    enum CalendarMode: String, CaseIterable { case day, week, month
        var label: String { switch self { case .day: "Tag"; case .week: "Woche"; case .month: "Monat" } }
    }
    var calendarMode: CalendarMode = CalendarMode(rawValue: UserDefaults.standard.string(forKey: "calendar.mode") ?? "") ?? .week {
        didSet { UserDefaults.standard.set(calendarMode.rawValue, forKey: "calendar.mode") }
    }
    /// Day shown in the day view; its month in the month view.
    var calendarDay: Date = Cal.day(Date())
    enum ShoppingTab: String { case list, pantry }
    var shoppingTab: ShoppingTab = .list
    /// Weekly meal plan instead of the recipe collection.
    var showMealPlan = false
    var selectedEventIDs: Set<String> = []

    /// Own undo stack for tasks, notes, recipes …; text fields keep the window's (see `undo()`).
    @ObservationIgnored let undoManager: UndoManager = {
        let m = UndoManager()
        m.levelsOfUndo = 50
        return m
    }()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored var onTasksChanged: (() -> Void)?

    /// In-memory store with sample data (previews); never touches the data file.
    init(sample: Bool) {
        data = AppStore.sampleData()
        data.notes = [AppStore.welcomeNote()]
        data.wheel.seed()
        isPreview = true
    }

    @ObservationIgnored private(set) var isPreview = false

    /// Shown as a banner until dismissed: the data file was unreadable at launch.
    var dataProblem: String?
    @ObservationIgnored private var savingBlocked = false
    /// The last save failed (disk full, no permission …).
    private(set) var saveError: String?
    /// Short message at the bottom of the window ("Gelöscht · Rückgängig").
    var toast: Toast?
    struct Toast: Identifiable, Equatable { let id = UUID(); var text: String; var undo = true }

    /// Many changes as one. Changing `data` element by element copies the array and tells every view once per element.
    private func batch(_ f: (inout AppData) -> Void) {
        var d = data
        f(&d)
        data = d
    }

    /// Changes data from the feature files; saving, widgets and exports follow as usual.
    func mutate(tasks: Bool = false, _ f: (inout AppData) -> Void) {
        f(&data)
        changed(tasks: tasks)
    }
    /// Called (debounced) after every change: notifications, Dock badge.
    @ObservationIgnored var onChanged: (() -> Void)?

    init() {
        DispatchQueue.global(qos: .utility).async { DataFile.protectAll() }
        switch DataFile.loadSafely() {
        case .ok(let loaded):
            data = loaded
            // Only a file that could be read may replace the last backup.
            DataFile.makeLaunchBackup()
        case .missing:
            data = AppStore.sampleData()
            try? DataFile.save(data) // so the widget has something to show right away
        case .recovered(let backup, let source, let kept):
            data = backup ?? AppData()
            let where_ = kept.map { " Die unlesbare Datei liegt als „\($0.lastPathComponent)“ im Datenordner." } ?? ""
            if kept == nil {
                // Could not even set the file aside: write nothing over it.
                savingBlocked = true
                dataProblem = "Die Datendatei ist unlesbar und ließ sich nicht sichern. orguys speichert deshalb nichts, bis du sie im Finder kopiert und orguys neu gestartet hast."
            } else if let source {
                dataProblem = "Die Datendatei war unlesbar. Geladen wurde: \(source)." + where_
            } else {
                dataProblem = "Die Datendatei war unlesbar und es gab keine lesbare Sicherung. orguys startet leer." + where_
            }
        }
        Holidays.use(data.holidayState)
        if data.notes.isEmpty { data.notes = [AppStore.welcomeNote()] }
        // One-time: recipes saved before categories existed get a guessed category.
        if !UserDefaults.standard.bool(forKey: "recipes.categorized.v1") {
            for i in data.recipes.indices where data.recipes[i].category == nil {
                data.recipes[i].category = RecipeCategory.guess(title: data.recipes[i].title)
            }
            UserDefaults.standard.set(true, forKey: "recipes.categorized.v1")
        }
        data.wheel.seed()
        NetworkPolicy.update(data.network)
        archiveOldTasks()
        // Checked again every hour, so tasks move into the archive while orguys stays open for days.
        archiveTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.archiveOldTasks() }
        }
        archiveTimer?.tolerance = 900
    }

    @ObservationIgnored private var archiveTimer: Timer?

    // MARK: - Archive

    /// Moves tasks that have been old (done or past) for ten days into their project's archive.
    func archiveOldTasks(now: Date = Date()) {
        let due = TaskArchive.due(data, now: now)
        guard !due.isEmpty else { return }
        batch { data in for i in data.tasks.indices where due.contains(data.tasks[i].id) { data.tasks[i].archivedAt = now } }
        changed(tasks: false)
    }

    /// Puts tasks into the archive by hand, with their subtasks.
    func archive(_ ids: Set<UUID>) {
        checkpoint("Archivieren")
        let all = withDescendants(ids)
        let now = Date()
        batch { data in
            for i in data.tasks.indices where all.contains(data.tasks[i].id) && data.tasks[i].archivedAt == nil {
                data.tasks[i].archivedAt = now
            }
        }
        if let s = selection, all.contains(s) { selection = nil }
        changed(tasks: false)
    }

    /// Takes tasks out of the archive, with their subtasks and the parents above them (so the tree stays whole).
    func unarchive(_ ids: Set<UUID>) {
        checkpoint("Aus dem Archiv holen")
        var all = withDescendants(ids)
        for id in ids {
            var p = task(id)?.parentID, guardCount = 0
            while let pid = p, guardCount < 50 { all.insert(pid); p = task(pid)?.parentID; guardCount += 1 }
        }
        let now = Date()
        batch { data in
            for i in data.tasks.indices where all.contains(data.tasks[i].id) && data.tasks[i].archivedAt != nil {
                data.tasks[i].archivedAt = nil
                data.tasks[i].unarchivedAt = now
            }
        }
        changed(tasks: false)
    }

    private func withDescendants(_ ids: Set<UUID>) -> Set<UUID> {
        var all = ids, queue = Array(ids)
        while let p = queue.popLast() {
            for t in data.tasks where t.parentID == p && !all.contains(t.id) { all.insert(t.id); queue.append(t.id) }
        }
        return all
    }

    /// Built once per change of `data` (and at most a minute old, for "today"), not on every view access:
    /// views read it many times per frame (rail badge, mini calendar cells, home cards).
    @ObservationIgnored private var plannerCache: (planner: Planner, built: Date)?
    var planner: Planner {
        // The cached one answers without reading `data`; a view that only asks the planner must still hear of changes.
        access(keyPath: \.data)
        let now = Date()
        if let c = plannerCache, now.timeIntervalSince(c.built) < 60, Cal.shared.isDate(c.built, inSameDayAs: now) {
            return c.planner
        }
        let p = Planner(data, now: now)
        plannerCache = (p, now)
        return p
    }

    @ObservationIgnored private var filterCache: (filter: TaskFilter, project: UUID?, built: Date, sets: (matches: Set<UUID>, context: Set<UUID>))?
    /// What the filter lets through in a project (nil = no filter set). The board asks once per node and connector.
    func filterSets(in project: UUID?) -> (matches: Set<UUID>, context: Set<UUID>)? {
        guard taskFilter.isActive else { return nil }
        access(keyPath: \.data)
        let now = Date()
        if let c = filterCache, c.filter == taskFilter, c.project == project, now.timeIntervalSince(c.built) < 60 { return c.sets }
        let sets = taskFilter.visibleIDs(in: data.tasks.filter { project == nil || $0.projectID == project }, now: now)
        filterCache = (taskFilter, project, now, sets)
        return sets
    }

    func task(_ id: UUID?) -> TaskItem? {
        guard let id else { return nil }
        return data.tasks.first { $0.id == id }
    }

    var selectedTask: TaskItem? { task(selection) }

    // MARK: - Persistence

    /// `widgets: false` for things no widget shows (where the board was scrolled to).
    func changed(tasks: Bool = true, widgets: Bool = true) {
        if widgets { widgetsStale = true }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, let self else { return }
            self.saveInBackground()
            self.onChanged?()
        }
        if tasks { onTasksChanged?() }
    }

    /// Writes the data file right away (blocks until written). Used where something else reads the file next
    /// (widget, intents) and when quitting.
    func saveNow() {
        guard !isPreview, !savingBlocked else { return }
        saveTask?.cancel()
        let snapshot = data
        Self.saveQueue.sync { Self.write(snapshot) }
        if widgetsChanged() || widgetTask != nil { reloadWidgets(now: true) }
    }

    /// Encoding and writing (~160 KB of JSON) off the main thread, in order, so typing never stutters.
    private func saveInBackground() {
        guard !isPreview, !savingBlocked else { return }
        let snapshot = data
        Self.saveQueue.async { Self.write(snapshot) }
        if widgetsStale { widgetsStale = false; if widgetsChanged() { reloadWidgets(now: false) } }
    }

    @ObservationIgnored private var widgetsStale = false

    /// What the widgets draw from. Reloading them starts another process that reads the whole data file,
    /// so typing in a note or moving a node must not do it.
    private struct WidgetState: Equatable {
        var tasks: [TaskItem], dependencies: [Dependency], people: [Person], shopping: [ShoppingItem], events: [CalendarEvent]
        init(_ d: AppData) {
            tasks = d.tasks
            for i in tasks.indices {
                tasks[i].position = Point(x: 0, y: 0)
                tasks[i].googleEventID = nil; tasks[i].exportedFingerprint = nil
            }
            dependencies = d.dependencies; people = d.people; shopping = d.shopping; events = d.events
        }
    }
    @ObservationIgnored private var widgetState: WidgetState?
    /// Compares with what was there at the last call.
    private func widgetsChanged() -> Bool {
        let s = WidgetState(data)
        defer { widgetState = s }
        return s != widgetState
    }
    private static let saveQueue = DispatchQueue(label: "de.orgize.save", qos: .utility)

    /// Only touched on `saveQueue`.
    nonisolated(unsafe) private static var lastWritten: Data?

    nonisolated private static func write(_ snapshot: AppData) {
        var problem: String?
        do {
            let bytes = try DataFile.encode(snapshot)
            // Back to what is on disk already (undone, the same value set again): spare the SSD.
            if bytes != lastWritten || !FileManager.default.fileExists(atPath: DataFile.url.path) {
                try DataFile.write(bytes)
                lastWritten = bytes
            }
        } catch {
            NSLog("orguys: save failed: \(error)")
            problem = error.localizedDescription
        }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let store = AppDelegate.store, store.saveError != problem else { return }
                store.saveError = problem
            }
        }
    }

    /// WidgetKit has a daily reload budget: while editing, reload at most every 10 seconds (and once at the end).
    @ObservationIgnored private var lastWidgetReload = Date.distantPast
    @ObservationIgnored private var widgetTask: Task<Void, Never>?
    private func reloadWidgets(now: Bool) {
        let wait = 10 - Date().timeIntervalSince(lastWidgetReload)
        if now || wait <= 0 {
            widgetTask?.cancel(); widgetTask = nil
            lastWidgetReload = Date()
            WidgetCenter.shared.reloadAllTimelines()
            return
        }
        guard widgetTask == nil else { return }
        widgetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.widgetTask = nil
            self.lastWidgetReload = Date()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: - Internet access

    func setNetwork(_ feature: NetworkFeature, _ allowed: Bool) {
        data.network[feature] = allowed
        changed(tasks: false)
    }

    /// What an undo step brings back. Everything else stays as it is now, so undoing a deleted task
    /// never throws away a note written in the meantime.
    struct UndoScope: OptionSet {
        let rawValue: Int
        static let board = UndoScope(rawValue: 1)
        static let notes = UndoScope(rawValue: 2)
        static let recipes = UndoScope(rawValue: 4)
        static let shopping = UndoScope(rawValue: 8)
        static let receipts = UndoScope(rawValue: 16)
        static let kitchen = UndoScope(rawValue: 32)
        static let wheel = UndoScope(rawValue: 64)
        static let movies = UndoScope(rawValue: 128)
    }

    /// Records the current state for ⌘Z before a structural change.
    func checkpoint(_ name: String, _ scope: UndoScope = .board) {
        let snapshot = data
        undoManager.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated { store.restore(snapshot, name: name, scope) }
        }
        undoManager.setActionName(name)
    }

    private func restore(_ snapshot: AppData, name: String, _ scope: UndoScope) {
        checkpoint(name, scope) // makes redo work
        var d = data
        if scope.contains(.board) {
            // Google events: what comes back must not be deleted there, what goes away again must be.
            let back = Set(snapshot.tasks.compactMap(\.googleEventID))
            let gone = Set(d.tasks.compactMap(\.googleEventID)).subtracting(back)
            d.calendar.pendingDeletes.removeAll { back.contains($0) }
            d.calendar.pendingDeletes += gone.filter { !d.calendar.pendingDeletes.contains($0) }
            d.tasks = snapshot.tasks
            d.dependencies = snapshot.dependencies
            d.groups = snapshot.groups
            d.presets = snapshot.presets
            d.templates = snapshot.templates
            d.projects = snapshot.projects
            d.people = snapshot.people
        }
        if scope.contains(.notes) {
            // Only deleted or added notes; text written since then stays.
            let now = Dictionary(d.notes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            d.notes = snapshot.notes.map { now[$0.id] ?? $0 }
            d.trashedNotes = snapshot.trashedNotes
            d.inboxNoteID = snapshot.inboxNoteID
            let links = Dictionary(snapshot.tasks.map { ($0.id, $0.noteID) }, uniquingKeysWith: { a, _ in a })
            for i in d.tasks.indices { if let n = links[d.tasks[i].id] { d.tasks[i].noteID = n } }
        }
        if scope.contains(.recipes) { d.recipes = snapshot.recipes }
        if scope.contains(.shopping) { d.shopping = snapshot.shopping }
        if scope.contains(.receipts) { d.receipts = snapshot.receipts }
        if scope.contains(.kitchen) { d.mealPlan = snapshot.mealPlan; d.pantry = snapshot.pantry }
        if scope.contains(.wheel) { d.wheel.lists = snapshot.wheel.lists; d.wheel.free = snapshot.wheel.free }
        if scope.contains(.movies) {
            // Pictures that arrived after the step stay.
            let now = Dictionary(d.movies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            d.movies = snapshot.movies.map { m in
                var m = m
                m.posterFile = m.posterFile ?? now[m.id]?.posterFile; m.backdropFile = m.backdropFile ?? now[m.id]?.backdropFile
                return m
            }
        }
        data = d
        if let s = selection, task(s) == nil { selection = nil }
        selectedIDs = selectedIDs.filter { task($0) != nil }
        if let n = openNoteID, note(n) == nil { openNoteID = sortedNotes.first?.id }
        changed()
    }

    func undo() { if undoManager.canUndo { undoManager.undo() } }
    func redo() { if undoManager.canRedo { undoManager.redo() } }

    /// Deletes whatever is selected on the board (one node or several) in one undo step.
    @discardableResult
    func deleteSelection() -> Bool {
        if selectedIDs.count > 1, selection != nil { deleteMany(selectedIDs); return true }
        guard let s = selection, task(s) != nil else { return false }
        delete(s)
        return true
    }

    // MARK: - Tasks

    @discardableResult
    func addTask(title: String = "", at position: Point, parent: UUID? = nil, kind: TaskKind = .task,
                 select: Bool = true, editTitle: Bool = true) -> UUID {
        checkpoint("Knoten hinzufügen")
        var t = TaskItem(title: title, kind: kind, parentID: parent, position: BoardLayout.snap(position),
                         sortIndex: (data.tasks.map(\.sortIndex).max() ?? 0) + 1)
        // Subtasks inherit people and the export setting of their parent.
        if let p = task(parent) {
            t.people = p.people
            t.exportToCalendar = false
        }
        t.projectID = task(parent)?.projectID ?? activeProjectID
        data.tasks.append(t)
        if select { selection = t.id }
        if editTitle { editingTitleID = t.id }
        changed()
        return t.id
    }

    /// Generic edit without undo checkpoint (used for field edits that already have native undo).
    func update(_ id: UUID, _ mutate: (inout TaskItem) -> Void) {
        guard let i = data.tasks.firstIndex(where: { $0.id == id }) else { return }
        var t = data.tasks[i]
        let before = t
        mutate(&t)
        if t.status == .done && before.status != .done { t.completedAt = Date() }
        if t.status != .done { t.completedAt = nil }
        if t.isFocus && !before.isFocus {
            for j in data.tasks.indices where data.tasks[j].isFocus { data.tasks[j].isFocus = false }
        }
        if t.interval != nil, before.interval == nil { t.isSomeday = nil }
        // Reopened: an archived task comes back onto the board.
        if t.archivedAt != nil && before.isDone && !t.isDone { t.archivedAt = nil; t.unarchivedAt = Date() }
        data.tasks[i] = t
        if t.status == .done && before.status != .done {
            completeSubtasks(of: id)
            if let next = data.spawnNextOccurrence(of: id) {
                if selection == id { selection = next }
                selectedIDs = []
                if let n = task(next)?.interval { toast = Toast(text: "Erledigt. Nächstes Mal: \(Fmt.weekdayDay.string(from: n.end))") }
            }
        }
        changed()
    }

    /// Finishing a task also ticks off all its subtasks (every level below it).
    private func completeSubtasks(of id: UUID) {
        let below = withDescendants([id]).subtracting([id])
        guard !below.isEmpty else { return }
        batch { data in
            for j in data.tasks.indices where below.contains(data.tasks[j].id) && data.tasks[j].status != .done {
                data.tasks[j].status = .done
                data.tasks[j].completedAt = Date()
            }
        }
    }

    /// Edit with an undo step (status, priority, dates from pickers ...).
    func edit(_ id: UUID, _ name: String, _ mutate: (inout TaskItem) -> Void) {
        checkpoint(name)
        update(id, mutate)
    }

    /// The same change for several tasks, as one undo step.
    func editMany(_ ids: Set<UUID>, _ change: BulkEdit) {
        let targets = data.tasks.filter { ids.contains($0.id) }.map(\.id)
        guard !targets.isEmpty else { return }
        checkpoint(change.label)
        for id in targets { update(id) { change.apply(to: &$0) } }
    }

    func move(_ id: UUID, to p: Point) {
        guard let i = data.tasks.firstIndex(where: { $0.id == id }) else { return }
        data.tasks[i].position = p
        changed(tasks: false)
    }

    func moveMany(_ deltas: [UUID: Point]) {
        checkpoint("Verschieben")
        batch { data in for i in data.tasks.indices { if let p = deltas[data.tasks[i].id] { data.tasks[i].position = p } } }
        changed(tasks: false)
    }

    /// Moves many nodes at once with a named undo step (used by "Board ordnen").
    func arrange(_ positions: [UUID: Point], name: String) {
        guard !positions.isEmpty else { return }
        checkpoint(name)
        batch { data in for i in data.tasks.indices { if let p = positions[data.tasks[i].id] { data.tasks[i].position = p } } }
        changed(tasks: false)
    }

    func toggleDone(_ id: UUID) {
        edit(id, "Status ändern") { $0.status = $0.status == .done ? .todo : .done }
    }

    func setFocus(_ id: UUID?) {
        checkpoint("Fokus setzen")
        batch { data in for i in data.tasks.indices { data.tasks[i].isFocus = data.tasks[i].id == id } }
        changed()
    }

    /// Deletes a task. Its subtasks move up to the task's own parent.
    func delete(_ id: UUID) {
        guard let t = task(id) else { return }
        checkpoint("Löschen")
        for i in data.tasks.indices where data.tasks[i].parentID == id {
            data.tasks[i].parentID = t.parentID
        }
        data.dependencies.removeAll { $0.from == id || $0.to == id }
        if let ev = t.googleEventID { data.calendar.pendingDeletes.append(ev) }
        data.tasks.removeAll { $0.id == id }
        if selection == id { selection = nil }
        toast = Toast(text: "Aufgabe gelöscht")
        changed()
    }

    func duplicate(_ id: UUID) {
        guard var t = task(id) else { return }
        checkpoint("Duplizieren")
        t.id = UUID()
        t.title += " (Kopie)"
        t.position = Point(x: t.position.x + 40, y: t.position.y + 40)
        t.googleEventID = nil
        t.exportedFingerprint = nil
        t.isFocus = false
        data.tasks.append(t)
        selection = t.id
        changed()
    }

    // MARK: - Projects

    var currentProject: Project? { data.projects.first { $0.id == currentProjectID } }

    /// Project new tasks go to: the open one, else the first.
    var activeProjectID: UUID? {
        if let id = currentProjectID, data.projects.contains(where: { $0.id == id }) { return id }
        if data.projects.isEmpty {
            data.projects = [Project(name: "Mein Projekt", colorIndex: 0)]
            changed(tasks: false)
        }
        return data.projects.first?.id
    }

    func project(_ id: UUID?) -> Project? {
        guard let id else { return nil }
        return data.projects.first { $0.id == id }
    }

    func tasks(in projectID: UUID?) -> [TaskItem] {
        guard let projectID else { return data.tasks }
        return data.tasks.filter { $0.projectID == projectID }
    }

    @discardableResult
    /// New category from the dictation dialog: no page switch, just the project.
    func addCategory(name: String) -> UUID {
        if let p = data.projects.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return p.id }
        let used = Set(data.projects.map(\.colorIndex))
        let color = (0..<Project.palette.count).first { !used.contains($0) } ?? data.projects.count
        let p = Project(name: name, colorIndex: color)
        data.projects.append(p)
        changed(tasks: false)
        return p.id
    }

    /// Adds dictated tasks, each read like a quick-add ("Müll rausbringen morgen"). Subtasks go under their parent
    /// (given by the draft's key) and stay in its category. Returns how many were added.
    @discardableResult
    func addDictatedTasks(_ items: [(key: UUID, text: String, projectID: UUID?, parent: UUID?)], names: [String: NameChoice] = [:]) -> Int {
        let v = data.viewport
        var made: [UUID: UUID] = [:]
        var top = 0
        // Parents first, so subtasks find them.
        for item in items.filter({ $0.parent == nil }) + items.filter({ $0.parent != nil }) {
            var pos = Point(x: (360 - v.offsetX) / v.zoom + Double(top % 3) * 250, y: (200 - v.offsetY) / v.zoom + Double(top / 3) * 150)
            let parent = item.parent.flatMap { made[$0] }
            if let p = task(parent) {
                pos = Point(x: p.position.x + Double(planner.kids(p.id).count) * 260, y: p.position.y + 190)
            } else { top += 1 }
            guard let id = quickAdd(item.text, at: pos, parent: parent, names: names) else { continue }
            if parent == nil { update(id) { $0.projectID = item.projectID } }
            made[item.key] = id
        }
        return made.count
    }

    func addProject(name: String = "Neues Projekt") -> UUID {
        checkpoint("Projekt anlegen")
        let used = Set(data.projects.map(\.colorIndex))
        let color = (0..<Project.palette.count).first { !used.contains($0) } ?? data.projects.count
        let p = Project(name: name, colorIndex: color)
        data.projects.append(p)
        currentProjectID = p.id
        section = .projects
        changed(tasks: false)
        return p.id
    }

    /// A task typed for a project that is not open (Rückblick); lands below the others on its board.
    func addTask(title: String, toProject pid: UUID) {
        checkpoint("Aufgabe hinzufügen")
        let there = data.tasks.filter { $0.projectID == pid && $0.archivedAt == nil }
        let at = Point(x: there.map(\.position.x).min() ?? 80, y: (there.map(\.position.y).max() ?? -200) + 280)
        var t = TaskItem(title: title, position: BoardLayout.snap(at), sortIndex: (data.tasks.map(\.sortIndex).max() ?? 0) + 1)
        t.projectID = pid
        data.tasks.append(t)
        changed()
    }

    func renameProject(_ id: UUID, _ name: String) {
        guard let i = data.projects.firstIndex(where: { $0.id == id }) else { return }
        data.projects[i].name = name
        changed(tasks: false)
    }

    /// Ties a project to a Google Calendar event colour (nil = none). The project takes on that colour.
    func setProjectGoogleColor(_ id: UUID, _ colorID: String?) {
        guard let i = data.projects.firstIndex(where: { $0.id == id }) else { return }
        // One colour belongs to one project.
        if let colorID {
            for j in data.projects.indices where data.projects[j].googleColorID == colorID { data.projects[j].googleColorID = nil }
        }
        data.projects[i].googleColorID = colorID
        changed()
    }

    func recolorProject(_ id: UUID, _ index: Int) {
        guard let i = data.projects.firstIndex(where: { $0.id == id }) else { return }
        data.projects[i].colorIndex = index
        data.projects[i].googleColorID = nil
        changed(tasks: false)
    }

    /// Deletes a project together with its tasks (undo restores everything).
    func deleteProject(_ id: UUID) {
        checkpoint("Projekt löschen")
        let ids = Set(data.tasks.filter { $0.projectID == id }.map(\.id))
        for t in data.tasks where ids.contains(t.id) {
            if let ev = t.googleEventID { data.calendar.pendingDeletes.append(ev) }
        }
        data.tasks.removeAll { ids.contains($0.id) }
        data.dependencies.removeAll { ids.contains($0.from) || ids.contains($0.to) }
        data.projects.removeAll { $0.id == id }
        if currentProjectID == id { currentProjectID = nil }
        if let s = selection, ids.contains(s) { selection = nil }
        toast = Toast(text: "Projekt gelöscht")
        changed()
    }

    /// Moves a task (with its subtasks) into another project.
    func moveTask(_ id: UUID, toProject pid: UUID) {
        checkpoint("In Projekt verschieben")
        let ids = Set([id] + planner.descendants(of: id).map(\.id))
        batch { data in for i in data.tasks.indices where ids.contains(data.tasks[i].id) { data.tasks[i].projectID = pid } }
        // A moved subtask leaves its old parent if that stays behind.
        if let i = data.tasks.firstIndex(where: { $0.id == id }), let p = task(data.tasks[i].parentID), p.projectID != pid {
            data.tasks[i].parentID = nil
        }
        changed()
    }

    /// Opens the board of the task's project.
    func goToBoard(_ taskID: UUID?) {
        if let pid = task(taskID)?.projectID { currentProjectID = pid } else if currentProjectID == nil { currentProjectID = data.projects.first?.id }
        section = .projects
    }

    /// Jumps to a task on its board and centres it there.
    func reveal(_ id: UUID) {
        selection = id
        goToBoard(id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NotificationCenter.default.post(name: .orgizeRevealTask, object: id)
        }
    }

    func openProject(_ id: UUID?) {
        currentProjectID = id
        section = .projects
    }

    /// Dictated task from Siri: goes into its project, below that project's other tasks.
    @discardableResult
    func addVoiceTask(_ v: VoiceTask) -> UUID {
        checkpoint("Aufgabe per Siri")
        let pid = data.projects.first { $0.name.caseInsensitiveCompare(v.projectName ?? "") == .orderedSame }?.id ?? activeProjectID
        let inProject = data.tasks.filter { $0.projectID == pid }
        let pos = Point(x: inProject.map(\.position.x).min() ?? 80, y: (inProject.map(\.position.y).max() ?? -200) + 320)
        let id = data.insert(v, projectID: pid, at: pos)
        selection = id
        changed()
        saveNow()
        return id
    }

    // MARK: - iPhone inbox (Reminders list "orguys")

    func updateReminders(_ mutate: (inout ReminderSettings) -> Void) {
        var r = data.reminders
        mutate(&r)
        guard r != data.reminders else { return }
        data.reminders = r
        changed(tasks: false, widgets: false)
    }

    /// Adds what came in from the phone: tasks into the named project (else the chosen target project),
    /// shopping items onto the list. Returns how many reminders were taken over.
    @discardableResult
    func importFromPhone(_ items: [(id: String, inbound: ReminderInbound)]) -> Int {
        let fresh = items.filter { !data.reminders.importedIDs.contains($0.id) }
        guard !fresh.isEmpty else { return 0 }
        checkpoint("Vom iPhone", [.board, .shopping])
        let target = data.reminders.targetProjectID.flatMap { id in data.projects.contains { $0.id == id } ? id : nil }
            ?? activeProjectID
        for (id, inbound) in fresh {
            switch inbound {
            case .task(let v):
                let pid = data.projects.first { $0.name.caseInsensitiveCompare(v.projectName ?? "") == .orderedSame }?.id ?? target
                let inProject = data.tasks.filter { $0.projectID == pid }
                let pos = Point(x: inProject.map(\.position.x).min() ?? 80, y: (inProject.map(\.position.y).max() ?? -200) + 320)
                data.insert(v, projectID: pid, at: pos)
            case .shopping(let names):
                for n in names { addShoppingText(n) }
            }
            data.reminders.remember(id)
        }
        data.reminders.lastImport = Date()
        data.reminders.importedCount += fresh.count
        changed()
        saveNow()
        return fresh.count
    }

    // MARK: - Recipes

    func recipe(_ id: UUID?) -> Recipe? {
        guard let id else { return nil }
        return data.recipes.first { $0.id == id }
    }

    func addRecipe(_ r: Recipe) {
        data.recipes.insert(r, at: 0)
        changed(tasks: false)
        saveNow()
    }

    func replaceRecipe(_ r: Recipe) {
        guard let i = data.recipes.firstIndex(where: { $0.id == r.id }) else { return }
        data.recipes[i] = r
        changed(tasks: false)
    }

    /// Links steps to ingredients etc. for recipes imported before that existed (once).
    func structureRecipes() {
        // Nothing to do on nearly every visit of the page.
        guard data.recipes.contains(where: { ($0.metric ?? 0) < RecipeMetric.version || $0.structured != true }) else { return }
        var any = false
        var recipes = data.recipes
        // German recipes: metric units right away (translated ones get it during translation).
        // Translated by an older version: metric again from the original lines, German names kept.
        for i in recipes.indices where (recipes[i].metric ?? 0) < RecipeMetric.version && recipes[i].translatedFrom != nil {
            recipes[i] = RecipeMetric.repairTranslated(recipes[i]); recipes[i].structured = nil; any = true
        }
        for i in recipes.indices where (recipes[i].metric ?? 0) < RecipeMetric.version && recipes[i].translatedFrom == nil
            && (!data.translateRecipes || RecipeTranslator.foreignLanguage(recipes[i]) == nil) {
            recipes[i] = RecipeMetric.apply(recipes[i]); recipes[i].structured = nil; any = true
        }
        for i in recipes.indices where recipes[i].structured != true {
            recipes[i] = RecipeStructure.apply(recipes[i]); any = true
        }
        if any { data.recipes = recipes }
        if any { changed(tasks: false) }
    }

    /// Names from the user's Google Calendar (Google does not hand them to other apps), matched by hue once.
    /// Editable in Settings → Kalender → Namen der Farben.
    func seedColorNames() {
        guard data.colorNames.isEmpty, !UserDefaults.standard.bool(forKey: "colorNames.seeded") else { return }
        UserDefaults.standard.set(true, forKey: "colorNames.seeded")
        data.colorNames = ["11": "Master", "6": "Arbeit", "2": "Leigh", "1": "Uni Work", "3": "Events"]
        changed(tasks: false)
    }

    func setTranslateRecipes(_ on: Bool) { data.translateRecipes = on; changed(tasks: false) }
    func setColorName(_ id: String, _ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { data.colorNames.removeValue(forKey: id) } else { data.colorNames[id] = n }
        changed(tasks: false)
    }

    func updateRecipe(_ id: UUID, _ mutate: (inout Recipe) -> Void) {
        guard let i = data.recipes.firstIndex(where: { $0.id == id }) else { return }
        let cooked = { (r: Recipe) in !r.steps.isEmpty && r.steps.allSatisfy(\.done) }
        let before = cooked(data.recipes[i])
        mutate(&data.recipes[i])
        if !before, cooked(data.recipes[i]) { data.recipes[i].lastCookedAt = Date() }
        changed(tasks: false)
    }

    func toggleStep(_ recipeID: UUID, _ stepID: UUID) {
        updateRecipe(recipeID) { r in
            if let i = r.steps.firstIndex(where: { $0.id == stepID }) { r.steps[i].done.toggle() }
        }
    }

    /// Sets a step by position (used by „Gemeinsam kochen“, where friends only know step numbers).
    func setStep(_ recipeID: UUID, index: Int, done: Bool) {
        guard recipe(recipeID)?.steps.indices.contains(index) == true, recipe(recipeID)?.steps[index].done != done else { return }
        updateRecipe(recipeID) { $0.steps[index].done = done }
    }

    func updateShare(_ mutate: (inout ShareSettings) -> Void) {
        mutate(&data.share)
        changed(tasks: false)
    }

    func resetSteps(_ recipeID: UUID) {
        updateRecipe(recipeID) { r in for i in r.steps.indices { r.steps[i].done = false } }
        for ing in recipe(recipeID)?.ingredients ?? [] { swaps[ing.id] = nil } // a new round: original ingredients again
    }

    /// The recipe as cooked now: one-time replacements applied (same ids, so steps keep their ingredients).
    func withSwaps(_ r: Recipe) -> Recipe {
        guard !swaps.isEmpty else { return r }
        var r = r
        for i in r.ingredients.indices { if let s = swaps[r.ingredients[i].id] { r.ingredients[i] = s.applied(to: r.ingredients[i]) } }
        return r
    }

    /// Writes a replacement into the recipe for good (undo with ⌘Z).
    func saveSwap(_ swap: IngredientSwap, recipeID: UUID, ingredientID: UUID) {
        checkpoint("Zutat ersetzen", .recipes)
        updateRecipe(recipeID) { r in
            if let i = r.ingredients.firstIndex(where: { $0.id == ingredientID }) { r.ingredients[i] = swap.applied(to: r.ingredients[i]) }
        }
        swaps[ingredientID] = nil
    }

    func deleteRecipe(_ id: UUID) {
        checkpoint("Rezept löschen", .recipes)
        // The photos stay until quitting, so ⌘Z brings the recipe back complete.
        imagesToRemove.formUnion([recipe(id)?.imageFile].compactMap { $0 } + (recipe(id)?.galleryFiles ?? []))
        data.recipes.removeAll { $0.id == id }
        toast = Toast(text: "Rezept gelöscht")
        if openRecipeID == id { openRecipeID = nil }
        changed(tasks: false)
    }

    // MARK: - Relations

    enum LinkResult { case ok, cycle, duplicate }

    @discardableResult
    func connect(from: UUID, to: UUID) -> LinkResult {
        if data.dependencies.contains(where: { $0.from == from && $0.to == to }) { return .duplicate }
        if planner.wouldCycle(from: from, to: to) { return .cycle }
        checkpoint("Verbinden")
        data.dependencies.append(Dependency(from: from, to: to))
        changed()
        return .ok
    }

    func disconnect(_ depID: UUID) {
        checkpoint("Verbindung lösen")
        data.dependencies.removeAll { $0.id == depID }
        changed()
    }

    @discardableResult
    func setParent(_ child: UUID, _ parent: UUID?) -> LinkResult {
        if let parent, planner.isSelfOrDescendant(parent, of: child) { return .cycle }
        edit(child, "Übergeordnete Aufgabe") { $0.parentID = parent }
        return .ok
    }

    // MARK: - People

    /// The person with this name, added when there is none. Only for explicit "add person" actions.
    @discardableResult
    func person(named name: String) -> Person? {
        let before = data.people.count
        guard let id = data.addPerson(named: name) else { return nil }
        if data.people.count != before { changed(tasks: false) }
        return data.people.first { $0.id == id }
    }

    /// Answer for a name heard in a task but not in the people list (applies to every task waiting on it).
    func answerPendingName(_ name: String, _ choice: NameChoice) {
        checkpoint(choice == .create ? "Person anlegen" : "Name zuordnen")
        data.answerPendingName(name, choice)
        changed()
    }

    /// Renames a person. Refused (false) when another person already has that name or it is empty.
    @discardableResult
    func renamePerson(_ id: UUID, to name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard let i = data.people.firstIndex(where: { $0.id == id }), !n.isEmpty,
              !data.personNameTaken(n, except: id) else { return false }
        data.people[i].name = n
        changed(tasks: false)
        return true
    }

    static func loadRail() -> [AppSection] {
        RailOrder.merged(saved: (UserDefaults.standard.string(forKey: "rail.order") ?? "").split(separator: " ").map(String.init),
                         standard: AppSection.standardRail.map(\.rawValue)).compactMap(AppSection.init)
    }

    func moveSection(_ s: AppSection, to target: Int) {
        rail = RailOrder.moved(rail.map(\.rawValue), s.rawValue, to: target).compactMap(AppSection.init)
    }

    private static func loadFilter() -> TaskFilter {
        guard let d = UserDefaults.standard.data(forKey: "tasks.filter"),
              let f = try? JSONDecoder().decode(TaskFilter.self, from: d) else { return TaskFilter() }
        return f
    }

    // MARK: - Time slots (hobby projects)

    /// Projects whose tasks get time suggestions (DIY & Co.).
    var hobbyProjectIDs: Set<UUID> { Set(data.projects.filter(SlotSuggester.isHobbyProject).map(\.id)) }

    /// Fresh suggestions for open hobby tasks, in the order they come up.
    func slotSuggestions(projectID: UUID? = nil, skipped: Set<UUID> = []) -> [(task: TaskItem, slot: TimeSlot)] {
        let ids = projectID.map { hobbyProjectIDs.contains($0) ? [$0] : [] }.map(Set.init) ?? hobbyProjectIDs
        guard !ids.isEmpty else { return [] }
        let tasks = SlotSuggester.candidates(in: data, projectIDs: ids).filter { !skipped.contains($0.id) }
        let found = SlotSuggester().suggest(for: tasks, data: data)
        return tasks.compactMap { t in found[t.id].map { (t, $0) } }.sorted { $0.slot.start < $1.slot.start }
    }

    /// Takes a suggested (or chosen) block: the task gets that day as its timebox.
    func setSlot(_ slot: TimeSlot?, for id: UUID) {
        edit(id, slot == nil ? "Zeitfenster entfernen" : "Zeitfenster übernehmen") { t in
            t.slot = slot
            if let s = slot {
                let day = Cal.day(s.start)
                // A longer timebox stays; a missing or shorter one becomes the slot's day.
                if let i = t.interval, i.start <= day, i.end >= day { return }
                t.start = day; t.end = max(day, t.end ?? day)
            }
        }
    }

    func recolorPerson(_ id: UUID) {
        guard let i = data.people.firstIndex(where: { $0.id == id }) else { return }
        data.people[i].colorIndex += 1
        changed(tasks: false)
    }

    func removePerson(_ id: UUID) {
        checkpoint("Person entfernen")
        data.people.removeAll { $0.id == id }
        batch { data in for i in data.tasks.indices { data.tasks[i].people.removeAll { $0 == id } } }
        changed()
    }

    func togglePerson(_ personID: UUID, on taskID: UUID) {
        edit(taskID, "Person zuordnen") { t in
            if let i = t.people.firstIndex(of: personID) { t.people.remove(at: i) } else { t.people.append(personID) }
        }
    }

    // MARK: - Quick add

    @discardableResult
    func quickAdd(_ text: String, at position: Point, parent: UUID? = nil, names: [String: NameChoice] = [:]) -> UUID? {
        // Same reading as Spotlight and the shortcut: holidays, "für Dominik", "bis Freitag", "!!", "2w", "#meilenstein".
        let v = TypedTaskParser.parse(text, knownPeople: data.people.map(\.name), projects: data.projects.map(\.name))
        guard !v.title.isEmpty else { return nil }
        let id = addTask(title: v.title, at: position, parent: parent, kind: v.kind ?? .task,
                         select: true, editTitle: false)
        // Unknown names are never added silently: answered in the dictation, otherwise asked in the details.
        let people = data.resolvePeople(v.people, choices: names)
        let projectID = v.projectName.flatMap { n in data.projects.first { $0.name.caseInsensitiveCompare(n) == .orderedSame }?.id }
        update(id) { t in
            if let p = v.priority { t.priority = p }
            if v.start != nil || v.due != nil {
                t.start = v.start ?? v.due.map { min(Cal.day(Date()), $0) }
                t.end = v.due ?? v.start
            }
            t.recurrence = v.recurrence
            t.isSomeday = v.someday
            var lines = v.notes
            if let m = v.clock {
                // "um 15 Uhr" becomes a real time slot on that day instead of a remark.
                let day = t.end ?? Cal.day(Date())
                if let at = Cal.shared.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day) {
                    t.slot = TimeSlot(start: at, minutes: 60)
                    if t.interval == nil { t.start = day; t.end = day }
                    lines.removeAll { $0 == VoiceTask.clockNote(m) }
                }
            }
            if !lines.isEmpty { t.notes = lines.map { "– " + $0 }.joined(separator: "\n") }
            if let projectID, parent == nil { t.projectID = projectID }
            t.people += people.ids.filter { !t.people.contains($0) }
            if !people.pending.isEmpty { t.pendingPeople = people.pending }
            for n in people.skipped { t.notes = TaskItem.noteNamed(n, to: t.notes) }
        }
        if people.ids.count > 0 || !people.skipped.isEmpty { changed(tasks: false) }
        return id
    }

    // MARK: - Settings & calendar data

    func updateCalendar(_ mutate: (inout CalendarSettings) -> Void) {
        var c = data.calendar
        mutate(&c)
        guard c != data.calendar else { return }
        data.calendar = c
        changed(tasks: false, widgets: false)
    }

    /// Shows or hides calendar events in the Gantt chart (only events picked here appear there).
    func setInGantt(_ ids: Set<String>, _ on: Bool) {
        data.ganttEventIDs.removeAll { ids.contains($0) }
        if on { data.ganttEventIDs += ids.sorted() }
        changed(tasks: false)
    }

    func updateMacCalendars(_ mutate: (inout MacCalendarSettings) -> Void) {
        var m = data.macCalendars
        mutate(&m)
        guard m != data.macCalendars else { return }
        data.macCalendars = m
        changed(tasks: false, widgets: false)
    }

    /// Replaces the events of one source: Google (default) or the macOS calendars (ids start with "ek:").
    func setEvents(_ events: [CalendarEvent], fromMac: Bool = false) {
        let keep = data.events.filter { $0.id.hasPrefix(MacCalendarSettings.idPrefix) != fromMac }
        // Always the same order, or two sources would look changed after every sync.
        setEvents(fromMac ? keep + events : events + keep)
    }

    func setEvents(_ events: [CalendarEvent]) {
        var d = data
        d.events = events
        // Tasks pasted from events follow them (date moved in Google → task and Gantt bar move too).
        let moved = d.followLinkedEvents()
        // Most syncs bring back exactly what is already here: nothing to redraw, save or tell the widgets.
        guard moved || events != data.events else { return }
        data = d
        changed(tasks: moved)
    }

    // MARK: - Calendar ↔ board

    /// Event → task in a project (or the project of the event's colour). Returns the task id.
    @discardableResult
    func addTask(fromEvent e: CalendarEvent, projectID: UUID?, at position: Point? = nil) -> UUID {
        checkpoint("Termin übernehmen")
        let pid = data.project(forEvent: e)?.id ?? projectID ?? activeProjectID
        let pos = position ?? {
            let inProject = data.tasks.filter { $0.projectID == pid }
            return Point(x: inProject.map(\.position.x).min() ?? 80, y: (inProject.map(\.position.y).max() ?? -200) + 320)
        }()
        let id = data.addTask(from: e, projectID: pid, at: pos)
        selection = id
        changed()
        return id
    }

    /// Copies events for pasting onto the board (orguys' own clipboard, see AppClipboard).
    func copyEvents(_ ids: Set<String>) {
        let events = data.events.filter { ids.contains($0.id) }.sorted { $0.start < $1.start }
        guard !events.isEmpty, let d = EventClip(events: events).encoded() else { return }
        AppClipboard.put(d, as: AppClipboard.eventsType)
    }

    /// ⌘C on the board: the selected nodes with the connections between them.
    @discardableResult
    func copySelection() -> Bool {
        let ids = selectedIDs.count > 1 ? selectedIDs : Set(selection.map { [$0] } ?? [])
        guard let d = TaskClip(ids: ids, in: data)?.encoded() else { return false }
        AppClipboard.put(d, as: AppClipboard.tasksType)
        return true
    }

    /// ⌘V on the board: copied nodes are duplicated, copied calendar events become tasks.
    /// Returns the new task ids.
    @discardableResult
    func pasteOnBoard(at position: Point) -> [UUID] {
        let pb = AppClipboard.pasteboard
        if let d = pb.data(forType: AppClipboard.tasksType), let clip = TaskClip.decode(d) {
            checkpoint("Einfügen")
            let (tasks, deps) = clip.pasted(at: position, projectID: activeProjectID,
                                            sortIndex: (data.tasks.map(\.sortIndex).max() ?? 0) + 1,
                                            people: Set(data.people.map(\.id)))
            data.tasks += tasks
            data.dependencies += deps
            selectedIDs = Set(tasks.map(\.id))
            selection = tasks.last?.id
            changed()
            return tasks.map(\.id)
        }
        guard let d = pb.data(forType: AppClipboard.eventsType), let clip = EventClip.decode(d) else { return [] }
        return clip.events.enumerated().map { i, e in
            addTask(fromEvent: e, projectID: activeProjectID, at: Point(x: position.x + Double(i) * 300, y: position.y))
        }
    }

    func setViewport(_ v: BoardViewport) {
        guard v != data.viewport else { return }
        data.viewport = v
        changed(tasks: false, widgets: false)
    }

    func setShowFocusInMenuBar(_ on: Bool) {
        data.showFocusInMenuBar = on
        changed(tasks: false)
    }

    /// Writes calendar bookkeeping for a task without triggering another export.
    func markExported(_ id: UUID, eventID: String?, fingerprint: String?) {
        guard let i = data.tasks.firstIndex(where: { $0.id == id }) else { return }
        batch { $0.tasks[i].googleEventID = eventID; $0.tasks[i].exportedFingerprint = fingerprint }
        changed(tasks: false, widgets: false)
    }


    // MARK: - Notes

    @discardableResult
    func newNote(body: String = "", tags: [String] = []) -> UUID {
        // A note made while the list is filtered by a tag gets that tag, otherwise it would vanish right away.
        let all = tags.isEmpty ? [notesTag].compactMap { $0 } : tags
        if let f = notesTag, !all.contains(where: { NoteTags.same($0, f) }) { notesTag = nil }
        let n = Note(body: body, tags: all.isEmpty ? nil : all)
        data.notes.insert(n, at: 0)
        openNoteID = n.id
        changed(tasks: false)
        return n.id
    }

    func addTag(_ tag: String, to id: UUID) {
        guard let i = data.notes.firstIndex(where: { $0.id == id }) else { return }
        // Same spelling as on other notes, so „diy“ and „DIY“ stay one tag.
        let known = NoteTags.clean(tag).flatMap { t in
            (NoteTags.counts(data.notes).map(\.tag) + NoteTags.suggestions).first { NoteTags.same($0, t) }
        }
        data.notes[i].add(tag: known ?? tag)
        changed(tasks: false)
    }

    func removeTag(_ tag: String, from id: UUID) {
        guard let i = data.notes.firstIndex(where: { $0.id == id }) else { return }
        data.notes[i].remove(tag: tag)
        if let f = notesTag, NoteTags.same(f, tag) { notesTag = nil }
        changed(tasks: false)
    }

    var sortedNotes: [Note] {
        let q = notesSearch.trimmingCharacters(in: .whitespaces).lowercased()
        return data.notes
            .filter { n in
                (notesTag.map { n.has(tag: $0) } ?? true)
                    && (q.isEmpty || AppLock.shared.hides(n) ? q.isEmpty || n.title.lowercased().contains(q) : n.body.lowercased().contains(q) || (n.tags ?? []).contains { $0.lowercased().contains(q) })
            }
            .sorted { a, b in
                if a.isPinned != b.isPinned { return a.isPinned }
                return a.updatedAt > b.updatedAt
            }
    }

    func note(_ id: UUID?) -> Note? {
        guard let id else { return nil }
        return data.notes.first { $0.id == id }
    }

    func setNoteBody(_ id: UUID, _ body: String) {
        guard let i = data.notes.firstIndex(where: { $0.id == id }), data.notes[i].body != body else { return }
        data.notes[i].body = body
        data.notes[i].updatedAt = Date()
        changed(tasks: false)
    }

    func togglePin(_ id: UUID) {
        guard let i = data.notes.firstIndex(where: { $0.id == id }) else { return }
        data.notes[i].isPinned.toggle()
        changed(tasks: false)
    }

    func deleteNote(_ id: UUID) {
        checkpoint("Notiz löschen", .notes)
        // Empty notes are not worth keeping; everything else waits 30 days in the trash.
        if let n = note(id), !n.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !(n.attachments ?? []).isEmpty {
            data.trashedNotes.insert(TrashedNote(note: n), at: 0)
        }
        toast = Toast(text: "Notiz gelöscht")
        data.notes.removeAll { $0.id == id }
        for i in data.tasks.indices where data.tasks[i].noteID == id { data.tasks[i].noteID = nil }
        if openNoteID == id { openNoteID = data.notes.first?.id }
        if data.inboxNoteID == id { data.inboxNoteID = nil }
        changed()
    }

    /// Text captured from Spotlight (/orgize) or the island lands in the "Eingang" note.
    func capture(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let line = "- " + t
        if let id = data.inboxNoteID, let i = data.notes.firstIndex(where: { $0.id == id }) {
            data.notes[i].body += (data.notes[i].body.hasSuffix("\n") ? "" : "\n") + line
            data.notes[i].updatedAt = Date()
        } else {
            var n = Note(body: "Eingang\n" + line)
            n.isPinned = true
            data.notes.insert(n, at: 0)
            data.inboxNoteID = n.id
        }
        changed(tasks: false)
        saveNow()
    }

    func markHandled(_ key: String, in noteID: UUID) {
        guard let i = data.notes.firstIndex(where: { $0.id == noteID }) else { return }
        if !data.notes[i].handledSuggestions.contains(key) { data.notes[i].handledSuggestions.append(key) }
        changed(tasks: false)
    }

    /// The home page asks for several notes on every redraw; the text rarely changed since.
    @ObservationIgnored private var analysisCache: [UUID: (body: String, people: [String], day: Date, result: NoteAnalysis)] = [:]

    /// Open suggestions for a note (already handled ones and products on the list are filtered out).
    func suggestions(for note: Note, extra: NoteAnalysis? = nil) -> NoteAnalysis {
        let people = data.people.map(\.name), today = Cal.day(Date())
        var a: NoteAnalysis
        if let c = analysisCache[note.id], c.body == note.body, c.people == people, c.day == today { a = c.result } else {
            a = NoteAnalyzer.analyze(note.body, knownPeople: people)
            if analysisCache.count > 50 { analysisCache = [:] }
            analysisCache[note.id] = (note.body, people, today, a)
        }
        if let extra {
            for t in extra.tasks where !a.tasks.contains(where: { $0.key == t.key }) { a.tasks.append(t) }
            for p in extra.products where !a.products.contains(where: { $0.key == p.key }) { a.products.append(p) }
        }
        let handled = Set(note.handledSuggestions)
        let existingTitles = Set(data.tasks.map { $0.title.lowercased() })
        let onList = Set(data.shopping.filter { !$0.done }.map { $0.name.lowercased() })
        a.tasks.removeAll { handled.contains($0.key) || existingTitles.contains($0.title.lowercased()) }
        a.products.removeAll { handled.contains($0.key) || onList.contains($0.name.lowercased()) }
        return a
    }

    @discardableResult
    func acceptTask(_ s: TaskSuggestion, from noteID: UUID?) -> UUID {
        // New nodes from notes line up in a column left of the board content.
        let fromNotes = data.tasks.filter { $0.noteID != nil }.count
        let minX = data.tasks.map(\.position.x).min() ?? 80
        let pos = Point(x: minX - 300, y: 80 + Double(fromNotes % 8) * 150)
        let id = addTask(title: s.title, at: pos, kind: s.kind ?? .task, select: false, editTitle: false)
        let people = data.resolvePeople(s.people)
        update(id) { t in
            t.noteID = noteID
            if !people.pending.isEmpty { t.pendingPeople = people.pending }
            if let p = s.priority { t.priority = p }
            if let d = s.due { t.end = d; t.start = s.start ?? d }
            t.people = people.ids
        }
        if let noteID { markHandled(s.key, in: noteID) }
        return id
    }

    // MARK: - Shopping

    func addShopping(_ name: String, emoji: String? = nil, category: String? = nil, noteID: UUID? = nil, quantity: Quantity? = nil) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let guess = Catalog.guess(n)
        if let i = data.shopping.firstIndex(where: { $0.name.caseInsensitiveCompare(n) == .orderedSame }) {
            // Bought earlier: a fresh start. Still open: the amounts add up.
            if data.shopping[i].done { data.shopping[i].quantities = nil; data.shopping[i].note = nil }
            data.shopping[i].done = false
            if let quantity {
                let old = data.shopping[i].note
                if data.shopping[i].quantities == nil, let o = old, let q = Quantity.split(o + " x").0 { data.shopping[i].quantities = [q] }
                let known = data.shopping[i].quantities
                let sum = Quantity.adding(quantity, to: known ?? [])
                data.shopping[i].quantities = sum
                data.shopping[i].note = (known == nil ? old.map { $0 + " + " } ?? "" : "") + (Quantity.label(sum) ?? "")
            }
            if let category { data.shopping[i].categoryID = category } // picked by hand: wins over the old one
        } else {
            var item = ShoppingItem(name: n, emoji: emoji ?? guess.emoji,
                                    categoryID: category ?? guess.categories.first ?? "sonstiges", noteID: noteID)
            if let quantity { item.quantities = [quantity]; item.note = quantity.label }
            data.shopping.append(item)
        }
        changed(tasks: false)
    }

    func acceptProduct(_ p: ProductSuggestion, category: String, from noteID: UUID?) {
        addShopping(p.name, emoji: p.emoji, category: category, noteID: noteID)
        if let noteID { markHandled(p.key, in: noteID) }
    }

    func toggleShopping(_ id: UUID) {
        guard let i = data.shopping.firstIndex(where: { $0.id == id }) else { return }
        data.shopping[i].done.toggle()
        changed(tasks: false)
    }

    func setShoppingCategory(_ id: UUID, _ cat: String) {
        guard let i = data.shopping.firstIndex(where: { $0.id == id }) else { return }
        data.shopping[i].categoryID = cat
        changed(tasks: false)
    }

    func removeShopping(_ id: UUID) {
        checkpoint("Artikel entfernen", .shopping)
        data.shopping.removeAll { $0.id == id }
        toast = Toast(text: "Artikel entfernt")
        changed(tasks: false)
    }

    func clearBoughtShopping() {
        checkpoint("Gekaufte entfernen", .shopping)
        data.shopping.removeAll(where: \.done)
        changed(tasks: false)
    }

    // MARK: - Receipts

    func addReceipt(_ r: Receipt) {
        checkpoint("Beleg hinzufügen", .receipts)
        data.receipts.append(r)
        receiptFilesToTrash.insert(r.file) // only goes to the trash if the entry is gone when quitting
        changed(tasks: false)
    }

    func updateReceipt(_ id: UUID, _ mutate: (inout Receipt) -> Void) {
        guard let i = data.receipts.firstIndex(where: { $0.id == id }) else { return }
        var r = data.receipts[i]
        mutate(&r)
        guard r != data.receipts[i] else { return }
        data.receipts[i] = r
        changed(tasks: false)
    }

    func deleteReceipt(_ id: UUID) {
        guard let r = data.receipts.first(where: { $0.id == id }) else { return }
        checkpoint("Beleg löschen", .receipts)
        data.receipts.removeAll { $0.id == id }
        toast = Toast(text: "Beleg gelöscht")
        receiptFilesToTrash.insert(r.file)
        changed(tasks: false)
    }

    /// Files of receipts deleted in this run. They stay until quitting, so ⌘Z works, and then go to the
    /// macOS trash (never removed for good by orguys).
    @ObservationIgnored private var receiptFilesToTrash: Set<String> = []
    /// Recipe photos and film covers to delete at quitting, unless something uses them.
    @ObservationIgnored var imagesToRemove: Set<String> = []
    func trashDeletedReceiptFiles() {
        guard !isPreview else { return }
        let photos = Set(data.recipes.flatMap { [$0.imageFile].compactMap { $0 } + ($0.galleryFiles ?? []) } + data.movies.flatMap(\.files))
        for f in imagesToRemove where !photos.contains(f) { RecipeImages.remove(f) }
        let used = Set(data.receipts.map(\.file))
        for f in receiptFilesToTrash where !used.contains(f) {
            try? FileManager.default.trashItem(at: ReceiptFiles.url(f), resultingItemURL: nil)
        }
    }

    // MARK: - Quick notes (island)

    func setQuickNote(_ id: Int, text: String) {
        guard let i = data.quickNotes.firstIndex(where: { $0.id == id }), data.quickNotes[i].text != text else { return }
        data.quickNotes[i].text = text
        data.quickNotes[i].updatedAt = Date()
        changed(tasks: false)
    }

    /// Turns a quick note into a full note with bullet points and clears the slot.
    @discardableResult
    func convertQuickNote(_ id: Int, body: String? = nil) -> UUID? {
        guard let q = data.quickNotes.first(where: { $0.id == id }),
              !q.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        // The category picked in the island becomes title and tag of the note.
        let title = "\(q.label) · \(Date().formatted(.dateTime.day().month(.abbreviated).hour().minute()))"
        let noteID = newNote(body: body ?? NoteAnalyzer.bulletize(q.text, title: title), tags: [q.label])
        setQuickNote(id, text: "")
        return noteID
    }

    // MARK: - Settings

    /// Changes island settings; the island follows immediately (position, size, content, behaviour).
    func updateIsland(_ mutate: (inout IslandSettings) -> Void) {
        var s = data.island
        mutate(&s)
        s = s.clamped
        guard s != data.island else { return }
        data.island = s
        changed(tasks: false)
        NotificationCenter.default.post(name: .orgizeIslandSettingChanged, object: nil)
    }

    func setIslandEnabled(_ on: Bool) {
        data.islandEnabled = on
        changed(tasks: false)
        NotificationCenter.default.post(name: .orgizeIslandSettingChanged, object: nil)
    }
    func setUseAppleIntelligence(_ on: Bool) { data.useAppleIntelligence = on; changed(tasks: false) }

    // MARK: - Conflict fixes

    func resolve(_ c: Conflict, preferOther: Bool) {
        guard let t = task(c.taskID), let other = task(c.otherID), let ti = t.interval, let oi = other.interval else { return }
        switch c.kind {
        case .endsAfterParent:
            if preferOther {
                edit(c.otherID, "Überaufgabe verlängern") { $0.end = ti.end }
            } else {
                let length = Cal.days(from: ti.start, to: ti.end)
                edit(c.taskID, "An Überaufgabe anpassen") { x in
                    x.end = oi.end
                    x.start = max(oi.start, Cal.add(days: -length, to: oi.end))
                }
            }
        case .startsBeforeParent:
            if preferOther {
                edit(c.otherID, "Überaufgabe vorziehen") { $0.start = ti.start }
            } else {
                let length = Cal.days(from: ti.start, to: ti.end)
                edit(c.taskID, "An Überaufgabe anpassen") { x in x.start = oi.start; x.end = max(ti.end, Cal.add(days: length, to: oi.start)) }
            }
        case .startsBeforeDependency:
            let length = Cal.days(from: ti.start, to: ti.end)
            let s = Cal.add(days: 1, to: oi.end)
            edit(c.taskID, "Nach Abhängigkeit verschieben") { x in x.start = s; x.end = Cal.add(days: length, to: s) }
        case .childEndsLater:
            edit(c.taskID, "Verlängern") { $0.end = oi.end }
        }
    }

    static func welcomeNote() -> Note {
        Note(body: """
        Willkommen bei orguys
        Notizen funktionieren wie in Apple Notizen. orguys erkennt beim Schreiben Aufgaben und Produkte und schlägt sie rechts in der Leiste vor.

        - Präsentation vorbereiten bis Freitag !
        - Mama anrufen
        Milch, Eier und Holzschrauben kaufen

        Tipp: In Spotlight „Zu orguys hinzufügen“ eintippen landet direkt im Eingang.
        """)
    }

    // MARK: - Sample data

    static func sampleRecipe() -> Recipe {
        var r = RecipeParser.parse(text: """
        Spaghetti Carbonara
        Zutaten
        400 g Spaghetti
        150 g Pancetta
        4 Eier
        60 g Parmesan
        1 Prise Pfeffer
        Zubereitung
        Spaghetti in reichlich Salzwasser bissfest kochen. Pancetta würfeln und in einer Pfanne knusprig braten. Eier mit dem geriebenen Parmesan und Pfeffer verquirlen. Nudeln abgießen, dabei eine Tasse Nudelwasser auffangen. Nudeln in die Pfanne geben, vom Herd nehmen und die Eimasse unterrühren. Mit etwas Nudelwasser cremig rühren und sofort servieren.
        """)
        r.servings = 4
        r.totalMinutes = 25
        r.sourceURL = "https://www.chefkoch.de/rezepte/carbonara.html"
        r.macros = RecipeParser.estimateMacros(r.ingredients, servings: 4)
        if r.steps.count > 2 { r.steps[0].done = true }
        return r
    }

    static func sampleData() -> AppData {
        var d = AppData()
        let today = Cal.day(Date())
        let anna = Person(name: "Anna Weber", colorIndex: 0)
        let tim = Person(name: "Tim Kraus", colorIndex: 4)
        d.people = [anna, tim]

        var research = TaskItem(title: "User Research", priority: .high, position: Point(x: 80, y: 120),
                                start: today, end: Cal.add(days: 4, to: today), people: [anna.id])
        research.status = .doing
        var ui = TaskItem(title: "UI Design", notes: "Komponenten auf Basis der Research-Ergebnisse.",
                          priority: .urgent, position: Point(x: 420, y: 120),
                          start: Cal.add(days: 5, to: today), end: Cal.add(days: 18, to: today),
                          people: [anna.id, tim.id], exportToCalendar: true)
        ui.sortIndex = 1
        let wcag = TaskItem(title: "Buttongrößen nach WCAG anpassen", priority: .normal, parentID: ui.id,
                            position: Point(x: 420, y: 330),
                            start: Cal.add(days: 6, to: today), end: Cal.add(days: 8, to: today))
        let tokens = TaskItem(title: "Farb-Tokens definieren", parentID: ui.id, position: Point(x: 700, y: 330),
                              start: Cal.add(days: 9, to: today), end: Cal.add(days: 11, to: today))
        let review = TaskItem(title: "Design Review", kind: .review, priority: .high,
                              position: Point(x: 760, y: 120),
                              start: Cal.add(days: 19, to: today), end: Cal.add(days: 20, to: today), people: [tim.id])
        let launch = TaskItem(title: "Abgabe Prototyp", kind: .milestone, priority: .urgent,
                              position: Point(x: 1080, y: 120),
                              start: Cal.add(days: 22, to: today), end: Cal.add(days: 22, to: today))
        let web = Project(name: "Website Relaunch", colorIndex: 0)
        let move = Project(name: "Umzug", colorIndex: 1)
        let thesis = Project(name: "Masterarbeit", colorIndex: 4)
        d.projects = [web, move, thesis]
        var webTasks = [research, ui, wcag, tokens, review, launch]
        for i in webTasks.indices { webTasks[i].projectID = web.id }

        func t(_ title: String, _ p: Project, parent: TaskItem? = nil, kind: TaskKind = .task, priority: Priority = .normal,
               from a: Int, to b: Int, done: Bool = false) -> TaskItem {
            var x = TaskItem(title: title, kind: kind, priority: priority, parentID: parent?.id,
                             start: Cal.add(days: a, to: today), end: Cal.add(days: b, to: today))
            x.projectID = p.id
            if done { x.status = .done; x.completedAt = Date() }
            return x
        }
        let boxes = t("Kartons besorgen", move, from: -3, to: 1, done: true)
        let cancel = t("Alte Wohnung kündigen", move, priority: .high, from: -1, to: 2)
        let van = t("Umzugswagen buchen", move, from: 2, to: 4)
        let admin = t("Ummelden", move, from: 10, to: 16)
        let power = t("Strom ummelden", move, parent: admin, from: 10, to: 12)
        let internet = t("Internet umziehen", move, parent: admin, from: 12, to: 16)
        let movein = t("Einzug", move, kind: .milestone, priority: .urgent, from: 9, to: 9)
        let lit = t("Literatur sichten", thesis, from: -6, to: 6)
        let expose = t("Exposé", thesis, priority: .high, from: 3, to: 12)
        let outline = t("Gliederung", thesis, parent: expose, from: 3, to: 6)
        let method = t("Methodik skizzieren", thesis, parent: expose, from: 6, to: 11)
        let talk = t("Gespräch Betreuerin", thesis, kind: .appointment, from: 13, to: 13)
        let ch1 = t("Kapitel 1 schreiben", thesis, from: 14, to: 30)
        d.tasks = webTasks + [boxes, cancel, van, admin, power, internet, movein, lit, expose, outline, method, talk, ch1]
        d.dependencies = [
            Dependency(from: research.id, to: ui.id),
            Dependency(from: ui.id, to: review.id),
            Dependency(from: review.id, to: launch.id),
            Dependency(from: boxes.id, to: van.id),
            Dependency(from: cancel.id, to: movein.id),
            Dependency(from: van.id, to: movein.id),
            Dependency(from: movein.id, to: admin.id),
            Dependency(from: lit.id, to: expose.id),
            Dependency(from: expose.id, to: talk.id),
            Dependency(from: talk.id, to: ch1.id),
            Dependency(from: research.id, to: lit.id),      // across projects
            Dependency(from: movein.id, to: ch1.id),        // across projects
        ]
        // Tidy, non-overlapping start layout per project.
        for p in d.projects {
            var sub = d
            sub.tasks = d.tasks.filter { $0.projectID == p.id }
            for (id, pos) in BoardLayout.flow(sub, sizes: [:], defaultSize: BoardLayout.Size(w: 264, h: 300)) {
                if let k = d.tasks.firstIndex(where: { $0.id == id }) { d.tasks[k].position = pos }
            }
        }
        d.recipes = [sampleRecipe()]
        return d
    }
}

extension AppStore {
    /// Deletes several tasks in one undo step.
    func deleteMany(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        checkpoint("Löschen")
        for id in ids {
            guard let t = task(id) else { continue }
            for i in data.tasks.indices where data.tasks[i].parentID == id && !ids.contains(data.tasks[i].id) {
                data.tasks[i].parentID = t.parentID
            }
            if let ev = t.googleEventID { data.calendar.pendingDeletes.append(ev) }
        }
        data.dependencies.removeAll { ids.contains($0.from) || ids.contains($0.to) }
        data.tasks.removeAll { ids.contains($0.id) }
        selection = nil
        selectedIDs = []
        pruneGroups()
        toast = Toast(text: ids.count == 1 ? "Aufgabe gelöscht" : "\(ids.count) Aufgaben gelöscht")
        changed()
    }

    func pruneGroups() {
        let used = Set(data.tasks.compactMap(\.groupID))
        data.groups.removeAll { !used.contains($0.id) }
    }

    /// Puts the nodes into one labelled frame (replacing any frame they were in).
    @discardableResult
    func group(_ ids: Set<UUID>, name: String = "Gruppe") -> UUID? {
        guard ids.count > 1 else { return nil }
        checkpoint("Gruppieren")
        let g = TaskGroup(name: name)
        data.groups.append(g)
        batch { data in for i in data.tasks.indices where ids.contains(data.tasks[i].id) { data.tasks[i].groupID = g.id } }
        pruneGroups()
        changed()
        return g.id
    }

    func ungroup(_ ids: Set<UUID>) {
        checkpoint("Gruppierung lösen")
        batch { data in for i in data.tasks.indices where ids.contains(data.tasks[i].id) { data.tasks[i].groupID = nil } }
        pruneGroups()
        changed()
    }

    func ungroup(group id: UUID) {
        ungroup(Set(data.tasks.filter { $0.groupID == id }.map(\.id)))
    }

    func renameGroup(_ id: UUID, _ name: String) {
        guard let i = data.groups.firstIndex(where: { $0.id == id }) else { return }
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        data.groups[i].name = n.isEmpty ? "Gruppe" : n
        changed(tasks: false)
    }

    // MARK: Blocks

    @discardableResult
    func saveBlock(from ids: Set<UUID>, name: String) -> TaskPreset? {
        let tasks = data.tasks.filter { ids.contains($0.id) }
        guard !tasks.isEmpty else { return nil }
        checkpoint("Block speichern")
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = TaskPreset.make(name: n.isEmpty ? "Block" : n, from: tasks, dependencies: data.dependencies)
        data.presets.append(p)
        changed(tasks: false)
        return p
    }

    func savePreset(_ p: TaskPreset) {
        checkpoint("Block speichern")
        if let i = data.presets.firstIndex(where: { $0.id == p.id }) { data.presets[i] = p } else { data.presets.append(p) }
        changed(tasks: false)
    }

    func deletePreset(_ id: UUID) {
        checkpoint("Block löschen")
        data.presets.removeAll { $0.id == id }
        changed(tasks: false)
    }

    /// Drops a block onto the board: its tasks, connections and timeboxes (from `start` on), inside a labelled frame.
    @discardableResult
    func insert(_ p: TaskPreset, at origin: Point, start: Date?) -> [UUID] {
        guard !p.steps.isEmpty else { return [] }
        checkpoint("Block einfügen")
        let group = TaskGroup(name: p.name)
        data.groups.append(group)
        let offsets = p.startOffsets()
        var sort = (data.tasks.map(\.sortIndex).max() ?? 0) + 1
        var ids: [UUID] = []
        for (i, s) in p.steps.enumerated() {
            var t = TaskItem(title: s.title, notes: s.notes,
                             position: BoardLayout.snap(Point(x: origin.x + s.x, y: origin.y + s.y)),
                             estimateHours: (s.daysMax ?? s.days) * 8, sortIndex: sort)
            t.summary = s.summary; t.links = s.links
            sort += 1
            t.projectID = activeProjectID
            t.groupID = group.id
            if let start {
                let day = Cal.add(days: offsets[i], to: Cal.day(start))
                t.start = day
                t.end = Cal.add(days: s.calendarDays - 1, to: day)
            }
            ids.append(t.id)
            data.tasks.append(t)
        }
        for (i, s) in p.steps.enumerated() {
            if let par = s.parent, ids.indices.contains(par), par != i,
               let k = data.tasks.firstIndex(where: { $0.id == ids[i] }) {
                data.tasks[k].parentID = ids[par]
            }
        }
        for l in p.links where ids.indices.contains(l.from) && ids.indices.contains(l.to) && l.from != l.to {
            data.dependencies.append(Dependency(from: ids[l.from], to: ids[l.to]))
        }
        selectedIDs = Set(ids)
        selection = ids.first
        changed()
        return ids
    }

    /// The example block from the wish list, once.
    func seedPresets() {
        guard !UserDefaults.standard.bool(forKey: "presets.seeded.v1") else { return }
        UserDefaults.standard.set(true, forKey: "presets.seeded.v1")
        if data.presets.isEmpty { data.presets = [TaskPreset.photoExample]; changed(tasks: false) }
    }
}


struct SwapRequest: Identifiable, Equatable {
    let recipeID: UUID
    let ingredientID: UUID
    var id: UUID { ingredientID }
}

extension AppStore {
    /// Notes stay in the trash for 30 days.
    func purgeTrash(now: Date = Date()) {
        let limit = Cal.add(days: -TrashedNote.days, to: now)
        guard data.trashedNotes.contains(where: { $0.deletedAt < limit }) else { return }
        for n in data.trashedNotes where n.deletedAt < limit { AttachmentFiles.removed.formUnion((n.note.attachments ?? []).map(\.file)) }
        mutate { $0.trashedNotes.removeAll { $0.deletedAt < limit } }
    }
}
