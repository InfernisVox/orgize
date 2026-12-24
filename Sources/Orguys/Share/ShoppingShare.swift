import CryptoKit
import SwiftUI
import OrguysCore

/// The shared shopping list. Unlike a cooking session it outlives quitting orguys: the link works for 24 hours,
/// and at the next start orguys catches up on what the others ticked.
@MainActor @Observable
final class ShoppingShareSession {
    static let shared = ShoppingShareSession()
    enum Status: Equatable { case idle, starting, live, reconnecting, ended, failed(String) }
    private(set) var status: Status = .idle
    private(set) var link: URL?
    private(set) var pin: String?
    private(set) var pinExpires: Date?
    private(set) var people: [String] = []
    private(set) var startedAt: Date?
    var isRunning: Bool { status == .starting || status == .live || status == .reconnecting }

    /// Kept in the Keychain, since it holds the key to the list.
    private struct Saved: Codable { var server: URL; var id: String; var key: String; var started: Date }
    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private var saved: Saved?
    @ObservationIgnored private var key: SymmetricKey?
    @ObservationIgnored private var merge = ShoppingMerge()
    @ObservationIgnored private var next = 0
    @ObservationIgnored private var caughtUp = false
    /// Own changes not yet seen in the log (encrypted event → item). The log decides the order: while one of ours is
    /// still on its way, older changes of the same item are skipped.
    @ObservationIgnored private var own: [String: String] = [:]
    @ObservationIgnored private var outbox: [String] = []
    @ObservationIgnored private var sending = false
    @ObservationIgnored private var job: Task<Void, Never>?
    static let lifetime: TimeInterval = 24 * 3600
    /// Says whether there is anything to read: every Keychain read may ask the user.
    private static let flag = "share.list.active"
    private func forget() {
        Keychain.set(nil, for: "shopping_share", service: Keychain.shareService)
        UserDefaults.standard.removeObject(forKey: Self.flag)
    }

    func resume(store: AppStore) {
        self.store = store
        guard !store.isPreview, UserDefaults.standard.bool(forKey: Self.flag), let text = Keychain.get("shopping_share", service: Keychain.shareService),
              let s = try? JSONDecoder().decode(Saved.self, from: Data(text.utf8)) else { return }
        guard Date().timeIntervalSince(s.started) < Self.lifetime, s.server == store.data.share.server, let k = try? CookShareCrypto.key(s.key) else {
            forget()
            return
        }
        saved = s; key = k; startedAt = s.started
        link = CookShareCrypto.listLink(server: s.server, id: s.id, key: s.key)
        status = .reconnecting
        run()
    }

    func start(store: AppStore) async {
        self.store = store
        guard let server = store.data.share.server else { status = .failed(ShareHTTP.Failure.notConfigured.localizedDescription); return }
        if isRunning { await end() }
        reset(.starting)
        let s = Saved(server: server, id: CookShareCrypto.newSessionID(), key: CookShareCrypto.newKey(), started: Date())
        func rank(_ i: ShoppingItem) -> Int { Catalog.categories.firstIndex { $0.id == i.categoryID } ?? 99 }
        let items = Array(store.data.shopping.filter { !$0.done }.sorted { rank($0) < rank($1) }.prefix(ShoppingMerge.maxItems))
        do {
            let k = try CookShareCrypto.key(s.key)
            // Bought things stay private and out of the way; ticking them again adds them.
            let first = ShoppingEvent.list(items.map(SharedItem.init), by: myName)
            let blob = try CookShareCrypto.sealValue(first, key: k), pin = CookShareCrypto.newPIN()
            let (_, code) = try await ShareHTTP.send(try ShareHTTP.request(server, "/api/session", method: "POST",
                json: ["id": s.id, "blob": blob, "pin": pin, "create": true], secret: ShareHTTP.ownerSecret), server: server)
            guard code == 201 else { throw ShareHTTP.Failure.status(code) }
            merge.take(first); next = 1; caughtUp = true
            saved = s; key = k; startedAt = s.started
            self.pin = pin; pinExpires = Date().addingTimeInterval(CookShareCrypto.pinLifetime)
            link = CookShareCrypto.listLink(server: server, id: s.id, key: s.key)
            if !store.isPreview, let d = try? JSONEncoder().encode(s) { Keychain.set(String(decoding: d, as: UTF8.self), for: "shopping_share", service: Keychain.shareService); UserDefaults.standard.set(true, forKey: Self.flag) }
            status = .live
            if !store.isPreview { copyLink() }
            syncLocal()
            run()
        } catch { reset(.failed(error.localizedDescription)) }
    }

