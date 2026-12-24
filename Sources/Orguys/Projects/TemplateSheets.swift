import SwiftUI
import OrguysCore

extension AppStore {
    /// "Als Vorlage sichern". A template of the same name is replaced.
    func saveTemplate(name: String, from project: UUID, people: Bool) {
        guard let p = self.project(project) else { return }
        checkpoint("Vorlage sichern")
        let t = ProjectTemplate(name: name, from: p, in: data, people: people)
        mutate { d in
            d.templates.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            d.templates.append(t)
        }
        toast = Toast(text: "Vorlage „\(name)“ gesichert")
    }
    func deleteTemplate(_ id: UUID) {
        checkpoint("Vorlage löschen")
        mutate { $0.templates.removeAll { $0.id == id } }
        toast = Toast(text: "Vorlage gelöscht")
    }
    /// A new project with everything from the template. `start` = its first day (nil: no dates).
    @discardableResult
    func addProject(from t: ProjectTemplate, name: String, start: Date?) -> UUID {
        checkpoint("Projekt aus Vorlage")
        let used = Set(data.projects.map(\.colorIndex))
        let color = used.contains(t.colorIndex) ? (0..<Project.palette.count).first { !used.contains($0) } ?? t.colorIndex : t.colorIndex
        let c = t.make(name: name, start: start, colorIndex: color, sortIndex: (data.tasks.map(\.sortIndex).max() ?? 0) + 1, people: Set(data.people.map(\.id)))
        mutate(tasks: true) { d in
            d.projects.append(c.project)
            d.groups += c.groups
            d.tasks += c.tasks
            d.dependencies += c.dependencies
        }
        openProject(c.project.id)
        toast = Toast(text: "„\(name)“ angelegt, \(c.tasks.count) Aufgaben")
        return c.project.id
    }
}

struct SaveTemplateSheet: View {
    @Environment(AppStore.self) private var store
    let project: Project
    let close: () -> Void
    @ViewState private var name = ""
    @ViewState private var people = true
    @FocusState private var focused: Bool

    var body: some View {
        let t = ProjectTemplate(name: "", from: project, in: store.data)
        let clean = name.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: Theme.l) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Als Vorlage sichern").font(Typo.headline)
                Text("Nimmt Aufgaben mit Subtasks, Verbindungen, Kurzbeschreibungen, Links und Checklisten auf. Termine zählen ab dem ersten Tag, alles startet wieder offen. Dateien bleiben beim Original.")
                    .font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
            }
            TextField("Name der Vorlage", text: $name).textFieldStyle(.roundedBorder).focused($focused).onSubmit(save)
            Toggle("Zugewiesene Personen mitnehmen", isOn: $people).font(.ui(14))
            Text(TemplatesSheet.facts(t)).font(.ui(13)).foregroundStyle(Theme.mutedText)
            if store.data.templates.contains(where: { $0.name.caseInsensitiveCompare(clean) == .orderedSame }) {
                Label("Die Vorlage „\(clean)“ gibt es schon. Sie wird ersetzt.", systemImage: "arrow.triangle.2.circlepath").font(.ui(13)).foregroundStyle(Theme.conflict)
            }
            HStack {
                Spacer()
                Button("Abbrechen", action: close).buttonStyle(OutlineButtonStyle(height: 32)).keyboardShortcut(.cancelAction)
                Button("Sichern", action: save).buttonStyle(PrimaryButtonStyle(height: 32)).disabled(clean.isEmpty)
            }
        }
        .padding(Theme.xl).frame(width: 440)
        .onAppear { if name.isEmpty { name = project.name }; focused = true }
    }
    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        store.saveTemplate(name: n, from: project.id, people: people); close()
    }
}

/// "Neues Projekt aus Vorlage": pick one, name it, choose the day it starts or has to be finished.
struct TemplatesSheet: View {
    @Environment(AppStore.self) private var store
    let close: () -> Void
    @ViewState var picked: UUID?
    @ViewState private var name = ""
    @ViewState private var mode = Mode.start
    @ViewState private var date = Cal.day(Date())
    enum Mode: Hashable { case start, end, none }

