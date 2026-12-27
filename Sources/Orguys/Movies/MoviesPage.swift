import SwiftUI
import OrguysCore

/// "Filme": a big film on top, rows to browse, or one genre as a grid.
struct MoviesPage: View {
    @Environment(AppStore.self) private var store
    @AppStorage("movies.sort") private var sort = MovieSort.added
    var scrolls = true

    var body: some View {
        let q = store.movieSearch.trimmingCharacters(in: .whitespaces)
        Group {
            if store.data.movies.isEmpty { empty }
            else if !q.isEmpty {
                grid("Suche", store.data.movies.filter { GlobalSearch.score(q, title: $0.title, body: ($0.tags + $0.genres + $0.directors + $0.cast).joined(separator: " ")) != nil })
            } else {
                switch store.movieRoute {
                case .start: start
                case .all: grid("Alle Filme", store.data.movies.filter { !$0.isWatched })
                case .seen: grid("Schon gesehen", store.data.movies.filter(\.isWatched))
                case .tag(let t): grid(t, store.data.movies.filter { !$0.isWatched && $0.tags.contains(t) })
                case .genre(let g): grid(g, store.data.movies.filter { !$0.isWatched && $0.genres.contains(g) })
                }
            }
        }
        .transition(.opacity)
        .animation(Theme.snappy, value: store.movieRoute)
        .task { await store.loadMissingMoviePictures() }
    }

    private func open(_ m: Movie) { store.sheet = .movie(m.id) }

    // MARK: Start

