import Foundation

/// A film on the watchlist.
public struct Movie: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// "tt0795421"; nil for films entered by hand.
    public var imdbID: String?
    public var title: String
    public var year: Int?
    /// IMDb rating, 0 … 10.
    public var rating: Double?
    /// German names, most important first.
    public var genres: [String]
    /// Own labels, for example who to watch it with. Change them through `MovieTags`.
    public var tags: [String] = []
    public var minutes: Int?
    public var plot: String?
    public var directors: [String]
    public var cast: [String]
    /// Files in the image folder.
    public var posterFile: String?
    public var backdropFile: String?
    public var addedAt: Date
    public var watchedAt: Date?

    public init(id: UUID = UUID(), imdbID: String? = nil, title: String, year: Int? = nil, rating: Double? = nil, genres: [String] = [],
                minutes: Int? = nil, plot: String? = nil, directors: [String] = [], cast: [String] = [], addedAt: Date = Date()) {
        self.id = id; self.imdbID = imdbID; self.title = title; self.year = year; self.rating = rating; self.genres = genres
        self.minutes = minutes; self.plot = plot; self.directors = directors; self.cast = cast; self.addedAt = addedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, imdbID, title, year, rating, genres, tags, minutes, plot, directors, cast, posterFile, backdropFile, addedAt, watchedAt
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        imdbID = (try? c.decodeIfPresent(String.self, forKey: .imdbID)).flatMap { $0 }.flatMap(MovieCatalog.imdbID)
        year = try? c.decodeIfPresent(Int.self, forKey: .year)
        rating = try? c.decodeIfPresent(Double.self, forKey: .rating)
        genres = (try? c.decodeIfPresent([String].self, forKey: .genres)) ?? []
        tags = MovieTags.clean((try? c.decodeIfPresent([String].self, forKey: .tags)) ?? [])
        minutes = try? c.decodeIfPresent(Int.self, forKey: .minutes)
        plot = try? c.decodeIfPresent(String.self, forKey: .plot)
        directors = (try? c.decodeIfPresent([String].self, forKey: .directors)) ?? []
        cast = (try? c.decodeIfPresent([String].self, forKey: .cast)) ?? []
        posterFile = try? c.decodeIfPresent(String.self, forKey: .posterFile)
        backdropFile = try? c.decodeIfPresent(String.self, forKey: .backdropFile)
        addedAt = (try? c.decodeIfPresent(Date.self, forKey: .addedAt)) ?? Date()
        watchedAt = try? c.decodeIfPresent(Date.self, forKey: .watchedAt)
    }

    public var isWatched: Bool { watchedAt != nil }
    public var files: [String] { [posterFile, backdropFile].compactMap { $0 } }
    /// "7,4"
    public var ratingText: String? { rating.map { $0.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "de_DE"))) } }
    /// "1 Std. 48 Min."
    public var lengthText: String? {
        guard let m = minutes, m > 0 else { return nil }
        return m < 60 ? "\(m) Min." : m % 60 == 0 ? "\(m / 60) Std." : "\(m / 60) Std. \(m % 60) Min."
    }
    public var imdbURL: URL? { imdbID.flatMap { URL(string: "https://www.imdb.com/title/\($0)/") } }

    /// Takes over what the catalogue says now; title, tags, dates and pictures stay as they are here.
    public mutating func refresh(from new: Movie) {
        imdbID = new.imdbID ?? imdbID; year = new.year ?? year; rating = new.rating ?? rating
        if !new.genres.isEmpty { genres = new.genres }
        minutes = new.minutes ?? minutes; plot = new.plot ?? plot
        if !new.directors.isEmpty { directors = new.directors }
        if !new.cast.isEmpty { cast = new.cast }
    }
}

/// Tags of films: free words, compared without regard to capitals and accents.
public enum MovieTags {
    static func same(_ a: String, _ b: String) -> Bool { a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }

