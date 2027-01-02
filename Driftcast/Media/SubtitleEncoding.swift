import Foundation

/// A text encoding that can be picked by hand for subtitles: in Settings > Subtitles for every file
/// that isn't Unicode, and in the subtitle menus' Text Encoding for one subtitle of one video.
struct SubtitleEncoding: Identifiable, Hashable, Sendable {
    /// The name iconv, and so ffmpeg's -sub_charenc, knows it by. It is what is saved.
    let id: String
    let title: String
    private let page: CFStringEncoding

    private init(_ id: String, _ title: String, _ page: CFStringEncodings) {
        self.init(id, title, CFStringEncoding(page.rawValue))
    }

    private init(_ id: String, _ title: String, _ page: CFStringEncoding) {
        self.id = id
        self.title = title
        self.page = page
    }

    static let utf8 = SubtitleEncoding("UTF-8", "Unicode (UTF-8)", CFStringBuiltInEncodings.UTF8.rawValue)

    /// The code pages from before Unicode.
    static let legacy: [SubtitleEncoding] = [
        .init("WINDOWS-1250", "Central European (Windows-1250)", .windowsLatin2),
        .init("ISO-8859-2", "Central European (ISO-8859-2)", .isoLatin2),
        .init("WINDOWS-1252", "Western European (Windows-1252)", CFStringBuiltInEncodings.windowsLatin1.rawValue),
        .init("ISO-8859-15", "Western European (ISO-8859-15)", .isoLatin9),
        .init("WINDOWS-1251", "Cyrillic (Windows-1251)", .windowsCyrillic),
        .init("KOI8-R", "Cyrillic (KOI8-R)", .KOI8_R),
        .init("ISO-8859-5", "Cyrillic (ISO-8859-5)", .isoLatinCyrillic),
        .init("WINDOWS-1253", "Greek (Windows-1253)", .windowsGreek),
        .init("ISO-8859-7", "Greek (ISO-8859-7)", .isoLatinGreek),
        .init("WINDOWS-1254", "Turkish (Windows-1254)", .windowsLatin5),
        .init("WINDOWS-1257", "Baltic (Windows-1257)", .windowsBalticRim),
        .init("WINDOWS-1255", "Hebrew (Windows-1255)", .windowsHebrew),
        .init("WINDOWS-1256", "Arabic (Windows-1256)", .windowsArabic),
        .init("CP874", "Thai (Windows-874)", .dosThai),
        .init("WINDOWS-1258", "Vietnamese (Windows-1258)", .windowsVietnamese),
        .init("CP932", "Japanese (Shift JIS)", .dosJapanese),
        .init("EUC-JP", "Japanese (EUC)", .EUC_JP),
        .init("GB18030", "Chinese, Simplified (GB 18030)", .GB_18030_2000),
        .init("BIG5", "Chinese, Traditional (Big5)", .big5),
        .init("CP949", "Korean (EUC-KR)", .dosKorean),
    ]

    static let all = [utf8] + legacy

    /// The one saved under this name; nil for Automatic (an empty name) or a name no longer listed.
    static func named(_ id: String?) -> SubtitleEncoding? { all.first { $0.id == id } }

    /// Every file reads as something: what the encoding has no character for becomes the
    /// replacement character, since a wrong pick should show itself on the screen and not fail.
    func text(_ data: Data) -> String {
        if self == Self.utf8 {
            let text = String(decoding: data, as: UTF8.self)
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(page))
        if let text = String(data: data, encoding: encoding) { return text }
        var converted: NSString?
        let found = NSString.stringEncoding(for: data, encodingOptions: [
            .suggestedEncodingsKey: [NSNumber(value: encoding.rawValue)],
            .useOnlySuggestedEncodingsKey: true,
            .allowLossyKey: true,
            .lossySubstitutionKey: "\u{FFFD}",
        ], convertedString: &converted, usedLossyConversion: nil)
        if found != 0, let converted { return converted as String }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }
}

extension SubtitleChoice {
    /// Whether its text can be in more than one encoding: not pictures, nor the two kinds inside
    /// a video that are UTF-8 by definition.
    var hasTextEncoding: Bool {
        guard !isPicture else { return false }
        if case .embedded(let track) = self { return !["mov_text", "webvtt"].contains(track.codec) }
        return true
    }
}

/// Tells which single-byte code page a subtitle file is in by reading it: each language's usual
/// code pages are tried, and the reading with the most of that language's everyday words and the
/// fewest letters foreign to it wins. Until this the language in the file's name or in Settings
/// alone decided, so "Movie.srt" in Croatian on an English Mac had "æ" and "è" for "ć" and "č", and
/// Serbian in Latin letters came out Cyrillic (a user's email, 2027-01-01).
enum LegacyEncodingDetector {
    struct Language {
        /// Two-letter codes that mean this language in a file's name or in Settings.
        let codes: Set<String>
        let pages: [CFStringEncoding]
        let letters: Set<Unicode.Scalar>
        let words: Set<String>