    private var start: some View {
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xxl) {
                if let m = MovieShelves.featured(store.data.movies) { MovieHero(movie: m) { open(m) } }
                ForEach(MovieShelves.rows(store.data.movies)) { s in
                    MovieRow(shelf: s, open: open)
                }
            }
            .padding(.top, MovieShelves.featured(store.data.movies) == nil ? Theme.xl : 0)
            .padding(.bottom, Theme.xxl)
        }
        .animation(Theme.snappy, value: store.data.movies)
    }

    // MARK: Grid

    private func grid(_ title: String, _ movies: [Movie]) -> some View {
        MaybeScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: Theme.xl) {
                HStack(spacing: Theme.m) {
                    Text(title).font(Typo.title).lineLimit(1)
                    CountPill(n: movies.count)
                    Spacer()
                    Menu {
                        Picker("Sortieren", selection: $sort) { ForEach(MovieSort.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.inline).labelsHidden()
                    } label: { Label(sort.label, systemImage: "arrow.up.arrow.down").font(.ui(13)) }
                        .menuStyle(.button).buttonStyle(OutlineButtonStyle()).fixedSize().help("Sortieren")
                }
                if movies.isEmpty {
                    Text(store.movieSearch.isEmpty ? "Hier ist gerade nichts." : "Kein Film auf deiner Liste passt dazu.").font(.ui(14)).foregroundStyle(Theme.mutedText)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 190), spacing: Theme.gutter)], alignment: .leading, spacing: Theme.xl) {
                    ForEach(MovieShelves.sorted(movies, by: sort)) { m in MovieCard(movie: m) { open(m) } }
                }
            }
            .padding(Theme.xl)
        }
        .animation(Theme.snappy, value: sort)
    }

    private var empty: some View {
        VStack(spacing: Theme.l) {
            ZStack {
                ForEach(0..<3) { i in
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LinearGradient(colors: [[Theme.Green.s700, Theme.Beige.s700, Theme.Green.s500][i], Theme.Green.s900], startPoint: .top, endPoint: .bottom))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.12)))
                        .frame(width: 84, height: 126)
                        .rotationEffect(.degrees(Double(i - 1) * 12), anchor: .bottom)
                        .offset(x: CGFloat(i - 1) * 34)
                }
                Image(systemName: "popcorn").font(.system(size: 30)).foregroundStyle(Theme.beige)
            }
            .padding(.bottom, Theme.m)
            .accessibilityHidden(true)
            Text("Was wollt ihr noch schauen?").font(.ui(24, .semibold)).tracking(-0.3)
            Text("Such einen Film, und er landet mit Cover, IMDb-Wertung und Genre auf deiner Liste.")
                .font(.ui(14.5)).foregroundStyle(Theme.mutedText).multilineTextAlignment(.center).frame(maxWidth: 380)
            Button { store.sheet = .addMovie } label: { Label("Ersten Film suchen", systemImage: "magnifyingglass") }.buttonStyle(PrimaryButtonStyle(height: 40))
        }
        .padding(Theme.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The film of the day across the whole width.
private struct MovieHero: View {
    @Environment(AppStore.self) private var store
    let movie: Movie
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            Spacer(minLength: 0)
            Text("Vorschlag für heute").font(.ui(12.5, .semibold)).foregroundStyle(Theme.accent)
            Text(movie.title).font(.ui(38, .bold)).tracking(-0.8).lineLimit(2).minimumScaleFactor(0.6)
            MovieFacts(movie: movie)
            if !movie.tags.isEmpty { HStack(spacing: 6) { ForEach(movie.tags.prefix(4), id: \.self) { TagMark(name: $0) } } }
            if let p = movie.plot { Text(p).font(.ui(14.5)).lineSpacing(3).lineLimit(3).foregroundStyle(Theme.foreground.opacity(0.85)) }
            HStack(spacing: Theme.s) {
                Button(action: open) { Label("Details", systemImage: "info.circle") }.buttonStyle(PrimaryButtonStyle(height: 38))
                Button { store.setMovieSeen(movie.id, true) } label: { Label("Gesehen", systemImage: "checkmark") }.buttonStyle(OutlineButtonStyle(height: 38))
            }
            .padding(.top, Theme.xs)
        }
        .frame(maxWidth: 520, alignment: .leading)
        .padding(.horizontal, Theme.xl).padding(.bottom, Theme.l)
        .frame(maxWidth: .infinity, minHeight: 380, maxHeight: 380, alignment: .leading)
        .background {
            GeometryReader { g in
                if let img = RecipeImages.image(movie.backdropFile) {
                    Image(nsImage: img).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height, alignment: .top).clipped()
                        // Fades into the page on the left and below, so the text stays readable.
                        .overlay(.black.opacity(0.18))
                        .overlay(LinearGradient(stops: [.init(color: .black.opacity(0.9), location: 0), .init(color: .black.opacity(0.72), location: 0.5), .init(color: .clear, location: 1)],
                                                startPoint: .leading, endPoint: .init(x: 0.95, y: 0.5)))
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.62), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                } else {
                    LinearGradient(colors: [Theme.Green.s800, .clear], startPoint: .topTrailing, endPoint: .bottomLeading)
                }
            }
        }
        .id(movie.id)
        .transition(.opacity)
    }
}

/// Rating, year, length and genres in one line.
struct MovieFacts: View {
    let movie: Movie
    var body: some View {
        HStack(spacing: Theme.m) {
            IMDbBadge(movie: movie, large: true)
            let facts = [movie.year.map(String.init), movie.lengthText, movie.genres.isEmpty ? nil : movie.genres.prefix(3).joined(separator: ", ")].compactMap { $0 }
            Text(facts.joined(separator: "  ·  ")).font(.ui(13.5)).foregroundStyle(Theme.foreground.opacity(0.8)).lineLimit(1)
        }
    }
}

