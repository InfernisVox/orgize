import SwiftUI
import OrguysCore

/// Files put down on the island for a moment. Only the paths are kept; the files stay where they are.
@MainActor @Observable
final class IslandShelf {
    static let shared = IslandShelf()
    static let limit = 20
    private static let key = "island.shelf"
    private(set) var files: [URL] = []

    private init() {
        let paths = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
        files = paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }
    func add(_ urls: [URL]) {
        for u in urls where u.isFileURL && !files.contains(u) && files.count < Self.limit { files.append(u) }
        save()
    }
    func remove(_ u: URL) { files.removeAll { $0 == u }; save() }
    func clear() { files = []; save() }
    private func save() { UserDefaults.standard.set(files.map(\.path), forKey: Self.key) }
}

struct IslandShelfRow: View {
    let over: Bool
    private var shelf: IslandShelf { .shared }
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray.full").font(.system(size: 12)).foregroundStyle(Theme.beige.opacity(0.55))
            if shelf.files.isEmpty { Text("Hier ablegen").font(.system(size: 12)).foregroundStyle(Theme.beige.opacity(0.7)) }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(shelf.files, id: \.self) { u in
                        HStack(spacing: 5) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 18, height: 18)
                            Text(u.lastPathComponent).font(.system(size: 11.5)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 120)
                            Button { shelf.remove(u) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).frame(width: 14, height: 18).contentShape(Rectangle()) }
                                .buttonStyle(.plain).foregroundStyle(Theme.beige.opacity(0.5)).accessibilityLabel("\(u.lastPathComponent) aus der Ablage nehmen")
                        }
                        .padding(.horizontal, 7).frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.beige.opacity(0.1)))
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { NSWorkspace.shared.open(u) }
                        .onDrag { NSItemProvider(contentsOf: u) ?? NSItemProvider() }
                        .help("Herausziehen, doppelt klicken zum Öffnen")
                    }
                }
            }
            .scrollIndicators(.never)
            if !shelf.files.isEmpty {
                Button("Leeren") { shelf.clear() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Theme.beige.opacity(0.6))
            }
        }
        .padding(.horizontal, 8).frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.beige.opacity(over ? 0.16 : 0.06)))
    }
}

/// Running focus round and cooking timers.
struct IslandTimers: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let focus = FocusTimer.shared, cook = CookTimers.shared.items
        if focus.isActive || !cook.isEmpty {
            HStack(spacing: 12) {
                if focus.isActive {
                    Image(systemName: "timer").foregroundStyle(Theme.lime)
                    Text(store.task(focus.taskID)?.title ?? "Fokus").font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    FocusTimerControls().fixedSize()
                }
                ForEach(cook.prefix(focus.isActive ? 1 : 3)) { t in
                    HStack(spacing: 5) {
                        Image(systemName: t.rang ? "bell.fill" : "frying.pan").foregroundStyle(t.rang ? Theme.lime : Theme.beige.opacity(0.6))
                        Text(t.title).lineLimit(1).frame(maxWidth: 110)
                        if t.rang { Text("fertig") } else {
                            TimelineView(.periodic(from: .now, by: 1)) { c in Text(clockText(max(0, t.end.timeIntervalSince(c.date)))).monospacedDigit() }
                        }
                        Button { CookTimers.shared.remove(t.id) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                            .buttonStyle(.plain).accessibilityLabel("Timer entfernen")
                    }
                    .font(.system(size: 12))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.beige.opacity(0.06)))
        }
    }
}

/// Takes files dropped on the island; hovering with files opens it.
struct ShelfDrop: ViewModifier {
    let on: Bool
    @Binding var over: Bool
    let changed: (Bool) -> Void
    func body(content: Content) -> some View {
        if on {
            content.dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                IslandShelf.shared.add(files)
                return !files.isEmpty
            } isTargeted: { over = $0; changed($0) }
        } else { content }
    }
}