        init(_ codes: String, _ pages: [CFStringEncoding], _ letters: String, _ words: String) {
            self.codes = Set(codes.split(separator: " ").map(String.init))
            self.pages = pages
            self.letters = Set(letters.unicodeScalars)
            self.words = Set(words.split(separator: " ").map(String.init))
        }
    }

    private static func pages(_ list: CFStringEncodings...) -> [CFStringEncoding] { list.map { CFStringEncoding($0.rawValue) } }
    private static let western = [CFStringBuiltInEncodings.windowsLatin1.rawValue, CFStringBuiltInEncodings.macRoman.rawValue]
    private static let central = pages(.windowsLatin2, .isoLatin2, .dosLatin2, .macCentralEurRoman)
    private static let cyrillic = pages(.windowsCyrillic, .KOI8_R, .isoLatinCyrillic, .dosRussian, .macCyrillic)

    /// Also what `SubtitleLanguage` tells languages apart by.
    static let languages: [Language] = [
        Language("en", western, "éèêëàâäáçñïîíôöóòøûüúåæœß",
                 "the you and to of is it that in what me this for my we your have no not are was on do he with be don know but they all she can get just here there out him her so"),
        Language("fr", western, "éèêëàâçùûüîïôœæÿ",
                 "je de est pas le vous la tu que un il et à en ne les on ça une ai pour des qui c moi dans ce mais elle bien sur plus avec oui non suis"),
        Language("es", western, "áéíóúüñ",
                 "que de no la el es y en lo un por qué me una te los se con para mi está si pero las su bien yo eso sí al aquí muy como más tu"),
        Language("it", western, "àèéìíîòóùú",
                 "non che di è la il un a per mi sono una ho lo ma hai ha in cosa si ti con se no come questo bene da qui sei del tu io"),
        Language("pt", western, "áâãàçéêíóôõúü",
                 "que o não de a é um eu para se me uma está com do por te os bem em você mas ele isso sim no da ela foi aqui como meu"),
        Language("de", western, "äöüß",
                 "ich sie das ist du nicht die und es der was wir zu er ein in mir mit ja wie den auf mich dass so hier eine wenn hat haben aber war"),
        Language("nl", western, "éëèêïíóöüáà",
                 "ik je het de dat is een niet en van we wat ze in hij op te zijn er maar me die heb voor met als ben was mijn hier dit naar"),
        Language("da", western, "æøåéü",
                 "jeg er det du ikke at en og har vi til på hvad med han for den af så der dig mig kan hun men som et skal var her hvor"),
        Language("no nb nn", western, "æøåéòôü",
                 "jeg er det du ikke en og har vi til på hva med han for den av så deg meg kan hun men som et skal var her hvor at"),
        Language("sv", western, "åäöéàü",
                 "jag är det du inte att en och har vi på i för han vad med den som av så dig mig kan hon men ett ska var här till"),
        Language("fi", western, "äöåšž",
                 "on ei se en hän mitä ja minä sinä että olen ole mutta tämä ovat niin nyt kun hyvä oli mikä joka minun sen te me ne jos vain"),
        Language("is", western, "áéíóúýðþæö",
                 "ég að er það þú ekki og við á í hann um til með en því hún var hvað af mig þig sem fyrir ef þetta svo"),
        Language("ca", western, "àèéíòóúüïç·",
                 "que no de la el és i un a en per què és hi ho amb una els has si et em bé tu això aquí molt"),
        // Croatian, Bosnian, Serbian in Latin letters, and Slovenian: the same letters.
        Language("hr bs sr sh", central, "čćđšž",
                 "je da se ne u na to što sam i ja si ti li nije a za su samo ali kako ako ću od smo bi dobro ovo šta mi sve te će me nisam ima"),
        Language("sl", central, "čšžćđ",
                 "je da se ne in sem na to kaj si za v ni bi so pa ti ste že smo mi kot ga bo sva zdaj dobro vse če kako bom tako"),
        Language("cs", central, "áčďéěíňóřšťúůýžöü",
                 "je to se že na co jsem ne a v ty si tak jsi do ale mi o by za jako ho kde tě mě pro jak když být není ano už"),
        Language("sk", central, "áäčďéíĺľňóôŕšťúýžě",
                 "je to sa že na čo som nie a v ty si tak do ale mi o by za ako ho kde ťa ma pre keď byť áno už sú"),
        Language("pl", central, "ąćęłńóśźż",
                 "nie to się w i na że co jest z do jak tak mi o ja ale za mnie czy ty go jestem dla już od ma po tego są tylko"),
        Language("hu", central, "áéíóöőúüű",
                 "a nem az hogy és egy is ez meg van de mit csak ha mi te én igen már azt ezt jó kell volt itt vagy el fel"),
        Language("ro mo", central, "ăâîşţșț",
                 "nu să de e ce a o un și şi în la am ai că te ca mai pe cu este asta da sunt mă din bine dar eu are"),
        Language("sq", central, "ëçéá",
                 "të e nuk është një në dhe për me se do i ka çfarë po unë ti kam mund këtu jam si më"),
        Language("ru", cyrillic, "абвгдеёжзийклмнопрстуфхцчшщъыьэюя",
                 "не я что в и ты на это как он мы с вы но а у да меня все за то его нет мне так тебя если есть"),
        Language("uk be", pages(.windowsCyrillic, .KOI8_U, .isoLatinCyrillic, .macCyrillic), "абвгґдеєжзиіїйклмнопрстуфхцчшщьюяўыэё",
                 "не я що в і ти на це як він ми з ви але а у так мене все за то його немає мені тебе якщо є та"),
        Language("bg", cyrillic, "абвгдежзийклмнопрстуфхцчшщъьюя",
                 "не да се на е и за това си че в как какво ще аз ти са с от но те ми го ли съм по само"),
        Language("sr mk bs", cyrillic, "абвгдђежзијклљмнњопрстћуфхцчџшѓќѕ",
                 "је да се ће те ме све сте не у на то што сам и ја си ти ли није а за су само али како ако ћу од смо би шта е ќе ова"),
        Language("el", pages(.windowsGreek, .isoLatinGreek), "αβγδεζηθικλμνξοπρσςτυφχψωάέήίόύώϊϋΐΰ",
                 "να το είναι δεν και θα η ο με για που τι μου σε την της του τα από στο αυτό ναι όχι σου τον μας στην"),
        Language("tr az", pages(.windowsLatin5, .isoLatin5), "çğıöşüâîûə",
                 "bir ve bu ne için da de mi ben sen çok o var değil evet hayır ama daha gibi bana seni beni şey kadar iyi onu"),
        Language("he", pages(.windowsHebrew, .isoLatinHebrew), "אבגדהוזחטיךכלםמןנסעףפץצקרשת",
                 "לא את אני זה של מה הוא לי על אתה כן היא לך יש אם אבל הם עם כל"),
        Language("ar fa ur", pages(.windowsArabic, .isoLatinArabic), "ءآأؤإئابةتثجحخدذرزسشصضطظعغفقكلمنهوىيپچژگکی،؟؛ًٌٍَُِّْـ",
                 "في من لا على أن هذا ما هل إلى أنا يا لم هو كل نعم أنت مع كان ذلك هذه را به که از این من نه"),
        Language("et", pages(.windowsBalticRim, .isoLatin4), "äöõüšž",
                 "ja on ei ma see sa et ta mis kui me ole seda oma mida aga nii siis ning olen siin"),
        Language("lv", pages(.windowsBalticRim, .isoLatin4), "āčēģīķļņšūž",
                 "ir un es tu nav ko to no kas ka tas man uz ar vai bet mēs jā nē viņš par tā kā"),
        Language("lt", pages(.windowsBalticRim, .isoLatin4), "ąčęėįšųūž",
                 "ir tai aš ne kad tu su į yra ką bet jis man kaip ar mes taip iš jūs čia tik už jo"),
        Language("vi", pages(.windowsVietnamese), "àáâãèéêìíòóôõùúýăđĩũơư\u{300}\u{301}\u{303}\u{309}\u{323}",
                 "là tôi không anh có và em cho thì ta con ông cô gì sao này khi ra"),
    ]