/// One row that moves sideways; arrows appear at its ends while the mouse is over it.
private struct MovieRow: View {
    @Environment(AppStore.self) private var store
    let shelf: MovieShelf
    let open: (Movie) -> Void
    @ViewState private var hover = false
    @ViewState private var position = ScrollPosition(edge: .leading)
    @ViewState private var view = Place()
    private struct Place: Equatable { var x: CGFloat = 0, width: CGFloat = 0, content: CGFloat = 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            Button {
                store.movieRoute = shelf.tag.map { .tag($0) } ?? shelf.genre.map { .genre($0) } ?? (shelf.movies.first?.isWatched == true ? .seen : .all)
            } label: {
                HStack(spacing: 6) {
                    Text(shelf.title).font(.ui(17, .semibold))
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.accent)
                        .opacity(hover ? 1 : 0).offset(x: hover ? 0 : -4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.horizontal, Theme.xl).help("Alle zeigen")
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Theme.m) {
                    ForEach(shelf.movies) { m in MovieCard(movie: m) { open(m) }.frame(width: 152) }
                }
                .padding(.horizontal, Theme.xl)
            }
            .scrollIndicators(.never).scrollClipDisabled()
            .scrollPosition($position)
            .onScrollGeometryChange(for: Place.self) { Place(x: $0.contentOffset.x, width: $0.containerSize.width, content: $0.contentSize.width) } action: { view = $1 }
            .frame(height: 282)
            .overlay(alignment: .leading) { if hover, view.x > 4 { arrow("chevron.left", -1) } }
            .overlay(alignment: .trailing) { if hover, view.x + view.width < view.content - 4 { arrow("chevron.right", 1) } }
        }
        .onHover { hover = $0 }
        .animation(Theme.quick, value: hover)
    }

    private func arrow(_ symbol: String, _ way: CGFloat) -> some View {
        Button {
            let x = min(max(0, view.x + way * (view.width - 180)), max(0, view.content - view.width))
            withAnimation(.spring(duration: 0.55, bounce: 0.1)) { position.scrollTo(x: x) }
        } label: {
            Image(systemName: symbol).font(.system(size: 16, weight: .bold))
                .frame(width: 40, height: 228)
                .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.horizontal, 4).padding(.bottom, 54)
        .accessibilityLabel(way < 0 ? "Zurück" : "Weiter")
        .transition(.opacity)
    }
}

/// Side panel: search in the list, seen films, tags, genres.
struct MoviesPanel: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        @Bindable var store = store
        let open = store.data.movies.filter { !$0.isWatched }
        PanelHeader(title: "Filme") {
            Button { store.sheet = .addMovie } label: { Image(systemName: "plus") }
                .buttonStyle(GhostButtonStyle(padding: 6)).foregroundStyle(Theme.mutedText).help("Film hinzufügen").accessibilityLabel("Film hinzufügen")
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                SearchField(prompt: "In deiner Liste …", text: $store.movieSearch).padding(.bottom, Theme.s)
                row("Entdecken", "sparkles.tv", nil, .start)
                row("Alle Filme", "square.grid.2x2", open.count, .all)
                row("Schon gesehen", "checkmark.circle", store.data.movies.count - open.count, .seen)
                let tags = MovieTags.all(open)
                if !tags.isEmpty {
                    SectionLabel("Tags").padding(.horizontal, 10).padding(.top, Theme.m).padding(.bottom, Theme.xs)
                    ForEach(tags, id: \.name) { t in row(t.name, "tag", t.count, .tag(t.name)) }
                }
                let genres = MovieShelves.genres(open)
                if !genres.isEmpty {
                    SectionLabel("Genres").padding(.horizontal, 10).padding(.top, Theme.m).padding(.bottom, Theme.xs)
                    ForEach(genres, id: \.name) { g in row(g.name, "film", g.count, .genre(g.name)) }
                }
            }
            .padding(Theme.m)
        }
        .scrollIndicators(.never)
    }

    private func row(_ t: String, _ symbol: String, _ n: Int?, _ r: MovieRoute) -> some View {
        PanelRow(title: t, count: n, selected: store.movieRoute == r && store.movieSearch.isEmpty) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Theme.mutedText)
        } action: { store.movieSearch = ""; store.movieRoute = r }
    }
}
