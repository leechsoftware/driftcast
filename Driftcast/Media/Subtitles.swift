import Foundation

struct SubtitleCue: Sendable, Hashable {
    var start: Double
    var end: Double
    var text: String
}

/// A subtitle the user can pick: a stream inside the file, or a separate file. `track` is set for
/// one language of a VobSub index (.idx) that holds several, each of which is a choice of its own;
/// until 1.1.7 build 24 such an index was a single choice that read only the language its `langidx:` line
/// names (or the first), and the others couldn't be had. The URL is the file's in every case.
enum SubtitleChoice: Hashable, Identifiable, Sendable {
    case embedded(MediaInfo.Subtitle)
    case external(URL, track: IndexTrack? = nil)

    /// One language of a VobSub index: its place among the index's languages, counting from 0
    /// (`VobSubIDX.languages(in:)`), and the code its `id:` line gives.
    struct IndexTrack: Hashable, Sendable {
        var number: Int
        var language: String?
    }

    static let externalTextExtensions: Set<String> = ["srt", "ass", "ssa", "vtt", "smi", "sami"]
    static let externalPictureExtensions: Set<String> = ["idx", "sup"]

    var id: String {
        switch self {
        case .embedded(let s): return "embedded-\(s.index)"
        // A file that is one choice keeps the id it always had: the subtitle picked for a video and
        // the text OCR has kept for it are both found by it.
        case .external(let url, let track): return "external-\(url.path)" + (track.map { "#\($0.number)" } ?? "")
        }
    }

    /// The separate file the choice is read from, nil for a stream inside the video. The languages of
    /// one VobSub index all have the same file.
    var externalFile: URL? {
        if case .external(let url, _) = self { return url }
        return nil
    }

    var isPicture: Bool {
        switch self {
        case .embedded(let s): return s.isPicture
        case .external(let url, _): return Self.externalPictureExtensions.contains(url.pathExtension.lowercased())
        }
    }

    var isForced: Bool {
        switch self {
        case .embedded(let s): return s.isForced
        case .external(let url, _): return Self.isForcedName(url)
        }
    }

    var language: String? {
        switch self {
        case .embedded(let s): return s.language
        case .external(let url, let track):
            // A language of an index is the one its section names, whatever the file is called.
            if let track { return track.language }
            // The name's word first; else what the text was found to be when the file was listed.
            return Self.languageInName(url) ?? SubtitleLanguage.known(url)
        }
    }

    /// Words a subtitle file name may end with besides its language: kinds of subtitle.
    private static let flagWords: Set<String> = ["forced", "foreign", "sdh", "hi", "cc", "default", "full", "normal",
                                                 "sub", "subs", "subtitle", "subtitles", "signs", "songs", "commentary"]

    /// Folders releases keep their subtitles in, beside the video.
    private static let subtitleFolderNames: Set<String> = ["subs", "subtitles", "sub", "subtitle"]

    /// The language a subtitle file's name ends with: "Movie.en.forced.srt" is "en", "Movie.pt-BR.srt"
    /// "pt-BR", "Movie.English.srt" "en".
    ///
    /// Only the parts at the end are read, past flags ("forced", "sdh") and numbers (a download's id, a
    /// track number), stopping at the first other word; the first part is the title and is never read.
    /// Every part used to be tried, title words included, so "Sin.City.2005.srt" was Sinhala and
    /// "El.Camino.2019.srt" Greek, which also picked the wrong code page to read the file with. In a
    /// Subs folder the whole name can be the language, as in releases' "2_English.srt".
    static func languageInName(_ url: URL) -> String? {
        var parts = url.deletingPathExtension().lastPathComponent.split(separator: ".").map(String.init)
        if !isInSubtitleFolder(url) {
            parts = Array(parts.dropFirst())
        }
        // "hi" is Hindi or hearing impaired; it is Hindi only when nothing else names a language.
        var flagLanguage: String?
        for part in parts.reversed() {
            var word = part
            if let underscore = word.firstIndex(of: "_"), underscore > word.startIndex,
               word[..<underscore].allSatisfy(\.isNumber) {
                word = String(word[word.index(after: underscore)...])
            }
            let lower = word.lowercased()
            if !lower.isEmpty, lower.allSatisfy(\.isNumber), !isYear(lower) {
                continue
            }
            if flagWords.contains(lower) {
                if flagLanguage == nil { flagLanguage = Lang.fileNameLanguage(word) }
                continue
            }
            if let language = Lang.fileNameLanguage(word) {
                return language
            }
            // "English (SDH)", "English SDH": a language's name and then something else.
            let leading = String(word.prefix { $0.isLetter })
            if leading.count >= 4, leading != word, let language = Lang.fileNameLanguage(leading) {
                return language
            }
            break
        }
        return flagLanguage
    }

