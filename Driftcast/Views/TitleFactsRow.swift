import SwiftUI

/// Under a video's title in the details panel: the year, length and network on one line,
/// the genres on the next and, for an episode, its air date on a third. The year leads the
/// first line in black, the rest being gray (the user's request, 2026-11-22).
///
/// The genres keep to one line: a list too long for the room is cut short with "…" (the
/// user's call the same day; it wrapped). The ratings were beside these lines at the right
/// edge, or under them, centered, when they didn't fit (2026-11-22). After 1.1.8 they are a
/// row of their own (`RatingBadges`; the user's placing, 2026-12-12: Play under the genres,
/// the marks under it, the ratings under those).
struct TitleFactsRow: View {
    /// "2008", or nil.
    let year: String?
    /// "1h 0m · AMC", or nil.
    let facts: String?
    /// "Drama, Crime, Thriller", or nil.
    let genres: String?
    /// An episode's air date, "2002-11-03": a third line, "Aired 2002-11-03", under the genres
    /// (the user's placing, 2026-11-22; it was a row of its own further down).
    var aired: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let year {
                line(Text(year).foregroundColor(.primary) + Text(facts.map { " · " + $0 } ?? "").foregroundColor(.secondary), wraps: true)
            } else if let facts {
                line(Text(facts).foregroundColor(.secondary), wraps: true)
            }
            if let genres {
                // One line, cut short with "…". Its ideal width is small on purpose: asked
                // how wide it would like to be, it would say the whole list (the ratings beside
                // it were judged by that until 1.1.8).
                Text(genres)
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(idealWidth: 40, maxWidth: .infinity, alignment: .leading)
                    .help(genres)
            }
            if let aired { line(Text("Aired \(aired)").foregroundColor(.secondary), wraps: false) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func line(_ words: Text, wraps: Bool) -> some View {
        let shown = words.font(.callout)
        if wraps {
            shown.fixedSize(horizontal: false, vertical: true)
        } else {
            shown.lineLimit(1).fixedSize()
        }
    }
}

/// A video's review scores, each in a gray box: "8.3/10" over "IMDb", "88%" over "Rotten
/// Tomatoes". A row of their own in the details panel after 1.1.8, under Play and the marks.
struct RatingBadges: View {
    let ratings: [MovieDetails.Rating]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(ratings, id: \.source) { rating in
                VStack(spacing: 1) {
                    Text(rating.value).font(.callout.weight(.semibold)).monospacedDigit()
                    Text(rating.source).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize()
    }
}
