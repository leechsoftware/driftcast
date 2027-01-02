import Foundation

/// The language a subtitle file is in, read from its text, for a file whose name doesn't say:
/// "Movie.srt" in English was of an unknown language, so it didn't come on by itself and
/// the captions mark said there were none in English (the user's go-ahead, 2027-01-01).
enum SubtitleLanguage {
    /// What a text was found to be: one language, or several written too much alike to tell apart
    /// (Croatian, Bosnian and Serbian in Latin letters).
    enum Found: Equatable, Sendable {
        case one(String)
        case oneOf(Set<String>)

        /// The language to go by. Of several, the one in Settings, whose reader reads them
        /// all; without that one, none, rather than a guess at a name.
        func code(preferred: String?) -> String? {
            switch self {
            case .one(let code): return code
            case .oneOf(let codes): return preferred.flatMap { codes.contains($0) ? $0 : nil }
            }
        }
    }

    // MARK: Files

    private struct Entry {
        var modified: Date?
        var size: Int?
        var encoding: String
        var found: Found?
    }

    private static let lock = NSLock()
    private static var entries: [String: Entry] = [:]

    /// Reads a file's language, unless it is known already. It touches the disk, so it is done where
    /// a video's subtitles are listed; `known` then answers from memory, as often as menus are drawn.
    static func learn(_ url: URL) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let modified = attributes?[.modificationDate] as? Date, size = (attributes?[.size] as? NSNumber)?.intValue
        let encoding = Prefs.string(Prefs.subtitleEncoding)
        lock.lock()
        let kept = entries[url.path]
        lock.unlock()
        if let kept, kept.modified == modified, kept.size == size, kept.encoding == encoding { return }
        var found: Found?
        if let handle = try? FileHandle(forReadingFrom: url) {
            // Enough of a film to tell by. An even number, so UTF-16 isn't cut inside a letter.
            let data = (try? handle.read(upToCount: 200_000)) ?? nil
            try? handle.close()
            found = data.flatMap { SubtitleText.decode($0, language: nil) }.flatMap(detect)
        }
        lock.lock()
        entries[url.path] = Entry(modified: modified, size: size, encoding: encoding, found: found)
        lock.unlock()
    }

    static func known(_ url: URL) -> String? {
        lock.lock()
        let found = entries[url.path]?.found
        lock.unlock()
        return found?.code(preferred: Lang.normalize(Prefs.string(Prefs.subtitleLanguage)))
    }

    // MARK: Text

    /// The language of a subtitle file's text, or nil when it isn't clear: too few words, a language
    /// not listed, or two nearly as likely. It decides what comes on by itself, so a doubt is a nil.
    static func detect(_ text: String) -> Found? {
        let speech = spoken(text)
        var words: [String: Int] = [:]
        var wordCount = 0
        var letters: [Unicode.Scalar: Int] = [:]
        var letterCount = 0
        var word = String.UnicodeScalarView()
        func endWord() {
            guard !word.isEmpty else { return }
            words[String(word), default: 0] += 1
            wordCount += 1
            word = String.UnicodeScalarView()
        }
        for scalar in speech.lowercased().precomposedStringWithCanonicalMapping.unicodeScalars {
            if scalar.properties.isAlphabetic || scalar.properties.generalCategory == .nonspacingMark {
                word.append(scalar)
                letters[scalar, default: 0] += 1
                letterCount += 1
            } else {
                endWord()
            }
        }
        endWord()
        guard letterCount >= 40 else { return nil }

        // Scripts that name their language by themselves.
        func share(_ range: ClosedRange<UInt32>) -> Double {
            Double(letters.reduce(0) { $0 + (range.contains($1.key.value) ? $1.value : 0) }) / Double(letterCount)
        }
        if share(0x3040 ... 0x30FF) > 0.15 { return .one("ja") }
        if share(0xAC00 ... 0xD7A3) > 0.3 { return .one("ko") }
        if share(0x4E00 ... 0x9FFF) > 0.3 { return .one("zh") }
        if share(0x0E00 ... 0x0E7F) > 0.5 { return .one("th") }

        guard wordCount >= 30 else { return nil }
        var best: (language: LegacyEncodingDetector.Language, score: Double)?
        var second = 0.0
        for language in LegacyEncodingDetector.languages {
            let hits = language.words.reduce(0) { $0 + (words[$1] ?? 0) }
            let foreign = letters.reduce(0) { $0 + ($1.key.value >= 0x80 && !language.letters.contains($1.key) ? $1.value : 0) }
            // Names and borrowed words bring a few foreign letters into any film.
            let score = Double(hits) / Double(wordCount) - Double(foreign) / Double(wordCount)
            guard hits >= 10, score >= 0.12 else { continue }
            // Danish and Norwegian are told apart below, by the words only one of them has.
            let paired = best.map { Self.danishNorwegian($0.language) && Self.danishNorwegian(language) } ?? false
            if score > best?.score ?? 0 {
                if !paired { second = best?.score ?? 0 }
                best = (language, score)
            } else if !paired {
                second = max(second, score)
            }
        }
        guard let best, best.score >= second * 1.15 else { return nil }
        func has(_ marks: String) -> Bool { marks.unicodeScalars.contains { (letters[$0] ?? 0) >= 2 } }
        // Languages that share an entry, by the letters only one of them has.
        let codes = best.language.codes
        if danishNorwegian(best.language) {
            func count(_ list: String) -> Int { list.split(separator: " ").reduce(0) { $0 + (words[String($1)] ?? 0) } }
            let danish = count("af hvad mig dig sig nej ud op mere noget bliver"), norwegian = count("av hva meg deg seg nei ut opp mer noe blir")
            return danish > 2 * norwegian ? .one("da") : norwegian > 2 * danish ? .one("no") : nil
        }
        if codes.contains("hr") { return .oneOf(["hr", "bs", "sr"]) }
        if codes.contains("mk") { return has("ћђ") ? .one("sr") : has("ќѓѕ") ? .one("mk") : nil }
        if codes.contains("uk") { return has("їє") ? .one("uk") : has("ўыэ") ? .one("be") : nil }
        if codes.contains("ar") { return has("ٹڈےں") ? .one("ur") : has("پچژگ") ? .one("fa") : .one("ar") }
        if codes.contains("tr") { return has("ə") ? .one("az") : .one("tr") }
        if codes.contains("ro") { return .one("ro") }
        return codes.first.map { .one($0) }
    }

    private static func danishNorwegian(_ language: LegacyEncodingDetector.Language) -> Bool {
        language.codes.contains("da") || language.codes.contains("no")
    }

    /// The words people say, without the tags, styles and headers around them.
    private static func spoken(_ text: String) -> String {
        var lines = text.components(separatedBy: .newlines)
        // ASS and SSA: what is said stands after the ninth comma of a Dialogue line.
        if lines.contains(where: { $0.hasPrefix("Dialogue:") }) {
            lines = lines.filter { $0.hasPrefix("Dialogue:") }.compactMap { line in
                let parts = line.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false)
                return parts.count == 10 ? parts[9].replacingOccurrences(of: "\\N", with: " ").replacingOccurrences(of: "\\n", with: " ") : nil
            }
        }
        var joined = lines.joined(separator: "\n")
        if let body = joined.range(of: "<body", options: .caseInsensitive) { joined = String(joined[body.lowerBound...]) }   // SAMI's styles
        return joined.replacingOccurrences(of: "<[^>\n]{0,200}>|\\{[^}\n]{0,200}\\}|&[a-z]+;", with: " ", options: .regularExpression)
    }
}
