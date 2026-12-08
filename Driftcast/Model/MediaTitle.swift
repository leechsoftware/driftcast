import Foundation

/// What a file name says about the film or episode in it: "Heat.1995.1080p.BluRay.x264" is
/// Heat from 1995, "Sopranos.S1.E11.dolby" is Sopranos, season 1, episode 11. Used to search
/// film databases and OpenSubtitles, and to show a file by name rather than as a release name.
struct MediaTitle: Equatable, Hashable, Sendable, Codable {
    var title: String
    var year: Int?
    var season: Int?
    var episode: Int?
    /// The country an episode's show is named with, the way release names tell apart two shows
    /// of one name ("The.Office.US.S01E01"): "US", "UK" or "AU". Used to pick the show online.
    var country: String?
    /// An episode's show as the file name writes it, when a year or a country was taken off the
    /// end of it ("Doctor Who 2005", "The Office US"). That is the name shown; `title`, `year`
    /// and `country` are what is looked up.
    var writtenTitle: String?
    /// The very entry the person picked from Search by Title's results, as "tvmaze:169",
    /// "wikipedia:Heat (1995 film)" or "imdb:tt0113277": looked up by that and nothing else.
    /// (The list was in the app for one evening, 2026-11-29; picks saved then still count.)
    var pick: String?
    /// The last of two or more episodes in one file ("Friends.S02E12E13", "S02E12-E13"): 13.
    /// Shown with the first ("S2 E12–13"); the lookup asks for the first (2026-12-04).
    var lastEpisode: Int?

    var isEpisode: Bool { episode != nil }

    /// "12–13" for a file of two episodes, "12" for one.
    private var episodeNumbers: String? {
        guard let episode else { return nil }
        if let lastEpisode, lastEpisode > episode { return "\(episode)\u{2013}\(lastEpisode)" }
        return "\(episode)"
    }

    /// The film or show as it is shown: "Doctor Who 2005", where the lookup asks for "Doctor Who".
    var shownTitle: String { writtenTitle ?? title }

    /// The words to search a database with ("Heat 1995", "Sopranos", "Doctor Who 2005").
    var searchQuery: String { writtenTitle ?? year.map { "\(title) \($0)" } ?? title }

    /// The same episode with its show's name as the file writes it, nothing taken out of it.
    /// A second try online, for a show whose name does end in a year: "Space 1999".
    var asWritten: MediaTitle? {
        guard let writtenTitle else { return nil }
        return MediaTitle(title: writtenTitle, season: season, episode: episode)
    }

    /// "Season 1, Episode 11" / "Episode 11" / "Season 2, Episodes 12–13".
    var episodeLabel: String? {
        guard let numbers = episodeNumbers else { return nil }
        let word = numbers.contains("\u{2013}") ? "Episodes" : "Episode"
        if let season { return "Season \(season), \(word) \(numbers)" }
        return "\(word) \(numbers)"
    }

    /// "S4 E7" / "E12" / "S2 E12–13": the episode's number for a title line.
    var episodeTag: String? {
        guard let numbers = episodeNumbers else { return nil }
        return season.map { "S\($0) E\(numbers)" } ?? "E\(numbers)"
    }

    /// What follows the name on a title line, kept whole when the name is shortened: the
    /// episode's number, else the film's year in brackets.
    var titleTag: String? { episodeTag ?? year.map { "(\($0))" } }

    /// The file as people read it: "The Sopranos S4 E7", "Heat (1995)". The release name's
    /// dots, quality, encoding, group and extension are left out.
    var displayName: String { titleTag.map { "\(shownTitle) \($0)" } ?? shownTitle }

    /// The lines on the TV's own pause and seek panel. An episode is its season and episode
    /// alone, "Season 4, Episode 7", without the show's name (the user's request, 2026-12-02;
    /// from 2026-11-29 it was "The Sopranos · Season 4, Episode 7" when that fitted on a line,
    /// else the name over the number). A film is its name alone, without the year once it has
    /// been found online (the poster card showed it); an unknown film keeps the year, the only
    /// hint of which one it is.
    func tvLines(lookedUp: Bool) -> (title: String, subtitle: String?) {
        if isEpisode, let label = episodeLabel { return (label, nil) }
        return (lookedUp ? title : displayName, nil)
    }

