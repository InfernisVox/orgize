import SwiftUI
import OrguysCore

/// What the film page shows.
enum MovieRoute: Hashable {
    case start, all, seen, genre(String), tag(String)
}

extension AppStore {
    func movie(_ id: UUID?) -> Movie? { data.movies.first { $0.id == id } }
    func movie(imdb id: String) -> Movie? { data.movies.first { $0.imdbID == id } }

    /// Adds the film once; its pictures follow in the background.
    @discardableResult
    func addMovie(_ m: Movie, poster: Data? = nil) -> UUID {
        if let id = m.imdbID, let old = movie(imdb: id) { return old.id }
        checkpoint("Film hinzufügen", .movies)
        var m = m
        m.posterFile = poster.flatMap { RecipeImages.store($0, name: "film-\(m.id.uuidString)", maxSide: 600) }
        if let f = m.posterFile { imagesToRemove.insert(f) } // only goes when no film uses it at quitting
        mutate { $0.movies.append(m) }
        Task { await loadMoviePictures(m.id) }
        return m.id
    }

    /// Cover and wide picture, as far as they are missing.
    func loadMoviePictures(_ id: UUID) async {
        guard let m = movie(id), let imdb = m.imdbID, NetworkPolicy.allows(.movies) else { return }
        async let wide = m.backdropFile == nil ? MovieService.backdrop(imdb) : nil
        async let cover = m.posterFile == nil ? MovieService.poster(imdb) : nil
        let (b, p) = await (wide, cover)
        let files = await Task.detached {
            (b.flatMap { RecipeImages.store($0, name: "film-\(id.uuidString)-breit", maxSide: 1600) },
             p.flatMap { RecipeImages.store($0, name: "film-\(id.uuidString)", maxSide: 600) })
        }.value
        guard files.0 != nil || files.1 != nil else { return }
        imagesToRemove.formUnion([files.0, files.1].compactMap { $0 })
        mutate { d in
            guard let i = d.movies.firstIndex(where: { $0.id == id }) else { return }
            if let f = files.0 { d.movies[i].backdropFile = f }
            if let f = files.1 { d.movies[i].posterFile = f }
        }
    }

    /// Once per launch: pictures that could not be loaded when the film was added.
    func loadMissingMoviePictures() async {
        for m in data.movies where m.imdbID != nil && m.files.count < 2 && !moviesTried.contains(m.id) {
            moviesTried.insert(m.id)
            await loadMoviePictures(m.id)
        }
    }

    func setMovieSeen(_ id: UUID, _ seen: Bool) {
        checkpoint(seen ? "Als gesehen markieren" : "Zurück auf die Liste", .movies)
        mutate { d in if let i = d.movies.firstIndex(where: { $0.id == id }) { d.movies[i].watchedAt = seen ? Date() : nil } }
        toast = Toast(text: seen ? "Als gesehen markiert" : "Wieder auf der Liste")
    }

    func addMovieTag(_ id: UUID, _ tag: String) {
        setMovieTags(id, MovieTags.adding(tag, to: movie(id)?.tags ?? [], known: MovieTags.all(data.movies).map(\.name)))
    }
    func removeMovieTag(_ id: UUID, _ tag: String) { setMovieTags(id, MovieTags.removing(tag, from: movie(id)?.tags ?? [])) }

    private func setMovieTags(_ id: UUID, _ tags: [String]) {
        guard let m = movie(id), m.tags != tags else { return }
        checkpoint("Tags ändern", .movies)
        mutate { d in if let i = d.movies.firstIndex(where: { $0.id == id }) { d.movies[i].tags = tags } }
    }

    func renameMovie(_ id: UUID, _ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, movie(id)?.title != t else { return }
        checkpoint("Film umbenennen", .movies)
        mutate { d in if let i = d.movies.firstIndex(where: { $0.id == id }) { d.movies[i].title = t } }
    }

    /// Current rating and details from the catalogue.
    func refreshMovie(_ id: UUID) async throws {
        guard let imdb = movie(id)?.imdbID else { return }
        let new = try await MovieService.details(imdb)
        mutate { d in if let i = d.movies.firstIndex(where: { $0.id == id }) { d.movies[i].refresh(from: new) } }
        await loadMoviePictures(id)
    }

    func deleteMovie(_ id: UUID) {
        guard let m = movie(id) else { return }
        checkpoint("Film entfernen", .movies)
        // The pictures stay until quitting, so ⌘Z brings the film back complete.
        imagesToRemove.formUnion(m.files)
        mutate { d in d.movies.removeAll { $0.id == id } }
        toast = Toast(text: "Film entfernt")
    }
}
