import SwiftUI
import WidgetKit
import OrgizeCore

// MARK: - Timeline

struct Entry: TimelineEntry {
    let date: Date
    let data: AppData?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), data: Self.preview) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), data: DataFile.load() ?? Self.preview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        let data = DataFile.load()
        // The app reloads the widgets on every change; refresh at least hourly and right after midnight.
        let midnight = Cal.add(days: 1, to: Cal.day(now))
        let hour = now.addingTimeInterval(3600)
        completion(Timeline(entries: [Entry(date: now, data: data)], policy: .after(min(midnight, hour))))
    }

    static var preview: AppData {
        var d = AppData()
        let today = Cal.day(Date())
        let ui = TaskItem(title: "UI Design", priority: .urgent, start: today, end: Cal.add(days: 6, to: today), isFocus: true)
        d.tasks = [
            ui,
            TaskItem(title: "Buttongrößen nach WCAG", parentID: ui.id, start: today, end: today),
            TaskItem(title: "Farb-Tokens", parentID: ui.id, start: today, end: Cal.add(days: 2, to: today)),
            TaskItem(title: "Design Review", kind: .review, priority: .high, start: Cal.add(days: 3, to: today), end: Cal.add(days: 3, to: today)),
        ]
        d.shopping = [ShoppingItem(name: "Milch", emoji: "🥛", categoryID: "milch"),
                      ShoppingItem(name: "Schrauben", emoji: "🔩", categoryID: "diy")]
        return d
    }
}

extension WidgetFamily {
    var size: WidgetSize {
        switch self {
        case .systemSmall: .small
        case .systemLarge, .systemExtraLarge: .large
        default: .medium
        }
    }
}

struct FocusEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry
    var body: some View {
        let id = entry.data.flatMap { Planner($0, now: entry.date).focus?.id }
        FocusWidgetContent(family: family.size, date: entry.date, data: entry.data)
            .widgetURL(URL(string: id.map { "orgize://task/\($0.uuidString)" } ?? "orgize://home"))
    }
}

struct WeekEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry
    var body: some View { WeekWidgetContent(family: family.size, date: entry.date, data: entry.data) }
}

struct ShoppingEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry
    var body: some View { ShoppingWidgetContent(family: family.size, data: entry.data).widgetURL(URL(string: "orgize://shopping")) }
}

struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.orgize.focus", provider: Provider()) { entry in
            FocusEntryView(entry: entry).environment(\.colorScheme, .dark).containerBackground(for: .widget) { WidgetBackdrop() }
        }
        .configurationDisplayName("Aktuelle Aufgabe")
        .description("Die wichtigste oder fokussierte Aufgabe mit ihren Subtasks.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.orgize.week", provider: Provider()) { entry in
            WeekEntryView(entry: entry).environment(\.colorScheme, .dark).containerBackground(for: .widget) { WidgetBackdrop() }
        }
        .configurationDisplayName("Diese Woche")
        .description("Alle Aufgaben, die für diese Woche getimeboxt sind.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct ShoppingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.orgize.shopping", provider: Provider()) { entry in
            ShoppingEntryView(entry: entry).environment(\.colorScheme, .dark).containerBackground(for: .widget) { WidgetBackdrop() }
        }
        .configurationDisplayName("Einkaufsliste")
        .description("Offene Einträge deiner Einkaufsliste.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct OrgizeWidgets: WidgetBundle {
    var body: some Widget {
        FocusWidget()
        WeekWidget()
        ShoppingWidget()
    }
}

/// Dark-only widget background: Orgize's green → black gradient, like the app window.
struct WidgetBackdrop: View {
    var body: some View {
        LinearGradient(stops: [.init(color: Color(hex: "#041A0B"), location: 0),
                               .init(color: Color(hex: "#020B05"), location: 0.4),
                               .init(color: Color(hex: "#050505"), location: 0.85)],
                       startPoint: .bottomLeading, endPoint: .topTrailing)
    }
}