    /// Whether a subtitle file's name marks it forced: "Movie.en.forced.srt", "Movie.forced.pt-BR.srt",
    /// "Movie.English (Forced).srt", "Subs/3_English_Forced.srt". Only the parts at the end are read,
    /// past languages, other flags and numbers, as `languageInName` reads them: "forced" anywhere in
    /// the name made every subtitle of "Forced Vengeance (1982).mkv" a forced one (2026-12-04).
    static func isForcedName(_ url: URL) -> Bool {
        var parts = url.deletingPathExtension().lastPathComponent.split(separator: ".").map(String.init)
        if !isInSubtitleFolder(url) {
            parts = Array(parts.dropFirst())
        }
        for part in parts.reversed() {
            if part.allSatisfy(\.isNumber) {
                if isYear(part) { return false }
                continue
            }
            if Lang.fileNameLanguage(part) != nil { continue }
            // Its words, numbers and brackets aside: "3_English_Forced" is english, forced.
            let words = part.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
            guard !words.isEmpty, words.allSatisfy({ flagWords.contains($0) || Lang.fileNameLanguage($0) != nil }) else {
                return false
            }
            if words.contains("forced") { return true }
        }
        return false
    }

    private static func isYear(_ digits: String) -> Bool {
        digits.count == 4 && (digits.hasPrefix("19") || digits.hasPrefix("20"))
    }

    private static func isInSubtitleFolder(_ url: URL) -> Bool {
        let parent = url.deletingLastPathComponent()
        return [parent, parent.deletingLastPathComponent()].contains {
            subtitleFolderNames.contains($0.lastPathComponent.lowercased())
        }
    }

    /// Whether a subtitle file named `name` belongs to the video named `base` (both without extension):
    /// the same name, or the name followed by a separator and then a language, a flag or the video's
    /// own extension ("Movie.mkv.srt"). A bare prefix used to be enough, so "Alien.mkv" took
    /// "Aliens.en.srt", "Show.S01E1.mkv" took "Show.S01E10.en.srt", and with captions set to come on,
    /// another video's subtitle came on.
    static func isSidecarName(_ name: String, of base: String) -> Bool {
        let name = name.lowercased(), base = base.lowercased()
        guard name.hasPrefix(base) else { return false }
        let rest = name.dropFirst(base.count)
        guard let separator = rest.first else { return true }
        let separators: Set<Character> = [".", "-", "_", " "]
        guard separators.contains(separator) else { return false }
        guard let first = rest.split(whereSeparator: { separators.contains($0) }).first.map(String.init) else { return true }
        return Lang.fileNameLanguage(first) != nil || flagWords.contains(first) || videoExtensions.contains(first)
    }

    var label: String {
        switch self {
        case .embedded(let s):
            var parts: [String] = [Lang.name(s.language) ?? "Unknown language"]
            parts.append(Codecs.subtitleName(s.codec))
            if s.isForced { parts.append("Forced") }
            if let t = s.title, !t.isEmpty, !parts.contains(t) { parts.append(t) }
            return parts.joined(separator: " · ")
        case .external(let url, let track):
            var parts: [String] = [Lang.name(language) ?? url.deletingPathExtension().lastPathComponent]
            parts.append(url.pathExtension.uppercased())
            // Languages of one index that have no name would all read alike without their number.
            if let track, Lang.name(language) == nil { parts.append("Track \(track.number + 1)") }
            if isForced { parts.append("Forced") }
            parts.append("External")
            return parts.joined(separator: " · ")
        }
    }

    /// "English, Spanish, English (forced)" for the details panel's one-line summary: each
    /// language once, forced tracks marked; "None" when the video has no subtitles at all.
    static func languageSummary(_ choices: [SubtitleChoice]) -> String {
        var names: [String] = []
        for choice in choices {
            var name = Lang.name(choice.language) ?? "Unknown language"
            if choice.isForced { name += " (forced)" }
            if !names.contains(name) { names.append(name) }
        }
        return names.isEmpty ? "None" : names.joined(separator: ", ")
    }