    /// One tidy name; nil if nothing is left.
    public static func name(_ text: String) -> String? {
        let t = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespaces))
        return t.isEmpty ? nil : String(t.prefix(40))
    }
    public static func clean(_ tags: [String]) -> [String] {
        tags.compactMap(name).reduce(into: []) { out, t in if !out.contains(where: { same($0, t) }) { out.append(t) } }
    }
    /// Adds the tag, spelled like it already is on other films.
    public static func adding(_ text: String, to tags: [String], known: [String] = []) -> [String] {
        guard let t = name(text) else { return tags }
        return clean(tags + [known.first { same($0, t) } ?? t])
    }
    public static func removing(_ tag: String, from tags: [String]) -> [String] { tags.filter { !same($0, tag) } }

    /// All tags in use, the most frequent first.
    public static func all(_ m: [Movie]) -> [(name: String, count: Int)] {
        Dictionary(m.flatMap(\.tags).map { ($0, 1) }, uniquingKeysWith: +)
            .map { (name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// One horizontal row on the film page.
public struct MovieShelf: Identifiable, Hashable, Sendable {
    public var title: String
    public var movies: [Movie]
    /// Set when the row is a genre, which can be opened on its own.
    public var genre: String?
    /// Set when the row is one of the user's tags.
    public var tag: String?
    public var id: String { tag.map { "#" + $0 } ?? title }
}

public enum MovieSort: String, CaseIterable, Sendable {
    case added, rating, title, year
    public var label: String {
        switch self { case .added: "Zuletzt hinzugefügt"; case .rating: "IMDb-Wertung"; case .title: "Titel"; case .year: "Erscheinungsjahr" }
    }
}

public enum MovieShelves {
    public static func sorted(_ m: [Movie], by s: MovieSort) -> [Movie] {
        func title(_ a: Movie, _ b: Movie) -> Bool { a.title.localizedStandardCompare(b.title) == .orderedAscending }
        return m.sorted { a, b in
            switch s {
            case .added: a.addedAt != b.addedAt ? a.addedAt > b.addedAt : title(a, b)
            case .rating: a.rating != b.rating ? (a.rating ?? -1) > (b.rating ?? -1) : title(a, b)
            case .title: title(a, b)
            case .year: a.year != b.year ? (a.year ?? 0) > (b.year ?? 0) : title(a, b)
            }
        }
    }

    /// Genres of these films, the most frequent first.
    public static func genres(_ m: [Movie]) -> [(name: String, count: Int)] {
        Dictionary(m.flatMap { Set($0.genres) }.map { ($0, 1) }, uniquingKeysWith: +)
            .map { (name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }

    /// The big film on top: an unseen one, another every day.
    public static func featured(_ m: [Movie], on day: Date = Date()) -> Movie? {
        let open = sorted(m.filter { !$0.isWatched }, by: .added), pictured = open.filter { $0.backdropFile != nil }
        let from = pictured.isEmpty ? open : pictured
        guard !from.isEmpty else { return nil }
        let n = Calendar(identifier: .gregorian).ordinality(of: .day, in: .era, for: day) ?? 0
        return from[n % from.count]
    }

    /// The list itself, one row per tag, the best ones and a row per genre with at least two films. Extra rows only appear
    /// when they show a real selection, not the same handful again.
    public static func rows(_ m: [Movie]) -> [MovieShelf] {
        let open = sorted(m.filter { !$0.isWatched }, by: .added)
        var out: [MovieShelf] = []
        if !open.isEmpty { out.append(MovieShelf(title: "Meine Liste", movies: open)) }
        for t in MovieTags.all(open) where t.count < open.count {
            out.append(MovieShelf(title: t.name, movies: open.filter { $0.tags.contains(t.name) }, tag: t.name))
        }
        let best = sorted(open.filter { ($0.rating ?? 0) >= 7.5 }, by: .rating)
        if best.count >= 3, best.count < open.count { out.append(MovieShelf(title: "Top bewertet auf IMDb", movies: Array(best.prefix(20)))) }
        for g in genres(open) where g.count >= 2 && g.count < open.count {
            out.append(MovieShelf(title: g.name, movies: sorted(open.filter { $0.genres.contains(g.name) }, by: .rating), genre: g.name))
        }
        let seen = m.filter(\.isWatched).sorted { $0.watchedAt! > $1.watchedAt! }
        if !seen.isEmpty { out.append(MovieShelf(title: "Schon gesehen", movies: seen)) }
        return out
    }
}

/// A search result: enough to tell films apart.
public struct MovieHit: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var year: Int?
    public init(id: String, title: String, year: Int? = nil) { self.id = id; self.title = title; self.year = year }
}

/// Addresses and answers of Cinemeta, the open film catalogue of Stremio (no account, no key).
public enum MovieCatalog {
    /// The only addresses film requests may go to. New films are answered by the two "live" ones.
    public static let hosts: Set<String> = ["v3-cinemeta.strem.io", "cinemeta-live.strem.io", "images.metahub.space", "live.metahub.space"]

    public static func isAllowed(_ u: URL) -> Bool {
        u.scheme?.lowercased() == "https" && u.host.map { hosts.contains($0.lowercased()) } == true
            && (u.port ?? 443) == 443 && u.user == nil && u.password == nil
    }

    /// "tt0795421", also out of an IMDb link; nil if there is none.
    public static func imdbID(_ text: String) -> String? {
        guard let r = text.range(of: #"(?<![A-Za-z0-9])tt[0-9]{7,10}(?![0-9])"#, options: .regularExpression) else { return nil }
        return String(text[r])
    }

    public static func searchURL(_ query: String) -> URL? {
        let q = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard !q.isEmpty, let e = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "https://v3-cinemeta.strem.io/catalog/movie/top/search=\(e).json")
    }
    /// `id` must come from `imdbID(_:)` or a parsed hit.
    public static func detailURL(_ id: String) -> URL? { picture(id) { "https://v3-cinemeta.strem.io/meta/movie/\($0).json" } }
    public static func posterURL(_ id: String) -> URL? { picture(id) { "https://images.metahub.space/poster/medium/\($0)/img" } }
    public static func backdropURL(_ id: String) -> URL? { picture(id) { "https://images.metahub.space/background/medium/\($0)/img" } }
    private static func picture(_ id: String, _ f: (String) -> String) -> URL? { imdbID(id) == id ? URL(string: f(id)) : nil }

    public static func hits(_ data: Data, limit: Int = 8) -> [MovieHit]? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let metas = o["metas"] as? [[String: Any]] else { return nil }
        var seen = Set<String>()
        return Array(metas.compactMap { m -> MovieHit? in
            guard let raw = (m["imdb_id"] ?? m["id"]) as? String, let id = imdbID(raw), id == raw, seen.insert(id).inserted,
                  let t = text(m["name"], 200) else { return nil }
            return MovieHit(id: id, title: t, year: year(m["releaseInfo"] ?? m["year"]))
        }.prefix(limit))
    }

    public static func movie(_ data: Data) -> Movie? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let m = o["meta"] as? [String: Any],
              let raw = (m["imdb_id"] ?? m["id"]) as? String, let id = imdbID(raw), let title = text(m["name"], 200) else { return nil }
        let r = (m["imdbRating"] as? String).flatMap(Double.init) ?? (m["imdbRating"] as? NSNumber)?.doubleValue
        return Movie(imdbID: id, title: title, year: year(m["year"] ?? m["releaseInfo"]), rating: r.flatMap { $0 > 0 && $0 <= 10 ? $0 : nil },
                     genres: list(m["genres"] ?? m["genre"], 6).map { german[$0] ?? $0 },
                     minutes: minutes(m["runtime"]), plot: text(m["description"], 2000),
                     directors: list(m["director"], 4), cast: list(m["cast"], 8))
    }

    /// "108 min", "1h 48min", "2h"
    static func minutes(_ v: Any?) -> Int? {
        guard let s = v as? String else { return nil }
        func n(_ p: String) -> Int? {
            s.range(of: p, options: [.regularExpression, .caseInsensitive]).flatMap { Int(s[$0].filter(\.isNumber)) }
        }
        let total = (n(#"\d{1,2}\s*h"#) ?? 0) * 60 + (n(#"\d{1,4}\s*m"#) ?? 0)
        return total > 0 && total < 2000 ? total : nil
    }
    private static func year(_ v: Any?) -> Int? {
        (v as? Int ?? (v as? String).flatMap { Int($0.prefix(4)) }).flatMap { (1870...2200).contains($0) ? $0 : nil }
    }
    private static func text(_ v: Any?, _ limit: Int) -> String? {
        guard let s = v as? String else { return nil }
        let t = s.components(separatedBy: .controlCharacters).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : String(t.prefix(limit))
    }
    private static func list(_ v: Any?, _ limit: Int) -> [String] {
        let all = (v as? [Any])?.compactMap { text($0, 80) } ?? text(v, 400)?.components(separatedBy: ", ") ?? []
        var seen = Set<String>()
        return Array(all.filter { seen.insert($0).inserted }.prefix(limit))
    }

    static let german = [
        "Adventure": "Abenteuer", "Biography": "Biografie", "Comedy": "Komödie", "Crime": "Krimi", "Documentary": "Doku", "Family": "Familie",
        "History": "Historie", "Music": "Musik", "Romance": "Romanze", "Sport": "Sport", "Short": "Kurzfilm", "War": "Krieg", "News": "Nachrichten",
    ]
}
