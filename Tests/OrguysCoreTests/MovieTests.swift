import Foundation
import Testing
@testable import OrguysCore

struct MovieTests {
    @Test func readsSearchResults() {
        let json = #"{"metas":[{"id":"tt0795421","imdb_id":"tt0795421","name":"Mamma Mia!","releaseInfo":"2008"},{"id":"tt0795421","name":"Doppelt"},{"id":"../x","name":"Böse"},{"id":"tt6911608","name":"Mamma Mia! Here We Go Again","releaseInfo":"2018"}]}"#
        let h = MovieCatalog.hits(Data(json.utf8))
        #expect(h?.map(\.id) == ["tt0795421", "tt6911608"])
        #expect(h?.first?.year == 2008)
        #expect(MovieCatalog.hits(Data("<html>".utf8)) == nil)
    }

    @Test func readsDetails() throws {
        let json = #"{"meta":{"imdb_id":"tt0795421","name":"Mamma Mia!","year":"2008","imdbRating":"6.5","genres":["Comedy","Musical","Romance"],"runtime":"108 min","description":"Donna\nis preparing.","director":["Phyllida Lloyd"],"cast":["Meryl Streep"]}}"#
        let m = try #require(MovieCatalog.movie(Data(json.utf8)))
        #expect(m.rating == 6.5 && m.ratingText == "6,5")
        #expect(m.genres == ["Komödie", "Musical", "Romanze"])
        #expect(m.minutes == 108 && m.lengthText == "1 Std. 48 Min.")
        #expect(m.plot == "Donna is preparing.")
        // A film that is not rated yet, and an empty answer.
        #expect(MovieCatalog.movie(Data(#"{"meta":{"id":"tt1234567","name":"Neu","imdbRating":""}}"#.utf8))?.rating == nil)
        #expect(MovieCatalog.movie(Data(#"{"meta":{}}"#.utf8)) == nil)
        #expect(MovieCatalog.minutes("2h 5min") == 125 && MovieCatalog.minutes("N/A") == nil)
    }

    @Test func onlyKnownAddresses() throws {
        #expect(MovieCatalog.imdbID("https://www.imdb.com/title/tt0795421/?ref_=x") == "tt0795421")
        #expect(MovieCatalog.imdbID("matt1234567") == nil)
        #expect(MovieCatalog.detailURL("tt0795421/../x") == nil)
        let s = try #require(MovieCatalog.searchURL("Der Schuh/des Manitu?&ü"))
        #expect(s.absoluteString.hasSuffix("/search=Der%20Schuh%2Fdes%20Manitu%3F%26%C3%BC.json") && MovieCatalog.isAllowed(s))
        #expect(MovieCatalog.searchURL("  ") == nil)
        for bad in ["http://v3-cinemeta.strem.io/x", "https://strem.io/x", "https://v3-cinemeta.strem.io.evil.example/x", "https://a@images.metahub.space/x", "https://images.metahub.space:8443/x"] {
            #expect(!MovieCatalog.isAllowed(URL(string: bad)!))
        }
    }

    private func film(_ t: String, _ r: Double?, _ g: [String], age: Double, seen: Bool = false) -> Movie {
        var m = Movie(title: t, rating: r, genres: g, addedAt: Date(timeIntervalSince1970: 1_000_000 - age))
        if seen { m.watchedAt = Date(timeIntervalSince1970: 2_000_000) }
        return m
    }

    @Test func rowsLikeAStreamingPage() {
        let all = [film("A", 8.1, ["Drama"], age: 5), film("B", 7.9, ["Drama", "Krimi"], age: 4), film("C", 9, ["Komödie"], age: 3),
                   film("D", nil, ["Komödie"], age: 2), film("E", 5, ["Horror"], age: 1), film("F", 8, ["Drama"], age: 0, seen: true)]
        let rows = MovieShelves.rows(all)
        #expect(rows.map(\.title) == ["Meine Liste", "Top bewertet auf IMDb", "Drama", "Komödie", "Schon gesehen"])
        #expect(rows[0].movies.map(\.title) == ["E", "D", "C", "B", "A"])
        #expect(rows[1].movies.map(\.title) == ["C", "A", "B"])
        #expect(rows[3].movies.map(\.title) == ["C", "D"])
        // Two films of the same genre: one row is enough.
        #expect(MovieShelves.rows([all[0], all[1]]).map(\.title) == ["Meine Liste"])
        #expect(MovieShelves.rows([]).isEmpty)
        #expect(MovieShelves.sorted(all, by: .rating).last?.title == "D")
    }