    /// Whether there is a full (not forced) subtitle in `language`: what "Turn on subtitles"
    /// needs and what the crossed-out captions mark reports the lack of.
    static func hasFull(_ choices: [SubtitleChoice], in language: String) -> Bool {
        !language.isEmpty && choices.contains { Lang.matches($0.language, language) && !$0.isForced }
    }

    /// Whether there is any subtitle in `language`, forced ones included: the crossed-out
    /// captions mark shows only when this is false, since a forced track in your language
    /// is still your language.
    static func hasAny(_ choices: [SubtitleChoice], in language: String) -> Bool {
        !language.isEmpty && choices.contains { Lang.matches($0.language, language) }
    }

    /// Embedded streams plus matching files next to the video plus ones the user attached.
    static func available(for item: MediaItem, info: MediaInfo) -> [SubtitleChoice] {
        var choices = info.subtitles.map { SubtitleChoice.embedded($0) }
        var seen = Set<URL>()
        for url in externalFiles(near: item.url) + item.extraSubtitles where !seen.contains(url) {
            seen.insert(url)
            if FileManager.default.fileExists(atPath: url.path) { choices += Self.choices(forFile: url) }
        }
        return choices
    }

    /// The choices one subtitle file gives: itself, or for a VobSub index that holds several
    /// languages, each of them, which the index file is read to find out. An index with one
    /// language, or one that can't be read, is the single choice it was until 1.1.7 build 24, with the same id.
    static func choices(forFile url: URL) -> [SubtitleChoice] {
        // A text file whose name gives no language is read to find it.
        if externalTextExtensions.contains(url.pathExtension.lowercased()), languageInName(url) == nil { SubtitleLanguage.learn(url) }
        guard url.pathExtension.lowercased() == "idx", let languages = VobSubIDX.languages(at: url),
              languages.count > 1 else { return [.external(url)] }
        return languages.enumerated().map { .external(url, track: IndexTrack(number: $0.offset, language: $0.element)) }
    }

    /// Subtitle files that belong to the video: beside it with its name (`isSidecarName`), and in a
    /// Subs or Subtitles folder beside it, the way releases ship them: in a folder named after the
    /// video ("Subs/Show.S01E01/2_English.srt"), named after the video, or, when the video is the only
    /// one in its folder, every subtitle file there ("Subs/2_English.srt").
    static func externalFiles(near video: URL) -> [URL] {
        let fileManager = FileManager.default
        let dir = video.deletingLastPathComponent()
        let base = video.deletingPathExtension().lastPathComponent.lowercased()
        let all = externalTextExtensions.union(externalPictureExtensions)
        func list(_ folder: URL) -> [URL] {
            // Hidden files are skipped: a drive formatted for Windows keeps a "._" file beside each one.
            (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                  options: [.skipsHiddenFiles])) ?? []
        }
        func isSubtitle(_ file: URL) -> Bool { all.contains(file.pathExtension.lowercased()) }
        func isFolder(_ url: URL) -> Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        func name(_ file: URL) -> String { file.deletingPathExtension().lastPathComponent }
        func sorted(_ files: [URL]) -> [URL] {
            files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        }

        let files = list(dir)
        var found = sorted(files.filter { isSubtitle($0) && isSidecarName(name($0), of: base) })
        let onlyVideo = files.filter { videoExtensions.contains($0.pathExtension.lowercased()) }.count <= 1
        for folder in files where subtitleFolderNames.contains(folder.lastPathComponent.lowercased()) && isFolder(folder) {
            var inFolder: [URL] = []
            for file in list(folder) {
                if isSubtitle(file) {
                    if onlyVideo || isSidecarName(name(file), of: base) { inFolder.append(file) }
                } else if file.lastPathComponent.lowercased() == base, isFolder(file) {
                    inFolder += list(file).filter(isSubtitle)
                }
            }
            found += sorted(inFolder)
        }
        return found
    }

    /// What counts as another video when deciding whether a Subs folder's files are this video's.
    /// Audio files don't: a film's folder can hold its soundtrack.
    private static let videoExtensions: Set<String> = ["mkv", "mp4", "m4v", "mov", "avi", "wmv", "ts", "m2ts", "mts",
                                                       "webm", "mpg", "mpeg", "flv", "ogv", "3gp", "vob", "divx", "rmvb"]
}

