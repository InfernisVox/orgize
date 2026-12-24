import SwiftUI
import OrguysCore

/// Island settings modelled on NotchNook, Boring Notch, Alcove and DynamicLake:
/// a small screen map to drag the island around, size sliders, what the wings and the open island show,
/// how it opens, which screen, and its look. Changes apply live.
struct IslandSettingsCards: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let s = store.data.island
        VStack(alignment: .leading, spacing: Theme.gutter) {
            SettingsCard(title: "Position", subtitle: "Ziehe die Island in der Skizze, oder direkt am Griff oben in der geöffneten Island.") {
                VStack(alignment: .leading, spacing: Theme.m) {
                    IslandScreenMap()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Theme.s)
                    SettingRow(title: "Platz", detail: s.placement == .top ? "Oben am Bildschirmrand, mittig sitzt sie über der Notch." : "Frei auf dem Bildschirm, als schwebende Pille.") {
                        SegmentedTabs(items: [(IslandSettings.Placement.top, "Oben angedockt"), (.floating, "Frei schwebend")],
                                      selection: bind(\.placement), fill: false).fixedSize()
                    }
                    if s.placement == .top {
                        SettingRow(title: "Seitlich verschieben", detail: s.centred ? "Mittig" : (s.topOffset < 0 ? "Nach links" : "Nach rechts")) {
                            HStack(spacing: Theme.s) {
                                ShadSlider(value: bind(\.topOffset), range: -1...1).frame(width: 200)
                                Button("Mitte") { store.updateIsland { $0.topOffset = 0 } }
                                    .buttonStyle(GhostButtonStyle()).disabled(s.centred)
                            }
                        }
                    }
                    SettingRow(title: "Bildschirm", detail: "Bei mehreren Bildschirmen.") {
                        Picker("", selection: bind(\.display)) {
                            Text("Mit Notch, sonst Hauptbildschirm").tag(IslandSettings.Display.automatic)
                            Text("Hauptbildschirm (Menüleiste)").tag(IslandSettings.Display.main)
                            Text("Eingebauter Bildschirm").tag(IslandSettings.Display.builtIn)
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                .padding(.vertical, Theme.m)
            }

            SettingsCard(title: "Größe", subtitle: "Auch direkt in der geöffneten Island: unten rechts an der Ecke ziehen.") {
                slider("Breite (geöffnet)", value: bind(\.width), range: IslandSettings.widthRange, step: 10, unit: "pt")
                slider("Höhe (geöffnet)", value: bind(\.height), range: IslandSettings.heightRange, step: 10, unit: "pt")
                slider("Flügel neben der Notch", value: bind(\.wingWidth), range: IslandSettings.wingRange, step: 2, unit: "pt",
                       detail: "Breite der kleinen Anzeigen links und rechts, wenn die Island zu ist.")
                slider("Ecken", value: bind(\.cornerRadius), range: IslandSettings.cornerRange, step: 1, unit: "pt")
            }

            SettingsCard(title: "Inhalt") {
                SettingRow(title: "Linker Flügel", detail: "Zu sehen, solange die Island geschlossen ist.") { wingPicker(bind(\.leftWing)) }
                SettingRow(title: "Rechter Flügel") { wingPicker(bind(\.rightWing)) }
                SettingRow(title: "Nächste Aufgaben", detail: "Alles für die nächsten 5 Tage (und Überfälliges), zum Abhaken und Öffnen. Die Liste lässt sich scrollen.") {
                    HStack(spacing: Theme.m) {
                        Toggle("", isOn: bind(\.showTasks)).toggleStyle(ShadSwitch()).labelsHidden()
                            .disabled(s.showTasks && !s.showNotes)
                    }
                }
                SettingRow(title: "Schnellnotizen", detail: "Vier Notizzettel, Wechsel am linken Rand. Kurzbefehle wie in Notion: „- “ Liste, „[] “ Checkbox, „1. “ Nummern, „-> “ Pfeil, „--- “ Linie.") {
                    Toggle("", isOn: bind(\.showNotes)).toggleStyle(ShadSwitch()).labelsHidden()
                        .disabled(s.showNotes && !s.showTasks)
                }
                SettingRow(title: "Nächster Termin", detail: "Zählt im rechten Flügel herunter. Geöffnet steht der Termin oben, bei Videokonferenzen mit „Beitreten“.") {
                    HStack(spacing: Theme.m) {
                        if s.showEvent {
                            Picker("", selection: bind(\.eventLead)) { ForEach(IslandSettings.leads, id: \.self) { Text($0 == 60 ? "ab 1 Std. vorher" : "ab \($0) Min. vorher").tag($0) } }
                                .labelsHidden().fixedSize()
                        }
                        Toggle("", isOn: bind(\.showEvent)).toggleStyle(ShadSwitch()).labelsHidden().accessibilityLabel("Nächster Termin")
                    }
                }
                SettingRow(title: "Musik", detail: "Was in Musik oder Spotify läuft, mit Pause und Weiter. macOS fragt beim ersten Mal, ob orguys die App steuern darf.") {
                    Toggle("", isOn: bind(\.showMusic)).toggleStyle(ShadSwitch()).labelsHidden()
                }
                SettingRow(title: "Ablage", detail: "Dateien auf die Island ziehen und später woanders wieder herausziehen. Die Dateien bleiben, wo sie sind.") {
                    Toggle("", isOn: bind(\.showShelf)).toggleStyle(ShadSwitch()).labelsHidden()
                }
                if s.showTasks && s.showNotes {
                    SettingRow(title: "Reihenfolge") {
                        SegmentedTabs(items: [(false, "Aufgaben links"), (true, "Notizen links")],
                                      selection: bind(\.notesFirst), fill: false).fixedSize()
                    }
                }
            }

            SettingsCard(title: "Verhalten und Aussehen") {
                SettingRow(title: "Öffnen", detail: s.trigger == .hover ? "Sobald der Zeiger darauf ruht." : "Erst bei einem Klick; Überfahren lässt sie zu.") {
                    SegmentedTabs(items: [(IslandSettings.Trigger.hover, "Beim Überfahren"), (.click, "Per Klick")],
                                  selection: bind(\.trigger), fill: false).fixedSize()
                }
                if s.trigger == .hover {
                    slider("Verzögerung", value: bind(\.hoverDelay), range: IslandSettings.delayRange, step: 0.05, unit: "s",
                           detail: "Verhindert versehentliches Aufklappen auf dem Weg zur Menüleiste.")
                }
                SettingRow(title: "Bei Vollbild ausblenden", detail: "Videos, Präsentationen und Vollbild-Apps bleiben frei.") {
                    Toggle("", isOn: bind(\.hideInFullscreen)).toggleStyle(ShadSwitch()).labelsHidden()
                }
                SettingRow(title: "Spürbares Feedback", detail: "Kurzes Klicken im Trackpad beim Öffnen.") {
                    Toggle("", isOn: bind(\.haptics)).toggleStyle(ShadSwitch()).labelsHidden()
                }
                SettingRow(title: "Aussehen", detail: "Schwarz verschmilzt mit der Notch, Glas lässt den Hintergrund durchscheinen, Verlauf zeigt geöffnet den grünen orguys-Verlauf.") {
                    SegmentedTabs(items: [(IslandSettings.Look.black, "Schwarz"), (.glass, "Glas"), (.gradient, "Verlauf")],
                                  selection: bind(\.look), fill: false).fixedSize()
                }
                if store.data.island.look == .gradient {
                    SettingRow(title: "Stärke des Verlaufs", detail: "Wie deutlich das Grün in der geöffneten Island zu sehen ist.") {
                        HStack(spacing: Theme.s) {
                            ShadSlider(value: bind(\.gradientStrength), range: IslandSettings.gradientRange).frame(width: 200)
                            Text("\(Int((store.data.island.gradientStrength * 100).rounded())) %")
                                .font(.ui(12)).monospacedDigit().foregroundStyle(Theme.mutedText)
                                .frame(width: 52, alignment: .trailing)
                        }
                    }
                }
                HStack {
                    Button("Island kurz öffnen") { IslandController.shared.peek() }.buttonStyle(OutlineButtonStyle())
                    Spacer()
                    Button("Position und Größe zurücksetzen") { store.updateIsland { $0.resetLayout() } }
                        .buttonStyle(GhostButtonStyle())
                }
                .padding(.vertical, Theme.m)
            }
        }
        .disabled(!store.data.islandEnabled)
        .opacity(store.data.islandEnabled ? 1 : 0.5)
    }

    private func bind<T>(_ key: WritableKeyPath<IslandSettings, T>) -> Binding<T> {
        Binding(get: { store.data.island[keyPath: key] }, set: { v in store.updateIsland { $0[keyPath: key] = v } })
    }

    private func wingPicker(_ value: Binding<IslandSettings.Wing>) -> some View {
        Picker("", selection: value) {
            Text("Offene Aufgaben").tag(IslandSettings.Wing.openCount)
            Text("Nächste Frist").tag(IslandSettings.Wing.nextDue)
            Text("Heute erledigt (Ring)").tag(IslandSettings.Wing.todayProgress)
            Text("Musik (läuft gerade)").tag(IslandSettings.Wing.music)
            Text("Nichts").tag(IslandSettings.Wing.none)
        }
        .labelsHidden().fixedSize()
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                        unit: String, detail: String? = nil) -> some View {
        SettingRow(title: title, detail: detail) {
            HStack(spacing: Theme.s) {
                ShadSlider(value: value, range: range, step: step).frame(width: 200)
                Text(unit == "s" ? String(format: "%.2f s", value.wrappedValue) : "\(Int(value.wrappedValue)) \(unit)")
                    .font(.ui(12)).monospacedDigit().foregroundStyle(Theme.mutedText)
                    .frame(width: 52, alignment: .trailing)
            }
        }
    }
}

