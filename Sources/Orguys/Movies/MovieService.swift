import Foundation
import OrguysCore

/// Loads titles, ratings and covers from the open film catalogue. Only the addresses in `MovieCatalog.hosts`,
/// only when the user allowed „Filmsuche“ (Einstellungen › Datenschutz).
enum MovieService {
    enum Failure: LocalizedError {
        case http(Int), unreadable, tooLarge, blocked
        var errorDescription: String? {
            switch self {
            case .http(let c): "Der Filmkatalog hat mit Fehler \(c) geantwortet."
            case .unreadable: "Der Filmkatalog hat etwas Unlesbares geschickt."
            case .tooLarge: "Die Antwort war ungewöhnlich groß und wurde verworfen."
            case .blocked: "Diese Adresse gehört nicht zum Filmkatalog und wird nicht geladen."
            }
        }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 30
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCredentialStorage = nil
        c.urlCache = nil
        c.tlsMinimumSupportedProtocolVersion = .TLSv12
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh)"]
        return URLSession(configuration: c, delegate: OnlyCatalogue.shared, delegateQueue: nil)
    }()

    private static func fetch(_ url: URL, limit: Int) async throws -> Data {
        try NetworkPolicy.check(.movies)
        guard MovieCatalog.isAllowed(url) else { throw Failure.blocked }
        let (file, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse, let final = http.url, MovieCatalog.isAllowed(final) else { throw Failure.blocked }
        guard (200..<300).contains(http.statusCode) else { throw Failure.http(http.statusCode) }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? .max
        guard size <= limit else { throw Failure.tooLarge }
        return try Data(contentsOf: file)
    }

    /// By title (also the German one), or the one film an IMDb link points to.
    static func search(_ text: String) async throws -> [MovieHit] {
        if let id = MovieCatalog.imdbID(text) {
            let m = try await details(id)
            return [MovieHit(id: id, title: m.title, year: m.year)]
        }
        guard let url = MovieCatalog.searchURL(text) else { return [] }
        guard let hits = MovieCatalog.hits(try await fetch(url, limit: 2_000_000)) else { throw Failure.unreadable }
        return hits
    }

    static func details(_ id: String) async throws -> Movie {
        guard let url = MovieCatalog.detailURL(id) else { throw Failure.blocked }
        guard let m = MovieCatalog.movie(try await fetch(url, limit: 2_000_000)) else { throw Failure.unreadable }
        return m
    }

    static func poster(_ id: String) async -> Data? { await picture(MovieCatalog.posterURL(id)) }
    static func backdrop(_ id: String) async -> Data? { await picture(MovieCatalog.backdropURL(id)) }
    private static func picture(_ url: URL?) async -> Data? {
        guard let url else { return nil }
        return try? await fetch(url, limit: 12 * 1024 * 1024)
    }
}

/// Follows redirects only within the film catalogue.
private final class OnlyCatalogue: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = OnlyCatalogue()
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        request.url.map(MovieCatalog.isAllowed) == true ? request : nil
    }
}