    @Test func featuredChangesDailyAndIsUnseen() {
        var a = film("A", 8, [], age: 2), b = film("B", 8, [], age: 1)
        let seen = film("S", 9, [], age: 0, seen: true), bare = film("X", 9, [], age: 0)
        a.backdropFile = "a.jpg"; b.backdropFile = "b.jpg"
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        let one = MovieShelves.featured([a, b, seen, bare], on: day)?.title, two = MovieShelves.featured([a, b, seen, bare], on: day + 86_400)?.title
        #expect(Set([one, two]) == ["A", "B"])
        #expect(MovieShelves.featured([seen]) == nil)
        #expect(MovieShelves.featured([bare])?.title == "X")
    }

    @Test func survivesSavingAndOldFiles() throws {
        var d = AppData()
        d.movies = [film("A", 8, ["Drama"], age: 0, seen: true)]
        d.network.movies = true
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let back = try dec.decode(AppData.self, from: DataFile.encode(d))
        #expect(back.movies == d.movies && back.network.movies)
        let old = try dec.decode(AppData.self, from: Data("{}".utf8))
        #expect(old.movies.isEmpty && !old.network.movies)
        #expect(GlobalSearch.run("drama", in: d).map(\.target) == [.movie(d.movies[0].id)])
    }

    @Test func tagsStayTidy() {
        #expect(MovieTags.name("  #Zu   zweit ") == "Zu zweit")
        #expect(MovieTags.name(" # ") == nil)
        #expect(MovieTags.clean(["Zu zweit", "zu zweit", "", "Winter"]) == ["Zu zweit", "Winter"])
        // Spelled like on the other films, never twice.
        #expect(MovieTags.adding("zu ZWEIT", to: ["Winter"], known: ["Zu zweit"]) == ["Winter", "Zu zweit"])
        #expect(MovieTags.adding("winter", to: ["Winter"]) == ["Winter"])
        #expect(MovieTags.adding("  ", to: ["Winter"]) == ["Winter"])
        #expect(MovieTags.removing("Winter", from: ["Winter", "Zu zweit"]) == ["Zu zweit"])
    }

    @Test func tagsGetTheirOwnRowAndSurvive() throws {
        var a = film("A", 5, ["Drama"], age: 0), b = film("B", 5, ["Horror"], age: 1)
        let c = film("C", 5, ["Krimi"], age: 2)
        a.tags = ["Zu zweit"]; b.tags = ["Zu zweit", "Winter"]
        let rows = MovieShelves.rows([a, b, c])
        #expect(rows.map(\.title) == ["Meine Liste", "Zu zweit", "Winter"])
        #expect(rows[1].tag == "Zu zweit" && rows[1].movies.map(\.title) == ["A", "B"])
        // Every film has it: the row would only repeat the list.
        #expect(MovieShelves.rows([a, b]).map(\.title) == ["Meine Liste", "Winter"])
        #expect(MovieTags.all([a, b, c]).map(\.count) == [2, 1])

        var d = AppData(); d.movies = [a, b, c]
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        #expect(try dec.decode(AppData.self, from: DataFile.encode(d)).movies.map(\.tags) == [["Zu zweit"], ["Zu zweit", "Winter"], []])
        // Films saved before there were tags.
        let old = #"{"movies":[{"id":"\#(UUID().uuidString)","title":"Alt","genres":["Drama"]}]}"#
        #expect(try dec.decode(AppData.self, from: Data(old.utf8)).movies.map(\.tags) == [[]])
        #expect(WheelEntry.entries(.movies, in: d).first { $0.title == "A" }?.groups == ["Zu zweit", "Drama"])
        #expect(GlobalSearch.run("winter", in: d).map(\.target) == [.movie(b.id)])
        a.refresh(from: Movie(title: "Neu", genres: ["Komödie"]))
        #expect(a.tags == ["Zu zweit"] && a.title == "A")
    }
}
