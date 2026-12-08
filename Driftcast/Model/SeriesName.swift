import Foundation

/// Works out which files in a batch belong to one show, and to which season of it, so that each
/// season can go into a playlist of its own ("Sopranos.S1.E11.dolby.mp4",
/// "Sopranos.S1.E12.dolby.mp4" -> "Sopranos S1").
enum SeriesName {
    struct Group: Equatable {
        /// The show's name alone.
        var show: String
        /// The season these episodes are from, when their names say.
        var season: Int?
        /// Positions in the list of names that was passed in.
        var members: [Int]

        /// What the playlist is called: "Sopranos S1", or "Sopranos" with no season to go by.
        var title: String { season.map { "\(show) S\($0)" } ?? show }
    }

    /// Where the show's name ends and the episode starts: S01E02, S1 E11, 1x02, Season 1,
    /// Episode 3, Ep 3, E03, Part 2, and the " - 03" used by fan releases. Since 2026-12-04 also
    /// two episodes in one file ("S02E12E13", "S02E12-E13"), and the "[01]" of fan releases
    /// (`MediaTitle`'s markers say the same).
    private static let markers: [NSRegularExpression] = [
        #"\bS\d{1,2}\s*[-x]?\s*E\d{1,3}(?:(?:-?E\d{1,3})+|-\d{1,3})?\b"#,
        #"\b\d{1,2}x\d{2,3}\b"#,
        #"\bSeason\s*\d{1,2}\b"#,
        #"\b(?:Episode|Ep|E|Part|Pt|Chapter|Volume|Vol|Disc|CD)\s*#?\d{1,4}\b"#,
        #"\s[-–]\s*\d{1,4}\b"#,
        #"\s*\[(?!(?:19[2-9]\d|20\d\d)\])\d{1,4}(?:v\d{1,2})?\](?=\s*$|\s*[\[\(])"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// "S.H.I.E.L.D", "M.A.S.H", "S.W.A.T", "A.K.A": three or more single letters with dots
    /// between them are an abbreviation's own dots, not a release name's spaces.
    private static let initials = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9])(?:[A-Za-z]\.){2,}[A-Za-z](?![A-Za-z0-9])"#)

    /// File name (no extension) with dots and underscores as spaces and release-group tags
    /// such as "[Group]" removed from the front.
    static func normalize(_ name: String) -> String {
        // An abbreviation keeps its dots (since 1.1.7 build 24): "Agents.of.S.H.I.E.L.D.S01E01"
        // was "Agents of S H I E L D", on its row and in what was looked up online.
        let keep = "\u{E000}"   // stands in for a kept dot while the others go
        var s = name
        for m in initials.matches(in: name, range: NSRange(name.startIndex..., in: name)).reversed() {
            guard let r = Range(m.range, in: s) else { continue }
            s.replaceSubrange(r, with: s[r].replacingOccurrences(of: ".", with: keep))
        }
        s = s.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
        while let r = s.range(of: #"^\s*[\[\(][^\]\)]*[\]\)]\s*"#, options: .regularExpression),
              isReleaseGroup(String(s[r]), before: s[r.upperBound...]) {
            s.removeSubrange(r)
        }
        return s.split(separator: " ").joined(separator: " ").replacingOccurrences(of: keep, with: ".")
    }

    /// Whether a bracket at the front of a name holds a release group ("[Group] Show - 03")
    /// rather than the start of the title. "(500) Days of Summer" opens with a number in round
    /// brackets, and "[REC] (2007)" has nothing after its bracket but a year and release tags:
    /// taken as groups, the first lost its number and the second its whole name.
    private static func isReleaseGroup(_ group: String, before rest: Substring) -> Bool {
        let inside = group.trimmingCharacters(in: CharacterSet(charactersIn: " []()"))
        let isYear = inside.count == 4 && (inside.hasPrefix("19") || inside.hasPrefix("20"))
        if group.trimmingCharacters(in: .whitespaces).hasPrefix("("), !inside.isEmpty,
           inside.allSatisfy(\.isNumber), !isYear { return false }
        return rest.split(separator: " ").contains { $0.contains(where: \.isLetter) && !MediaTitle.isReleaseTag($0) }
    }

    /// A show's name, trimmed. Before "S01E02" or "1x02" a name can be a number or a single
    /// letter ("24", "1883", "9-1-1", "V"); before the looser markers ("Part 2", " - 03") it
    /// needs letters, so that a bare number isn't taken for a show.
    private static func tidy(_ title: String, numbersAllowed: Bool = false) -> String? {
        let trimmed = title.trimmingCharacters(in: CharacterSet(charactersIn: " -–:,([{#"))
        if numbersAllowed {
            guard trimmed.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        } else {
            guard trimmed.count >= 2, trimmed.contains(where: \.isLetter) else { return nil }
        }
        // All-lowercase file names read better capitalized as a playlist name.
        return trimmed == trimmed.lowercased() ? MediaTitle.capitalizedWords(trimmed) : trimmed
    }

    /// The show's name when the file name carries an episode marker, otherwise nil.
    static func title(fromFileName name: String) -> String? {
        // Words written with hyphens are read as the list reads them: "the-sopranos-s01e01"
        // was shown as "The Sopranos S1 E1" and put in a playlist called "The-Sopranos S1",
        // beside the "The Sopranos S1" it belonged in (until 1.1.7).
        let s = normalize(MediaTitle.wordsFromSlug(name))
        let whole = NSRange(s.startIndex..., in: s)
        // The marker that comes first in the name, and which kind it is.
        let found = markers.enumerated().compactMap { kind, marker in
            marker.firstMatch(in: s, range: whole).map { (kind: kind, at: $0.range.location) }
        }
        guard let first = found.min(by: { ($0.at, $0.kind) < ($1.at, $1.kind) }),
              let end = Range(NSRange(location: 0, length: first.at), in: s) else { return nil }
        return tidy(String(s[end]), numbersAllowed: first.kind < 2)
    }

    /// For names without episode markers ("Lecture 01", "Lecture 02"): what they all start
    /// with, if that is most of the name rather than a shared "The".
    static func commonTitle(_ names: [String]) -> String? {
        let cleaned = names.map { normalize(MediaTitle.wordsFromSlug($0)) }
        guard cleaned.count >= 2, Set(cleaned.map { $0.lowercased() }).count >= 2, var prefix = cleaned.first else { return nil }
        for name in cleaned.dropFirst() {
            prefix = String(zip(prefix, name).prefix { $0.0.lowercased() == $0.1.lowercased() }.map(\.0))
        }
        // Don't stop in the middle of a word or a number.
        let cutsWord = cleaned.contains { name in
            guard name.count > prefix.count, let last = prefix.last else { return false }
            let next = name[name.index(name.startIndex, offsetBy: prefix.count)]
            return last.isLetter && next.isLetter
        }
        if cutsWord { prefix = prefix.split(separator: " ").dropLast().joined(separator: " ") }
        while let last = prefix.last, last.isNumber || " -–:,([{#".contains(last) { prefix.removeLast() }
        let shortest = cleaned.map(\.count).min() ?? 0
        guard prefix.count >= 4, prefix.count * 2 >= shortest else { return nil }
        return tidy(prefix)
    }

    /// What the playlist of this episode's season is called ("The.Wire.S02E05.720p" -> "The
    /// Wire S2"), for a file whose name gives both a show and a season. An episode added on
    /// its own joins that playlist when there is one, and otherwise stays where it was put.
    static func seasonPlaylist(forFileName name: String) -> String? {
        guard let show = title(fromFileName: name), let season = MediaTitle.parse(fileName: name).season else { return nil }
        return Group(show: show, season: season, members: []).title
    }

    /// `seasonPlaylist(forFileName:)` of a file, whose name may leave its show to its folder
    /// ("Breaking Bad/Season 1/S01E01 - Pilot.mkv" is in "Breaking Bad S1", 2026-12-04).
    static func seasonPlaylist(for url: URL) -> String? {
        seasonPlaylist(forFileName: MediaTitle.fullName(of: url))
    }

    /// Splits a batch of file names into shows (two or more files each) and everything else.
    /// A show is split again by season, a group for each in season order ("Sopranos S1",
    /// "Sopranos S2"); a season with a single episode in the batch still gets its group, since
    /// the rest of the batch says it is a show. Episodes that carry no season number stay
    /// together under the show's name. One file of a show on its own is left in `rest`: a
    /// playlist isn't made for a single video (see `seasonPlaylist` for where it may go).
    static func group(_ names: [String]) -> (series: [Group], rest: [Int]) {
        var order: [String] = []
        var byKey: [String: Group] = [:]
        var unmarked: [Int] = []
        for (i, name) in names.enumerated() {
            guard let title = title(fromFileName: name) else { unmarked.append(i); continue }
            let key = title.lowercased()
            if byKey[key] == nil { order.append(key); byKey[key] = Group(show: title, season: nil, members: []) }
            byKey[key]?.members.append(i)
        }
        var series: [Group] = []
        var rest: [Int] = []
        for key in order {
            guard let g = byKey[key] else { continue }
            guard g.members.count >= 2 else { rest += g.members; continue }
            // The season as the rows show it ("Sopranos S1 E11"), so a playlist's name agrees with what is in it.
            let bySeason = Dictionary(grouping: g.members) { MediaTitle.parse(fileName: names[$0]).season }
            for season in bySeason.keys.sorted(by: { ($0 ?? .max) < ($1 ?? .max) }) {
                series.append(Group(show: g.show, season: season, members: bySeason[season] ?? []))
            }
        }
        if let title = commonTitle(unmarked.map { names[$0] }) {
            series.append(Group(show: title, season: nil, members: unmarked))
        } else {
            rest += unmarked
        }
        return (series, rest.sorted())
    }
}