    /// One way release names write an episode's number, and which of its groups hold the season,
    /// the episode and a last episode (0 for none).
    private struct Marker {
        let pattern: NSRegularExpression
        let season: Int
        let episode: Int
        var last: [Int] = []
        var hasSeason: Bool { season != 0 }

        init(_ pattern: String, season: Int = 0, episode: Int, last: [Int] = []) {
            self.pattern = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
            self.season = season
            self.episode = episode
            self.last = last
        }
    }

    /// Tried in this order; the first that is in the name wins.
    private static let episodeMarkers: [Marker] = [
        // Two episodes in one file, "S02E12E13" or "S02E12-E13" or "S02E12-13" (2026-12-04): the
        // word boundary after the first number failed against the second "E", and the file was
        // taken for a film.
        Marker(#"\bS(\d{1,2})\s*[-x]?\s*E(\d{1,3})(?:(?:-?E\d{1,3})*-?E(\d{1,3})|-(\d{1,3}))?\b"#, season: 1, episode: 2, last: [3, 4]),
        Marker(#"\b(\d{1,2})x(\d{2,3})\b"#, season: 1, episode: 2),
        Marker(#"\bSeason\s*(\d{1,2})\b.*?\b(?:Episode|Ep|E)\s*(\d{1,3})\b"#, season: 1, episode: 2),
        Marker(#"\b(?:Episode|Ep)\s*#?(\d{1,4})\b"#, episode: 1),
        // "Show E03", and the "Show - 03" of fan releases, which `SeriesName` already groups.
        // Two to four digits, never four that could be a year, so "Concert - 2019" and "Rocky
        // - 2" are left alone, and only at the end of the name or before a bracket, a version
        // or a picture size, so "Party - 12 05 2023" (a date) is too. Four digits since 1.1.7
        // build 24: "One Piece - 1071" was a film called that.
        Marker(#"\bE(\d{2,4})\b"#, episode: 1),
        Marker(#"\s[-–]\s*((?!(?:19[2-9]\d|20\d\d)(?!\d))\d{2,4})(?=$|\s*[\[\(]|v\d|\s+[-–]\s|\s+\d{3,4}[pi]\b)"#, episode: 1),
        // "[VCB-Studio] Show [01][Ma10p_1080p][x265_flac]": a number of one to three digits in
        // square brackets after the title, with nothing else saying which episode it is, the
        // way fan releases write it (2026-12-04). Last, so any other marker comes first. Its
        // season is left unsaid, as with "Show - 03", and is looked up as season 1. A year
        // ("[2019]") stays one; other numbers of four digits are episodes too ("[1071]").
        Marker(#"\s*\[((?!(?:19[2-9]\d|20\d\d)\])\d{1,4})(?:v\d{1,2})?\](?=\s*$|\s*[\[\(])"#, episode: 1),
    ]

    /// The markers a name can start with, its show's name left to the folder it is in
    /// (`fullName(of:)`): all but the fan releases' two, which follow a title.
    private static var leadingMarkers: ArraySlice<Marker> { episodeMarkers.prefix(5) }

    private static let yearPattern = try! NSRegularExpression(pattern: #"\b(19[2-9]\d|20\d\d)\b"#)

    /// Words that end a film's title in release names. Compared as whole words.
    static let releaseTags: Set<String> = [
        "2160p", "1080p", "1080i", "720p", "576p", "480p", "4k", "uhd", "bluray", "blu-ray", "bdrip", "brrip",
        "bdremux", "remux", "web-dl", "webdl", "webrip", "hdtv", "hdrip", "dvdrip", "dvdscr", "x264", "x265",
        "h264", "h265", "h.264", "h.265", "hevc", "avc", "av1", "xvid", "divx", "hdr", "hdr10", "hdr10+", "dolby",
        "atmos", "aac", "aac2", "ac3", "dd5", "ddp", "ddp5", "dts", "dts-hd", "truehd", "eac3", "flac", "multi",
        "proper", "repack", "internal", "limited", "extended", "unrated", "remastered", "amzn", "nf", "hmax",
        "dsnp", "atvp", "10bit", "8bit", "hybrid", "criterion", "sdr", "dv",
    ]

    static func parse(fileName: String) -> MediaTitle {
        // A camera's counter can look like a year ("IMG_2019" is not a film from 2019), and
        // nothing else in such a name says what the video is.
        var found = isDeviceRecording(fileName: fileName) ? plainTitle(fileName) : read(fileName)
        // Cleaning can leave nothing to show; then the name is shown as the file has it.
        if !found.title.contains(where: { $0.isLetter || $0.isNumber }) {
            found = MediaTitle(title: fileName.trimmingCharacters(in: .whitespaces))
        }
        return found
    }

    /// What the file at `url` is: `parse(fileName:)` of its name, with its show's name taken
    /// from its folder when the name starts with the episode's number (`fullName(of:)`).
    static func parse(url: URL) -> MediaTitle {
        // A sound file's number is its track's, not an episode's: "Pink Floyd - The Wall - 05 -
        // Another Brick in the Wall.flac" was shown as "Pink Floyd - The Wall E5" and looked
        // up as a television episode (until 1.1.7). Its name is shown as words.
        if soundExtensions.contains(url.pathExtension.lowercased()) {
            let name = url.deletingPathExtension().lastPathComponent
            let found = plainTitle(name)
            return found.title.contains(where: { $0.isLetter || $0.isNumber }) ? found : MediaTitle(title: name)
        }
        return parse(fileName: fullName(of: url))
    }

    /// The sound files among `Library.videoExtensions`.
    static let soundExtensions: Set<String> = ["mp3", "m4a", "flac", "wav", "aac", "ogg", "opus"]

    /// The file's name without its extension, with its show's name put in front when the name
    /// starts with the episode's number: "Breaking Bad/Season 1/S01E01 - Pilot.mkv" is "Breaking
    /// Bad S01E01 - Pilot", and "Breaking Bad/Season 2/E05.mkv" "Breaking Bad Season 2 E05".
    /// Read alone, such a name was a film called "S01E01 - Pilot", looked up online as one, and
    /// its season had no playlist (2026-12-04). The show is the folder the file is in, or the
    /// one above it when that is a season's ("Season 1", "Series 2", "S01", "Specials"). With
    /// no such folder (the file is in Downloads, or at the top of a disk), the name as it is.
    static func fullName(of url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        guard let marker = leadingMarker(name) else { return numberedInSeason(name, at: url) ?? name }
        guard let (show, folderSeason) = folderShow(of: url) else { return name }
        let season = marker.hasSeason ? "" : folderSeason.map { "Season \($0) " } ?? ""
        let whole = "\(show) \(season)\(name)"
        // "Star Wars/Episode 4 A New Hope 1977.mkv" is still a film, and keeps its own name.
        return parse(fileName: whole).isEpisode ? whole : name
    }

    /// A name that starts with a bare number, in a folder that says the season: "Breaking
    /// Bad/Season 1/01 - Pilot.mkv" is "Breaking Bad S01E01 - Pilot", and "Show/Season 2/5.mkv"
    /// "Show S02E05" (since 1.1.7 build 24; such a file was a film called "01 - Pilot"). One
    /// to three digits, then the end of the name or a space, dot, underscore or hyphen with no
    /// digit after it, so a date ("01-02-2024") and "2001 A Space Odyssey" are left alone.
    /// Only with a season's folder: anywhere else a number at the front says nothing.
    private static let leadingNumber = try! NSRegularExpression(pattern: #"^(\d{1,3})(?=$|[\s._-]+(?!\d))"#)

    private static func numberedInSeason(_ name: String, at url: URL) -> String? {
        guard let m = leadingNumber.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let digits = Range(m.range(at: 1), in: name), let episode = Int(name[digits]),
              let (show, folderSeason) = folderShow(of: url), let season = folderSeason else { return nil }
        let whole = "\(show) S\(String(format: "%02d", season))E\(String(format: "%02d", episode))\(name[digits.upperBound...])"
        return parse(fileName: whole).isEpisode ? whole : nil
    }

    /// Whether a file name starts with an episode's number ("S01E01 - Pilot", "1x01", "E05"):
    /// a name with no show's name in it. Read as if one came first, so that "Episode 4 A New
    /// Hope 1977" is still a film.
    static func startsWithEpisode(fileName: String) -> Bool {
        leadingMarker(fileName) != nil && parse(fileName: "Title " + fileName).isEpisode
    }

    private static func leadingMarker(_ name: String) -> Marker? {
        let s = SeriesName.normalize(wordsFromSlug(withoutTrailingTags(name)))
        let whole = NSRange(s.startIndex..., in: s)
        return leadingMarkers.first { $0.pattern.firstMatch(in: s, range: whole)?.range.location == 0 }
    }

    private static let seasonFolder = try! NSRegularExpression(
        pattern: #"^(?:season|series|s)[\s._-]*(\d{1,3})(?:\s*[\(\[].*)?$|^specials?$"#, options: [.caseInsensitive])

    /// Folders that hold videos of every kind, named after nothing in them.
    private static let generalFolders: Set<String> = [
        "downloads", "desktop", "documents", "movies", "films", "videos", "video", "tv", "tv shows", "shows",
        "series", "media", "anime",
    ]

    /// The show a file belongs to by its folders, and the season when a folder says it.
    private static func folderShow(of url: URL) -> (show: String, season: Int?)? {
        var folder = url.deletingLastPathComponent()
        var season: Int?
        let parent = folder.lastPathComponent.trimmingCharacters(in: .whitespaces)
        if let m = seasonFolder.firstMatch(in: parent, range: NSRange(parent.startIndex..., in: parent)) {
            season = Range(m.range(at: 1), in: parent).flatMap { Int(parent[$0]) }
            folder = folder.deletingLastPathComponent()
        }
        // Not "/", a disk, a home folder, or a folder for videos of every kind.
        let parts = folder.standardizedFileURL.pathComponents
        guard parts.count > 3 || (parts.count == 3 && !["Volumes", "Users"].contains(parts[1])),
              !generalFolders.contains(folder.lastPathComponent.lowercased()) else { return nil }
        // A season's release names its folder too: "Breaking.Bad.S01.1080p.BluRay.x264-GRP".
        var name = SeriesName.normalize(folder.lastPathComponent)
        if let m = seasonInName.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
           let cut = Range(m.range, in: name) {
            if season == nil { season = Range(m.range(at: 1), in: name).flatMap { Int(name[$0]) } }
            name.removeSubrange(cut)
        }
        guard let show = tidy(cutAtReleaseTag(name)), show.contains(where: \.isLetter) else { return nil }
        return (show, season)
    }

    /// " S01 1080p BluRay", " Season 2", " Series 1 Complete": a season and what follows it in
    /// a folder's name.
    private static let seasonInName = try! NSRegularExpression(
        pattern: #"\s*\b(?:S|Season\s*|Series\s*)(\d{1,2})(?:E\d{1,3})?\b.*$"#, options: [.caseInsensitive])

    /// Names that cameras, phones, drones, the screen recorder and messaging apps give their
    /// files: IMG_1234, IMG_E1234, DSC_0042, DSCF0042, MVI_0001, DJI_0001,
    /// PXL_20240102_103015123, VID_20240102_103015, GOPR0001, GH010001, "Screen Recording
    /// 2024-01-02 at 10.30.15". Since 2026-12-04 also an iPhone's screen recordings
    /// (RPReplay_Final1700000000), WhatsApp's ("WhatsApp Video 2024-01-02 at 10.30.15"),
    /// Samsung's camera (20240102_103015), Zoom's (GMT20240102-103015_Recording) and
    /// Telegram's (video_2024-01-02_10-30-15), whose dates were sent to Wikipedia and TVmaze.
    private static let deviceName = try! NSRegularExpression(
        pattern: #"^(?:(?:IMG|VID|MVI|MOV|DSC[FN]?|DJI|PXL|GOPR|G[HX]\d\d)[_-]?[A-Z]?\d{3,}|(?:Simulator )?Screen Recording\b|RPReplay(?:[_ -]|$)|WhatsApp[ _]Video\b|\d{8}[_-]\d{6}|GMT\d{8}-\d{6}|video_\d{4}-\d\d-\d\d)"#,
        options: [.caseInsensitive])

    /// Whether a file name is one a camera, a phone, the screen recorder or a messaging app
    /// made up, rather than the name of a film or a show.
    static func isDeviceRecording(fileName: String) -> Bool {
        deviceName.firstMatch(in: fileName, range: NSRange(fileName.startIndex..., in: fileName)) != nil
    }

    /// The name made readable, read for nothing more than words.
    private static func plainTitle(_ fileName: String) -> MediaTitle {
        let plain = readable(wordsFromSlug(withoutTrailingTags(fileName)))
        return MediaTitle(title: tidy(cutAtReleaseTag(plain)) ?? tidy(plain) ?? plain)
    }

    private static func read(_ fileName: String) -> MediaTitle {
        let name = wordsFromSlug(withoutTrailingTags(fileName))
        let s = SeriesName.normalize(name)
        let whole = NSRange(s.startIndex..., in: s)

        for marker in episodeMarkers {
            // A name that starts with its episode's number has no show's name in it; that is
            // the folder's (`fullName(of:)`).
            guard let m = marker.pattern.firstMatch(in: s, range: whole), m.range.location > 0,
                  let range = Range(m.range, in: s) else { continue }
            // "Star Wars Episode 4 A New Hope 1977" is a film: "Episode 4" with no season, then
            // more of the name, then the year it came out.
            // So is "Harry Potter - 02 - Chamber of Secrets (2002)": the word after the number
            // is the first one with a letter or a digit in it, not the hyphen before it.
            if !marker.hasSeason, let (_, year) = filmYear(in: s), year.lowerBound >= range.upperBound,
               let next = s[range.upperBound..<year.lowerBound].split(separator: " ")
                   .first(where: { $0.contains { $0.isLetter || $0.isNumber } }),
               next.contains(where: \.isLetter), !isReleaseTag(next) { continue }
            func number(_ i: Int) -> Int? { i == 0 ? nil : Range(m.range(at: i), in: s).flatMap { Int(s[$0]) } }
            let season = number(marker.season)
            let episode = number(marker.episode)
            let head = String(s[..<range.lowerBound])
            let title = tidy(cutAtReleaseTag(head)) ?? tidy(head) ?? head
            var found = MediaTitle(title: title, year: nil, season: season, episode: episode)
            if let last = marker.last.lazy.compactMap(number).first, let episode, last > episode { found.lastEpisode = last }
            found.separateQualifiers()
            return found
        }

        // A film: the title ends at its year.
        if let (year, range) = filmYear(in: s) {
            let head = String(s[..<range.lowerBound])
            if let title = tidy(cutAtReleaseTag(head)) ?? tidy(head) {
                return MediaTitle(title: title, year: year)
            }
        }
        // Anything else (a film with no year, a home video, a screen recording, a download):
        // the name made readable, up to the first release tag.
        let plain = readable(name)
        return MediaTitle(title: tidy(cutAtReleaseTag(plain)) ?? tidy(plain) ?? plain)
    }

    /// The countries release names put after a show's name, as they write them.
    private static let countries: Set<String> = ["US", "UK", "AU"]

    /// "Doctor Who 2005", "The Office US": the year or the country that release names put after
    /// a show's name to tell it from another show of that name. They are taken off `title` into
    /// `year` and `country`, so that the lookup asks for the "Doctor Who" first shown in 2005.
    /// Asked for a show called "Doctor Who 2005", the services gave whichever "Doctor Who" came
    /// first, the one from 1963 as likely as not. The name stays as written for showing
    /// (`writtenTitle`).
    ///
    /// A name that is nothing but a year keeps it ("1923"). A country counts when it is written
    /// in capitals in a name that isn't ("This Is Us" is a show of its own), or in brackets.
    private mutating func separateQualifiers() {
        var words = title.split(separator: " ").map(String.init)
        let latest = Calendar(identifier: .gregorian).component(.year, from: Date()) + 1
        var foundYear: Int?, foundCountry: String?
        while words.count > 1, let last = words.last {
            let bare = last.trimmingCharacters(in: CharacterSet(charactersIn: "()[]"))
            let bracketed = bare.count < last.count
            if foundYear == nil, bare.count == 4, bare.allSatisfy(\.isNumber), let y = Int(bare), (1920...latest).contains(y) {
                foundYear = y
            } else if foundCountry == nil, Self.countries.contains(bare.uppercased()),
                      bracketed || (bare == bare.uppercased() && title != title.uppercased()) {
                foundCountry = bare.uppercased()
            } else {
                break
            }
            words.removeLast()
        }
        guard foundYear != nil || foundCountry != nil else { return }
        let rest = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -–:,"))
        guard rest.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        writtenTitle = title
        title = rest
        year = foundYear
        country = foundCountry
    }

    /// The year a film came out, as release names write it: "(1995)", or a bare 1995 that ends
    /// the name or comes before release tags ("Heat 1995 1080p"). A year at the very start
    /// ("2001 A Space Odyssey 1968"), one in a date ("2023-05-12", "Birthday 2023 at Grandma's")
    /// or one still to come ("Blade Runner 2049") is part of the name.
    private static func filmYear(in s: String) -> (Int, Range<String.Index>)? {
        let latest = Calendar(identifier: .gregorian).component(.year, from: Date()) + 1
        for m in yearPattern.matches(in: s, range: NSRange(s.startIndex..., in: s)) where m.range.location > 0 {
            guard let range = Range(m.range, in: s), let year = Int(s[range]), year <= latest else { continue }
            let before = String(s[..<range.lowerBound]), after = String(s[range.upperBound...])
            let rest = after.trimmingCharacters(in: CharacterSet(charactersIn: " )]"))
            let tagged = rest.split(separator: " ").contains(where: isReleaseTag)
            // "12 05 2023" is a day and a month before their year. Not when the numbers can't
            // be ("Die Hard 4 0 2007"), nor when release tags follow, as they follow a film's
            // year ("Fahrenheit 9 11 2004 DVDRip").
            let isDate = after.range(of: #"^[-\s]\d{1,2}[-\s]\d{1,2}\b"#, options: .regularExpression) != nil
                || (endsWithDayAndMonth(before) && !tagged)
            if isDate { continue }
            // "Wonder Woman 1984 2020": a year straight after this one is when the film came
            // out, and this one is part of its name.
            if let next = rest.split(separator: " ").first, next.count == 4, let following = Int(next),
               (1920...latest).contains(following), after.hasPrefix(" ") { continue }
            if before.last == "(" || before.last == "[" { return (year, range) }
            let onlyGroup = rest.hasPrefix("-") && !rest.contains(" ")   // "Heat 1995-GRP"
            if rest.isEmpty || onlyGroup || tagged || isCutName(rest) {
                return (year, range)
            }
        }
        return nil
    }

    /// "Directors Cut", "The Final Cut", "Special Edition": words after a year that name a cut
    /// of the film and nothing else. A cut's noun must be among them, so "Project 2023 Final"
    /// keeps its name.
    private static func isCutName(_ text: String) -> Bool {
        let words = text.lowercased().split(separator: " ")
            .map { $0.filter { $0.isLetter || $0.isNumber } }.filter { !$0.isEmpty }
        let describing: Set<String> = ["the", "directors", "director", "s", "theatrical", "final", "special", "uncut",
                                       "redux", "ultimate", "anniversary"]
        return words.contains(where: cutNouns.contains)
            && words.allSatisfy { cutNouns.contains($0) || everydayTags.contains($0) || describing.contains($0) }
    }

    private static let dayAndMonth = try! NSRegularExpression(pattern: #"\b(\d{1,2})[-\s](\d{1,2})[-\s]$"#)

    /// Whether the text ends in two numbers that can be a day and a month, in either order.
    private static func endsWithDayAndMonth(_ text: String) -> Bool {
        guard let m = dayAndMonth.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let a = Range(m.range(at: 1), in: text).flatMap({ Int(text[$0]) }),
              let b = Range(m.range(at: 2), in: text).flatMap({ Int(text[$0]) }) else { return false }
        return (1...31).contains(a) && (1...31).contains(b) && min(a, b) <= 12
    }

    /// Square-bracketed tags at the end of a name say nothing about the video: a download's
    /// video id ("[dQw4w9WgXcQ]"), a release site ("[YTS.MX]"), a quality ("[1080p]"). A year
    /// ("Heat [1995]") does, and stays for `filmYear` to read, and so does an episode's number
    /// ("Show [01]", 2026-12-04), for the last of `episodeMarkers`.
    private static func withoutTrailingTags(_ name: String) -> String {
        var s = name
        while let r = s.range(of: #"\s*\[[^\[\]]*\]\s*$"#, options: .regularExpression) {
            let bare = String(s[r]).trimmingCharacters(in: CharacterSet(charactersIn: " []"))
            let inside = SeriesName.normalize(bare)
            let marksEpisode = episodeMarkers.contains { $0.pattern.firstMatch(in: inside, range: NSRange(inside.startIndex..., in: inside)) != nil }
                || bare.range(of: #"^\d{1,4}(?:v\d{1,2})?$"#, options: [.regularExpression, .caseInsensitive]) != nil
            let whole = NSRange(inside.startIndex..., in: inside)
            let isYear = yearPattern.firstMatch(in: inside, range: whole)?.range == whole
            guard s[..<r.lowerBound].contains(where: \.isLetter), !marksEpisode, !isYear else { break }
            s.removeSubrange(r)
        }
        return s
    }

    /// "my-summer-vacation-2023" -> "my summer vacation 2023": a name written with hyphens for
    /// spaces. Hyphens between numbers (a date) stay; a single hyphen ("Spider-Man") is left alone.
    static func wordsFromSlug(_ name: String) -> String {
        guard !name.contains(where: { $0 == " " || $0 == "." || $0 == "_" }),
              name.filter({ $0 == "-" }).count >= 2 else { return name }
        // "Spider-Man-2", "X-Men-2": a hyphenated title and its number, not words joined by hyphens.
        let parts = name.split(separator: "-", omittingEmptySubsequences: false)
        if parts.count == 3, (1...2).contains(parts[2].count), parts[2].allSatisfy(\.isNumber),
           parts[0].first?.isUppercase == true, parts[1].first?.isUppercase == true {
            return "\(parts[0])-\(parts[1]) \(parts[2])"
        }
        return name.replacingOccurrences(of: #"(?<=[A-Za-z])-|-(?=[A-Za-z])"#, with: " ", options: .regularExpression)
    }

    /// The dots of a time or date ("at 10.30.15", "12.05.2023", "2024.01.02").
    private static let numberDots = try! NSRegularExpression(pattern: #"\b(?:\d{4}\.\d{1,2}\.\d{1,2}|\d{1,2}(?:\.\d{1,2})?\.\d{2,4})\b"#)

    /// A name that isn't a release name, made readable like one: underscores and dots become
    /// spaces, except the dots of a time or date.
    private static func readable(_ name: String) -> String {
        let keep: Character = "\u{2024}"   // stands in for a kept dot while the others go
        var s = name
        for m in numberDots.matches(in: name, range: NSRange(name.startIndex..., in: name)).reversed() {
            guard let r = Range(m.range, in: s) else { continue }
            s.replaceSubrange(r, with: s[r].replacingOccurrences(of: ".", with: String(keep)))
        }
        return SeriesName.normalize(s).replacingOccurrences(of: String(keep), with: ".")
    }

    /// Release tags that are everyday words too, and so turn up in titles.
    private static let everydayTags: Set<String> = [
        "proper", "repack", "internal", "limited", "extended", "unrated", "remastered", "hybrid", "criterion",
        "multi", "dolby", "atmos",
    ]
    /// What such a word is followed by when it names a cut: "Extended Cut", "Limited Edition",
    /// "Criterion Collection".
    private static let cutNouns: Set<String> = ["cut", "edition", "version", "collection", "release"]

    /// The words before the first release tag ("Heat 1080p BluRay" -> "Heat"). A tag that is an
    /// everyday word ends the title only when nothing but tags follows it: "Heat Extended Cut
    /// 1080p" is Heat, and "Our Extended Family Christmas" keeps its whole name.
    static func cutAtReleaseTag(_ text: String) -> String {
        let words = text.split(separator: " ")
        var kept: [Substring] = []
        for (i, word) in words.enumerated() {
            if !kept.isEmpty, isReleaseTag(word), !isEverydayTag(word) || onlyTagsFollow(words[(i + 1)...]) { break }
            kept.append(word)
        }
        return kept.joined(separator: " ")
    }

    private static func tagForms(_ word: Substring) -> (bare: String, beforeGroup: String) {
        let bare = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[](){}-"))
        return (bare, bare.split(separator: "-").first.map(String.init) ?? bare)
    }

    private static func isEverydayTag(_ word: Substring) -> Bool {
        let (bare, beforeGroup) = tagForms(word)
        return everydayTags.contains(bare) || everydayTags.contains(beforeGroup)
    }

    /// True when the words up to the next unmistakable tag, or to the end, are all tag words.
    private static func onlyTagsFollow(_ rest: ArraySlice<Substring>) -> Bool {
        for word in rest {
            if isEverydayTag(word) || cutNouns.contains(tagForms(word).bare) { continue }
            return isReleaseTag(word)
        }
        return true
    }

    /// A word of a release name that isn't the title: "1080p", "BluRay", a tag joined to the
    /// release group by a hyphen ("x265-RARBG"), a frame rate ("60fps"), a picture size ("1920x1080").
    static func isReleaseTag(_ word: Substring) -> Bool {
        let (bare, beforeGroup) = tagForms(word)
        if releaseTags.contains(bare) || releaseTags.contains(beforeGroup) { return true }
        return beforeGroup.range(of: #"^(\d{2,3}fps|\d{3,4}x\d{3,4})$"#, options: .regularExpression) != nil
    }

    private static func tidy(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: CharacterSet(charactersIn: " -–:,([{#"))
        // "[REC]", "(500) Days of Summer": a bracket the name opens with stays when it closes.
        if let open = text.trimmingCharacters(in: CharacterSet(charactersIn: " -–:,#")).first,
           let close = ["(": ")", "[": "]", "{": "}"][open], t.contains(close) {
            t = String(open) + t
        }
        t = t.split(separator: " ").joined(separator: " ")
        guard t.contains(where: \.isLetter) || t.contains(where: \.isNumber) else { return nil }
        return t == t.lowercased() ? capitalizedWords(t) : t
    }

    /// An all-lowercase name with a capital at the start of each word: "3rd Rock From The Sun",
    /// "Se7en", "Spider-Man". Plain `capitalized` starts a word again after a digit ("3Rd",
    /// "Se7En"); the word rules of a fixed language don't, and give the same on every Mac (a
    /// Turkish one would write "Ice" with a dotted capital I).
    static func capitalizedWords(_ text: String) -> String {
        text.capitalized(with: Locale(identifier: "en_US_POSIX"))
    }
}