    func end() async {
        job?.cancel()
        if let s = saved, let r = try? ShareHTTP.request(s.server, "/api/session?id=\(s.id)", method: "DELETE", secret: ShareHTTP.ownerSecret) {
            let code = try? await ShareHTTP.send(r, server: s.server).1
            // Without confirmation the link may still work, so keep the session and say so.
            guard let code, code == 200 || code == 404 else {
                store?.toast = .init(text: "Nicht beendet: keine Verbindung zum Teil-Dienst.", undo: false)
                run(); return
            }
        }
        reset(.ended)
    }

    func renewPIN() async {
        guard let s = saved else { return }
        let p = CookShareCrypto.newPIN()
        guard let r = try? ShareHTTP.request(s.server, "/api/session", method: "POST", json: ["id": s.id, "pin": p, "renewPin": true], secret: ShareHTTP.ownerSecret),
              let (_, code) = try? await ShareHTTP.send(r, server: s.server) else { return }
        if code == 200 { pin = p; pinExpires = Date().addingTimeInterval(CookShareCrypto.pinLifetime) } else if code == 404 { reset(.ended) }
    }
    func copyLink() {
        guard let link else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(link.absoluteString, forType: .string)
    }

    /// Called after every change in orguys: sends what the others do not know yet.
    func syncLocal() {
        guard isRunning, caughtUp, let store, let key else { return }
        // A bought item the others never saw is not sent.
        let list = store.data.shopping.filter { !$0.done || merge.known[$0.id] != nil }
        for e in merge.changes(in: list, by: myName) { if let b = try? CookShareCrypto.sealValue(e, key: key) { outbox.append(b); own[b] = e.itemID ?? "" } }
        flush()
    }

    private var myName: String {
        let n = store?.data.share.displayName.trimmingCharacters(in: .whitespaces) ?? ""
        return n.isEmpty ? "orguys" : n
    }
    private func reset(_ s: Status) {
        job?.cancel(); job = nil
        if saved != nil { forget() }
        status = s; saved = nil; key = nil; link = nil; pin = nil; pinExpires = nil; startedAt = nil; people = []
        merge = ShoppingMerge(); next = 0; caughtUp = false; own = [:]; outbox = []
    }

    /// One after the other, so a tick and its undo arrive in order. What fails stays queued.
    private func flush() {
        guard !sending, let s = saved, !outbox.isEmpty else { return }
        sending = true
        Task {
            defer { sending = false }
            while let blob = outbox.first, saved?.id == s.id {
                guard let r = try? ShareHTTP.request(s.server, "/api/session", method: "POST", json: ["id": s.id, "blob": blob], secret: ShareHTTP.ownerSecret),
                      let (_, code) = try? await ShareHTTP.send(r, server: s.server) else { return }
                guard saved?.id == s.id else { return }
                if code == 404 { reset(.ended); return }
                if code >= 500 { return }
                if !outbox.isEmpty { outbox.removeFirst() }
                if code != 200 { own[blob] = nil; store?.toast = .init(text: "Eine Änderung konnte nicht geteilt werden (Fehler \(code)).", undo: false) }
            }
        }
    }

