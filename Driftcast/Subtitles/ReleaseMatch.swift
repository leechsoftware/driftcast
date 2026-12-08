import Foundation

/// Whether a subtitle was made for the same release as the video, judged by their names.
/// Subtitles are timed to one release; another cut or source (a Blu-ray against a streaming
/// copy with a different intro) can drift out of sync.
enum ReleaseMatch {
    /// True when the subtitle's release name is the video's file name and that name says which
    /// release it is (a group or a source), or comes from the same release group and source
    /// ("…1080p.BluRay.x265-RARBG" and "…720p.BluRay.x264-RARBG"), and doesn't name a different
    /// film, year, episode or cut.
    static func isSameRelease(_ subtitle: String, as video: String) -> Bool {
        let sub = withoutExtension(subtitle), vid = withoutExtension(video)
        let s = MediaTitle.parse(fileName: sub), v = MediaTitle.parse(fileName: vid)
        if let a = s.year, let b = v.year, a != b { return false }
        if s.isEpisode, v.isEpisode, s.season != v.season || s.episode != v.episode { return false }
        // A whole season's pack ("Show.S04.720p…") is not this episode's subtitle, nor a film's.
        if s.isEpisode != v.isEpisode { return false }
        // "The Office UK" is not "The Office US": the country is taken out of both titles.
        if let x = s.country, let y = v.country, x != y { return false }
        let a = words(sub), b = words(vid)
        // One of a film's two discs has the other's subtitle only by name ("CD1", "CD2").
        if disc(a) != disc(b) { return false }
        // What a name says besides its title: "Charlotte's Web (2006)" names no source, though
        // "web" is one of its words (until 1.1.7 it counted as a streaming copy's name, and a
        // subtitle called just that was installed by itself).
        let ra = beyondTitle(a, title: s.title), rb = beyondTitle(b, title: v.title)
        // The same name only says "the same release" when the name names one. "Heat (1995)" is
        // every copy of the film, so a subtitle called that was timed to some other copy, and as
        // a "same release" it was installed by itself, maybe out of sync (2026-12-04): such a
        // name is a close match (`closeness`), offered but never installed by itself.
        if !a.isEmpty, a == b, hasReleaseInfo(sub, ra) || hasReleaseInfo(vid, rb) { return true }
        // A group puts out many films, and more than one cut of a film.
        let ta = TitleMatch.normalize(s.title), tb = TitleMatch.normalize(v.title)
        guard ta == tb, cut(a) == cut(b) else { return false }
        guard let g = group(sub), g == group(vid) else { return false }
        let sa = source(ra), sb = source(rb)
        return sa == nil || sb == nil || sa == sb
    }

    /// How near a subtitle that is not for the same release still is, by its name: 1 when it
    /// was taken from the same kind of source as the video (both Blu-ray, both DVD) and names
    /// no other cut, so it is likely in sync, or when no source is given but two or more of
    /// the release's other words are the video's too (not counting a resolution and codec alone),
    /// or when it is the video's own name with no release in it; -1 when it names another source, cut,
    /// episode or (for a film) year, so it likely isn't; 0 when the names don't say.
    static func closeness(_ subtitle: String, to video: String) -> Int {
        let sub = withoutExtension(subtitle), vid = withoutExtension(video)
        let s = MediaTitle.parse(fileName: sub), v = MediaTitle.parse(fileName: vid)
        // A show's subtitle often carries the year the show began, not the episode's.
        if !v.isEpisode, let a = s.year, let b = v.year, a != b { return -1 }
        if s.isEpisode, v.isEpisode, s.season != v.season || s.episode != v.episode { return -1 }
        if let x = s.country, let y = v.country, x != y { return -1 }
        let a = words(sub), b = words(vid)
        if cut(a) != cut(b) { return -1 }
        if let x = disc(a), let y = disc(b), x != y { return -1 }
        // The video's own name with nothing in it to say which release ("Heat (1995)"): near,
        // but not the same release (`isSameRelease`), so it is offered and never installed by itself.
        if !a.isEmpty, a == b { return 1 }
        // Another film's or show's name ("Alien 3" for "Alien", found by the same search) says
        // nothing about this one, whatever it was taken from (until 1.1.7 a shared source made
        // it a close match).
        let ta = TitleMatch.normalize(s.title), tb = TitleMatch.normalize(v.title)
        if !ta.isEmpty, !tb.isEmpty, ta != tb { return 0 }
        guard let sa = source(beyondTitle(a, title: s.title)), let sb = source(beyondTitle(b, title: v.title)) else {
            // Two shared words, one of them more telling than a resolution or a codec: half the
            // subtitles of a film share "1080p" and "x264" with any copy of it.
            let shared = sharedTagWords(sub, with: vid)
            return shared.count >= 2 && shared.contains(where: { !isCommonTag($0) }) ? 1 : 0
        }
        return sa == sb ? 1 : -1
    }

