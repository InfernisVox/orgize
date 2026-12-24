import Charts
import SwiftUI
import OrguysCore

/// „Leistung“: what orguys itself draws, above all while it sits in the background.
struct PowerSettings: View {
    private let monitor = EnergyMonitor.shared
    @ViewState private var range = Range.day
    @ViewState private var showTable = false

    enum Range: Hashable {
        case hour, day
        var seconds: TimeInterval { self == .hour ? 3600 : 24 * 3600 }
        var slots: Int { self == .hour ? 30 : 48 }
    }

    // The question is the background, so it gets the accent; time in front is context in grey.
    fileprivate static let backgroundColor = Theme.accent
    fileprivate static let activeColor = Theme.mutedText.opacity(0.55)

    var body: some View {
        let now = monitor.history.samples.last?.end ?? Date()
        let slots = monitor.history.slots(range: range.seconds, count: range.slots, now: now)
        let since = now.addingTimeInterval(-range.seconds)
        let back = monitor.history.average(background: true, since: since)
        let front = monitor.history.average(background: false, since: since)
        let measured = monitor.history.samples.contains { $0.millijoules > 0 }
        VStack(alignment: .leading, spacing: Theme.l) {
            HStack(spacing: Theme.s) {
                stat("Im Hintergrund", back.map { Self.power($0.milliwatts, measured: measured, cpu: $0.cpuPercent) } ?? "–", back.map { "CPU \(Self.percent($0.cpuPercent))" })
                stat("Im Vordergrund", front.map { Self.power($0.milliwatts, measured: measured, cpu: $0.cpuPercent) } ?? "–", front.map { "CPU \(Self.percent($0.cpuPercent))" })
                stat("Arbeitsspeicher", monitor.memoryMB > 0 ? "\(Int(monitor.memoryMB)) MB" : "–", "gerade")
            }
            VStack(alignment: .leading, spacing: Theme.m) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(measured ? "Leistungsaufnahme" : "CPU-Last").font(.ui(15, .semibold))
                        Text(measured ? "Durchschnitt in Milliwatt" : "Durchschnitt in Prozent eines Kerns").font(.ui(13)).foregroundStyle(Theme.mutedText)
                    }
                    Spacer()
                    SegmentedTabs(items: [(Range.hour, "1 Stunde"), (Range.day, "24 Stunden")], selection: $range, fill: false).fixedSize()
                }
                if slots.contains(where: { $0.covered > 0 }) {
                    if measured {
                        HStack(spacing: Theme.l) { key("Hintergrund", Self.backgroundColor); key("Vordergrund", Self.activeColor) }
                    }
                    PowerChart(slots: slots, measured: measured, start: since, end: now)
                    Button { withAnimation(Theme.snappy) { showTable.toggle() } } label: {
                        Label(showTable ? "Werte ausblenden" : "Werte als Tabelle", systemImage: "tablecells").font(.ui(12.5))
                    }
                    .buttonStyle(.plain).foregroundStyle(Theme.mutedText)
                    if showTable { table(slots.filter { $0.covered > 0 }, measured: measured) }
                } else {
                    Text("Noch keine Messung. Der erste Wert erscheint nach etwa einer Minute.")
                        .font(.ui(13)).foregroundStyle(Theme.mutedText).frame(maxWidth: .infinity, minHeight: 180)
                }
            }
            .pageCard(padding: Theme.l)
            SettingsCard(title: "So spart orguys Energie") {
                VStack(alignment: .leading, spacing: Theme.s) {
                    line("Animationen und der 3D-Cluster stehen still, sobald das Fenster verdeckt ist oder eine andere App vorne liegt.")
                    line("Im Stromsparmodus von macOS bleiben sie ganz aus\(monitor.lowPower ? " (gerade aktiv)" : "").")
                    line("Kalender- und Erinnerungsabgleich warten auf Momente, in denen der Mac ohnehin wach ist.")
                    line("Gemessen wird einmal pro Minute mit dem Zähler, den macOS für jede App führt. Er umfasst den Prozessor, nicht Bildschirm und Grafik. Die Werte bleiben 24 Stunden auf diesem Mac.")
                }
                .padding(.vertical, Theme.m)
            }
        }
    }

    private func table(_ slots: [PowerHistory.Slot], measured: Bool) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: Theme.l, verticalSpacing: 5) {
            GridRow {
                Text("Zeit").gridColumnAlignment(.leading)
                if measured { Text("Hintergrund"); Text("Vordergrund") }
                Text("CPU")
            }
            .foregroundStyle(Theme.mutedText)
            ForEach(slots.reversed()) { s in
                GridRow {
                    Text(Self.time(s))
                    if measured { Text(Self.milliwatts(s.backgroundMW)); Text(Self.milliwatts(s.activeMW)) }
                    Text(Self.percent(s.cpuPercent))
                }
            }
        }
        .font(.ui(12.5)).monospacedDigit()
        .textSelection(.enabled)
    }

    // MARK: Pieces

    private func stat(_ title: String, _ value: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.ui(13)).foregroundStyle(Theme.mutedText)
            Text(value).font(.ui(22, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(detail ?? "keine Messung").font(.ui(12)).foregroundStyle(Theme.mutedText)
        }
        .pageCard(padding: Theme.l)
    }

    private func key(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(text).font(.ui(12.5)).foregroundStyle(Theme.mutedText)
        }
    }

    private func line(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.s) {
            Image(systemName: "leaf").font(.system(size: 11)).foregroundStyle(Theme.accent)
            Text(text).font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
        }
    }

    private static func power(_ mw: Double, measured: Bool, cpu: Double) -> String { measured ? milliwatts(mw) : percent(cpu) }
    static func milliwatts(_ v: Double) -> String {
        v >= 1000 ? (v / 1000).formatted(.number.precision(.fractionLength(1))) + " W"
            : v.formatted(.number.precision(.fractionLength(v < 10 ? 1 : 0))) + " mW"
    }
    static func percent(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(v < 10 ? 1 : 0))) + " %" }
    fileprivate static func time(_ s: PowerHistory.Slot) -> String {
        let f = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        return "\(s.start.formatted(f))–\(s.end.formatted(f))"
    }
}

