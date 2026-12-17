import OrgizeCore
import SwiftUI

struct VoiceTasksRequest: Identifiable {
    let id = UUID()
    var text = ""
}

/// Speak (or type) several tasks at once → check and edit the list → pick a category for each → add.
struct VoiceTasksSheet: View {
    enum Step { case speak, thinking, review, categories }
    struct Draft: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var include = true
        var projectID: UUID?
    }

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @ViewState private var recorder = DictationRecorder()
    @ViewState private var text: String
    @ViewState private var step: Step
    @ViewState private var drafts: [Draft]
    @ViewState private var creatingFor: UUID?
    @ViewState private var newName = ""
    @FocusState private var focusedDraft: UUID?
    private let autoStart: Bool

    init(request: VoiceTasksRequest, step: Step = .speak, drafts: [Draft] = []) {
        _text = ViewState(wrappedValue: request.text)
        _step = ViewState(wrappedValue: step)
        _drafts = ViewState(wrappedValue: drafts)
        autoStart = request.text.trimmingCharacters(in: .whitespaces).isEmpty && step == .speak
    }

    private var chosen: [Draft] { drafts.filter { $0.include && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.l) {
            header
            switch step {
            case .speak: speak
            case .thinking: thinking
            case .review: review
            case .categories: categories
            }
        }
        .padding(22)
        .frame(width: 580)
        .frame(minHeight: 380, alignment: .top)
        .task { if autoStart { await recorder.start() } }
        .onDisappear { Task { await recorder.cancel() } }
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
        }
    }

    private var stepIndex: Int {
        switch step { case .speak, .thinking: 0; case .review: 1; case .categories: 2 }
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
                Button("Abbrechen") { dismiss() }.buttonStyle(OutlineButtonStyle())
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
                    await recorder.start()
                }
            }
        } label: {
            ZStack {
                Circle().fill((on ? Color.red : Theme.accent).opacity(0.18))
                    .scaleEffect(on ? 1 + recorder.level * 0.45 : 1)
                    .animation(.easeOut(duration: 0.12), value: recorder.level)
                Circle().fill(on ? Color.red : Theme.accent).padding(8)
                Image(systemName: on ? "stop.fill" : "mic.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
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
        drafts = items.map { i in
            let parsed = TypedTaskParser.parse(i.text, knownPeople: store.data.people.map(\.name), projects: projects.map(\.name))
            let name = i.category ?? parsed.projectName
            return Draft(text: i.text, projectID: name.flatMap { n in projects.first { $0.name.caseInsensitiveCompare(n) == .orderedSame }?.id })
        }
        withAnimation(Theme.snappy) { step = .review }
    }

    // MARK: 2 · Thinking

    private var thinking: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text("\(DictationSplitter.engine ?? "Orgize") teilt das Diktat in Aufgaben auf …")
                .font(.ui(13.5)).foregroundStyle(Theme.mutedText)
            Text(text).font(.ui(12.5)).foregroundStyle(Theme.mutedText.opacity(0.8)).lineLimit(3).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.top, 50)
    }

    // MARK: 3 · Review

    private var review: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            Text(drafts.isEmpty ? "Keine Aufgabe erkannt. Füge selbst eine hinzu oder sprich noch einmal."
                 : "\(drafts.count == 1 ? "1 Aufgabe" : "\(drafts.count) Aufgaben") erkannt. Abwählen, was nicht rein soll, Text direkt ändern.")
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
        return HStack(alignment: .top, spacing: 10) {
            Button { d.wrappedValue.include.toggle() } label: {
                Image(systemName: d.wrappedValue.include ? "checkmark.square.fill" : "square")
                    .font(.system(size: 17)).foregroundStyle(d.wrappedValue.include ? Theme.accent : Theme.mutedText)
            }
            .buttonStyle(.plain).padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                TextField("Aufgabe", text: d.text)
                    .textFieldStyle(.plain).font(.ui(14.5, .medium))
                    .focused($focusedDraft, equals: d.wrappedValue.id)
                    .strikethrough(!d.wrappedValue.include, color: Theme.mutedText)
                    .foregroundStyle(d.wrappedValue.include ? Theme.foreground : Theme.mutedText)
                badges(parsed)
            }
            Button { drafts.removeAll { $0.id == d.wrappedValue.id } } label: {
                Image(systemName: "trash").font(.system(size: 12))
            }
            .buttonStyle(.plain).foregroundStyle(Theme.mutedText).padding(.top, 3).help("Entfernen")
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.muted.opacity(d.wrappedValue.include ? 0.55 : 0.25)))
    }

    @ViewBuilder private func badges(_ v: VoiceTask) -> some View {
        let showTitle = !v.title.isEmpty
        HStack(spacing: 5) {
            if showTitle {
                Label(v.title, systemImage: "arrow.turn.down.right").font(.ui(11.5)).foregroundStyle(Theme.mutedText).lineLimit(1)
                    .help("So heißt die Aufgabe danach")
            }
            if let w = QuickAddPanel.when(v) { Badge(text: w, systemImage: "calendar") }
            if let p = v.priority { PriorityBadge(priority: p) }
            ForEach(v.people, id: \.self) { Badge(text: $0, systemImage: "person") }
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
                    if d.include && !d.text.trimmingCharacters(in: .whitespaces).isEmpty { categoryRow($d) }
                }
            }
            HStack {
                Button("Zurück") { withAnimation(Theme.snappy) { step = .review } }.buttonStyle(OutlineButtonStyle())
                Spacer()
                Button(chosen.count == 1 ? "Aufgabe hinzufügen" : "\(chosen.count) Aufgaben hinzufügen") {
                    store.addDictatedTasks(chosen.map { ($0.text, $0.projectID) })
                    dismiss()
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

    /// Picker for one draft, or for all of them when `id` is nil.
    private func categoryMenu(_ id: UUID?, label: String?) -> some View {
        let current = id.flatMap { i in drafts.first { $0.id == i } }?.projectID
        let project = store.data.projects.first { $0.id == current }
        func set(_ p: UUID?) {
            for i in drafts.indices where id == nil || drafts[i].id == id { drafts[i].projectID = p }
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
        .frame(maxHeight: 360, alignment: .top)
    }
}