    /// Signs any language's subtitles have: quotes, dashes, notes. They count neither way.
    private static let signs = Set("“”„‚‘’‹›«»…–—¿¡•·°©®™€£§♪\u{A0}\u{AD}".unicodeScalars)
    /// Languages written with many bytes to a character, or without spaces, which this can't weigh.
    private static let unread: Set<String> = ["ja", "zh", "ko", "th"]

    /// What a reading in one code page comes to, whatever the language.
    private struct Reading {
        var words: [String: Int] = [:]
        var wordCount = 0
        /// How often each character above ASCII comes, in lower case, signs left out.
        var high: [Unicode.Scalar: Int] = [:]
        var highCount = 0
        /// Bytes with no character, and capitals straight after a small letter, as in "пРИВЕТ".
        var odd = 0
    }

    /// The character each byte stands for in a code page; nil where it has none.
    private static func table(_ page: CFStringEncoding) -> [Unicode.Scalar?] {
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(page))
        return (0 ... 255).map { byte -> Unicode.Scalar? in
            if byte < 0x80 { return Unicode.Scalar(UInt8(byte)) }
            guard let scalar = String(data: Data([UInt8(byte)]), encoding: encoding)?.unicodeScalars.first,
                  scalar.value > 0x9F, !(0xE000 ... 0xF8FF).contains(scalar.value) else { return nil }
            return scalar
        }
    }

    private static let tables: [CFStringEncoding: [Unicode.Scalar?]] = {
        var tables: [CFStringEncoding: [Unicode.Scalar?]] = [:]
        for page in Set(languages.flatMap(\.pages)) { tables[page] = table(page) }
        return tables
    }()

    private static func read(_ bytes: [UInt8], _ table: [Unicode.Scalar?]) -> Reading {
        // Worked out once for each byte value, not for each byte of the file.
        let kinds = table.map { scalar -> (letter: Bool, upper: Bool, lower: Unicode.Scalar)? in
            guard let scalar else { return nil }
            let p = scalar.properties
            let lower = p.lowercaseMapping.unicodeScalars.first ?? scalar
            return (p.isAlphabetic || p.generalCategory == .nonspacingMark, p.isUppercase, lower)
        }
        var reading = Reading()
        var word = String.UnicodeScalarView()
        var afterSmall = false
        func endWord() {
            guard !word.isEmpty else { return }
            reading.words[String(word), default: 0] += 1
            reading.wordCount += 1
            word = String.UnicodeScalarView()
            afterSmall = false
        }
        for byte in bytes {
            guard let kind = kinds[Int(byte)] else {
                reading.odd += 1
                reading.highCount += 1
                endWord()
                continue
            }
            if byte >= 0x80, !signs.contains(kind.lower) {
                reading.high[kind.lower, default: 0] += 1
                reading.highCount += 1
                if kind.upper, afterSmall { reading.odd += 1 }
            }
            if kind.letter {
                word.append(kind.lower)
                afterSmall = !kind.upper
            } else {
                endWord()
            }
        }
        endWord()
        return reading
    }

    /// The text without what isn't speech: "<i>", "{\\an8}", and the numbers and times, which hold
    /// no letters. At most the first 100,000 bytes, which is most of a film.
    private static func speech(_ data: Data) -> [UInt8] {
        var out: [UInt8] = []
        var closing: UInt8?
        var inside = 0
        for byte in data.prefix(100_000) {
            if let end = closing {
                inside += 1
                // A lone "<" isn't a tag: what follows is read again after a line's length.
                if byte == end || byte == 0x0A || inside > 200 { closing = nil; out.append(0x20) }
                continue
            }
            switch byte {
            case 0x3C: closing = 0x3E; inside = 0
            case 0x7B: closing = 0x7D; inside = 0
            default: out.append(byte)
            }
        }
        return out
    }

    /// The code page the text reads best in, or nil when it isn't clear (a few words, a language not
    /// listed here), when the hints alone must do. `named` is the language the file's name gives and
    /// `preferred` the one in Settings; they tip the balance between readings that are about as good.
    static func page(for data: Data, named: String?, preferred: String?) -> CFStringEncoding? {
        if let named, unread.contains(named) { return nil }
        let bytes = speech(data)
        var readings: [CFStringEncoding: Reading] = [:]
        var best: (page: CFStringEncoding, score: Double)?
        for language in languages {
            for (place, page) in language.pages.enumerated() {
                guard let table = tables[page] else { continue }
                let reading = readings[page] ?? read(bytes, table)
                readings[page] = reading
                guard reading.wordCount > 0 else { continue }
                let hits = language.words.reduce(0) { $0 + (reading.words[$1] ?? 0) }
                let share = Double(hits) / Double(reading.wordCount)
                let own = reading.high.reduce(0) { $0 + (language.letters.contains($1.key) ? $1.value : 0) }
                let foreign = Double(reading.highCount - own + reading.odd) / Double(max(reading.highCount, 1))
                guard hits >= 3, share >= 0.05, foreign <= 0.3 else { continue }
                var score = 4 * share - 4 * foreign - 0.01 * Double(place)
                if let named, language.codes.contains(named) { score += 0.5 }
                if let preferred, language.codes.contains(preferred) { score += 0.1 }
                if score > best?.score ?? -.infinity { best = (page, score) }
            }
        }
        return best?.page
    }

    /// The whole text in a code page found by `page(for:)`. A byte with no character in it becomes
    /// the replacement character.
    static func text(_ data: Data, _ page: CFStringEncoding) -> String? {
        guard let table = tables[page] else { return nil }
        var scalars = String.UnicodeScalarView()
        for byte in data { scalars.append(table[Int(byte)] ?? "\u{FFFD}") }
        return String(scalars).precomposedStringWithCanonicalMapping
    }
}