    static func facts(_ t: ProjectTemplate) -> String {
        [t.items.count == 1 ? "1 Aufgabe" : "\(t.items.count) Aufgaben",
         t.links.isEmpty ? nil : t.links.count == 1 ? "1 Verbindung" : "\(t.links.count) Verbindungen",
         t.totalDays.map { $0 == 1 ? "1 Tag" : "\($0) Tage" } ?? "ohne Termine"].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        let all = store.data.templates.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        VStack(alignment: .leading, spacing: Theme.l) {
            HStack {
                Text("Neues Projekt aus Vorlage").font(Typo.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(GhostButtonStyle(padding: 5)).keyboardShortcut(.cancelAction).accessibilityLabel("Schließen")
            }
            if all.isEmpty {
                EmptyState(symbol: "square.on.square.dashed", title: "Noch keine Vorlage",
                           text: "Rechtsklick auf ein Projekt in der Seitenleiste, dann „Als Vorlage sichern …“.") {}
                    .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 6) { ForEach(all) { row($0) } }
                if let t = all.first(where: { $0.id == picked }) { form(t) }
            }
        }
        .padding(Theme.xl).frame(width: 480)
        .onAppear { if picked == nil, all.count == 1 { pick(all[0]) } else if let t = all.first(where: { $0.id == picked }) { name = t.name } }
    }

    private func pick(_ t: ProjectTemplate) {
        picked = t.id; name = t.name
        if t.totalDays == nil { mode = .none } else if mode == .none { mode = .start }
    }

    private func row(_ t: ProjectTemplate) -> some View {
        let on = picked == t.id
        return Button { withAnimation(Theme.snappy) { pick(t) } } label: {
            HStack(spacing: Theme.m) {
                ProjectDot(color: Color(hex: Project.palette[abs(t.colorIndex) % Project.palette.count]))
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.name).font(.ui(14, .medium)).lineLimit(1)
                    Text(Self.facts(t)).font(.ui(12.5)).foregroundStyle(Theme.mutedText)
                }
                Spacer()
                if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent) }
            }
            .padding(.horizontal, Theme.m).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? Theme.accentSoft : Theme.muted))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(on ? Theme.accent.opacity(0.6) : Theme.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Vorlage löschen", role: .destructive) { store.deleteTemplate(t.id); if picked == t.id { picked = nil } } }
    }

    private func form(_ t: ProjectTemplate) -> some View {
        let clean = name.trimmingCharacters(in: .whitespaces), span = (t.totalDays ?? 1) - 1
        let start: Date? = mode == .none || t.totalDays == nil ? nil : mode == .start ? Cal.day(date) : Cal.add(days: -span, to: Cal.day(date))
        return VStack(alignment: .leading, spacing: Theme.m) {
            TextField("Name des Projekts", text: $name).textFieldStyle(.roundedBorder)
            if t.totalDays != nil {
                HStack(spacing: Theme.m) {
                    SegmentedTabs(items: [(Mode.start, "Startet am"), (.end, "Fertig am"), (.none, "Ohne Termine")], selection: $mode, fill: false).fixedSize()
                    if mode != .none { DatePicker("", selection: $date, displayedComponents: .date).labelsHidden() }
                    Spacer(minLength: 0)
                }
                if let start {
                    Text("Läuft \(Fmt.range((start, Cal.add(days: span, to: start))))\(start < Cal.day(Date()) ? " und hätte schon beginnen müssen" : "")")
                        .font(.ui(13)).foregroundStyle(start < Cal.day(Date()) ? Theme.conflict : Theme.mutedText)
                }
            }
            HStack {
                Spacer()
                Button("Projekt anlegen") { close(); store.addProject(from: t, name: clean, start: start) }
                    .buttonStyle(PrimaryButtonStyle(height: 34)).disabled(clean.isEmpty).keyboardShortcut(.defaultAction)
            }
        }
        .padding(.top, Theme.s)
    }
}
