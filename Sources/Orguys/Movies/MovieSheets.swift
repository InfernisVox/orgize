import SwiftUI
import AppKit
import OrguysCore

/// One film with everything known about it.
struct MovieSheet: View {
    @Environment(AppStore.self) private var store
    let id: UUID
    let close: () -> Void
    @ViewState private var name: String?
    @ViewState private var busy = false
    @ViewState private var problem: String?
    @FocusState private var naming: Bool

    var body: some View {
        if let m = store.movie(id) { content(m) } else { Color.clear.frame(width: 1, height: 1).onAppear(perform: close) }
    }

    private func content(_ m: Movie) -> some View {
        VStack(alignment: .leading, spacing: Theme.l) {
            HStack(alignment: .bottom, spacing: Theme.l) {
                MoviePoster(m).equatable().frame(width: 132).shadow(color: .black.opacity(0.5), radius: 14, y: 8)
                VStack(alignment: .leading, spacing: Theme.s) {
                    if let n = name {
                        TextField("Titel", text: Binding(get: { n }, set: { name = $0 })).focused($naming).fieldBox(focused: naming)
                            .onSubmit { store.renameMovie(m.id, n); name = nil }
                    } else {
                        Text(m.title).font(.ui(26, .bold)).tracking(-0.4).lineLimit(3).minimumScaleFactor(0.7).textSelection(.enabled)
                    }
                    MovieFacts(movie: m)
                    if let d = m.watchedAt {
                        Label("Gesehen am \(d.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "de_DE"))))", systemImage: "checkmark.circle.fill")
                            .font(.ui(13)).foregroundStyle(Theme.accent)
                    }
                }
                .padding(.bottom, 4)
                Spacer(minLength: 0)
            }
            .padding(.top, 130)
            MovieTagEditor(movie: m)
            if let p = m.plot { Text(p).font(.ui(14.5)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
            if !m.directors.isEmpty || !m.cast.isEmpty {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Theme.l, verticalSpacing: 6) {
                    if !m.directors.isEmpty { fact("Regie", m.directors) }
                    if !m.cast.isEmpty { fact("Mit", m.cast) }
                }
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.ui(13)).foregroundStyle(Theme.red) }
            HStack(spacing: Theme.s) {
                Button { store.setMovieSeen(m.id, !m.isWatched); close() } label: {
                    Label(m.isWatched ? "Zurück auf die Liste" : "Gesehen", systemImage: m.isWatched ? "arrow.uturn.backward" : "checkmark")
                }
                .buttonStyle(PrimaryButtonStyle(height: 36))
                if let u = m.imdbURL {
                    Button { NSWorkspace.shared.open(u) } label: { Label("IMDb", systemImage: "arrow.up.right") }.buttonStyle(OutlineButtonStyle(height: 36))
                        .help("Seite des Films im Browser öffnen")
                }
                Menu {
                    Button("Titel ändern") { name = m.title; naming = true }
                    if m.imdbID != nil { Button("Wertung aktualisieren") { refresh(m) } }
                    Divider()
                    Button("Entfernen", role: .destructive) { store.deleteMovie(m.id); close() }
                } label: { if busy { LoadingSpinner() } else { Image(systemName: "ellipsis") } }
                    .menuStyle(.button).buttonStyle(IconButtonStyle(size: 36)).menuIndicator(.hidden).fixedSize().accessibilityLabel("Mehr")
                Spacer()
                Button("Schließen", action: close).buttonStyle(OutlineButtonStyle(height: 36)).keyboardShortcut(.cancelAction)
            }
        }
        .padding(Theme.xl)
        .frame(width: 640)
        .background(alignment: .top) {
            if let img = RecipeImages.image(m.backdropFile) {
                Image(nsImage: img).resizable().scaledToFill().frame(width: 640, height: 320).clipped()
                    .overlay(.black.opacity(0.25))
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.3), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            } else {
                LinearGradient(colors: [Theme.Green.s800, .clear], startPoint: .top, endPoint: .bottom).frame(height: 260)
            }
        }
        .background(Theme.background)
    }

    private func fact(_ label: String, _ names: [String]) -> some View {
        GridRow {
            Text(label).font(.ui(13)).foregroundStyle(Theme.mutedText)
            Text(names.joined(separator: ", ")).font(.ui(13.5)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func refresh(_ m: Movie) {
        guard store.data.network.movies else { problem = NetworkFeature.movies.blockedMessage; return }
        busy = true; problem = nil
        Task {
            do { try await store.refreshMovie(m.id) } catch { problem = "Das hat nicht geklappt: \(error.localizedDescription)" }
            busy = false
        }
    }
}

/// Search the catalogue and put films on the list, one after the other.
struct AddMovieSheet: View {
    @Environment(AppStore.self) private var store
    let close: () -> Void
    @ViewState private var query = ""
    @ViewState private var hits: [MovieHit]?
    @ViewState private var details: [String: Movie] = [:]
    @ViewState private var covers: [String: Data] = [:]
    @ViewState private var busy = false
    @ViewState private var problem: String?
    @FocusState private var focused: Bool

    init(query: String = "", close: @escaping () -> Void) { _query = ViewState(initialValue: query); self.close = close }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines), allowed = store.data.network.movies
        VStack(alignment: .leading, spacing: Theme.l) {
            HStack { Text("Film hinzufügen").font(Typo.headline); Spacer(); if busy { LoadingSpinner(size: 16) } }
            HStack(spacing: Theme.s) {
                Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(Theme.mutedText)
                TextField("Titel, auch auf Deutsch, oder IMDb-Link", text: $query).focused($focused)
            }
            .fieldBox(height: 42, focused: focused)
            if !allowed { permission }
            ScrollView {
                VStack(spacing: Theme.s) {
                    if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.ui(13)).foregroundStyle(Theme.red).frame(maxWidth: .infinity, alignment: .leading) }
                    if let hits, !q.isEmpty {
                        ForEach(hits) { h in row(h) }
                        if hits.isEmpty, !busy { Text("Dazu gibt es im Katalog nichts.").font(.ui(14)).foregroundStyle(Theme.mutedText).frame(maxWidth: .infinity, alignment: .leading) }
                    } else if busy {
                        ForEach(0..<4, id: \.self) { _ in skeleton }
                    }
                    if !q.isEmpty, !busy, !allowed || hits != nil || problem != nil, MovieCatalog.imdbID(q) == nil {
                        Button { store.addMovie(Movie(title: String(q.prefix(200)))); query = "" } label: {
                            Label("„\(q)“ ohne Cover und Wertung hinzufügen", systemImage: "plus").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(GhostButtonStyle()).font(.ui(13)).foregroundStyle(Theme.mutedText)
                    }
                }
            }
            .scrollIndicators(.never)
            HStack {
                Text("Quelle: Cinemeta, der offene Filmkatalog von Stremio").font(.ui(12)).foregroundStyle(Theme.mutedText)
                Spacer()
                Button("Fertig", action: close).buttonStyle(PrimaryButtonStyle(height: 34)).keyboardShortcut(.cancelAction)
            }
        }
        .padding(Theme.xl).frame(width: 600, height: 620)
        .onAppear { focused = true }
        .task(id: allowed ? q : "") { await search(q, allowed) }
    }

    private var permission: some View {
        HStack(alignment: .top, spacing: Theme.m) {
            Image(systemName: "network.slash").foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text("Für Cover und Wertungen braucht orguys das Internet").font(.ui(14, .medium))
                Text(NetworkFeature.movies.detail + " Sonst wird nichts gesendet.").font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Erlauben") { store.setNetwork(.movies, true) }.buttonStyle(PrimaryButtonStyle(height: 32))
        }
        .pageCard(padding: Theme.l)
    }

    private func row(_ h: MovieHit) -> some View {
        let m = details[h.id], listed = store.movie(imdb: h.id)
        return HStack(spacing: Theme.m) {
            Group {
                if let d = covers[h.id], let img = NSImage(data: d) { Image(nsImage: img).resizable().scaledToFill() }
                else { Rectangle().fill(Theme.fill).overlay { Image(systemName: "film").foregroundStyle(Theme.mutedText) } }
            }
            .frame(width: 52, height: 78).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                Text(h.title).font(.ui(15, .medium)).lineLimit(2)
                HStack(spacing: Theme.s) {
                    if let m { IMDbBadge(movie: m) }
                    Text([h.year.map(String.init), m?.lengthText, m?.genres.prefix(3).joined(separator: ", ")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.ui(12.5)).foregroundStyle(Theme.mutedText).lineLimit(1)
                }
            }
            Spacer(minLength: Theme.s)
            if let listed {
                Label(listed.isWatched ? "Gesehen" : "Auf der Liste", systemImage: "checkmark").font(.ui(13, .medium)).foregroundStyle(Theme.accent)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button { add(h) } label: { Label("Merken", systemImage: "plus") }.buttonStyle(OutlineButtonStyle()).disabled(m == nil)
                    .accessibilityLabel("\(h.title) merken")
            }
        }
        .padding(Theme.s)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.cardColor))
        .animation(Theme.snappy, value: listed != nil)
    }

    private var skeleton: some View {
        HStack(spacing: Theme.m) {
            SkeletonBlock(width: 52, height: 78)
            VStack(alignment: .leading, spacing: 10) { SkeletonBlock(width: 220, height: 13); SkeletonBlock(width: 150, height: 10) }
            Spacer()
        }
        .padding(Theme.s)
    }

    private func add(_ h: MovieHit) {
        guard let m = details[h.id] else { return }
        store.addMovie(m, poster: covers[h.id])
    }

    private func search(_ q: String, _ allowed: Bool) async {
        problem = nil
        guard allowed, q.count >= 2 else { hits = nil; busy = false; return }
        // Only once typing pauses, so half words are not sent.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        busy = true
        do {
            let found = try await MovieService.search(q)
            guard !Task.isCancelled else { return }
            hits = found
            await withTaskGroup(of: (String, Movie?, Data?).self) { g in
                for h in found where details[h.id] == nil { g.addTask { (h.id, try? await MovieService.details(h.id), nil) } }
                for h in found where covers[h.id] == nil { g.addTask { (h.id, nil, await MovieService.poster(h.id)) } }
                for await (id, m, d) in g where !Task.isCancelled {
                    if let m { details[id] = m }
                    if let d { covers[id] = d }
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            hits = nil
            problem = (error as? URLError)?.code == .notConnectedToInternet ? "Keine Internetverbindung." : error.localizedDescription
        }
        if !Task.isCancelled { busy = false }
    }
}