/// A sketch of the screen (menu bar, notch) with the island at its place; drag it to move it.
/// Near the top edge it docks (and snaps to the notch in the middle), lower down it floats.
struct IslandScreenMap: View {
    @Environment(AppStore.self) private var store
    @ViewState private var drag: CGPoint?

    private let size = CGSize(width: 320, height: 200)
    private let screenWidth: CGFloat = 1512
    private var scale: CGFloat { size.width / screenWidth }

    var body: some View {
        let s = store.data.island
        let w = CGFloat(s.width) * scale, h = CGFloat(s.height) * scale
        let bar: CGFloat = 7
        let pos = drag ?? anchor(s, w: w, h: h, bar: bar)
        let docked = drag.map { $0.y < 14 } ?? (s.placement == .top)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10)
                .fill(LinearGradient(colors: [Color(hex: "#3B4C6B"), Color(hex: "#1E2433")], startPoint: .top, endPoint: .bottom))
            Rectangle().fill(Theme.beige.opacity(0.14)).frame(height: bar)
            // Notch
            UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3)
                .fill(.black).frame(width: 200 * scale * 1.3, height: bar)
                .offset(x: size.width / 2 - 200 * scale * 0.65)
            // Island (open size)
            Group {
                if docked {
                    UnevenRoundedRectangle(bottomLeadingRadius: CGFloat(s.cornerRadius) * scale * 1.6,
                                           bottomTrailingRadius: CGFloat(s.cornerRadius) * scale * 1.6)
                        .fill(Color.black)
                } else {
                    RoundedRectangle(cornerRadius: CGFloat(s.cornerRadius) * scale * 1.6).fill(Color.black)
                }
            }
            .overlay {
                VStack(spacing: 2.5) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(Theme.beige.opacity(i == 0 ? 0.5 : 0.25)).frame(width: w * (i == 0 ? 0.5 : 0.62), height: 2.5)
                    }
                }
                .padding(.top, docked ? bar : 0)
            }
            .shadow(color: .black.opacity(drag == nil ? 0.25 : 0.5), radius: drag == nil ? 3 : 8, y: 2)
            .frame(width: w, height: h)
            .offset(x: pos.x - w / 2, y: docked ? 0 : pos.y)
            .gesture(DragGesture(coordinateSpace: .named("map"))
                .onChanged { g in
                    var p = CGPoint(x: g.location.x, y: g.location.y - h / 2)
                    p.x = min(max(p.x, w / 2 + 2), size.width - w / 2 - 2)
                    p.y = min(max(p.y, 0), size.height - h - 2)
                    if p.y < 14 && abs(p.x - size.width / 2) < 10 { p.x = size.width / 2 }
                    drag = p
                }
                .onEnded { _ in commit() })
            .pointerStyle(.grabIdle)
            .animation(drag == nil ? .spring(response: 0.35, dampingFraction: 0.8) : nil, value: pos)
        }
        .frame(width: size.width, height: size.height)
        .coordinateSpace(.named("map"))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
        .help("Ziehen: oben andocken (Mitte = über der Notch) oder frei platzieren")
    }

    /// Island centre (x) and top (y) in map coordinates.
    private func anchor(_ s: IslandSettings, w: CGFloat, h: CGFloat, bar: CGFloat) -> CGPoint {
        switch s.placement {
        case .top:
            let maxShift = max(0, (size.width - w) / 2 - 2)
            return CGPoint(x: size.width / 2 + CGFloat(s.topOffset) * maxShift, y: 0)
        case .floating:
            // floatY is measured from the bottom of the visible area (AppKit), the map counts from the top.
            let usable = size.height - bar
            let x = CGFloat(s.floatX) * size.width
            let top = bar + (1 - CGFloat(s.floatY)) * usable
            return CGPoint(x: min(max(x, w / 2 + 2), size.width - w / 2 - 2), y: min(max(top, bar + 4), size.height - h - 2))
        }
    }

    private func commit() {
        guard let p = drag else { return }
        let s = store.data.island
        let w = CGFloat(s.width) * scale
        let bar: CGFloat = 7
        store.updateIsland { i in
            if p.y < 14 {
                i.placement = .top
                let maxShift = max(1, (size.width - w) / 2 - 2)
                i.topOffset = abs(p.x - size.width / 2) < 0.5 ? 0 : Double((p.x - size.width / 2) / maxShift)
            } else {
                i.placement = .floating
                i.floatX = Double(p.x / size.width)
                i.floatY = Double(1 - (p.y - bar) / (size.height - bar))
            }
        }
        drag = nil
    }
}