    /// Words nearly every release of a film carries, which say nothing about which one it is.
    static func isCommonTag(_ word: String) -> Bool {
        if word.range(of: #"^\d{3,4}[pi]$"#, options: .regularExpression) != nil { return true }
        return ["264", "265", "xvid", "divx", "aac", "ac3", "dts", "hdr", "10bit", "8bit", "mp4", "mkv", "avi",
                "hd", "uhd", "4k", "en", "eng", "english", "sub", "subs", "subtitle", "subtitles"].contains(word)
    }

    /// How many of the words that describe the video's release (not its title, episode or
    /// year) the subtitle's name has too: "720p", "bluray", "x264", "reward". The more, the
    /// nearer the two names, which orders results that are otherwise alike.
    static func sharedTags(_ subtitle: String, with video: String) -> Int { sharedTagWords(subtitle, with: video).count }

    static func sharedTagWords(_ subtitle: String, with video: String) -> Set<String> {
        let vid = withoutExtension(video)
        let title = Set(words(MediaTitle.parse(fileName: vid).title))
        return tags(withoutExtension(subtitle), title: title).intersection(tags(vid, title: title))
    }

    private static func tags(_ name: String, title: Set<String>) -> Set<String> {
        var found = Set<String>()
        for word in words(name) where word.count > 1 && !title.contains(word) {
            // "s01e01", "s01", "e01", "1x01" and a year say which video, not which release.
            if word.range(of: #"^(s\d+(e\d+)?|e\d+|\d+x\d+|(19|20)\d\d)$"#, options: .regularExpression) != nil { continue }
            switch word {
            case "x264", "h264", "avc": found.insert("264")
            case "x265", "h265", "hevc": found.insert("265")
            default: found.insert(word)
            }
        }
        return found
    }

    /// The words of a name, lower-cased: "The.Sopranos.S04E07.1080p.BluRay.x265-RARBG" ->
    /// the, sopranos, s04e07, 1080p, bluray, x265, rarbg.
    static func words(_ name: String) -> [String] {
        name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// The group that made the release, after the last hyphen of the name's last part:
    /// "x265-RARBG" -> "rarbg". A language code after it ("-GRP.en", "-GRP.pt-BR") is skipped.
    /// "WEB-DL", "DTS-HD" and "H-264" end in a tag, not a group, and a name with no release
    /// tags at all ("Spider-Man") has no group.
    static func group(_ name: String) -> String? {
        var parts = name.split(whereSeparator: { $0 == "." || $0 == " " }).map(String.init)
        while let last = parts.last, isLanguageCode(last) { parts.removeLast() }
        guard let last = parts.last, let dash = last.lastIndex(of: "-") else { return nil }
        let tail = last[last.index(after: dash)...].lowercased()
        guard (2...20).contains(tail.count), tail.allSatisfy({ $0.isLetter || $0.isNumber }),
              tail.contains(where: \.isLetter),
              !["dl", "hd", "ma", "rip", "ray", "es", "ex", "hr", "lc", "aac", "plus", "tv"].contains(tail),
              parts.contains(where: { MediaTitle.isReleaseTag(Substring($0)) }) else { return nil }
        return tail
    }

    /// The words that name a longer or different cut of a film, which is timed differently
    /// ("Extended", "Unrated", "Director's Cut" or "DC", and since 1.1.7 "Final Cut", "Ultimate
    /// Edition", "Special Edition", "Alternate Cut", "Assembly Cut", "Rogue Cut": those by the
    /// word before "cut", "edition" or "version", since "final" and "special" alone are in many
    /// titles). None means the cut shown in cinemas.
    static func cut(_ words: [String]) -> Set<String> {
        var found = Set(words).intersection(["extended", "unrated", "uncut", "redux", "directors", "director", "dc"])
        if found.remove("director") != nil { found.insert("directors") }
        if found.remove("dc") != nil { found.insert("directors") }
        for (word, next) in zip(words, words.dropFirst()) where ["cut", "edition", "version"].contains(next) {
            if ["final", "ultimate", "special", "alternate", "assembly", "rogue"].contains(word) { found.insert(word) }
        }
        return found
    }

    /// Which disc of a film split over two or more its name gives: "CD1", "Disc 2". Each disc has
    /// a subtitle file of its own, timed from that disc's start.
    static func disc(_ words: [String]) -> Int? {
        for (i, word) in words.enumerated() {
            for prefix in ["cd", "disc", "disk"] where word.hasPrefix(prefix) {
                let rest = word.dropFirst(prefix.count)
                if !rest.isEmpty, rest.count <= 2, let n = Int(rest) { return n }
                if rest.isEmpty, i + 1 < words.count, words[i + 1].count <= 2, let n = Int(words[i + 1]) { return n }
            }
        }
        return nil
    }

    /// A name's words without its title's, each taken out once: what is left describes the
    /// release ("Charlottes.Web.2006.WEB.x264-GRP" keeps its second "web").
    static func beyondTitle(_ words: [String], title: String) -> [String] {
        var rest = words
        for word in Self.words(title) {
            if let at = rest.firstIndex(of: word) { rest.remove(at: at) }
        }
        return rest
    }

    /// Whether a name says which release it is: a release group or a source ("BluRay",
    /// "WEB-DL", "HDTV"). A resolution and a codec alone don't; most copies share them.
    /// `words` are the name's without its title's (`beyondTitle`).
    static func hasReleaseInfo(_ name: String, _ words: [String]) -> Bool {
        group(name) != nil || source(words) != nil
    }

    /// Where the release was taken from, which decides its timing.
    static func source(_ words: [String]) -> String? {
        let joined = " " + words.joined(separator: " ") + " "
        if ["bluray", "bdrip", "brrip", "bdremux"].contains(where: words.contains) || joined.contains(" blu ray ") { return "bluray" }
        if ["dvdrip", "dvd"].contains(where: words.contains) { return "dvd" }
        if ["hdtv", "pdtv"].contains(where: words.contains) { return "tv" }
        if ["web", "webrip", "webdl", "amzn", "nf", "dsnp", "hmax", "atvp"].contains(where: words.contains) { return "web" }
        return nil
    }

    private static func isLanguageCode(_ part: String) -> Bool {
        let lower = part.lowercased()
        if ["sdh", "hi", "cc", "forced"].contains(lower) { return true }
        // "pt-BR", "zh-Hans": a language with its region or script.
        if part.range(of: #"^[a-z]{2,3}-[A-Za-z]{2,4}$"#, options: .regularExpression) != nil { return true }
        return (2...3).contains(part.count) && part.allSatisfy(\.isLetter) && part == lower
    }

    private static func withoutExtension(_ name: String) -> String {
        name.replacingOccurrences(of: #"\.(srt|sub|ass|ssa|vtt|idx|mkv|mp4|m4v|avi|mov)$"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
    }
}
