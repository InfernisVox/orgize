import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import OrguysCore

/// Start at login, through macOS' own list (Systemeinstellungen → Anmeldeobjekte).
@MainActor @Observable
final class LoginItem {
    static let shared = LoginItem()
    private(set) var status = SMAppService.mainApp.status
    private(set) var problem: String?
    var isOn: Bool { status == .enabled || status == .requiresApproval }
    var needsApproval: Bool { status == .requiresApproval }

    func refresh() { status = SMAppService.mainApp.status }
    func set(_ on: Bool) {
        problem = nil
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { problem = error.localizedDescription }
        refresh()
    }
}

/// Dated copies in the background, at the interval from the settings (off by default).
@MainActor
final class BackupService {
    static let shared = BackupService()
    private var timer: Timer?
    func start(store: AppStore) {
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak store] _ in
            MainActor.assumeIsolated { if let store { BackupService.shared.check(store) } }
        }
        timer?.tolerance = 120
        check(store)
    }
    func check(_ store: AppStore) {
        guard Backups.isDue(store.data.backup, last: Backups.list().first?.date) else { return }
        let data = store.data, keep = store.data.backup.keep
        Task.detached(priority: .utility) {
            do { try Backups.make(data, keep: keep) } catch { NSLog("orguys: backup failed: \(error)") }
        }
    }
}

/// Number of tasks due today or late, on the Dock icon.
extension Notification.Name { static let orguysDockBadge = Notification.Name("orguys.dockBadge") }

@MainActor
enum DockBadge {
    static var isOn: Bool { UserDefaults.standard.object(forKey: "dock.badge") as? Bool ?? false }
    static func update(_ store: AppStore) {
        let tile = NSApp.dockTile
        if tile.badgeLabel == "REC" { return } // the dictation shows that it is recording
        let n = isOn ? DayPlan.overdue(store.data).count + store.data.tasks.filter { t in
            !t.isDone && t.archivedAt == nil && t.isSomeday != true && t.kind != .phase && (t.interval.map { Cal.shared.isDateInToday($0.end) } ?? false)
        }.count : 0
        let label = n > 0 ? "\(n)" : nil
        if tile.badgeLabel != label { tile.badgeLabel = label }
    }
}

/// ⌥ Leertaste in every app. Carbon hot keys need no accessibility permission.
@MainActor
final class GlobalHotKey {
    static let shared = GlobalHotKey()
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private(set) var failed = false
    static var isOn: Bool { UserDefaults.standard.object(forKey: "hotkey.quickAdd") as? Bool ?? true }

    func apply() {
        if let ref { UnregisterEventHotKey(ref); self.ref = nil }
        failed = false
        guard Self.isOn else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { QuickEntryWindow.shared.toggle() } }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        let id = EventHotKeyID(signature: 0x4F524759, id: 1) // "ORGY"
        failed = RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), id, GetApplicationEventTarget(), 0, &ref) != noErr
    }
}

/// Quick entry floating above whatever app is in front.
@MainActor
final class QuickEntryWindow: NSObject, NSWindowDelegate {
    static let shared = QuickEntryWindow()
    private final class Panel: NSPanel { override var canBecomeKey: Bool { true } }
    private var panel: Panel?

    func toggle() {
        guard let store = AppDelegate.store else { return }
        if panel != nil { close(); return }
        // With the main window in front the field inside it does the same job.
        if NSApp.isActive, let w = NSApp.keyWindow, w.identifier?.rawValue.hasPrefix("main") == true { store.showQuickAdd.toggle(); return }
        let p = Panel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 130), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.appearance = NSAppearance(named: .darkAqua)
        p.isReleasedWhenClosed = false
        p.delegate = self
        p.contentView = NSHostingView(rootView: QuickAddPanel(onClose: { [weak self] in self?.close() })
            .environment(store).padding(20).foregroundStyle(Theme.foreground).tint(Theme.accent))
        p.setContentSize(p.contentView!.fittingSize)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let f = screen?.visibleFrame { p.setFrameOrigin(NSPoint(x: f.midX - p.frame.width / 2, y: f.maxY - f.height * 0.28)) }
        panel = p
        p.makeKeyAndOrderFront(nil)
    }
    func close() { let p = panel; panel = nil; p?.orderOut(nil) }
    func windowDidResignKey(_ notification: Notification) { close() }
}

// MARK: - Whole-data export and import

