import SwiftUI

public enum WidgetSize: Sendable { case small, medium, large }

// MARK: - Focus widget

public struct FocusWidgetContent: View {
    public let family: WidgetSize
    public let date: Date
    public let data: AppData?
    public init(family: WidgetSize, date: Date, data: AppData?) { self.family = family; self.date = date; self.data = data }

    public var body: some View {
        if let data = data {
            let planner = Planner(data, now: date)
            if let focus = planner.focus {
                content(focus, planner)
            } else {
                WidgetEmpty(text: "Keine offenen Aufgaben")
            }
        } else {
            WidgetEmpty(text: "Öffne Orgize, um zu starten")
        }
    }

    private func content(_ t: TaskItem, _ planner: Planner) -> some View {
        let accent = t.accent(in: planner)
        let kids = planner.kids(t.id)
        let progress = planner.progress(of: t.id)
        let maxKids = family == .small ? 2 : (family == .large ? 9 : 3)
        return VStack(alignment: .leading, spacing: family == .small ? 6 : 8) {
            HStack(spacing: 5) {
                Image(systemName: t.isFocus ? "star.fill" : "scope").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                Text(t.isFocus ? "FOKUS" : "JETZT").font(.system(size: 10, weight: .semibold)).tracking(0.5)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if t.priority >= .high {
                    Text(t.priority.short)
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .foregroundStyle(t.priority == .urgent ? Palette.beige : (Palette.priority[t.priority] ?? .orange))
                        .background(Capsule().fill((Palette.priority[t.priority] ?? .orange).opacity(t.priority == .urgent ? 1 : 0.15)))
                }
            }
            HStack(alignment: .top, spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 3)
                VStack(alignment: .leading, spacing: 3) {
                    Text(t.title.isEmpty ? "Ohne Titel" : t.title)
                        .font(.system(size: family == .small ? 14 : 16, weight: .semibold))
                        .lineLimit(family == .small ? 3 : 2)
                    if let i = t.interval {
                        Text(Fmt.due(i.end, now: date))
                            .font(.system(size: 11))
                            .foregroundStyle(i.end < Cal.day(date) ? .red : .secondary)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !kids.isEmpty {
                ProgressBar(done: progress.done, total: progress.total, color: accent)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(kids.prefix(maxKids)) { k in
                        HStack(spacing: 6) {
                            Image(systemName: k.isDone ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 11))
                                .foregroundStyle(k.isDone ? Color.green : .secondary)
                            Text(k.title.isEmpty ? "Ohne Titel" : k.title)
                                .font(.system(size: 11.5))
                                .strikethrough(k.isDone)
                                .foregroundStyle(k.isDone ? .secondary : .primary)
                                .lineLimit(1)
                        }
                    }
                    if kids.count > maxKids {
                        Text("+ \(kids.count - maxKids) weitere").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            if family != .small {
                HStack {
                    AvatarStack(t.people.compactMap(planner.person), size: 18)
                    Spacer()
                    if let blocker = planner.openBlockers(of: t.id).first {
                        Label("wartet auf \(blocker.title)", systemImage: "lock.fill")
                            .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
}

// MARK: - Week widget

public struct WeekWidgetContent: View {
    public let family: WidgetSize
    public let date: Date
    public let data: AppData?
    public init(family: WidgetSize, date: Date, data: AppData?) { self.family = family; self.date = date; self.data = data }

    public var body: some View {
        if let data = data {
            let planner = Planner(data, now: date)
            content(planner)
        } else {
            WidgetEmpty(text: "Öffne Orgize, um zu starten")
        }
    }

    private func content(_ planner: Planner) -> some View {
        let week = planner.thisWeek
        let open = week.filter { !$0.isDone }
        let limit = family == .large ? 9 : (family == .medium ? 4 : 3)
        let events = planner.events(on: date)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text("Diese Woche").font(.system(size: 13, weight: .semibold))
                Text("KW \(Cal.weekNumber(date))").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Text("\(week.count - open.count)/\(week.count)")
                    .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
            }
            if family != .small { WeekStrip(planner: planner, now: date) }
            if week.isEmpty {
                Spacer()
                Text("Nichts für diese Woche geplant").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(week.prefix(limit)) { t in
                        Link(destination: URL(string: "orgize://task/\(t.id.uuidString)")!) {
                            row(t, planner)
                        }
                    }
                }
                if week.count > limit {
                    Text("+ \(week.count - limit) weitere").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            if family == .large && !events.isEmpty {
                Divider()
                Text("Heute im Kalender").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(events.prefix(3)) { e in
                    HStack(spacing: 6) {
                        Circle().fill(Palette.appointment).frame(width: 6, height: 6)
                        Text(e.isAllDay ? "ganztägig" : Fmt.time.string(from: e.start))
                            .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.secondary)
                        Text(e.title).font(.system(size: 11.5)).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ t: TaskItem, _ planner: Planner) -> some View {
        let progress = planner.progress(of: t.id)
        return HStack(spacing: 7) {
            Image(systemName: t.isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 11))
                .foregroundStyle(t.isDone ? Color.green : .secondary)
            KindGlyph(kind: t.kind, color: t.accent(in: planner), size: 7)
            Text(t.title.isEmpty ? "Ohne Titel" : t.title)
                .font(.system(size: 12, weight: t.isFocus ? .semibold : .regular))
                .strikethrough(t.isDone)
                .foregroundStyle(t.isDone ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 2)
            if progress.total > 0 && family != .small {
                Text("\(progress.done)/\(progress.total)").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary)
            }
            if t.priority == .urgent { Image(systemName: "flame.fill").font(.system(size: 9)).foregroundStyle(.red) }
            if family != .small, let i = t.interval {
                Text(Fmt.weekdayDay.string(from: i.end)).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }
}

/// Mon–Sun strip with a dot per day that has timeboxed work.
public struct WeekStrip: View {
    let planner: Planner
    let now: Date
    public var body: some View {
        let w = Cal.week(containing: now)
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                let d = Cal.add(days: i, to: w.start)
                let isToday = Cal.shared.isDate(d, inSameDayAs: now)
                let load = planner.data.tasks.filter { t in
                    guard !t.isDone, let iv = t.interval else { return false }
                    return iv.start <= d && iv.end >= d
                }.count
                VStack(spacing: 3) {
                    Text(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][i])
                        .font(.system(size: 9, weight: isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? .primary : .secondary)
                    Capsule()
                        .fill(isToday ? Palette.today : (load > 0 ? Palette.level2 : Color.primary.opacity(0.08)))
                        .frame(height: 4)
                        .opacity(load > 0 || isToday ? 1 : 0.6)
                }
            }
        }
    }
}

// MARK: - Shared

public struct ProgressBar: View {
    let done: Int
    let total: Int
    let color: Color
    public var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(color).frame(width: total == 0 ? 0 : g.size.width * CGFloat(done) / CGFloat(total))
            }
        }
        .frame(height: 4)
    }
}

public struct WidgetEmpty: View {
    let text: String
    public var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "scope").font(.title2).foregroundStyle(.secondary)
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

public extension TaskItem {
    func accent(in planner: Planner) -> Color {
        Palette.color(kind: kind, depth: planner.depth(of: id), hasChildren: !planner.kids(id).isEmpty)
    }
}


// MARK: - Shopping widget

public struct ShoppingWidgetContent: View {
    public let family: WidgetSize
    public let data: AppData?
    public init(family: WidgetSize, data: AppData?) { self.family = family; self.data = data }

    public var body: some View {
        let open = (data?.shopping ?? []).filter { !$0.done }
        let limit = family == .large ? 12 : (family == .medium ? 6 : 4)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Einkaufsliste").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(open.count)").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
            }
            if open.isEmpty {
                Spacer()
                Text("Alles erledigt").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: family == .small ? 2 : 3)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                    ForEach(open.prefix(limit)) { item in
                        VStack(spacing: 2) {
                            Text(item.emoji).font(.system(size: family == .small ? 18 : 20))
                            Text(item.name).font(.system(size: 10, weight: .medium)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: "#E5484D").opacity(0.12)))
                    }
                }
                if open.count > limit {
                    Text("+ \(open.count - limit) weitere").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }
}
