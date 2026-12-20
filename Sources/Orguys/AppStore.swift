import SwiftUI
import WidgetKit
import OrguysCore

/// Single source of truth for the app. All mutations go through here so that
/// saving, undo, widget refresh and calendar export stay consistent.
enum AppSection: String, CaseIterable, Identifiable {
    case home, projects, calendar, notes, recipes, shopping, receipts, settings
    var id: String { rawValue }
    /// Sections in the icon rail (settings sits at the bottom of the rail).
    static let rail: [AppSection] = [.home, .projects, .calendar, .notes, .recipes, .shopping, .receipts]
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
        case .share: "Gemeinsam kochen"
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
                || data.ganttEventIDs != oldValue.ganttEventIDs { plannerCache = nil }
            if data.network != oldValue.network { NetworkPolicy.update(data.network) }
        }
    }
    var selection: UUID?
    /// Several nodes picked on the board (drag a frame or ⇧-click); `selection` is one of them.
    var selectedIDs: Set<UUID> = []
    /// Task whose title field should grab focus (set right after creating a node).
    var editingTitleID: UUID?
    var showQuickAdd = false
    /// The dictation dialog; the string is what was already typed into quick-add.
    var voiceTasks: VoiceTasksRequest?
    var section: AppSection = .home
    var openNoteID: UUID?
    /// Project shown in "Projekte"; nil = Übersicht (all projects).
    var currentProjectID: UUID?
    var openRecipeID: UUID?
    /// "Habe ich nicht": replacements just for this cooking (ingredient id → swap). Not saved.
    var swaps: [UUID: IngredientSwap] = [:]
    /// Ingredient whose replacement sheet is open.
    var swapRequest: SwapRequest?
    var notesSearch = ""
    /// Notes list shows only notes with this tag.
    var notesTag: String?
    var recipeSearch = ""
    var recipeFilter: RecipeFilter = .all
    /// Ingredient names the recipe grid is filtered by (all must be in a recipe).
    /// Recipe filters on the recipe page (nil = no limit).
    var recipeMaxKcal: Int?
    var recipeIngredients: Set<String> = []
    var recipeMaxMinutes: Int?
    var settingsTab: SettingsTab = .calendar
    /// First day of the week shown in "Kalender".
    var calendarWeek: Date = Cal.week(containing: Date()).start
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
        isPreview = true
    }

    @ObservationIgnored private var isPreview = false

    init() {
        DataFile.makeLaunchBackup()
        DispatchQueue.global(qos: .utility).async { DataFile.protectAll() }
        if let loaded = DataFile.load() {
            data = loaded
        } else {
            data = AppStore.sampleData()
            try? DataFile.save(data) // so the widget has something to show right away
        }
        if data.notes.isEmpty { data.notes = [AppStore.welcomeNote()] }
        // One-time: recipes saved before categories existed get a guessed category.
        if !UserDefaults.standard.bool(forKey: "recipes.categorized.v1") {
            for i in data.recipes.indices where data.recipes[i].category == nil {
                data.recipes[i].category = RecipeCategory.guess(title: data.recipes[i].title)
            }
            UserDefaults.standard.set(true, forKey: "recipes.categorized.v1")
        }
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
        for i in data.tasks.indices where due.contains(data.tasks[i].id) { data.tasks[i].archivedAt = now }
        changed(tasks: false)
    }

    /// Puts tasks into the archive by hand, with their subtasks.
    func archive(_ ids: Set<UUID>) {
        checkpoint("Archivieren")
        let all = withDescendants(ids)
        let now = Date()
        for i in data.tasks.indices where all.contains(data.tasks[i].id) && data.tasks[i].archivedAt == nil {
            data.tasks[i].archivedAt = now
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
        for i in data.tasks.indices where all.contains(data.tasks[i].id) && data.tasks[i].archivedAt != nil {
            data.tasks[i].archivedAt = nil
            data.tasks[i].unarchivedAt = now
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
        let now = Date()
        if let c = plannerCache, now.timeIntervalSince(c.built) < 60, Cal.shared.isDate(c.built, inSameDayAs: now) {
            return c.planner
        }
        let p = Planner(data, now: now)
        plannerCache = (p, now)
        return p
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
        }
        if tasks { onTasksChanged?() }
    }

    /// Writes the data file right away (blocks until written). Used where something else reads the file next
    /// (widget, intents) and when quitting.
    func saveNow() {
        guard !isPreview else { return }
        saveTask?.cancel()
        let snapshot = data
        Self.saveQueue.sync { Self.write(snapshot) }
        reloadWidgets(now: true)
    }

    /// Encoding and writing (~160 KB of JSON) off the main thread, in order, so typing never stutters.
    private func saveInBackground() {
        guard !isPreview else { return }
        let snapshot = data
        Self.saveQueue.async { Self.write(snapshot) }
        if widgetsStale { widgetsStale = false; reloadWidgets(now: false) }
    }

    @ObservationIgnored private var widgetsStale = false
    private static let saveQueue = DispatchQueue(label: "de.orgize.save", qos: .utility)

    nonisolated private static func write(_ snapshot: AppData) {
        do { try DataFile.save(snapshot) } catch { NSLog("orguys: save failed: \(error)") }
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
            d.projects = snapshot.projects
            d.people = snapshot.people
        }
        if scope.contains(.notes) {
            // Only deleted or added notes; text written since then stays.
            let now = Dictionary(d.notes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            d.notes = snapshot.notes.map { now[$0.id] ?? $0 }
            d.inboxNoteID = snapshot.inboxNoteID
            let links = Dictionary(snapshot.tasks.map { ($0.id, $0.noteID) }, uniquingKeysWith: { a, _ in a })
            for i in d.tasks.indices { if let n = links[d.tasks[i].id] { d.tasks[i].noteID = n } }
        }
        if scope.contains(.recipes) { d.recipes = snapshot.recipes }
        if scope.contains(.shopping) { d.shopping = snapshot.shopping }
        if scope.contains(.receipts) { d.receipts = snapshot.receipts }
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
        // Reopened: an archived task comes back onto the board.
        if t.archivedAt != nil && before.isDone && !t.isDone { t.archivedAt = nil; t.unarchivedAt = Date() }
        data.tasks[i] = t
        if t.status == .done && before.status != .done { completeSubtasks(of: id) }
        changed()
    }

    /// Finishing a task also ticks off all its subtasks (every level below it).
    private func completeSubtasks(of id: UUID) {
        var parents: Set<UUID> = [id]
        var queue = [id]
        while let p = queue.popLast() {
            for j in data.tasks.indices where data.tasks[j].parentID == p && !parents.contains(data.tasks[j].id) {
                parents.insert(data.tasks[j].id)
                queue.append(data.tasks[j].id)
                if data.tasks[j].status != .done {
                    data.tasks[j].status = .done
                    data.tasks[j].completedAt = Date()
                }
            }
        }
    }

    /// Edit with an undo step (status, priority, dates from pickers ...).
    func edit(_ id: UUID, _ name: String, _ mutate: (inout TaskItem) -> Void) {
        checkpoint(name)
        update(id, mutate)
    }

    func move(_ id: UUID, to p: Point) {
        guard let i = data.tasks.firstIndex(where: { $0.id == id }) else { return }
        data.tasks[i].position = p
        changed(tasks: false)
    }

    func moveMany(_ deltas: [UUID: Point]) {
        checkpoint("Verschieben")
        for (id, p) in deltas {
            if let i = data.tasks.firstIndex(where: { $0.id == id }) { data.tasks[i].position = p }
        }
        changed(tasks: false)
    }

    /// Moves many nodes at once with a named undo step (used by "Board ordnen").
    func arrange(_ positions: [UUID: Point], name: String) {
        guard !positions.isEmpty else { return }
        checkpoint(name)
        for i in data.tasks.indices {
            if let p = positions[data.tasks[i].id] { data.tasks[i].position = p }
        }
        changed(tasks: false)
    }

    func toggleDone(_ id: UUID) {
        edit(id, "Status ändern") { $0.status = $0.status == .done ? .todo : .done }
    }

    func setFocus(_ id: UUID?) {
        checkpoint("Fokus setzen")
        for i in data.tasks.indices { data.tasks[i].isFocus = data.tasks[i].id == id }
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
    func addDictatedTasks(_ items: [(key: UUID, text: String, projectID: UUID?, parent: UUID?)]) -> Int {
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
            guard let id = quickAdd(item.text, at: pos, parent: parent) else { continue }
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
        changed()
    }

    /// Moves a task (with its subtasks) into another project.
    func moveTask(_ id: UUID, toProject pid: UUID) {
        checkpoint("In Projekt verschieben")
        let ids = Set([id] + planner.descendants(of: id).map(\.id))
        for i in data.tasks.indices where ids.contains(data.tasks[i].id) { data.tasks[i].projectID = pid }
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
        mutate(&data.reminders)
        changed(tasks: false)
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
                for n in names { addShopping(n) }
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
        var any = false
        // German recipes: metric units right away (translated ones get it during translation).
        // Translated by an older version: metric again from the original lines, German names kept.
        for i in data.recipes.indices where (data.recipes[i].metric ?? 0) < RecipeMetric.version && data.recipes[i].translatedFrom != nil {
            data.recipes[i] = RecipeMetric.repairTranslated(data.recipes[i]); data.recipes[i].structured = nil; any = true
        }
        for i in data.recipes.indices where (data.recipes[i].metric ?? 0) < RecipeMetric.version && data.recipes[i].translatedFrom == nil
            && (!data.translateRecipes || RecipeTranslator.foreignLanguage(data.recipes[i]) == nil) {
            data.recipes[i] = RecipeMetric.apply(data.recipes[i]); data.recipes[i].structured = nil; any = true
        }
        for i in data.recipes.indices where data.recipes[i].structured != true {
            data.recipes[i] = RecipeStructure.apply(data.recipes[i]); any = true
        }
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
        mutate(&data.recipes[i])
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
        if let file = recipe(id)?.imageFile { RecipeImages.remove(file) }
        for file in recipe(id)?.galleryFiles ?? [] { RecipeImages.remove(file) }
        data.recipes.removeAll { $0.id == id }
        if openRecipeID == id { openRecipeID = nil }
        changed(tasks: false)
    }

    /// Puts the ingredients (scaled to `servings`) on the shopping list.
    func addIngredientsToShopping(_ r: Recipe, servings: Int) {
        let factor = Double(servings) / Double(max(r.servings, 1))
        for ing in r.ingredients {
            let name = ing.name
            guard !name.isEmpty else { continue }
            addShopping(name)
            if let i = data.shopping.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
               let a = ing.amount {
                data.shopping[i].note = RecipeFormat.amount(a * factor, unit: ing.unit)
            }
        }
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

    @discardableResult
    func person(named name: String) -> Person {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let p = data.people.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) { return p }
        let p = Person(name: trimmed, colorIndex: data.people.count)
        data.people.append(p)
        changed(tasks: false)
        return p
    }

    func renamePerson(_ id: UUID, to name: String) {
        guard let i = data.people.firstIndex(where: { $0.id == id }) else { return }
        data.people[i].name = name
        changed(tasks: false)
    }

    func recolorPerson(_ id: UUID) {
        guard let i = data.people.firstIndex(where: { $0.id == id }) else { return }
        data.people[i].colorIndex += 1
        changed(tasks: false)
    }

    func removePerson(_ id: UUID) {
        checkpoint("Person entfernen")
        data.people.removeAll { $0.id == id }
        for i in data.tasks.indices { data.tasks[i].people.removeAll { $0 == id } }
        changed()
    }

    func togglePerson(_ personID: UUID, on taskID: UUID) {
        edit(taskID, "Person zuordnen") { t in
            if let i = t.people.firstIndex(of: personID) { t.people.remove(at: i) } else { t.people.append(personID) }
        }
    }

    // MARK: - Quick add

    @discardableResult
    func quickAdd(_ text: String, at position: Point, parent: UUID? = nil) -> UUID? {
        // Same reading as Spotlight and the shortcut: holidays, "für Dominik", "bis Freitag", "!!", "2w", "#meilenstein".
        let v = TypedTaskParser.parse(text, knownPeople: data.people.map(\.name), projects: data.projects.map(\.name))
        guard !v.title.isEmpty else { return nil }
        let id = addTask(title: v.title, at: position, parent: parent, kind: v.kind ?? .task,
                         select: true, editTitle: false)
        let people = v.people.map { person(named: $0).id }
        let projectID = v.projectName.flatMap { n in data.projects.first { $0.name.caseInsensitiveCompare(n) == .orderedSame }?.id }
        update(id) { t in
            if let p = v.priority { t.priority = p }
            if v.start != nil || v.due != nil {
                t.start = v.start ?? v.due.map { min(Cal.day(Date()), $0) }
                t.end = v.due ?? v.start
            }
            if !v.notes.isEmpty { t.notes = v.notes.map { "– " + $0 }.joined(separator: "\n") }
            if let projectID, parent == nil { t.projectID = projectID }
            t.people = Array(Set(t.people + people))
        }
        return id
    }

    // MARK: - Settings & calendar data

    func updateCalendar(_ mutate: (inout CalendarSettings) -> Void) {
        mutate(&data.calendar)
        changed(tasks: false)
    }

    /// Shows or hides calendar events in the Gantt chart (only events picked here appear there).
    func setInGantt(_ ids: Set<String>, _ on: Bool) {
        data.ganttEventIDs.removeAll { ids.contains($0) }
        if on { data.ganttEventIDs += ids.sorted() }
        changed(tasks: false)
    }

    func updateMacCalendars(_ mutate: (inout MacCalendarSettings) -> Void) {
        mutate(&data.macCalendars)
        changed(tasks: false)
    }

    /// Replaces the events of one source: Google (default) or the macOS calendars (ids start with "ek:").
    func setEvents(_ events: [CalendarEvent], fromMac: Bool = false) {
        let keep = data.events.filter { $0.id.hasPrefix(MacCalendarSettings.idPrefix) != fromMac }
        setEvents(keep + events)
    }

    func setEvents(_ events: [CalendarEvent]) {
        data.events = events
        // Tasks pasted from events follow them (date moved in Google → task and Gantt bar move too).
        let moved = data.followLinkedEvents()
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
        data.tasks[i].googleEventID = eventID
        data.tasks[i].exportedFingerprint = fingerprint
        changed(tasks: false)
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
                    && (q.isEmpty || n.body.lowercased().contains(q) || (n.tags ?? []).contains { $0.lowercased().contains(q) })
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

    /// Open suggestions for a note (already handled ones and products on the list are filtered out).
    func suggestions(for note: Note, extra: NoteAnalysis? = nil) -> NoteAnalysis {
        var a = NoteAnalyzer.analyze(note.body, knownPeople: data.people.map(\.name))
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
        let people = s.people.map { person(named: $0).id }
        update(id) { t in
            t.noteID = noteID
            if let p = s.priority { t.priority = p }
            if let d = s.due { t.end = d; t.start = s.start ?? d }
            t.people = people
        }
        if let noteID { markHandled(s.key, in: noteID) }
        return id
    }

    // MARK: - Shopping

    func addShopping(_ name: String, emoji: String? = nil, category: String? = nil, noteID: UUID? = nil) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let guess = Catalog.guess(n)
        if let i = data.shopping.firstIndex(where: { $0.name.caseInsensitiveCompare(n) == .orderedSame }) {
            data.shopping[i].done = false
            if let category { data.shopping[i].categoryID = category } // picked by hand: wins over the old one
        } else {
            data.shopping.append(ShoppingItem(name: n, emoji: emoji ?? guess.emoji,
                                              categoryID: category ?? guess.categories.first ?? "sonstiges", noteID: noteID))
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
        receiptFilesToTrash.insert(r.file)
        changed(tasks: false)
    }

    /// Files of receipts deleted in this run. They stay until quitting, so ⌘Z works, and then go to the
    /// macOS trash (never removed for good by orguys).
    @ObservationIgnored private var receiptFilesToTrash: Set<String> = []
    func trashDeletedReceiptFiles() {
        guard !isPreview else { return }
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
        for i in data.tasks.indices where ids.contains(data.tasks[i].id) { data.tasks[i].groupID = g.id }
        pruneGroups()
        changed()
        return g.id
    }

    func ungroup(_ ids: Set<UUID>) {
        checkpoint("Gruppierung lösen")
        for i in data.tasks.indices where ids.contains(data.tasks[i].id) { data.tasks[i].groupID = nil }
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