/// Everything in one .zip: data.json, recipe photos, receipts, attachments.
enum DataArchive {
    static let folders = ["images", "receipts", "attachments"]
    enum Failure: LocalizedError {
        case unreadable, tool
        var errorDescription: String? {
            switch self { case .unreadable: "Darin ist keine lesbare orguys-Datei."; case .tool: "Das Archiv ließ sich nicht verarbeiten." }
        }
    }
    private static func ditto(_ args: [String]) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = args
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Failure.tool }
    }
    private static func temp() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("orguys-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return u
    }
    static func export(_ data: AppData, to target: URL) throws {
        let fm = FileManager.default, dir = try temp(), out = dir.appendingPathComponent("orguys-Daten", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }
        try DataFile.save(data, to: out.appendingPathComponent("data.json"))
        for f in folders {
            let src = DataFile.folder.appendingPathComponent(f)
            if fm.fileExists(atPath: src.path) { try fm.copyItem(at: src, to: out.appendingPathComponent(f)) }
        }
        let zip = dir.appendingPathComponent("out.zip")
        try ditto(["-c", "-k", "--keepParent", out.path, zip.path])
        if fm.fileExists(atPath: target.path) { _ = try fm.replaceItemAt(target, withItemAt: zip) } else { try fm.moveItem(at: zip, to: target) }
    }
    /// Reads a .zip or .json. Files are only added, existing ones stay as they are.
    static func read(_ url: URL) throws -> AppData {
        let fm = FileManager.default
        if url.pathExtension.lowercased() == "json" {
            guard let d = DataFile.load(from: url) else { throw Failure.unreadable }
            return d
        }
        let dir = try temp(); defer { try? fm.removeItem(at: dir) }
        try ditto(["-x", "-k", url.path, dir.path])
        let root = [dir.appendingPathComponent("orguys-Daten"), dir].first { fm.fileExists(atPath: $0.appendingPathComponent("data.json").path) }
        guard let root, let d = DataFile.load(from: root.appendingPathComponent("data.json")) else { throw Failure.unreadable }
        for f in folders {
            let to = DataFile.folder.appendingPathComponent(f, isDirectory: true)
            let files = (try? fm.contentsOfDirectory(at: root.appendingPathComponent(f), includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])) ?? []
            if !files.isEmpty { try fm.createDirectory(at: to, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
            for file in files {
                let v = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                let target = to.appendingPathComponent(file.lastPathComponent)
                guard v?.isRegularFile == true, v?.isSymbolicLink != true, !fm.fileExists(atPath: target.path) else { continue }
                try fm.copyItem(at: file, to: target)
                DataFile.protect(target)
            }
        }
        return d
    }
}

// MARK: - Attachments

enum AttachmentFiles {
    static var folder: URL { DataFile.folder.appendingPathComponent("attachments", isDirectory: true) }
    static let maxBytes = 200 * 1024 * 1024
    static func url(_ a: Attachment) -> URL? {
        let n = a.file
        guard !n.isEmpty, !n.contains("/"), n != "..", n != "." else { return nil }
        return folder.appendingPathComponent(n)
    }
    /// Copies a file into the attachments folder.
    static func add(_ source: URL) throws -> Attachment {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let v = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard v.isRegularFile == true else { throw CocoaError(.fileReadUnsupportedScheme, userInfo: [NSLocalizedDescriptionKey: "Nur einzelne Dateien, keine Ordner."]) }
        guard (v.fileSize ?? 0) <= maxBytes else { throw CocoaError(.fileReadTooLarge, userInfo: [NSLocalizedDescriptionKey: "Die Datei ist größer als 200 MB."]) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let ext = source.pathExtension.filter { $0.isLetter || $0.isNumber }
        let name = UUID().uuidString + (ext.isEmpty ? "" : "." + ext)
        let target = folder.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: target)
        DataFile.protect(target)
        return Attachment(file: name, name: source.lastPathComponent)
    }
    /// Files no task, note or trashed note refers to go to the macOS trash (called when quitting).
    @MainActor static func trashUnused(_ d: AppData) {
        var used: Set<String> = []
        for t in d.tasks { used.formUnion((t.attachments ?? []).map(\.file)) }
        for n in d.notes { used.formUnion((n.attachments ?? []).map(\.file)) }
        for n in d.trashedNotes { used.formUnion((n.note.attachments ?? []).map(\.file)) }
        for id in removed where !used.contains(id) { try? FileManager.default.trashItem(at: folder.appendingPathComponent(id), resultingItemURL: nil) }
    }
    /// Files taken off something in this run.
    @MainActor static var removed: Set<String> = []
}