/// Reads subtitle files written in any encoding. Downloaded subtitles from before UTF-8 took over
/// are in whatever code page their language used, and nothing in the file says which.
enum SubtitleText {
    /// Legacy encodings for a two-letter language, most likely first.
    private static func codePages(_ language: String?, for data: Data? = nil) -> [CFStringEncoding] {
        func page(_ e: CFStringEncodings) -> CFStringEncoding { CFStringEncoding(e.rawValue) }
        switch language {
        // Serbian is written in both alphabets, and the code pages for Cyrillic read any Latin text
        // without complaint: in Cyrillic nearly every letter is a high byte, in Latin one in ten.
        case "sr" where data.map(isMostlyASCIILetters) == true: return [page(.windowsLatin2), page(.isoLatin2)]
        case "ru", "uk", "be", "bg", "sr", "mk": return [page(.windowsCyrillic), page(.KOI8_R), page(.macCyrillic)]
        case "pl", "cs", "sk", "hu", "hr", "sl", "ro", "bs", "sq": return [page(.windowsLatin2), page(.isoLatin2)]
        case "el": return [page(.windowsGreek), page(.isoLatinGreek)]
        case "tr": return [page(.windowsLatin5), page(.isoLatin5)]
        case "he": return [page(.windowsHebrew), page(.isoLatinHebrew)]
        case "ar", "fa", "ur": return [page(.windowsArabic), page(.isoLatinArabic)]
        case "vi": return [page(.windowsVietnamese)]
        case "th": return [page(.dosThai)]
        case "et", "lv", "lt": return [page(.windowsBalticRim), page(.isoLatin4)]
        case "ja": return [page(.dosJapanese), page(.EUC_JP), page(.ISO_2022_JP)]
        case "zh": return [page(.GB_18030_2000), page(.big5), page(.big5_HKSCS_1999)]
        case "ko": return [page(.dosKorean), page(.EUC_KR)]
        default: return [CFStringBuiltInEncodings.windowsLatin1.rawValue, CFStringBuiltInEncodings.macRoman.rawValue]
        }
    }

    private static func isMostlyASCIILetters(_ data: Data) -> Bool {
        var plain = 0, high = 0
        for byte in data {
            if byte >= 0x80 { high += 1 } else if (0x41 ... 0x5A).contains(byte & 0xDF) { plain += 1 }
        }
        return plain > high
    }

