import SwiftUI
import OrguysCore

/// The yellow IMDb mark with the rating.
struct IMDbBadge: View {
    let movie: Movie
    var large = false
    var body: some View {
        if let r = movie.ratingText {
            HStack(spacing: large ? 6 : 5) {
                Text("IMDb").font(.system(size: large ? 12 : 9.5, weight: .black)).foregroundStyle(.black)
                    .padding(.horizontal, large ? 5 : 4).padding(.vertical, large ? 2 : 1.5)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Color(hex: "#F5C518")))
                Text(r).font(.ui(large ? 15 : 12.5, .semibold)).monospacedDigit()
            }
            .fixedSize()
            .accessibilityElement().accessibilityLabel("IMDb-Wertung \(r) von 10")
        }
    }
}

/// Cover in 2:3; without a picture the title stands on a coloured card.
struct MoviePoster: View, Equatable {
    let title: String
    let file: String?
    var corner: CGFloat = 10
    init(_ m: Movie, corner: CGFloat = 10) { title = m.title; file = m.posterFile; self.corner = corner }

    var body: some View {
        Color.clear.aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                if let img = RecipeImages.image(file) {
                    Image(nsImage: img).resizable().interpolation(.high).scaledToFill()
                } else {
                    let c = Color(hex: Project.palette[title.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Project.palette.count])
                    LinearGradient(colors: [c.opacity(0.55), Theme.Green.s900], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(title).font(.ui(15, .semibold)).multilineTextAlignment(.center).minimumScaleFactor(0.5).padding(8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.white.opacity(0.08)))
            .accessibilityHidden(true)
    }
}

/// Cover, title, rating and genre. `picked` nil: opens the film; otherwise it is a choice for the Glücksrad.
struct MovieCard: View {
    @Environment(AppStore.self) private var store
    let movie: Movie
    var picked: Bool?
    let action: () -> Void
    @ViewState private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                MoviePoster(movie).equatable()
                    .overlay {
                        if picked == true { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent, lineWidth: 3) }
                    }
                    .overlay(alignment: .topTrailing) {
                        if let picked { PickMark(on: picked).padding(8) }
                        else if movie.isWatched {
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.onAccent)
                                .frame(width: 22, height: 22).background(Circle().fill(Theme.accent)).padding(8)
                                .accessibilityLabel("Gesehen")
                        }
                    }
                    .shadow(color: .black.opacity(hover ? 0.55 : 0.25), radius: hover ? 16 : 5, y: hover ? 10 : 3)
                    .scaleEffect(hover ? 1.05 : 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(movie.title).font(.ui(13.5, .medium)).lineLimit(1)
                    HStack(spacing: 7) {
                        IMDbBadge(movie: movie)
                        Text(movie.genres.prefix(2).joined(separator: ", ")).font(.ui(12)).foregroundStyle(Theme.mutedText).lineLimit(1)
                    }
                    .frame(height: 18)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .zIndex(hover ? 1 : 0)
        .animation(.spring(duration: 0.3, bounce: 0.25), value: hover)
        .animation(Theme.snappy, value: picked)
        .help(movie.title)
        .accessibilityAddTraits(picked == true ? .isSelected : [])
        .contextMenu {
            Button("Details") { store.sheet = .movie(movie.id) }
            Button(movie.isWatched ? "Zurück auf die Liste" : "Als gesehen markieren") { store.setMovieSeen(movie.id, !movie.isWatched) }
            Button("Entfernen", role: .destructive) { store.deleteMovie(movie.id) }
        }
    }
}

/// Square tick for choosing several entries.
struct PickMark: View {
    let on: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? Theme.accent : Color.black.opacity(0.45))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(on ? .clear : Theme.control, lineWidth: 1.5))
            .overlay {
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.onAccent).transition(.scale.combined(with: .opacity)) }
            }
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
    }
}