/// The columns. Has its own state for the pointer, so moving the mouse redraws the chart only when it reaches
/// another column, and never the averages above it.
private struct PowerChart: View {
    let slots: [PowerHistory.Slot]
    let measured: Bool
    let start: Date
    let end: Date
    @ViewState private var picked: Date?

    var body: some View {
        let current = picked.flatMap { id in slots.first { $0.id == id } }
        // Columns end 2 pt before the next one: a gap in the surface colour, no outlines.
        return Chart {
            ForEach(slots.filter { $0.covered > 0 }) { s in
                let inset = s.length * 0.1
                let from = s.start.addingTimeInterval(inset), to = s.end.addingTimeInterval(-inset)
                if measured {
                    RectangleMark(xStart: .value("Von", from), xEnd: .value("Bis", to), yStart: .value("mW", 0), yEnd: .value("mW", s.backgroundMW))
                        .foregroundStyle(PowerSettings.backgroundColor).cornerRadius(2)
                    if s.activeMW > 0 {
                        RectangleMark(xStart: .value("Von", from), xEnd: .value("Bis", to), yStart: .value("mW", s.backgroundMW), yEnd: .value("mW", s.totalMW))
                            .foregroundStyle(PowerSettings.activeColor).cornerRadius(2)
                    }
                } else {
                    RectangleMark(xStart: .value("Von", from), xEnd: .value("Bis", to), yStart: .value("%", 0), yEnd: .value("%", s.cpuPercent))
                        .foregroundStyle(PowerSettings.backgroundColor).cornerRadius(2)
                }
            }
            if let p = current {
                RuleMark(x: .value("Zeit", p.start.addingTimeInterval(p.length / 2)))
                    .foregroundStyle(Theme.borderStrong).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) { tip(p, measured: measured) }
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: .automatic(includesZero: true))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { v in
                AxisValueLabel {
                    if let d = v.as(Date.self) {
                        Text(d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))).font(.ui(11)).foregroundStyle(Theme.mutedText).fixedSize()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.border)
                AxisValueLabel().font(.ui(11)).foregroundStyle(Theme.mutedText)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { g in
                Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                    if case .active(let p) = phase, let f = proxy.plotFrame {
                        let at: Date? = proxy.value(atX: p.x - g[f].origin.x)
                        let id = at.flatMap { d in slots.first { $0.start <= d && d < $0.end }?.id }
                        if id != picked { picked = id }
                    } else if picked != nil { picked = nil }
                }
            }
        }
        .frame(height: 210)
        .accessibilityLabel(measured ? "Leistungsaufnahme im Verlauf" : "CPU-Last im Verlauf")
    }

    private func tip(_ s: PowerHistory.Slot, measured: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(PowerSettings.time(s)).font(.ui(11)).foregroundStyle(Theme.mutedText)
            if s.covered <= 0 {
                Text("orguys lief nicht").font(.ui(12))
            } else if measured {
                if s.backgroundMW > 0 { Text("Hintergrund \(PowerSettings.milliwatts(s.backgroundMW))").font(.ui(12, .medium)) }
                if s.activeMW > 0 { Text("Vordergrund \(PowerSettings.milliwatts(s.activeMW))").font(.ui(12, .medium)) }
            }
            if s.covered > 0 { Text("CPU \(PowerSettings.percent(s.cpuPercent))").font(.ui(12)) }
        }
        .monospacedDigit()
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.fill))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
    }
}