/// Row of files with add button; also takes dropped files.
struct AttachmentsView: View {
    let items: [Attachment]
    let change: ([Attachment]) -> Void
    @ViewState private var problem: String?
    @ViewState private var over = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 6) {
                ForEach(items) { a in chip(a) }
                Button { pick() } label: { Label("Datei", systemImage: "paperclip") }.buttonStyle(ChipStyle(on: false))
            }
            if let problem { Text(problem).font(.ui(12)).foregroundStyle(Theme.red) }
        }
        .padding(over ? 6 : 0)
        .background(RoundedRectangle(cornerRadius: 8).fill(over ? Theme.accentSoft : .clear))
        .dropDestination(for: URL.self) { urls, _ in add(urls.filter(\.isFileURL)); return true } isTargeted: { over = $0 }
        .animation(Theme.quick, value: over)
    }

    @ViewBuilder private func chip(_ a: Attachment) -> some View {
        let url = AttachmentFiles.url(a)
        Button { if let url { NSWorkspace.shared.open(url) } } label: {
            HStack(spacing: 6) {
                if a.isImage, let url, let img = NSImage(contentsOf: url) {
                    Image(nsImage: img).resizable().scaledToFill().frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 5))
                } else { Image(systemName: "doc") }
                Text(a.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: 150)
            }
        }
        .buttonStyle(ChipStyle(on: false))
        .help("Öffnen: \(a.name)")
        .contextMenu {
            if let url { Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
            Button("Entfernen", role: .destructive) { AttachmentFiles.removed.insert(a.file); change(items.filter { $0.id != a.id }) }
        }
    }
    private func pick() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false
        if p.runModal() == .OK { add(p.urls) }
    }
    private func add(_ urls: [URL]) {
        problem = nil
        var out = items
        for u in urls { do { out.append(try AttachmentFiles.add(u)) } catch { problem = error.localizedDescription } }
        if out.count != items.count { change(out) }
    }
}

// MARK: - Messages in the window

/// "Aufgabe gelöscht · Rückgängig", disappears by itself.
struct ToastView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        ZStack {
            if let t = store.toast {
                HStack(spacing: Theme.m) {
                    Text(t.text).font(.ui(14, .medium))
                    if t.undo {
                        Button("Rückgängig") { store.toast = nil; withAnimation(Theme.snappy) { store.undo() }; store.toast = nil }
                            .buttonStyle(.plain).font(.ui(14, .semibold)).foregroundStyle(Theme.accent)
                    }
                    Button { store.toast = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                        .buttonStyle(.plain).foregroundStyle(Theme.mutedText).accessibilityLabel("Hinweis schließen")
                }
                .padding(.horizontal, Theme.l).frame(height: 42)
                .glassPanel(radius: 12)
                .padding(.bottom, Theme.xl)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: t.id) {
                    try? await Task.sleep(for: .seconds(6))
                    if !Task.isCancelled, store.toast?.id == t.id { store.toast = nil }
                }
            }
        }
        .animation(.spring(duration: 0.3), value: store.toast)
    }
}

/// Unreadable data file or failed saving: stays until it is dealt with.
struct ProblemBanner: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if let e = store.saveError {
            row("Deine letzten Änderungen konnten nicht gespeichert werden: \(e)") {
                Button("Erneut versuchen") { store.saveNow() }.buttonStyle(OutlineButtonStyle(height: 28))
            }
        }
        if let p = store.dataProblem {
            row(p) {
                Button("Im Finder zeigen") { NSWorkspace.shared.open(DataFile.folder) }.buttonStyle(OutlineButtonStyle(height: 28))
                Button("OK") { store.dataProblem = nil }.buttonStyle(OutlineButtonStyle(height: 28))
            }
        }
    }
    private func row<A: View>(_ text: String, @ViewBuilder _ actions: () -> A) -> some View {
        HStack(spacing: Theme.m) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.red)
            Text(text).font(.ui(13)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.m)
            actions()
        }
        .padding(.horizontal, Theme.l).padding(.vertical, 10)
        .background(Theme.red.opacity(0.14))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.red.opacity(0.4)).frame(height: 1) }
    }
}