    private func run() {
        job?.cancel()
        job = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self, let s = self.saved else { return }
                do {
                    if !self.caughtUp { try await self.catchUp(s) }
                    guard self.saved != nil else { return }
                    self.status = .live
                    self.flush()
                    if try await self.stream(s) { self.reset(.ended); return }
                    failures = 0
                } catch is CancellationError { return } catch is NetworkPolicy.Blocked {
                    self.status = .reconnecting
                    try? await Task.sleep(for: .seconds(30))
                } catch {
                    if Task.isCancelled { return }
                    failures += 1
                    self.status = .reconnecting
                    try? await Task.sleep(for: .seconds(min(60, 1 << min(failures, 6))))
                }
            }
        }
    }

    private struct Page: Decodable { struct Event: Decodable { var index: Int; var blob: String }; var gone: Bool?; var events: [Event]; var next: Int }
    /// After a restart: the whole log first, then compare with the list here.
    private func catchUp(_ s: Saved) async throws {
        while true {
            let (d, code) = try await ShareHTTP.send(try ShareHTTP.request(s.server, "/api/session?id=\(s.id)&from=\(next)", secret: ShareHTTP.ownerSecret), server: s.server)
            guard code == 200 else { throw ShareHTTP.Failure.status(code) }
            let p = try JSONDecoder().decode(Page.self, from: d)
            if p.gone == true { reset(.ended); return }
            for e in p.events { take(e.blob) }
            next = max(next, p.next)
            if p.events.isEmpty { break }
        }
        caughtUp = true
        applyRemote()
        syncLocal()
    }

    private func stream(_ s: Saved) async throws -> Bool {
        try NetworkPolicy.check(.cookShare)
        let r = try ShareHTTP.request(s.server, "/api/stream?id=\(s.id)&from=\(next)", secret: ShareHTTP.ownerSecret)
        let (bytes, response) = try await ShareHTTP.session.bytes(for: r)
        guard let http = response as? HTTPURLResponse, ShareSettings.allows(http.url, server: s.server) else { throw ShareHTTP.Failure.blocked }
        guard http.statusCode == 200 else { throw ShareHTTP.Failure.status(http.statusCode) }
        var name = "", index: Int?
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.utf8.count <= ShareHTTP.maxLineBytes else { throw ShareHTTP.Failure.badResponse }
            if line.hasPrefix("event:") { name = line.dropFirst(6).trimmingCharacters(in: .whitespaces) }
            else if line.hasPrefix("id:") { index = Int(line.dropFirst(3).trimmingCharacters(in: .whitespaces)) }
            else if line.hasPrefix("data:") {
                defer { name = ""; index = nil }
                if name == "gone" { return true }
                if name == "error" { throw ShareHTTP.Failure.badResponse }
                guard let i = index, i >= next else { continue }
                next = i + 1
                if take(line.dropFirst(5).trimmingCharacters(in: .whitespaces)) { applyRemote() }
            }
        }
        return false
    }

    /// Returns true when someone else changed something.
    @discardableResult private func take(_ blob: String) -> Bool {
        if own.removeValue(forKey: blob) != nil { return false }
        guard let key, let e = try? CookShareCrypto.openValue(ShoppingEvent.self, blob, key: key) else { return false }
        if case .hello(let new, let old?) = e, let i = people.firstIndex(of: old), !people.contains(new) { people[i] = new }
        if !e.by.isEmpty, e.by != myName, !people.contains(e.by), people.count < 20 { people.append(e.by) }
        // Local changes still waiting are sent first, or an older event could overwrite them unseen.
        if caughtUp { syncLocal() }
        if let id = e.itemID, own.values.contains(where: { $0.caseInsensitiveCompare(id) == .orderedSame }) { return false }
        merge.take(e)
        return true
    }
    private func applyRemote() {
        guard let store else { return }
        let new = merge.apply(to: store.data.shopping)
        if new != store.data.shopping { store.mutate { $0.shopping = new } }
        syncLocal() // names the others typed get their emoji and category from here
    }

    #if DEBUG
    func previewSet(_ s: Status) { status = s; pin = "482913"; pinExpires = Date().addingTimeInterval(1500); people = ["Flinker Fuchs"]; startedAt = Date() }
    #endif
}

struct ShoppingShareBar: View {
    @Environment(AppStore.self) private var store
    @ViewState private var copied = false
    private var share: ShoppingShareSession { .shared }

