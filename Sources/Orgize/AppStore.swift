import SwiftUI
import WidgetKit
import OrgizeCore

/// Single source of truth for the app. All mutations go through here so that
/// saving, undo, widget refresh and calendar export stay consistent.
enum AppSection: String, CaseIterable, Identifiable {
    case home, board, timeline, notes, shopping
    var id: String { rawValue }
    var label: String {
        switch self {
        case .home: "Start"
        case .board: "Board"
        case .timeline: "Zeitplan"
        case .notes: "Notizen"
        case .shopping: "Einkaufsliste"
        }
    }
    var selectedSymbol: String {
        switch self {
        case .home: "house.fill"
        case .shopping: "cart.fill"
        default: symbol
        }
    }
    var symbol: String {
        switch self {
        case .home: "house"
        case .board: "point.3.connected.trianglepath.dotted"
        case .timeline: "chart.bar.xaxis"
        case .notes: "note.text"
        case .shopping: "cart"
        }
    }
}

@MainActor
@Observable
final class AppStore {
    private(set) var data: AppData
    var selection: UUID?
    /// Task whose title field should grab focus (set right after creating a node).
    var editingTitleID: UUID?
    var showQuickAdd = false
    var section: AppSection = .home
    var openNoteID: UUID?

    @ObservationIgnored weak var undoManager: UndoManager?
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
        if let loaded = DataFile.load() {
            data = loaded
        } else {
            data = AppStore.sampleData()
            try? DataFile.save(data) // so the widget has something to show right away
        }
        if data.notes.isEmpty { data.notes = [AppStore.welcomeNote()] }
    }

    var planner: Planner { Planner(data) }

    func task(_ id: UUID?) -> TaskItem? {
        guard let id else { return nil }
        return data.tasks.first { $0.id == id }
    }

    var selectedTask: TaskItem? { task(selection) }

    // MARK: - Persistence

    private func changed(tasks: Bool = true) {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            self.saveNow()
        }
        if tasks { onTasksChanged?() }
    }

    func saveNow() {
        guard !isPreview else { return }
        do {
            try DataFile.save(data)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            NSLog("Orgize: save failed: \(error)")
        }
    }

    /// Records the current state for ⌘Z before a structural change.
    private func checkpoint(_ name: String) {
        let snapshot = data
        undoManager?.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated { store.restore(snapshot, name: name) }
        }
        undoManager?.setActionName(name)
    }

    private func restore(_ snapshot: AppData, name: String) {
        checkpoint(name) // makes redo work
        data = snapshot
        if let s = selection, task(s) == nil { selection = nil }
        changed()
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
        data.tasks[i] = t
        changed()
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
        let r = QuickAdd.parse(text)
        guard !r.title.isEmpty else { return nil }
        let id = addTask(title: r.title, at: position, parent: parent, kind: r.kind ?? .task,
                         select: true, editTitle: false)
        let people = r.people.map { person(named: $0).id }
        update(id) { t in
            if let p = r.priority { t.priority = p }
            if let d = r.durationDays {
                let s = Cal.day(Date())
                t.start = s
                t.end = Cal.add(days: d - 1, to: s)
            }
            t.people = Array(Set(t.people + people))
        }
        return id
    }

    // MARK: - Settings & calendar data

    func updateCalendar(_ mutate: (inout CalendarSettings) -> Void) {
        mutate(&data.calendar)
        changed(tasks: false)
    }

    func setEvents(_ events: [CalendarEvent]) {
        data.events = events
        changed(tasks: false)
    }

    func setViewport(_ v: BoardViewport) {
        data.viewport = v
        changed(tasks: false)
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
    func newNote(body: String = "") -> UUID {
        let n = Note(body: body)
        data.notes.insert(n, at: 0)
        openNoteID = n.id
        changed(tasks: false)
        return n.id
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
        checkpoint("Notiz löschen")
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
        data.shopping.removeAll { $0.id == id }
        changed(tasks: false)
    }

    func clearBoughtShopping() {
        checkpoint("Gekaufte entfernen")
        data.shopping.removeAll(where: \.done)
        changed(tasks: false)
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
        let title = "Schnellnotiz · \(Date().formatted(.dateTime.day().month(.abbreviated).hour().minute()))"
        let noteID = newNote(body: body ?? NoteAnalyzer.bulletize(q.text, title: title))
        setQuickNote(id, text: "")
        return noteID
    }

    // MARK: - Settings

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
        Willkommen bei Orgize
        Notizen funktionieren wie in Apple Notizen. Orgize erkennt beim Schreiben Aufgaben und Produkte und schlägt sie rechts in der Leiste vor.

        - Präsentation vorbereiten bis Freitag !
        - Mama anrufen
        Milch, Eier und Holzschrauben kaufen

        Tipp: In Spotlight „Zu Orgize hinzufügen“ eintippen landet direkt im Eingang.
        """)
    }

    // MARK: - Sample data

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
        d.tasks = [research, ui, wcag, tokens, review, launch]
        d.dependencies = [
            Dependency(from: research.id, to: ui.id),
            Dependency(from: ui.id, to: review.id),
            Dependency(from: review.id, to: launch.id),
        ]
        // Tidy, non-overlapping start layout.
        for (id, p) in BoardLayout.flow(d, sizes: [:], defaultSize: BoardLayout.Size(w: 264, h: 300)) {
            if let k = d.tasks.firstIndex(where: { $0.id == id }) { d.tasks[k].position = p }
        }
        return d
    }
}
