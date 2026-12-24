import OrguysCore
import SwiftUI

struct VoiceTasksRequest: Identifiable {
    let id = UUID()
    var text = ""
}

/// Speak (or type) several tasks at once → check and edit the list → pick a category for each → add.
struct VoiceTasksSheet: View {
    enum Step { case speak, thinking, review, categories, people }
    struct Draft: Identifiable, Equatable {
        var id = UUID()
        var text: String
        var include = true
        var projectID: UUID?
        /// The draft this one is a subtask of.
        var parentID: UUID?
        init(text: String, include: Bool = true, projectID: UUID? = nil, parentID: UUID? = nil) {
            self.text = text; self.include = include; self.projectID = projectID; self.parentID = parentID
        }
        init(id: UUID, text: String, projectID: UUID?, parentID: UUID?) {
            self.id = id; self.text = text; self.projectID = projectID; self.parentID = parentID
        }
    }

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @ViewState private var recorder = DictationRecorder()
    @ViewState private var text: String
    @ViewState private var step: Step
    @ViewState private var drafts: [Draft]
    @ViewState private var creatingFor: UUID?
    @ViewState private var newName = ""
    /// Answers for names that are not in the people list (key: normalised name).
    @ViewState private var nameChoices: [String: NameChoice] = [:]
    @FocusState private var focusedDraft: UUID?
    private let autoStart: Bool

    init(request: VoiceTasksRequest, step: Step = .speak, drafts: [Draft] = []) {
        _text = ViewState(wrappedValue: request.text)
        _step = ViewState(wrappedValue: step)
        _drafts = ViewState(wrappedValue: drafts)
        autoStart = request.text.trimmingCharacters(in: .whitespaces).isEmpty && step == .speak
    }

    private var chosen: [Draft] { drafts.filter { $0.include && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } }
    /// Parent as it will be added: none when the parent itself is left out.
    private func parent(of d: Draft) -> UUID? {
        d.parentID.flatMap { p in chosen.contains { $0.id == p } ? p : nil }
    }

    // Subtask editing: one level, under the nearest task above.
    private func indent(_ id: UUID) {
        guard let i = drafts.firstIndex(where: { $0.id == id }), drafts[i].parentID == nil,
              let p = drafts[..<i].last(where: { $0.parentID == nil }) else { return }
        withAnimation(Theme.snappy) {
            for j in drafts.indices where drafts[j].parentID == id { drafts[j].parentID = p.id } // its own subtasks move along
            drafts[i].parentID = p.id
        }
    }
    private func outdent(_ id: UUID) {
        guard let i = drafts.firstIndex(where: { $0.id == id }), drafts[i].parentID != nil else { return }
        withAnimation(Theme.snappy) {
            drafts[i].parentID = nil
            // Later siblings now hang under this one, like an outline.
            var j = i + 1
            while j < drafts.count, drafts[j].parentID != nil { drafts[j].parentID = id; j += 1 }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.l) {
            header
            switch step {
            case .speak: speak
            case .thinking: thinking
            case .review: review
            case .categories: categories
            case .people: peopleStep
            }
        }
        .padding(22)
        .frame(width: 580)
        .frame(minHeight: 380, alignment: .top)
        .task { if autoStart { await recorder.start() } }
        .onDisappear { Task { await recorder.cancel() } }
        // The recorder stopped itself (orguys left the foreground, sleep, lock): keep what was heard.
        .onChange(of: recorder.interruptions) { _, _ in
            if let kept = recorder.takeInterruptedText() {
                text = [text, kept].filter { !$0.isEmpty }.joined(separator: " ")
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
            Text("Aufgaben diktieren").font(.ui(17, .semibold))
            Spacer()
            HStack(spacing: 5) {
                ForEach(Array(["Sprechen", "Prüfen", "Kategorien"].enumerated()), id: \.offset) { i, name in
                    let on = i <= stepIndex
                    Text(name).font(.ui(11.5, on ? .semibold : .regular))
                        .foregroundStyle(on ? Theme.foreground : Theme.mutedText)
                    if i < 2 { Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Theme.mutedText) }
                }
            }
            Button { close() } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.mutedText)
                    .frame(width: 24, height: 24).background(Circle().fill(Theme.muted.opacity(0.7)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain).padding(.leading, 6)
            .help("Schließen – nichts wird hinzugefügt (esc)")
            .accessibilityLabel("Schließen")
        }
    }