    private static func encoding(_ page: CFStringEncoding) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(page))
    }

    /// The name iconv (and so ffmpeg's -sub_charenc) knows a track's code page by: the one picked in
    /// Settings, else the one its text (`sample`) reads best in, else its language's usual one.
    static func iconvName(forLanguage code: String?, sample: Data = Data()) -> String? {
        if let picked = SubtitleEncoding.named(Prefs.string(Prefs.subtitleEncoding)) { return picked.id }
        let language = Lang.normalize(code)
        let found = LegacyEncodingDetector.page(for: sample, named: language, preferred: Lang.normalize(Prefs.string(Prefs.subtitleLanguage)))
        guard let page = found ?? codePages(language, for: sample).first,
              let name = CFStringConvertEncodingToIANACharSetName(page) else { return nil }
        return name as String
    }

    /// `encoding` is one picked by hand for this very subtitle (`SubtitleEncoding.id`), which is taken
    /// at its word. The one picked in Settings is only for files that aren't Unicode, so that
    /// picking Windows-1250 there doesn't spoil the UTF-8 ones.
    static func decode(_ data: Data, language: String?, encoding picked: String? = nil) -> String? {
        if let picked = SubtitleEncoding.named(picked) { return picked.text(data) }
        let bytes = [UInt8](data.prefix(4))
        // A byte-order mark says the encoding. When the text after it doesn't read cleanly as that
        // (one bad byte, a last byte cut off), it goes through the same detection as a file with no
        // mark, which reads around the damage: it used to be rejected whole (2026-12-04).
        let marks: [([UInt8], String.Encoding)] = [
            ([0xFF, 0xFE, 0x00, 0x00], .utf32LittleEndian), ([0x00, 0x00, 0xFE, 0xFF], .utf32BigEndian),
            ([0xEF, 0xBB, 0xBF], .utf8), ([0xFF, 0xFE], .utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian),
        ]
        guard let (mark, marked) = marks.first(where: { bytes.starts(with: $0.0) }) else {
            return detect(data, language: language, marked: nil)
        }
        let rest = Data(data.dropFirst(mark.count))
        if let s = String(data: rest, encoding: marked) { return s }
        return detect(rest, language: language, marked: marked)
    }

    /// The text of a file whose encoding isn't known for sure. `marked` is the encoding a mark at
    /// its start named, already tried and failed; a UTF-16 or UTF-32 one is still read as that.
    private static func detect(_ data: Data, language: String?, marked: String.Encoding?) -> String? {
        func text(_ encoding: String.Encoding) -> String? { String(data: data, encoding: encoding) }
        // Read as UTF-32 by its zeroes below, it would come out with a NUL between letters.
        if marked == .utf32LittleEndian || marked == .utf32BigEndian {
            return lossyWide(data, unit: 4, bigEndian: marked == .utf32BigEndian)
        }

        // UTF-16 without a mark: every other byte of Latin text is zero. Checked before UTF-8,
        // which would happily accept those zeroes.
        let sample = [UInt8](data.prefix(4096))
        let zeroes = (odd: stride(from: 1, to: sample.count, by: 2).filter { sample[$0] == 0 }.count,
                      even: stride(from: 0, to: sample.count, by: 2).filter { sample[$0] == 0 }.count)
        if zeroes.odd > sample.count / 4, let s = text(.utf16LittleEndian) { return s }
        if zeroes.even > sample.count / 4, let s = text(.utf16BigEndian) { return s }
        // UTF-16 by its mark or its zeroes, with a bad unit somewhere: one replacement character,
        // where a code page would have read the whole file with a NUL between letters.
        if marked == .utf16LittleEndian || marked == .utf16BigEndian {
            return lossyWide(data, unit: 2, bigEndian: marked == .utf16BigEndian)
        }
        if zeroes.odd > sample.count / 4 || zeroes.even > sample.count / 4 {
            return lossyWide(data, unit: 2, bigEndian: zeroes.even > zeroes.odd)
        }

        if let utf8 = text(.utf8) { return utf8 }
        // Nearly all UTF-8, with a stray byte or two (a line pasted in from an older file): read as
        // UTF-8 with the stray bytes replaced. One bad byte sent the whole file to Windows-1252,
        // every accented letter coming out as "Ã©" (2026-12-04).
        if isNearlyUTF8(data) { return String(decoding: data, as: UTF8.self) }

        if let picked = SubtitleEncoding.named(Prefs.string(Prefs.subtitleEncoding)) { return picked.text(data) }
        let named = Lang.normalize(language), preferred = Lang.normalize(Prefs.string(Prefs.subtitleLanguage))
        if let page = LegacyEncodingDetector.page(for: data, named: named, preferred: preferred),
           let text = LegacyEncodingDetector.text(data, page) { return text }

        // Too little to go by, or a language the detector doesn't weigh: the file's own language
        // if its name gives one, else the one the person reads.
        let hint = named ?? preferred
        let pages = codePages(hint, for: data).map(encoding)
        var converted: NSString?
        var lossy = ObjCBool(false)
        var options: [StringEncodingDetectionOptionsKey: Any] = [
            .suggestedEncodingsKey: pages.map { NSNumber(value: $0.rawValue) },
            .useOnlySuggestedEncodingsKey: true,
            .allowLossyKey: false,
        ]
        if let hint { options[.likelyLanguageKey] = hint }
        let found = NSString.stringEncoding(for: data, encodingOptions: options, convertedString: &converted, usedLossyConversion: &lossy)
        if found != 0, let converted { return converted as String }
        for page in pages { if let s = String(data: data, encoding: page) { return s } }
        return String(data: data, encoding: .isoLatin1)
    }

    /// UTF-16 (`unit` 2) or UTF-32 (4) text with each bad unit, and a part unit cut off at the
    /// end, read as the replacement character.
    private static func lossyWide(_ data: Data, unit: Int, bigEndian: Bool) -> String {
        let bytes = [UInt8](data)
        let values = stride(from: 0, to: bytes.count - (unit - 1), by: unit).map { start -> UInt32 in
            let part = Array(bytes[start ..< start + unit])
            return (bigEndian ? part : Array(part.reversed())).reduce(0) { $0 << 8 | UInt32($1) }
        }
        if unit == 2 { return String(decoding: values.map { UInt16($0) }, as: UTF16.self) }
        var scalars = String.UnicodeScalarView()
        for value in values { scalars.append(Unicode.Scalar(value) ?? "\u{FFFD}") }
        return String(scalars)
    }

    /// Whether bytes that aren't valid UTF-8 are nearly so: well-formed multi-byte sequences (accented
    /// letters, curly quotes) at least ten times as many as the bytes that fit no sequence. A file in
    /// a legacy code page is the other way round: its accented letters are lone high bytes, and
    /// what pairs up by chance (in GBK, about one character in seven) is outnumbered.
    static func isNearlyUTF8(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        var valid = 0, invalid = 0, i = 0
        while i < bytes.count {
            let byte = bytes[i]
            if byte < 0x80 { i += 1; continue }
            // The sequence's length, and the range its second byte must be in (no overlong forms,
            // surrogates or values past U+10FFFF).
            let length: Int, second: ClosedRange<UInt8>
            switch byte {
            case 0xC2 ... 0xDF: (length, second) = (2, 0x80 ... 0xBF)
            case 0xE0: (length, second) = (3, 0xA0 ... 0xBF)
            case 0xED: (length, second) = (3, 0x80 ... 0x9F)
            case 0xE1 ... 0xEF: (length, second) = (3, 0x80 ... 0xBF)
            case 0xF0: (length, second) = (4, 0x90 ... 0xBF)
            case 0xF1 ... 0xF3: (length, second) = (4, 0x80 ... 0xBF)
            case 0xF4: (length, second) = (4, 0x80 ... 0x8F)
            default: invalid += 1; i += 1; continue
            }
            let whole = i + length <= bytes.count && second.contains(bytes[i + 1])
                && bytes[(i + 2) ..< (i + length)].allSatisfy { (0x80 ... 0xBF).contains($0) }
            if whole { valid += 1; i += length } else { invalid += 1; i += 1 }
        }
        return valid > 0 && valid >= invalid * 10
    }
}

