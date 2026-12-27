import SwiftUI
import OrguysCore

/// The films in the draw, all visible at once. While drawing, a highlight races over the covers and darkens the rest.
struct FilmWall: View {
    let films: [Movie]
    let run: WheelRun?
    let started: Date
    let winner: Int?
    let size: CGSize
    /// The highlight has moved on; `calm` 0 … 1 grows as it slows down.
    let step: (_ calm: Double) -> Void

    private static let gap: CGFloat = 8

    /// Number of columns that gives the largest covers.
    static func columns(_ n: Int, in s: CGSize) -> (count: Int, width: CGFloat) {
        var best = (1, CGFloat(0))
        for c in 1...max(n, 1) {
            let rows = CGFloat((max(n, 1) + c - 1) / c)
            let w = min((s.width - CGFloat(c - 1) * gap) / CGFloat(c), (s.height - (rows - 1) * gap) / rows / 1.5, 200)
            if w > best.1 { best = (c, w) }
        }
        return best
    }

    var body: some View {
        let (columns, width) = Self.columns(films.count, in: size)
        TimelineView(.animation(paused: run == nil)) { tl in
            let t = tl.date.timeIntervalSince(started), lit = run?.index(at: t)
            VStack(spacing: Self.gap) {
                ForEach(Array(stride(from: 0, to: films.count, by: columns)), id: \.self) { row in
                    let cells = row..<min(row + columns, films.count)
                    HStack(spacing: Self.gap) {
                        ForEach(cells, id: \.self) { i in
                            tile(films[i], width, on: lit == i, won: winner == i,
                                 shade: run?.shade(i, at: t) ?? (winner == nil || winner == i ? 0 : 1))
                        }
                    }
                    .zIndex((lit ?? winner).map(cells.contains) == true ? 1 : 0)
                }
            }
            .onChange(of: lit) { _, now in
                guard let run, now != nil else { return }
                step(min(1, max(0, t / run.duration - 0.35) / 0.55))
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement().accessibilityLabel("\(films.count) Filme zur Auswahl")
    }

    private func tile(_ m: Movie, _ w: CGFloat, on: Bool, won: Bool, shade: Double) -> some View {
        let corner = max(4, w * 0.06), shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        return MoviePoster(m, corner: corner).equatable().frame(width: w)
            // Lightly while it runs, more once one has won.
            .overlay(shape.fill(.black.opacity((winner == nil ? 0.42 : 0.62) * shade)))
            .overlay { if on || won { shape.strokeBorder(Theme.lime, lineWidth: max(2, w * 0.022)) } }
            .shadow(color: Theme.lime.opacity(won ? 0.75 : on ? 0.45 : 0), radius: won ? 22 : 10)
            .scaleEffect(won ? 1.12 : on ? 1.05 : 1)
            .zIndex(on || won ? 1 : 0)
            .animation(.spring(duration: 0.5, bounce: 0.45), value: won)
    }
}