    /// Closes without adding anything; a running recording is discarded at once.
    private func close() {
        Task { await recorder.cancel() }
        dismiss()
    }

    private var stepIndex: Int {
        switch step { case .speak, .thinking: 0; case .review: 1; case .categories, .people: 2 }
    }

    // MARK: 1 · Speak

    private var speak: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            HStack(alignment: .center, spacing: 16) {
                micButton
                VStack(alignment: .leading, spacing: 3) {
                    Text(statusTitle).font(.ui(14, .medium))
                    Text(statusDetail).font(.ui(12.5)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                }
            }
            ZStack(alignment: .topLeading) {
                if recorder.isRunning {
                    ScrollView {
                        (Text(recorder.finalText + (recorder.finalText.isEmpty ? "" : " "))
                         + Text(recorder.liveText).foregroundStyle(Theme.mutedText))
                            .font(.ui(15)).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    }
                } else {
                    TextEditor(text: $text)
                        .font(.ui(15)).scrollContentBackground(.hidden).padding(6)
                    if text.isEmpty {
                        Text("Oder hier tippen: „Morgen Müll rausbringen, bis Freitag Hausarbeit abgeben und Geschenk für Dominik kaufen“")
                            .font(.ui(15)).foregroundStyle(Theme.mutedText.opacity(0.7)).padding(.horizontal, 11).padding(.vertical, 6)
                            .allowsHitTesting(false)
                    }
                }
            }
            .frame(height: 150)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.muted.opacity(0.5)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.border))
            HStack {
                Button("Abbrechen") { close() }.buttonStyle(OutlineButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    Task { await recognise() }
                } label: { Label("Aufgaben erkennen", systemImage: "sparkles") }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled((recorder.isRunning ? recorder.transcript : text).trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var micButton: some View {
        let on = recorder.state == .listening
        return Button {
            Task {
                if recorder.isRunning {
                    await recorder.stop()
                    text = [text, recorder.finalText].filter { !$0.isEmpty }.joined(separator: " ")
                } else {
                    // Pressed by hand: this recording may go on while you work in another app.
                    await recorder.start(explicit: true)
                }
            }
        } label: {
            ZStack {
                Circle().fill((on ? Color.red : Theme.accent).opacity(0.18))
                    .scaleEffect(on ? 1 + recorder.level * 0.45 : 1)
                    .animation(.easeOut(duration: 0.12), value: recorder.level)
                Circle().fill(on ? Color.red : Theme.accent).padding(8)
                Image(systemName: on ? "stop.fill" : "mic.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(on ? Theme.beige : Theme.onAccent)
            }
            .frame(width: 64, height: 64)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(on ? "Aufnahme beenden" : "Aufnahme starten")
    }

    private var statusTitle: String {
        switch recorder.state {
        case .idle: text.isEmpty ? "Auf das Mikrofon klicken und losreden" : "Text prüfen oder weitersprechen"
        case .preparing: "Einen Moment …"
        case .listening: "Ich höre zu …"
        case .finishing: "Letzte Worte …"
        case .failed: "Spracheingabe geht gerade nicht"
        }
    }

    private var statusDetail: String {
        switch recorder.state {
        case .preparing(let s): s
        case .failed(let s): s
        case .idle where recorder.notice != nil: recorder.notice!
        case .listening where recorder.explicit:
            "Läuft weiter, auch wenn du in eine andere App wechselst (höchstens 10 Minuten, im Dock steht dann „REC“). Sperren oder Ruhezustand beenden sie."
        default: "Mehrere Aufgaben auf einmal sind okay, mit Zeit und Personen: „morgen“, „bis Freitag“, „für Anna“. Erkennung auf diesem Mac, ohne Internet."
        }
    }

    private func recognise() async {
        if recorder.isRunning {
            await recorder.stop()
            text = [text, recorder.finalText].filter { !$0.isEmpty }.joined(separator: " ")
        }
        withAnimation(Theme.snappy) { step = .thinking }
        let projects = store.data.projects
        let items = await DictationSplitter.split(text, categories: projects.map(\.name))
        let ids = items.map { _ in UUID() }
        drafts = items.enumerated().map { k, i in
            let parsed = TypedTaskParser.parse(i.text, knownPeople: store.data.people.map(\.name), projects: projects.map(\.name))
            let name = i.category ?? parsed.projectName
            return Draft(id: ids[k], text: i.text,
                         projectID: name.flatMap { n in projects.first { $0.name.caseInsensitiveCompare(n) == .orderedSame }?.id },
                         parentID: i.parent.map { ids[$0] })
        }
        withAnimation(Theme.snappy) { step = .review }
    }

    // MARK: 2 · Thinking

    private var thinking: some View {
        VStack(spacing: 12) {
            LoadingSpinner(size: 16)
            Text("\(DictationSplitter.engine ?? "orguys") teilt das Diktat in Aufgaben auf …")
                .font(.ui(13.5)).foregroundStyle(Theme.mutedText)
            Text(text).font(.ui(12.5)).foregroundStyle(Theme.mutedText.opacity(0.8)).lineLimit(3).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.top, 50)
    }

    // MARK: 3 · Review

    private var review: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            let subs = drafts.filter { $0.parentID != nil }.count, tops = drafts.count - subs
            Text(drafts.isEmpty ? "Keine Aufgabe erkannt. Füge selbst eine hinzu oder sprich noch einmal."
                 : "\(tops == 1 ? "1 Aufgabe" : "\(tops) Aufgaben")\(subs == 0 ? "" : subs == 1 ? " mit 1 Unteraufgabe" : " mit \(subs) Unteraufgaben") erkannt. Abwählen, was nicht rein soll, Text direkt ändern, ⇥ macht eine Unteraufgabe.")
                .font(.ui(13)).foregroundStyle(Theme.mutedText)
            list {
                ForEach($drafts) { $d in reviewRow($d) }
                Button {
                    let d = Draft(text: "")
                    drafts.append(d); focusedDraft = d.id
                } label: { Label("Aufgabe hinzufügen", systemImage: "plus").font(.ui(13, .medium)) }
                .buttonStyle(GhostButtonStyle()).foregroundStyle(Theme.accent).padding(.top, 2)
            }
            HStack {
                Button("Zurück") { withAnimation(Theme.snappy) { step = .speak } }.buttonStyle(OutlineButtonStyle())
                Spacer()
                Button("Weiter zu den Kategorien") { withAnimation(Theme.snappy) { step = .categories } }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.isEmpty)
            }
        }
    }

    private func reviewRow(_ d: Binding<Draft>) -> some View {
        let parsed = TypedTaskParser.parse(d.wrappedValue.text, knownPeople: store.data.people.map(\.name), projects: store.data.projects.map(\.name))
        let id = d.wrappedValue.id
        let isSub = d.wrappedValue.parentID != nil
        let canIndent = !isSub && drafts.prefix { $0.id != id }.contains { $0.parentID == nil }
        return HStack(alignment: .top, spacing: 10) {
            if isSub {
                Image(systemName: "arrow.turn.down.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.mutedText).padding(.top, 4).padding(.leading, 6)
            }
            Button { d.wrappedValue.include.toggle() } label: {
                Image(systemName: d.wrappedValue.include ? "checkmark.square.fill" : "square")
                    .font(.system(size: 17)).foregroundStyle(d.wrappedValue.include ? Theme.accent : Theme.mutedText)
            }
            .buttonStyle(.plain).padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                TextField("Aufgabe", text: d.text)
                    .textFieldStyle(.plain).font(.ui(14.5, .medium))
                    .focused($focusedDraft, equals: d.wrappedValue.id)
                    .onKeyPress(.tab, phases: .down) { press in
                        if press.modifiers.contains(.shift) { outdent(id) } else { indent(id) }
                        return .handled
                    }
                    .strikethrough(!d.wrappedValue.include, color: Theme.mutedText)
                    .foregroundStyle(d.wrappedValue.include ? Theme.foreground : Theme.mutedText)
                badges(parsed)
            }
            Group {
                if isSub {
                    Button { outdent(id) } label: { Image(systemName: "arrow.left.to.line").font(.system(size: 12)) }
                        .help("Eigene Aufgabe (⇧⇥)").accessibilityLabel("Eigene Aufgabe")
                } else if canIndent {
                    Button { indent(id) } label: { Image(systemName: "arrow.right.to.line").font(.system(size: 12)) }
                        .help("Unteraufgabe der Aufgabe darüber (⇥)").accessibilityLabel("Unteraufgabe der Aufgabe darüber (⇥)")
                }
            }
            .buttonStyle(.plain).foregroundStyle(Theme.mutedText).padding(.top, 3)
            Button {
                withAnimation(Theme.snappy) {
                    for j in drafts.indices where drafts[j].parentID == id { drafts[j].parentID = nil }
                    drafts.removeAll { $0.id == id }
                }
            } label: {
                Image(systemName: "trash").font(.system(size: 12))
            }
            .buttonStyle(.plain).foregroundStyle(Theme.mutedText).padding(.top, 3).help("Entfernen")
        }
        .padding(isSub ? 8 : 10)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.muted.opacity(d.wrappedValue.include ? (isSub ? 0.35 : 0.55) : 0.2)))
        .padding(.leading, isSub ? 26 : 0)
    }

    @ViewBuilder private func badges(_ v: VoiceTask) -> some View {
        let showTitle = !v.title.isEmpty
        HStack(spacing: 5) {
            if showTitle {
                Label(v.title, systemImage: "checkmark.circle").font(.ui(11.5)).foregroundStyle(Theme.mutedText).lineLimit(1)
                    .help("So heißt die Aufgabe danach")
            }
            if let w = QuickAddPanel.when(v) { Badge(text: w, systemImage: "calendar") }
            if let p = v.priority { PriorityBadge(priority: p) }
            ForEach(v.people, id: \.self) { n in
                if case .known = PeopleMatch.match(n, in: store.data.people) {
                    Badge(text: n, systemImage: "person")
                } else {
                    Badge(text: n + " · neu", systemImage: "person.badge.plus")
                        .help("„\(n)“ steht nicht in deiner Personenliste. orguys fragt vor dem Hinzufügen nach.")
                }
            }
            ForEach(v.notes, id: \.self) { Badge(text: $0, systemImage: "clock") }
        }
    }

    // MARK: 4 · Categories

    private var categories: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            HStack {
                Text("In welche Kategorie kommt jede Aufgabe?").font(.ui(13)).foregroundStyle(Theme.mutedText)
                Spacer()
                categoryMenu(nil, label: "Alle in …")
            }
            list {
                ForEach($drafts) { $d in
                    if d.include && !d.text.trimmingCharacters(in: .whitespaces).isEmpty {
                        if parent(of: d) == nil { categoryRow($d) } else { subtaskRow(d) }
                    }
                }
            }
            HStack {
                Button("Zurück") { withAnimation(Theme.snappy) { step = .review } }.buttonStyle(OutlineButtonStyle())
                Spacer()
                let subs = chosen.filter { parent(of: $0) != nil }.count, tops = chosen.count - subs
                Button(unknownNames.isEmpty ? addTitle : "Weiter zu den Personen") {
                    if unknownNames.isEmpty { add() } else { withAnimation(Theme.snappy) { step = .people } }
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        }
    }

    private func categoryRow(_ d: Binding<Draft>) -> some View {
        let parsed = TypedTaskParser.parse(d.wrappedValue.text, knownPeople: store.data.people.map(\.name), projects: store.data.projects.map(\.name))
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(parsed.title.isEmpty ? d.wrappedValue.text : parsed.title).font(.ui(14, .medium)).lineLimit(1)
                if let w = QuickAddPanel.when(parsed) { Text(w).font(.ui(11.5)).foregroundStyle(Theme.mutedText) }
            }
            Spacer(minLength: 8)
            if creatingFor == d.wrappedValue.id {
                TextField("Neue Kategorie", text: $newName)
                    .textFieldStyle(.roundedBorder).frame(width: 170)
                    .onSubmit {
                        let n = newName.trimmingCharacters(in: .whitespaces)
                        if !n.isEmpty { d.wrappedValue.projectID = store.addCategory(name: n) }
                        creatingFor = nil; newName = ""
                    }
                    .onExitCommand { creatingFor = nil; newName = "" }
            } else {
                categoryMenu(d.wrappedValue.id, label: nil)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.muted.opacity(0.55)))
    }

    /// Subtasks go where their task goes.
    private func subtaskRow(_ d: Draft) -> some View {
        let parsed = TypedTaskParser.parse(d.text, knownPeople: store.data.people.map(\.name), projects: store.data.projects.map(\.name))
        return HStack(spacing: 8) {
            Image(systemName: "arrow.turn.down.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.mutedText)
            Text(parsed.title.isEmpty ? d.text : parsed.title).font(.ui(13)).lineLimit(1)
            if let w = QuickAddPanel.when(parsed) { Text(w).font(.ui(11.5)).foregroundStyle(Theme.mutedText) }
            Spacer()
            Text("Unteraufgabe").font(.ui(11.5)).foregroundStyle(Theme.mutedText)
        }
        .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 3)
    }

    // MARK: 5 · People (only when names were heard that are not in the list)

    /// Names in the chosen tasks that match nobody in the people list, each once.
    private var unknownNames: [String] {
        let names = chosen.flatMap {
            TypedTaskParser.parse($0.text, knownPeople: store.data.people.map(\.name), projects: store.data.projects.map(\.name)).people
        }
        return PeopleMatch.unknownNames(names, in: store.data.people)
    }

    private var addTitle: String {
        let subs = chosen.filter { parent(of: $0) != nil }.count, tops = chosen.count - subs
        return (tops == 1 ? "1 Aufgabe" : "\(tops) Aufgaben") + (subs == 0 ? "" : " + \(subs) Unteraufgabe\(subs == 1 ? "" : "n")") + " hinzufügen"
    }

    private func add() {
        // Only answers for names still unknown count; a choice must point at a person that still exists.
        let names = unknownNames
        let answers = nameChoices.filter { k, _ in names.contains { PeopleMatch.normalized($0) == k } }
        guard names.allSatisfy({ answers[PeopleMatch.normalized($0)] != nil }) else { return }
        store.addDictatedTasks(chosen.map { ($0.id, $0.text, $0.projectID, parent(of: $0)) }, names: answers)
        dismiss()
    }

    private var peopleStep: some View {
        let names = unknownNames
        let open = names.filter { nameChoices[PeopleMatch.normalized($0)] == nil }.count
        return VStack(alignment: .leading, spacing: Theme.m) {
            Text(names.count == 1 ? "Diesen Namen gibt es noch nicht in deiner Personenliste. Soll er hinzugefügt werden?"
                 : "Diese Namen gibt es noch nicht in deiner Personenliste. Soll jeder hinzugefügt werden?")
                .font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
            list {
                ForEach(names, id: \.self) { personRow($0) }
            }
            HStack {
                Button("Zurück") { withAnimation(Theme.snappy) { step = .categories } }.buttonStyle(OutlineButtonStyle())
                if open > 0 {
                    Text(open == 1 ? "Noch 1 Name offen" : "Noch \(open) Namen offen").font(.ui(12)).foregroundStyle(Theme.mutedText)
                }
                Spacer()
                Button(addTitle) { add() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(open > 0 || chosen.isEmpty)
            }
        }
    }

    private func personRow(_ name: String) -> some View {
        let key = PeopleMatch.normalized(name)
        let choice = nameChoices[key]
        let similar: Person? = {
            if case .unknown(let s?) = PeopleMatch.match(name, in: store.data.people) { return store.data.people.first { $0.id == s } }
            return nil
        }()
        func pick(_ c: NameChoice) { withAnimation(Theme.snappy) { nameChoices[key] = c } }
        func chip(_ title: String, _ icon: String, _ c: NameChoice) -> some View {
            let on = choice == c
            return Button { pick(c) } label: {
                Label(title, systemImage: icon).font(.ui(12.5, on ? .semibold : .medium)).lineLimit(1)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(Capsule().fill(on ? Theme.accent : Theme.background))
                    .foregroundStyle(on ? Theme.onAccent : Theme.foreground)
                    .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.border))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        let other: Person? = { if case .person(let id) = choice, id != similar?.id { return store.data.people.first { $0.id == id } }; return nil }()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "person.badge.plus").foregroundStyle(Theme.accent)
                Text(name).font(.ui(14.5, .semibold))
                if let similar { Text("Meintest du \(similar.name)?").font(.ui(12)).foregroundStyle(Theme.mutedText) }
                Spacer()
            }
            HStack(spacing: 6) {
                chip("Hinzufügen", "plus", .create)
                if let similar { chip("Ist \(similar.name)", "person.fill.checkmark", .person(similar.id)) }
                if !store.data.people.isEmpty {
                    Menu {
                        ForEach(store.data.people) { p in Button(p.name) { pick(.person(p.id)) } }
                    } label: {
                        Text(other.map { "Ist \($0.name)" } ?? "Andere Person …").font(.ui(12.5, other == nil ? .medium : .semibold))
                    }
                    .menuStyle(.button).fixedSize()
                }
                chip("Nicht hinzufügen", "xmark", .skip)
                    .help("Die Aufgabe bekommt keine Person; der Name bleibt in den Notizen stehen.")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.muted.opacity(0.55)))
    }

    /// Picker for one draft, or for all of them when `id` is nil.
    private func categoryMenu(_ id: UUID?, label: String?) -> some View {
        let current = id.flatMap { i in drafts.first { $0.id == i } }?.projectID
        let project = store.data.projects.first { $0.id == current }
        func set(_ p: UUID?) {
            for i in drafts.indices where (id == nil && drafts[i].parentID == nil) || drafts[i].id == id { drafts[i].projectID = p }
        }
        return Menu {
            ForEach(store.data.projects) { p in
                Button { set(p.id) } label: { Text(p.name) }
            }
            if !store.data.projects.isEmpty { Divider() }
            Button("Ohne Kategorie") { set(nil) }
            if let id {
                Button("Neue Kategorie …") { newName = ""; creatingFor = id }
            }
        } label: {
            HStack(spacing: 6) {
                if label == nil {
                    Circle().fill(project.map { Color(hex: $0.colorHex) } ?? Theme.mutedText.opacity(0.4)).frame(width: 8, height: 8)
                }
                Text(label ?? project?.name ?? "Ohne Kategorie").font(.ui(13, .medium)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.mutedText)
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(Theme.background))
            .overlay(Capsule().strokeBorder(Theme.border))
        }
        .menuStyle(.button).buttonStyle(.plain).fixedSize()
    }

    /// Scrolls when long; the snapshot renderer can't draw ScrollView content, so short lists render plain.
    private func list<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        let c = VStack(alignment: .leading, spacing: 6) { content() }
        return ViewThatFits(in: .vertical) {
            c
            ScrollView { c }
        }
        .frame(maxHeight: 470, alignment: .top)
    }
}