/// Converts any text subtitle (embedded or external) to cues through ffmpeg's WebVTT writer.
actor SubtitleLoader {
    static let shared = SubtitleLoader()
    private var cache: [String: [SubtitleCue]] = [:]

    /// `encoding` is the text encoding picked by hand for this subtitle, nil for Automatic.
    func cues(for choice: SubtitleChoice, media: URL, encoding: String? = nil) async throws -> [SubtitleCue] {
        // With the file's date in the key, a subtitle fixed or replaced while Driftcast is open is read
        // again the next time it is chosen, instead of its old cues being served until a relaunch.
        let source: URL
        if case .external(let url, _) = choice { source = url } else { source = media }
        let modified = (try? FileManager.default.attributesOfItem(atPath: source.path)[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? 0
        // And with what its text is read by, so a change of encoding or language reads it again.
        let reading = [encoding ?? "", Prefs.string(Prefs.subtitleEncoding), Prefs.string(Prefs.subtitleLanguage)].joined(separator: "|")
        let key = choice.id + "|" + media.path + "|\(modified)|" + reading
        if let c = cache[key] { return c }
        guard let exe = FFmpeg.ffmpeg else { throw FFmpegError.notFound }
        let cues: [SubtitleCue]
        switch choice {
        case .embedded(let s):
            let track = ["-i", media.path, "-map", "0:\(s.index)", "-vn", "-an"]
            let quiet = ["-hide_banner", "-nostdin", "-loglevel", "error"]
            func read(_ charset: [String]) async throws -> [SubtitleCue] {
                WebVTT.parse(String(decoding: try await FFmpeg.run(exe, quiet + charset + track + ["-f", "webvtt", "-"]), as: UTF8.self))
            }
            if let picked = SubtitleEncoding.named(encoding), picked != .utf8, choice.hasTextEncoding {
                cues = try await read(["-sub_charenc", picked.id])
            } else {
                var found = (try? await read([])) ?? []
                if found.isEmpty, choice.hasTextEncoding {
                    // Old MKVs can carry subtitles in a legacy encoding, which ffmpeg won't guess. The
                    // track's bytes as they are tell which.
                    let sample = (try? await FFmpeg.run(exe, quiet + track + ["-c", "copy", "-f", "data", "-"])) ?? Data()
                    if let charset = SubtitleText.iconvName(forLanguage: choice.language, sample: sample) {
                        found = try await read(["-sub_charenc", charset])
                    }
                }
                cues = found
            }
        case .external(let url, _):
            let data = try Data(contentsOf: url)
            guard let text = SubtitleText.decode(data, language: choice.language, encoding: encoding) else {
                throw FFmpegError.failed("\(url.lastPathComponent) isn't a text file Driftcast can read.")
            }
            if url.pathExtension.lowercased() == "vtt" {
                cues = WebVTT.parse(text)
            } else {
                // ffmpeg reads the text as UTF-8, so it gets a UTF-8 copy.
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent("driftcast-subtitle-\(UUID().uuidString)")
                    .appendingPathExtension(url.pathExtension)
                try text.write(to: copy, atomically: true, encoding: .utf8)
                defer { try? FileManager.default.removeItem(at: copy) }
                let args = ["-hide_banner", "-nostdin", "-loglevel", "error", "-i", copy.path, "-f", "webvtt", "-"]
                cues = WebVTT.parse(String(decoding: try await FFmpeg.run(exe, args), as: UTF8.self))
            }
        }
        // A load that was called off (ffmpeg stopped part-way) must not leave half a subtitle
        // behind as the one to serve from then on.
        try Task.checkCancellation()
        cache[key] = cues
        return cues
    }
}

enum WebVTT {
    static func parse(_ text: String) -> [SubtitleCue] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var cues: [SubtitleCue] = []
        for block in normalized.components(separatedBy: "\n\n") {
            let lines = block.components(separatedBy: "\n")
            guard let i = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[i].components(separatedBy: "-->")
            guard parts.count == 2,
                  let start = time(parts[0]),
                  let end = time(parts[1].trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? "") else { continue }
            let body = lines[(i + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty { cues.append(SubtitleCue(start: start, end: end, text: body)) }
        }
        return cues.sorted { $0.start < $1.start }
    }

    /// The latest time a cue may have, about 115 days. Anything later is damage, and turned into a
    /// whole number of milliseconds it can overflow `Int` and crash.
    static let latest: Double = 10_000_000

    /// A cue time in seconds, or nil for one that can't be read. Double() takes "inf", "nan" and
    /// "1e300", so a cue like `00:00:01.000 --> inf:00.000` was read and crashed the app when it
    /// was served (2026-12-04); a time that isn't finite, or is past `latest`, drops its cue.
    static func time(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let comps = s.split(separator: ":").map(String.init)
        guard (2...3).contains(comps.count), let sec = Double(comps[comps.count - 1]) else { return nil }
        let units = comps.dropLast().compactMap { Double($0) }
        guard units.count == comps.count - 1 else { return nil }
        let total = units.count == 2 ? units[0] * 3600 + units[1] * 60 + sec : units[0] * 60 + sec
        guard total.isFinite, abs(total) <= latest else { return nil }
        return total
    }

    static func stamp(_ t: Double) -> String {
        // Held between 0 and `latest`, so a time from anywhere else can't overflow the conversion.
        let held = t.isFinite ? min(max(0, t), latest) : 0
        let ms = Int((held * 1000).rounded())
        return String(format: "%02d:%02d:%02d.%03d", ms / 3_600_000, (ms / 60_000) % 60, (ms / 1000) % 60, ms % 1000)
    }

    /// A WebVTT document with cue times moved earlier by `shift` (for streams that start mid-file).
    /// `window` limits output to cues overlapping that range (HLS subtitle segments).
    static func document(_ cues: [SubtitleCue], shift: Double, window: Range<Double>? = nil, timestampMap: Bool = false) -> String {
        var out = "WEBVTT\n"
        if timestampMap { out += "X-TIMESTAMP-MAP=MPEGTS:0,LOCAL:00:00:00.000\n" }
        out += "\n"
        for cue in cues {
            let s = cue.start - shift, e = cue.end - shift
            guard e > 0 else { continue }
            if let w = window, !(s < w.upperBound && e > w.lowerBound) { continue }
            out += "\(stamp(s)) --> \(stamp(e))\n\(cue.text)\n\n"
        }
        return out
    }
}