    var body: some View {
        let running = share.isRunning
        VStack(alignment: .leading, spacing: Theme.m) {
            HStack(spacing: Theme.m) {
                if share.status == .live { Circle().fill(Theme.green).frame(width: 8, height: 8).frame(width: 22) }
                else if running { LoadingSpinner(size: 16).frame(width: 22) }
                else { Image(systemName: "person.2.wave.2").foregroundStyle(Theme.accent).frame(width: 22) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ui(14, .medium))
                    Text(detail).font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Theme.m)
                controls.fixedSize()
            }
            if running, share.link != nil || share.pin != nil {
                TimelineView(.periodic(from: .now, by: 5)) { c in
                    let left = max(0, (share.pinExpires ?? .distantPast).timeIntervalSince(c.date))
                    HStack(spacing: Theme.m) {
                        Image(systemName: "key.fill").font(.system(size: 13)).foregroundStyle(left > 0 ? Theme.green : Theme.mutedText).frame(width: 22)
                        if left > 0, let p = share.pin {
                            Text(CookShareCrypto.formatPIN(p)).font(.system(size: 20, weight: .semibold, design: .monospaced)).textSelection(.enabled)
                            Text("Passwort, gilt noch \(CookTogetherBar.remaining(left))").font(.ui(12)).foregroundStyle(Theme.mutedText)
                        } else { Text("Wer schon drin ist, bleibt dabei. Für weitere Personen ein neues Passwort erstellen.").font(.ui(12)).foregroundStyle(Theme.mutedText) }
                        Spacer()
                        Button { Task { await share.renewPIN() } } label: { Label("Neues Passwort", systemImage: "arrow.clockwise") }.buttonStyle(OutlineButtonStyle())
                    }
                }
            }
        }
        .padding(.horizontal, Theme.l).padding(.vertical, Theme.m)
        .background(RoundedRectangle(cornerRadius: 10).fill(running ? Theme.green.opacity(0.07) : Theme.fill.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(running ? Theme.green.opacity(0.35) : Theme.border))
        .animation(Theme.snappy, value: share.status)
    }
    private var title: String {
        switch share.status {
        case .live: "Geteilte Einkaufsliste · live"
        case .reconnecting: "Geteilte Einkaufsliste · verbinde neu …"
        case .failed: "Teilen hat nicht geklappt"
        case .ended: "Liste wird nicht mehr geteilt"
        default: "Gemeinsam einkaufen"
        }
    }
    private var detail: String {
        if share.isRunning {
            let who = share.people.isEmpty ? "Noch niemand dabei." : "Dabei: " + share.people.map { "\(ShareAvatar.emoji(for: $0)) \($0)" }.joined(separator: "  ")
            let until = share.startedAt.map { " Link gilt bis \(Fmt.weekdayDay.string(from: $0.addingTimeInterval(86_400))) \(Fmt.time.string(from: $0))." } ?? ""
            return (copied ? "Link kopiert. " : "") + who + until
        }
        if case .failed(let m) = share.status { return m }
        if store.data.share.server == nil { return "Einmal dein Vercel-Projekt einrichten, dann haken andere im Browser mit ab." }
        if !store.data.network.cookShare { return "Dafür braucht orguys Internet, nur zu deinem eigenen Vercel-Projekt und nur solange du teilst." }
        return "Link und Passwort verschicken: Alle sehen die Liste, haken ab und ergänzen. Ende-zu-Ende verschlüsselt."
    }
    @ViewBuilder private var controls: some View {
        HStack(spacing: Theme.s) {
            if share.isRunning {
                Button { share.copyLink(); flash() } label: { Label("Link kopieren", systemImage: "link") }.buttonStyle(OutlineButtonStyle())
                Button("Beenden") { Task { await share.end() } }.buttonStyle(OutlineButtonStyle()).disabled(share.status == .starting)
            } else if store.data.share.server == nil {
                Button("Einrichten") { store.settingsTab = .share; store.section = .settings }.buttonStyle(OutlineButtonStyle())
            } else if !store.data.network.cookShare {
                Button { store.setNetwork(.cookShare, true) } label: { Label("Internet erlauben", systemImage: "network") }.buttonStyle(OutlineButtonStyle())
            } else {
                Button { Task { await share.start(store: store); if share.isRunning { flash() } } } label: { Label("Liste teilen", systemImage: "link.badge.plus") }.buttonStyle(OutlineButtonStyle())
            }
        }
    }
    private func flash() { copied = true; Task { try? await Task.sleep(for: .seconds(4)); copied = false } }
}
