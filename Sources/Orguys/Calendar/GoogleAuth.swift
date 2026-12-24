import AppKit
import CryptoKit
import Foundation
import Network
import OrguysCore
import Security

/// Google Calendar's network access. Every request is checked against this list and against the user's
/// permission for this feature (Einstellungen › Datenschutz).
/// Hardening: HTTPS only, TLS 1.2+, system certificate validation (App Transport Security), no redirects,
/// no cookies, no cache, no credentials stored by URLSession, responses capped in size.
enum GoogleHTTP {
    static let allowedHosts: Set<String> = ["oauth2.googleapis.com", "www.googleapis.com"]
    static let maxResponseBytes = 8 * 1024 * 1024

    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 60
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCredentialStorage = nil
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.tlsMinimumSupportedProtocolVersion = .TLSv12
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: NoRedirects.shared, delegateQueue: nil)
    }()

    static func isAllowed(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host, allowedHosts.contains(host),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return false }
        return true
    }

    static func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try NetworkPolicy.check(.googleCalendar)
        guard isAllowed(request.url) else { throw GoogleError.blockedHost(request.url?.host ?? "?") }
        var request = request
        request.httpShouldHandleCookies = false
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, isAllowed(http.url) else { throw GoogleError.badResponse }
        guard data.count <= maxResponseBytes else { throw GoogleError.badResponse }
        return (data, http)
    }

    static func form(_ params: [String: String]) -> Data {
        var c = URLComponents()
        c.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        return Data((c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
    }
}

/// Refuses every HTTP redirect, so a request can never end up at another host.
final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = NoRedirects()
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

enum GoogleError: LocalizedError {
    case blockedHost(String)
    case badResponse
    case http(Int, String)
    case notConnected
    case missingClient
    case cancelled
    case timeout

    var errorDescription: String? {
        switch self {
        case .blockedHost(let h): "Verbindung zu \(h) ist in orguys nicht erlaubt."
        case .badResponse: "Unerwartete Antwort von Google."
        case .http(let code, let msg): "Google meldet Fehler \(code): \(msg)"
        case .notConnected: "Google Kalender ist nicht verbunden."
        case .missingClient: "Bitte Client-ID und Client-Secret eintragen."
        case .cancelled: "Anmeldung abgebrochen."
        case .timeout: "Anmeldung hat zu lange gedauert."
        }
    }
}

// MARK: - Keychain

enum Keychain {
    static let service = "de.orgize.google"
    static let shareService = "de.orgize.share"

    /// Every Keychain read can raise a macOS prompt (the app is only ad-hoc signed, so the "always allow" choice
    /// does not survive an update). Each secret is therefore read at most once per launch and kept in memory.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: String?] = [:]

    @discardableResult
    static func set(_ value: String?, for account: String, service: String = Keychain.service) -> Bool {
        lock.lock(); defer { lock.unlock() }
        cache["\(service)/\(account)"] = .some(value)
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard let value else { return true }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        // Never synced to iCloud. Without an Apple certificate this is the login keychain: open while the user is
        // logged in, and only for this app. (The class below only counts in the data protection keychain.)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess { NSLog("orguys: keychain write failed (\(status))") }
        return status == errSecSuccess
    }

    static func get(_ account: String, service: String = Keychain.service) -> String? {
        lock.lock(); defer { lock.unlock() }
        let key = "\(service)/\(account)"
        if let hit = cache[key] { return hit }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        var value: String?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data { value = String(data: d, encoding: .utf8) }
        cache[key] = .some(value)
        return value
    }
}

// MARK: - OAuth (installed app, loopback redirect + PKCE)

@MainActor
final class GoogleAuth {
    /// Least privilege: read the calendar list, read/write events. No access to settings, sharing or other Google data.
    static let scopes = [
        "https://www.googleapis.com/auth/calendar.calendarlist.readonly",
        "https://www.googleapis.com/auth/calendar.events",
    ]

    private var accessToken: String?
    private var expiry: Date = .distantPast
    private var server: LoopbackServer?

    var clientSecret: String? {
        get { Keychain.get("client_secret") }
        set { Keychain.set(newValue, for: "client_secret") }
    }

    var hasRefreshToken: Bool { Keychain.get("refresh_token") != nil }

    /// Opens the Google consent page in the default browser and waits for the redirect.
    func authorize(clientID: String) async throws {
        guard !clientID.isEmpty, let secret = clientSecret, !secret.isEmpty else { throw GoogleError.missingClient }

        let verifier = Self.randomURLSafe(64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let state = Self.randomURLSafe(24)

        let server = LoopbackServer(expectedState: state)
        self.server = server
        defer { server.stop(); self.server = nil }
        let port = try await server.start()
        let redirect = "http://127.0.0.1:\(port)"

        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Self.scopes.joined(separator: " ")),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state),
            .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent"),
        ]
        NSWorkspace.shared.open(c.url!)

        let params = try await server.waitForRedirect(timeout: 300)
        guard params["state"] == state else { throw GoogleError.cancelled }
        guard let code = params["code"] else { throw GoogleError.cancelled }

        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = GoogleHTTP.form([
            "code": code, "client_id": clientID, "client_secret": secret,
            "redirect_uri": redirect, "grant_type": "authorization_code", "code_verifier": verifier,
        ])
        let token = try await tokenRequest(req)
        if let r = token.refresh_token { Keychain.set(r, for: "refresh_token") }
        accessToken = token.access_token
        expiry = Date().addingTimeInterval(TimeInterval(token.expires_in ?? 3000) - 60)
        NSApp.activate()
    }

    func validAccessToken(clientID: String) async throws -> String {
        if let accessToken, Date() < expiry { return accessToken }
        guard let refresh = Keychain.get("refresh_token") else { throw GoogleError.notConnected }
        guard let secret = clientSecret else { throw GoogleError.missingClient }
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = GoogleHTTP.form([
            "refresh_token": refresh, "client_id": clientID, "client_secret": secret, "grant_type": "refresh_token",
        ])
        let token = try await tokenRequest(req)
        accessToken = token.access_token
        expiry = Date().addingTimeInterval(TimeInterval(token.expires_in ?? 3000) - 60)
        return token.access_token
    }

    func disconnect() async {
        if let refresh = Keychain.get("refresh_token") {
            var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = GoogleHTTP.form(["token": refresh])
            _ = try? await GoogleHTTP.send(req)
        }
        Keychain.set(nil, for: "refresh_token")
        accessToken = nil
        expiry = .distantPast
    }

    func cancelPendingAuthorization() { server?.cancel() }

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int?
        let refresh_token: String?
    }

    private func tokenRequest(_ req: URLRequest) async throws -> TokenResponse {
        let (data, http) = try await GoogleHTTP.send(req)
        guard http.statusCode == 200 else {
            let msg = String((String(data: data, encoding: .utf8) ?? "").prefix(300))
            if http.statusCode == 400 || http.statusCode == 401, msg.contains("invalid_grant") {
                Keychain.set(nil, for: "refresh_token")
                throw GoogleError.notConnected
            }
            throw GoogleError.http(http.statusCode, msg)
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    /// Cryptographically random. Never falls back to zeros: if the system RNG fails, the arc4random-backed
    /// SystemRandomNumberGenerator (also a CSPRNG) is used instead.
    static func randomURLSafe(_ bytes: Int) -> String {
        var b = [UInt8](repeating: 0, count: bytes)
        if SecRandomCopyBytes(kSecRandomDefault, bytes, &b) != errSecSuccess {
            var g = SystemRandomNumberGenerator()
            b = (0..<bytes).map { _ in UInt8.random(in: .min ... .max, using: &g) }
        }
        return Data(b).base64URL
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Loopback HTTP server (127.0.0.1 only, one request)

final class LoopbackServer: @unchecked Sendable {
    /// Only the redirect carrying this value counts. Anything else on the port (another app, a web page
    /// probing localhost) is answered with 400 and neither ends nor changes the sign-in.
    private let expectedState: String
    init(expectedState: String) { self.expectedState = expectedState }
    private var listener: NWListener?
    private var continuation: CheckedContinuation<[String: String], Error>?
    private let queue = DispatchQueue(label: "orgize.oauth.loopback")
    private let lock = NSLock()

    func start() async throws -> UInt16 {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        params.acceptLocalOnly = true
        let listener = try NWListener(using: params)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            let once = OnceFlag()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.take() { cont.resume(returning: listener.port?.rawValue ?? 0) }
                case .failed(let e):
                    if once.take() { cont.resume(throwing: e) }
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func waitForRedirect(timeout: TimeInterval) async throws -> [String: String] {
        try await withCheckedThrowingContinuation { cont in
            lock.lock(); continuation = cont; lock.unlock()
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(.failure(GoogleError.timeout)) }
        }
    }

    func cancel() { finish(.failure(GoogleError.cancelled)) }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func finish(_ result: Result<[String: String], Error>) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(with: result)
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, _, _ in
            guard let self, let data, let text = String(data: data, encoding: .utf8),
                  let line = text.split(separator: "\r\n").first else { conn.cancel(); return }
            let parts = line.split(separator: " ")
            let path = parts.count > 1 ? String(parts[1]) : "/"
            guard path.hasPrefix("/?") || path.hasPrefix("/?code") || path.contains("code=") || path.contains("error=") else {
                self.respond(conn, status: "404 Not Found", body: "")
                return
            }
            let comps = URLComponents(string: "http://127.0.0.1\(path)")
            var params: [String: String] = [:]
            for item in comps?.queryItems ?? [] where params[item.name] == nil { params[item.name] = item.value ?? "" }
            // Constant-time comparison, so the state can't be guessed byte by byte.
            let given = Array((params["state"] ?? "").utf8), want = Array(self.expectedState.utf8)
            guard given.count == want.count, zip(given, want).reduce(0, { $0 | ($1.0 ^ $1.1) }) == 0 else {
                self.respond(conn, status: "400 Bad Request", body: "")
                return
            }
            let ok = params["code"] != nil
            let html = """
            <!doctype html><html lang="de"><meta charset="utf-8"><title>orguys</title>
            <body style="font-family:-apple-system,system-ui;display:grid;place-items:center;height:90vh;color:#18181b">
            <div style="text-align:center"><h2>\(ok ? "orguys ist mit Google Kalender verbunden." : "Anmeldung abgebrochen.")</h2>
            <p style="color:#71717a">Du kannst dieses Fenster schließen.</p></div></body></html>
            """
            self.respond(conn, status: "200 OK", body: html)
            self.finish(ok ? .success(params) : .failure(GoogleError.cancelled))
        }
    }

    private func respond(_ conn: NWConnection, status: String, body: String) {
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\n"
            + "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\n"
            + "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'\r\nConnection: close\r\n\r\n\(body)"
        conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in conn.cancel() })
    }
}

/// Thread-safe "only the first caller wins" flag.
final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
