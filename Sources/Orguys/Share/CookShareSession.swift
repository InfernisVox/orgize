import AppKit
import CryptoKit
import Foundation
import OrguysCore

/// The second (and only other) network access orguys makes: to the user's own relay for „Gemeinsam kochen“.
/// Only while a session is running, only to the one configured address, HTTPS + TLS 1.2+, no redirects,
/// no cookies, no cache. Everything sent is end-to-end encrypted except the session id and the owner secret.
/// Copies secrets so clipboard managers skip them (nspasteboard.org markers) and clears them again
/// after a while, unless something else was copied in the meantime.
@MainActor
enum SecretClipboard {
    static func copy(_ text: String, clearAfter seconds: Double) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
                         NSPasteboard.PasteboardType("org.nspasteboard.TransientType")], owner: nil)
        pb.setString(text, forType: .string)
        pb.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        pb.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        let count = pb.changeCount
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            if pb.changeCount == count { pb.clearContents() }
        }
    }
}

enum ShareHTTP {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 40
        c.timeoutIntervalForResource = 120
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCredentialStorage = nil
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.tlsMinimumSupportedProtocolVersion = .TLSv12
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: NoRedirects.shared, delegateQueue: nil)
    }()

    static let maxResponseBytes = 1024 * 1024
    static let maxLineBytes = 200 * 1024

    enum Failure: LocalizedError {
        case notConfigured, blocked, status(Int), badResponse
        var errorDescription: String? {
            switch self {
            case .notConfigured: "Zuerst in den Einstellungen unter „Teilen“ die Adresse deines Vercel-Projekts eintragen."
            case .blocked: "Anfrage an eine andere Adresse blockiert."
            case .status(401): "Der geheime Schlüssel passt nicht zu deinem Vercel-Projekt."
            case .status(503): "In Vercel fehlt die Variable ORGIZE_SHARE_SECRET."
            case .status(let s): "Der Teil-Dienst antwortet mit Fehler \(s)."
            case .badResponse: "Unerwartete Antwort vom Teil-Dienst."
            }
        }
    }

    static func request(_ server: URL, _ path: String, method: String = "GET", json: [String: Any]? = nil,
                        secret: String? = nil) throws -> URLRequest {
        guard let url = URL(string: server.absoluteString + path), ShareSettings.allows(url, server: server) else { throw Failure.blocked }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.httpShouldHandleCookies = false
        if let json {
            r.httpBody = try JSONSerialization.data(withJSONObject: json)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let secret { r.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization") }
        return r
    }

    static func send(_ r: URLRequest, server: URL) async throws -> (Data, Int) {
        try NetworkPolicy.check(.cookShare)
        guard ShareSettings.allows(r.url, server: server) else { throw Failure.blocked }
        let (data, response) = try await session.data(for: r)
        guard let http = response as? HTTPURLResponse, ShareSettings.allows(http.url, server: server),
              data.count <= maxResponseBytes else { throw Failure.badResponse }
        return (data, http.statusCode)
    }

    static var ownerSecret: String {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["ORGIZE_SHARE_SECRET_DEBUG"] { return s } // self-test only
        #endif
        if let s = Keychain.get("share_secret", service: Keychain.shareService) { return s }
        let s = CookShareCrypto.newOwnerSecret()
        Keychain.set(s, for: "share_secret", service: Keychain.shareService)
        return s
    }

    static func renewOwnerSecret() { Keychain.set(CookShareCrypto.newOwnerSecret(), for: "share_secret", service: Keychain.shareService) }

    struct Health: Decodable {
        var service: String?
        var version: Int?
        var storage: String?
        var storageKind: String?
        var storageError: String?
        var secret: String?
        var owner: Bool?
        var ok: Bool?
    }

    /// Asks the relay's /api/health what is set up (with the owner secret, so it also says whether that matches)
    /// and turns the answer into one clear sentence. Creates nothing.
    static func check(server: URL) async -> (ok: Bool, message: String) {
        let data: Data, code: Int
        do {
            (data, code) = try await send(try request(server, "/api/health", secret: ownerSecret), server: server)
        } catch let e as URLError {
            switch e.code {
            case .cannotFindHost, .dnsLookupFailed: return (false, "Adresse nicht gefunden. Stimmt sie? In Vercel unter Domains steht die richtige.")
            case .notConnectedToInternet: return (false, "Keine Internetverbindung.")
            case .timedOut: return (false, "Keine Antwort (Zeitüberschreitung).")
            case .serverCertificateUntrusted, .secureConnectionFailed: return (false, "Sichere Verbindung fehlgeschlagen (Zertifikat).")
            default: return (false, "Nicht erreichbar: \(e.localizedDescription)")
            }
        } catch {
            return (false, (error as? Failure)?.errorDescription ?? error.localizedDescription)
        }
        if (300..<400).contains(code) || code == 401 || code == 403 {
            return (false, "Vercel lässt orguys nicht durch. Nimm die Production-Adresse (….vercel.app ohne Zufallsteil) oder schalte unter Settings → Deployment Protection den Schutz aus.")
        }
        if code == 404 {
            return (false, "Unter dieser Adresse läuft kein aktuelles orgize-share. Neu deployen oder Adresse prüfen.")
        }
        guard code == 200, let h = try? JSONDecoder().decode(Health.self, from: data), ["orgize-share", "orguys-share"].contains(h.service) else {
            return (false, "Unter dieser Adresse antwortet etwas anderes (Fehler \(code)).")
        }
        switch h.storage {
        case "missing": return (false, "Speicher fehlt: In Vercel unter Storage „Upstash for Redis“ (oder Redis) mit dem Projekt verbinden, dann neu deployen.")
        case "error": return (false, "Speicher antwortet nicht\(h.storageError.map { ": \($0)" } ?? ""). In Vercel unter Storage die Verbindung prüfen.")
        default: break
        }
        switch h.secret {
        case "missing": return (false, "In Vercel fehlt ORGIZE_SHARE_SECRET: oben „Kopieren“, unter Settings → Environment Variables eintragen, dann neu deployen.")
        case "too-short": return (false, "ORGIZE_SHARE_SECRET in Vercel ist zu kurz. Den Schlüssel von oben kopieren und ersetzen, dann neu deployen.")
        default: break
        }
        if h.owner == false {
            return (false, "Der Schlüssel in Vercel passt nicht zu diesem Mac. Oben „Kopieren“, in Vercel ersetzen, dann neu deployen.")
        }
        return (true, "Alles bereit: Adresse erreichbar, Speicher verbunden (\(h.storageKind == "redis" ? "Redis" : h.storageKind == "memory" ? "Test-Speicher" : "Upstash")), Schlüssel passt.")
    }
}

/// One running „Gemeinsam kochen“ session (at most one at a time).
@MainActor @Observable
final class CookShareSession {
    enum Status: Equatable { case idle, starting, live, reconnecting, ended, failed(String) }

    private(set) var status: Status = .idle
    private(set) var recipeID: UUID?
    private(set) var link: URL?
    private(set) var people: [String] = []
    /// Who ticked which step in this session (step index → name), for the stamp on the step.
    private(set) var doneBy: [Int: String] = [:]
    /// Name used in this session: the one from the settings, or a random "Flinker Fuchs".
    private(set) var sessionName = ""
    private(set) var startedAt: Date?
    /// The 6-digit password friends need to join, and until when it works.
    private(set) var pin: String?
    private(set) var pinExpires: Date?
    var pinValid: Bool { pinExpires.map { $0 > Date() } ?? false }
    /// Servings changed by a friend; the cook view follows `servingsVersion`.
    private(set) var remoteServings: Int?
    /// Friends can switch the recipe to English on the page (it was sent with an English version).
    private(set) var hasEnglish = false
    private(set) var servingsVersion = 0

    private let store: AppStore
    private var server: URL?
    private var id = ""
    private var key: SymmetricKey?
    private var next = 0
    private var listenTask: Task<Void, Never>?
    private var ownBlobs: Set<String> = []
    /// Name → the sign-ins (token hashes) their browsers announced, to remove them on the server.
    private var refs: [String: Set<String>] = [:]
    /// Removed in this session: events still under that name don't bring them back into the list.
    private var removed: Set<String> = []

    init(store: AppStore) {
        self.store = store
        // Timers started, stopped or confirmed here go to everyone who cooks along.
        CookTimers.shared.onChange = { [weak self] t, running in self?.sendTimer(t, running: running) }
    }

    var isRunning: Bool { status == .starting || status == .live || status == .reconnecting }
    func isSharing(_ recipeID: UUID) -> Bool { isRunning && self.recipeID == recipeID }

    /// `shared`: what friends get, e.g. with an English version; nil = the recipe as it is in orguys.
    func start(recipe: Recipe, servings: Int, shared: SharedRecipe? = nil) async {
        if isRunning { await end() }
        guard let server = store.data.share.server else { status = .failed(ShareHTTP.Failure.notConfigured.localizedDescription); return }
        status = .starting
        recipeID = recipe.id; people = []; doneBy = [:]; next = 0; ownBlobs = []; remoteServings = nil; refs = [:]; removed = []
        let own = store.data.share.displayName.trimmingCharacters(in: .whitespaces)
        sessionName = own.isEmpty ? ShareAvatar.randomName() : own
        let id = CookShareCrypto.newSessionID()
        let keyText = CookShareCrypto.newKey()
        do {
            let key = try CookShareCrypto.key(keyText)
            let content = shared ?? Self.shared(recipe)
            hasEnglish = content.en != nil
            let blob = try CookShareCrypto.seal(.recipe(content, done: recipe.steps.map(\.done), by: myName), key: key)
            let pin = CookShareCrypto.newPIN()
            let (_, code) = try await ShareHTTP.send(try ShareHTTP.request(server, "/api/session", method: "POST",
                json: ["id": id, "blob": blob, "pin": pin, "create": true], secret: ShareHTTP.ownerSecret), server: server)
            guard code == 201 else { throw ShareHTTP.Failure.status(code) }
            self.pin = pin
            pinExpires = Date().addingTimeInterval(CookShareCrypto.pinLifetime)
            self.server = server; self.id = id; self.key = key
            ownBlobs.insert(blob)
            link = CookShareCrypto.link(server: server, id: id, key: keyText)
            startedAt = Date()
            status = .live
            if servings != recipe.servings { send(.servings(servings, by: myName)) }
            for t in CookTimers.shared.items where !t.rang { sendTimer(t, running: true) }
            copyLink()
            listen()
        } catch {
            status = .failed(error.localizedDescription)
            recipeID = nil
        }
    }

    /// A fresh 30-minute password for latecomers (also unlocks after too many wrong tries).
    func renewPIN() async {
        guard isRunning, let server else { return }
        let pin = CookShareCrypto.newPIN()
        guard let r = try? ShareHTTP.request(server, "/api/session", method: "POST",
                                             json: ["id": id, "pin": pin, "renewPin": true], secret: ShareHTTP.ownerSecret),
              let (_, code) = try? await ShareHTTP.send(r, server: server) else { return }
        if code == 200 {
            self.pin = pin
            pinExpires = Date().addingTimeInterval(CookShareCrypto.pinLifetime)
        } else if code == 404 {
            reset(.ended)
        }
    }

    /// Takes someone out of the session: their browser's sign-in stops working at once, everyone's list
    /// drops them, and a still valid password is replaced, so they can't simply join again.
    func remove(_ name: String) async {
        guard isRunning, let server, name != sessionName else { return }
        people.removeAll { $0 == name }
        removed.insert(name)
        let theirs = refs.removeValue(forKey: name) ?? []
        for ref in theirs {
            guard let r = try? ShareHTTP.request(server, "/api/session?id=\(id)&remove=\(ref)", method: "DELETE", secret: ShareHTTP.ownerSecret) else { continue }
            _ = try? await ShareHTTP.send(r, server: server)
        }
        send(.leave(who: name, by: myName))
        if pinValid { await renewPIN() }
    }

    func copyPIN() {
        guard let pin else { return }
        SecretClipboard.copy(pin, clearAfter: 120)
    }

    /// Called when orguys quits: ends a running session on the server, so the link stops working at once.
    /// Waits at most 2 seconds.
    nonisolated static func endOnQuit(server: URL, id: String) {
        guard NetworkPolicy.allows(.cookShare), let r = try? ShareHTTP.request(server, "/api/session?id=\(id)", method: "DELETE", secret: ShareHTTP.ownerSecret),
              ShareSettings.allows(r.url, server: server) else { return }
        let done = DispatchSemaphore(value: 0)
        ShareHTTP.session.dataTask(with: r) { _, _, _ in done.signal() }.resume()
        _ = done.wait(timeout: .now() + 2)
    }

    /// Server and id of the running session, for `endOnQuit`.
    var runningSession: (server: URL, id: String)? {
        guard isRunning, let server, !id.isEmpty else { return nil }
        return (server, id)
    }

    func copyLink() {
        guard let link else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link.absoluteString, forType: .string)
    }

    func sendStep(index: Int, done: Bool) {
        doneBy[index] = done ? myName : nil
        send(.step(index: index, done: done, by: myName))
    }
    private func sendTimer(_ t: CookTimers.Item, running: Bool) {
        guard let id = t.recipeID, isSharing(id) else { return }
        let step = t.stepID.flatMap { s in store.recipe(id)?.steps.firstIndex { $0.id == s } }
        send(.timer(SharedTimer(id: t.key, step: step, title: step == nil ? t.title : "", minutes: t.minutes, end: running ? t.end : nil), by: myName))
    }
    func sendServings(_ n: Int) {
        guard n != remoteServings else { return } // don't echo a friend's change back
        send(.servings(n, by: myName))
    }

    func end() async {
        listenTask?.cancel(); listenTask = nil
        if let server, !id.isEmpty {
            if let r = try? ShareHTTP.request(server, "/api/session?id=\(id)", method: "DELETE", secret: ShareHTTP.ownerSecret) {
                _ = try? await ShareHTTP.send(r, server: server)
            }
        }
        reset(.ended)
    }

    func dismiss() { if !isRunning { reset(.idle) } }

    /// The recipe as friends get it, with steps as short lines or whole text like in orguys.
    static func shared(_ recipe: Recipe) -> SharedRecipe {
        SharedRecipe(recipe, bullets: !UserDefaults.standard.bool(forKey: "recipe.fullText"))
    }

    /// Previews only (--render-previews): show a state without any network.
    func previewSet(_ status: Status, recipeID: UUID?, people: [String] = [], doneBy: [Int: String] = [:]) {
        self.status = status; self.recipeID = recipeID; self.people = people; self.doneBy = doneBy
        sessionName = "Gemütlicher Panda"
        pin = status == .live ? "482913" : nil
        pinExpires = status == .live ? Date().addingTimeInterval(27 * 60 + 20) : nil
    }

    // MARK: - private

    private var myName: String { sessionName }

    private func reset(_ s: Status) {
        status = s; key = nil; id = ""; server = nil; link = nil; recipeID = nil; startedAt = nil; pin = nil; pinExpires = nil
        ownBlobs = []; people = []; doneBy = [:]; refs = [:]; removed = []; hasEnglish = false
    }

    private func send(_ event: CookEvent) {
        guard isRunning, let server, let key, let blob = try? CookShareCrypto.seal(event, key: key),
              let r = try? ShareHTTP.request(server, "/api/session", method: "POST", json: ["id": id, "blob": blob],
                                             secret: ShareHTTP.ownerSecret) else { return }
        ownBlobs.insert(blob)
        Task {
            let result = try? await ShareHTTP.send(r, server: server)
            if result?.1 == 404 { self.reset(.ended) }
        }
    }

    private func listen() {
        listenTask?.cancel()
        listenTask = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self, self.isRunning, let server = self.server else { return }
                do {
                    let gone = try await self.streamOnce(server: server)
                    if gone { self.reset(.ended); return }
                    failures = 0
                    if self.status == .reconnecting { self.status = .live }
                } catch is CancellationError {
                    return
                } catch is NetworkPolicy.Blocked {
                    self.reset(.ended); return
                } catch {
                    if Task.isCancelled { return }
                    failures += 1
                    self.status = .reconnecting
                    try? await Task.sleep(for: .seconds(min(30, 1 << min(failures, 5))))
                }
            }
        }
    }

    /// Reads one stream window (the server closes it after ~25 s). Returns true when the session is gone.
    private func streamOnce(server: URL) async throws -> Bool {
        try NetworkPolicy.check(.cookShare)
        let r = try ShareHTTP.request(server, "/api/stream?id=\(id)&from=\(next)", secret: ShareHTTP.ownerSecret)
        let (bytes, response) = try await ShareHTTP.session.bytes(for: r)
        guard let http = response as? HTTPURLResponse, ShareSettings.allows(http.url, server: server) else { throw ShareHTTP.Failure.blocked }
        guard http.statusCode == 200 else { throw ShareHTTP.Failure.status(http.statusCode) }
        var eventName = ""
        var eventID: Int?
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.utf8.count <= ShareHTTP.maxLineBytes else { throw ShareHTTP.Failure.badResponse }
            if line.hasPrefix("event:") {
                eventName = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("id:") {
                eventID = Int(line.dropFirst(3).trimmingCharacters(in: .whitespaces))
            } else if line.hasPrefix("data:") {
                let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                defer { eventName = ""; eventID = nil }
                if eventName == "gone" { return true }
                if eventName == "error" { throw ShareHTTP.Failure.badResponse }
                guard let index = eventID, index >= next else { continue }
                next = index + 1
                receive(data)
            }
        }
        return false
    }

    private func receive(_ blob: String) {
        if ownBlobs.remove(blob) != nil { return } // our own event coming back
        guard let key, let event = try? CookShareCrypto.open(blob, key: key) else { return }
        let by = event.by
        if case .hello(let new, let old?, _) = event, !new.isEmpty {
            // A friend changed their name (e.g. rolled a new random one): same person, new name.
            if let i = people.firstIndex(of: old) {
                if people.contains(new) { people.remove(at: i) } else { people[i] = new }
            }
            for (k, v) in doneBy where v == old { doneBy[k] = new }
            if let moved = refs.removeValue(forKey: old) { refs[new, default: []].formUnion(moved) }
        }
        if case .hello(let who, _, let ref?) = event, !who.isEmpty, refs[who, default: []].count < 5 {
            refs[who, default: []].insert(ref)
        }
        if case .leave(let who, _) = event {
            people.removeAll { $0 == who }
            return
        }
        if !by.isEmpty, !people.contains(by), !removed.contains(by), people.count < 20 { people.append(by) }
        guard let recipeID else { return }
        switch event {
        case .step(let i, let done, let by):
            store.setStep(recipeID, index: i, done: done)
            doneBy[i] = done && !by.isEmpty ? by : nil
        case .servings(let n, _) where (1...99).contains(n):
            remoteServings = n
            servingsVersion += 1
        case .timer(let t, let by):
            CookTimers.shared.receive(t, recipe: store.recipe(recipeID), by: by)
        // `.end` from the log is ignored on purpose: every participant has the key and could forge it.
        // Only deleting the session on the server (orguys's „Beenden“) ends it.
        default:
            break
        }
    }
}
