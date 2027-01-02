import Foundation

/// The text encoding of subtitles (2027-01-01): found from the text, and picked by hand.
func encodingTests() {
    func page(_ p: CFStringEncodings) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(p.rawValue)))
    }
    func srt(_ text: String) -> String {
        text.components(separatedBy: ". ").enumerated().map { "\($0.offset + 1)\n00:00:0\($0.offset + 1),000 --> 00:00:0\($0.offset + 1),900\n<i>\($0.element)</i>\n" }.joined(separator: "\n")
    }
    let defaults = UserDefaults.standard
    let language = defaults.object(forKey: Prefs.subtitleLanguage), encoding = defaults.object(forKey: Prefs.subtitleEncoding)
    defer {
        defaults.set(language, forKey: Prefs.subtitleLanguage)
        defaults.set(encoding, forKey: Prefs.subtitleEncoding)
    }
    defaults.removeObject(forKey: Prefs.subtitleEncoding)

    let croatian = "Što ćeš večeras? Đorđe je došao kući, a žena još čeka. Možda će sutra biti bolje, kaže šef"
    let serbian = "Шта ћеш вечерас? Ђорђе је дошао кући, а жена још чека. Можда ће сутра бити боље, каже шеф"
    let windows1252 = String.Encoding.windowsCP1252
    // The text, its encoding, and the languages its file's name may truthfully give.
    let samples: [(String, String, String.Encoding, [String?])] = [
        ("Croatian, 1250", croatian, page(.windowsLatin2), [nil, "hr", "bs", "sr"]),
        ("Croatian, 8859-2", croatian, page(.isoLatin2), [nil, "hr", "bs", "sr"]),
        ("Serbian Cyrillic, 1251", serbian, page(.windowsCyrillic), [nil, "sr"]),
        ("Slovenian", "Kaj si rekel? Nisem vedel, da je že tukaj. Če boš šel domov, bom tudi jaz. Vse je dobro", page(.windowsLatin2), [nil, "sl"]),
        ("Czech", "Co se děje? Řekl jsem ti, že to není možné. Když přijde, tak mu to řekni. Já už musím jít", page(.windowsLatin2), [nil, "cs"]),
        ("Slovak", "Čo sa deje? Povedal som ti, že to nie je možné. Keď príde, tak mu to povedz. Ja už musím ísť", page(.windowsLatin2), [nil, "sk"]),
        ("Polish, 1250", "Co się dzieje? Mówiłem ci, że to nie jest możliwe. Jak przyjdzie, to mu powiedz. Już muszę iść, źle się czuję", page(.windowsLatin2), [nil, "pl"]),
        ("Polish, 8859-2", "Co się dzieje? Mówiłem ci, że to nie jest możliwe. Jak przyjdzie, to mu powiedz. Już muszę iść, źle się czuję", page(.isoLatin2), [nil, "pl"]),
        ("Hungarian", "Mi történik itt? Mondtam, hogy ez nem lehetséges. Ha megjön, mondd meg neki, hogy várjon. Már el kell mennem, őt is hívd fel", page(.windowsLatin2), [nil, "hu"]),
        ("Romanian", "Ce faci aici? Ţi-am spus că nu este posibil. Dacă vine, să îi spui şi lui. Eu nu mai pot să aştept", page(.windowsLatin2), [nil, "ro"]),
        ("French", "Qu'est-ce que tu as fait ? Je ne sais pas où il est, mais ça va être très difficile. Elle a déjà mangé à l'hôtel", windows1252, [nil, "fr"]),
        ("French, Mac", "Qu'est-ce que tu as fait ? Je ne sais pas où il est, mais ça va être très difficile. Elle a déjà mangé à l'hôtel", .macOSRoman, [nil, "fr"]),
        ("Spanish", "¿Qué has hecho? No sé dónde está, pero mañana será más difícil. Ella ya se comió el jamón con el niño", windows1252, [nil, "es"]),
        ("Italian", "Che cosa è successo? Non so perché lui non è qui. Sarà più difficile di così, ma non c'è un'altra possibilità", windows1252, [nil, "it"]),
        ("Portuguese", "O que você está fazendo? Não sei onde ele está, mas amanhã é outro dia. As lições não são fáceis para mim", windows1252, [nil, "pt"]),
        ("German", "Was ist hier los? Ich weiß nicht, wo er ist, aber das wäre schön. Natürlich können wir es später für dich öffnen", windows1252, [nil, "de"]),
        ("Danish", "Hvad er det du siger? Jeg ved ikke hvor han er, men det er på tide at gå. Hun kan også få en øl på værelset", windows1252, [nil, "da"]),
        ("Norwegian", "Hva er det du sier? Jeg vet ikke hvor han er, men det er på tide å gå. Hun kan også få en øl av meg på rommet", windows1252, [nil, "no"]),
        ("Swedish", "Vad är det du säger? Jag vet inte var han är, men det är dags att gå. Hon kan också få en öl på rummet", windows1252, [nil, "sv"]),
        ("Finnish", "Mitä sinä sanoit? En tiedä missä hän on, mutta tämä ei ole hyvä. Minä olen täällä ja se on nyt myöhäistä", windows1252, [nil, "fi"]),
        ("English", "What did you say to me? I don’t know what this café is, but it’s not the one you and I know. She has a naïve fiancé", windows1252, [nil, "en"]),
        ("Turkish", "Bu ne demek? Ben bir şey bilmiyorum ama çok iyi değil. Yarın için daha güzel bir gün olacak, sen de gel. Ağabey, ışığı aç", page(.windowsLatin5), [nil, "tr"]),
        ("Greek", "Τι είναι αυτό; Δεν ξέρω που είναι, αλλά θα το βρω. Πες μου για την Ελένη και το σπίτι της", page(.windowsGreek), [nil, "el"]),
        ("Russian, 1251", "Что это такое? Я не знаю, где он, но мы его найдём. Если ты не хочешь, то и не надо", page(.windowsCyrillic), [nil, "ru"]),
        ("Russian, KOI8-R", "Что это такое? Я не знаю, где он, но мы его найдём. Если ты не хочешь, то и не надо", page(.KOI8_R), [nil, "ru"]),
        ("Lithuanian", "Kas tai yra? Aš nežinau, kur jis, bet mes jį rasime. Jei tu nenori, tai ir nereikia, čia ne už ką", page(.windowsBalticRim), [nil, "lt"]),
        ("Hebrew", "מה זה? אני לא יודע איפה הוא, אבל אני אמצא את הבית של אמא. אתה לא רוצה את זה", page(.windowsHebrew), [nil, "he"]),
        ("Arabic", "ما هذا؟ أنا لا أعرف أين هو، لكن هذا ما كان في البيت. هل أنت من هنا؟ لا، أنا من مصر", page(.windowsArabic), [nil, "ar"]),
    ]
    for (name, text, encoding, names) in samples {
        guard let data = srt(text).data(using: encoding) else { check(false, "encoding test text fits its encoding: \(name)"); continue }
        for preferred in ["en", "sr", "hr", "fr", "ru"] {
            defaults.set(preferred, forKey: Prefs.subtitleLanguage)
            for named in names {
                let read = SubtitleText.decode(data, language: named)
                check(read == srt(text), "encoding found: \(name), named \(named ?? "nothing"), Settings in \(preferred)"
                      + (read == srt(text) ? "" : " (\(read?.dropFirst(36).prefix(60) ?? "nil"))"))
            }
        }
    }

    // The language, from the text: right or not said, never another one.
    defaults.set("en", forKey: Prefs.subtitleLanguage)
    var unsaid: [String] = []
    for (name, text, _, names) in samples {
        let long = srt([text, text, text].joined(separator: ". "))
        let found = SubtitleLanguage.detect(long)
        let right = name.hasPrefix("Croatian") ? SubtitleLanguage.Found.oneOf(["hr", "bs", "sr"]) : .one(names[1]!)
        if found == nil { unsaid.append(name) }
        check(found == nil || found == right, "language found in the text: \(name) (\(found.map { "\($0)" } ?? "not clear"))")
    }
    check(unsaid.isEmpty, "most languages are told by their text (not: \(unsaid))")
    for (text, code) in [("こんにちは、お元気ですか。字幕のテストです。", "ja"), ("你好，这是字幕编码测试。今天天气很好。", "zh"), ("안녕하세요, 자막 인코딩 시험입니다.", "ko")] {
        check(SubtitleLanguage.detect(srt([text, text, text, text].joined(separator: ". "))) == .one(code), "language found by its script: \(code)")
    }
    let latinSerbian = SubtitleLanguage.Found.oneOf(["hr", "bs", "sr"])
    check(latinSerbian.code(preferred: "sr") == "sr" && latinSerbian.code(preferred: "hr") == "hr" && latinSerbian.code(preferred: "en") == nil,
          "Croatian, Bosnian and Serbian go by the one in Settings, else by no name")
    check(SubtitleLanguage.detect("1\n00:00:01,000 --> 00:00:02,000\nYou are here.\n") == nil && SubtitleLanguage.detect("") == nil, "a few words name no language")
    do {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("harness-language-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let english = "What did you say to me? I don't know what it is, but we have to get out of here. She was with him and they know it"
        let body = [english, english, english].joined(separator: ". ")
        let plain = folder.appendingPathComponent("Film.srt"), named = folder.appendingPathComponent("Film.de.srt"), ass = folder.appendingPathComponent("Film.ass")
        try! Data(srt(body).utf8).write(to: plain)
        try! Data(srt(body).utf8).write(to: named)
        try! Data(("[Script Info]\nTitle: Il film di Roma\n[Events]\n" + body.components(separatedBy: ". ").map {
            "Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\\i1}\($0)\\Nand you" }.joined(separator: "\n")).utf8).write(to: ass)
        let choices = [plain, named, ass].flatMap { SubtitleChoice.choices(forFile: $0) }
        check(choices.map(\.language) == ["en", "de", "en"] && choices[0].id == "external-\(plain.path)", "a plain file's language is its text's, a named one's its name's (\(choices.map { $0.language ?? "nil" }))")
        check(choices[0].label.hasSuffix("SRT · External") && SubtitleChoice.hasFull([choices[0]], in: "en"), "it counts as captions in that language (\(choices[0].label))")
        let auto = defaults.object(forKey: Prefs.subtitleAuto)
        defaults.set(SubtitleAuto.always.rawValue, forKey: Prefs.subtitleAuto)
        check(MainActor.assumeIsolated { PlaybackController.startingSubtitle([choices[0]], audio: nil, added: []) } == choices[0], "and comes on by itself when Settings ask for captions")
        defaults.set(auto, forKey: Prefs.subtitleAuto)
        // Replaced by one in another language, it is read again.
        try! srt([croatian, croatian, croatian].joined(separator: ". ")).data(using: page(.windowsLatin2))!.write(to: plain)
        let again = SubtitleChoice.choices(forFile: plain)[0]
        defaults.set("hr", forKey: Prefs.subtitleLanguage)
        let forCroats = again.language
        defaults.set("en", forKey: Prefs.subtitleLanguage)
        check(forCroats == "hr" && again.language == nil, "a file replaced by a Croatian one (\(forCroats ?? "nil"), \(again.language ?? "nil"))")
    }

    // Too short to weigh: the name decides, and for Serbian the alphabet.
    let short = "Đorđe, čekaj!".data(using: page(.windowsLatin2))!
    check(SubtitleText.decode(short, language: "sr") == "Đorđe, čekaj!" && SubtitleText.decode(short, language: "hr") == "Đorđe, čekaj!"
          && SubtitleText.decode("Ђорђе, чекај!".data(using: page(.windowsCyrillic))!, language: "sr") == "Ђорђе, чекај!",
          "a few words of Serbian are read in the alphabet they are in")
    // Chinese with English under it isn't taken for English.
    let both = "你好，这是字幕编码测试。今天天气很好。What is it that you want to do with me?"
    check(SubtitleText.decode(both.data(using: page(.GB_18030_2000))!, language: "zh") == both, "Chinese with English lines is read as Chinese")

    // By hand, for one subtitle: taken at its word.
    let cp1250 = croatian.data(using: page(.windowsLatin2))!
    check(SubtitleText.decode(cp1250, language: "ru", encoding: "WINDOWS-1250") == croatian
          && SubtitleText.decode(cp1250, language: nil, encoding: "WINDOWS-1251") != croatian, "an encoding picked for a subtitle is the one used")
    check(SubtitleText.decode(Data(croatian.utf8), language: nil, encoding: "WINDOWS-1250")?.contains("Ĺ") == true
          && SubtitleText.decode(Data(croatian.utf8), language: nil, encoding: "gone") == croatian, "even a wrong one; a name not known is Automatic")
    // In Settings: for what isn't Unicode.
    defaults.set("WINDOWS-1251", forKey: Prefs.subtitleEncoding)
    let bom = Data([0xFF, 0xFE]) + croatian.data(using: .utf16LittleEndian)!
    check(SubtitleText.decode(cp1250, language: "hr") == String(data: cp1250, encoding: page(.windowsCyrillic))
          && SubtitleText.decode(Data(croatian.utf8), language: nil) == croatian && SubtitleText.decode(bom, language: nil) == croatian
          && SubtitleText.decode(cp1250, language: nil, encoding: "WINDOWS-1250") == croatian,
          "Settings' encoding is for files that aren't Unicode, and one picked for a subtitle goes before it")
    defaults.removeObject(forKey: Prefs.subtitleEncoding)

    // Every one in the list reads what it wrote, and ffmpeg knows its name.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("harness-encodings-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let plain = folder.appendingPathComponent("plain.srt")
    try! Data("1\n00:00:01,000 --> 00:00:02,000\nPlain words\n".utf8).write(to: plain)
    var unknown: [String] = []
    for one in SubtitleEncoding.all {
        let args = ["-hide_banner", "-nostdin", "-loglevel", "error", "-sub_charenc", one.id, "-i", plain.path, "-f", "webvtt", "-"]
        let out = try? await_ { try await FFmpeg.run(FFmpeg.ffmpeg!, args) }.get()
        if out.map({ String(decoding: $0, as: UTF8.self).contains("Plain words") }) != true || one.text(Data("Plain".utf8)) != "Plain" { unknown.append(one.id) }
    }
    check(unknown.isEmpty && Set(SubtitleEncoding.all.map(\.id)).count == SubtitleEncoding.all.count, "ffmpeg and macOS know every encoding listed (\(unknown))")
    check(SubtitleEncoding.named("WINDOWS-1252")!.text(Data([0x41, 0x81, 0x42])).hasPrefix("A"), "a byte an encoding has no letter for doesn't lose the file")

    // A track inside an MKV, in an encoding the file doesn't say.
    let raw = folder.appendingPathComponent("raw.srt"), mkv = folder.appendingPathComponent("old.mkv")
    try! srt(croatian).data(using: page(.windowsLatin2))!.write(to: raw)
    _ = try? await_ { try await FFmpeg.run(FFmpeg.ffmpeg!, ["-hide_banner", "-nostdin", "-loglevel", "error", "-y", "-i", raw.path, "-c:s", "copy",
                                                            "-metadata:s:s:0", "language=srp", mkv.path]) }.get()
    if let info = try? await_({ try await MediaProbe.shared.probe(mkv) }).get(), let track = info.subtitles.first {
        let found = try? await_ { try await SubtitleLoader.shared.cues(for: .embedded(track), media: mkv) }.get()
        let picked = try? await_ { try await SubtitleLoader.shared.cues(for: .embedded(track), media: mkv, encoding: "WINDOWS-1251") }.get()
        check(found?.first?.text.contains("Što ćeš večeras") == true, "a Serbian track in Windows-1250 inside an MKV: \(found?.first?.text ?? "nil")")
        check(picked?.first?.text.contains("Љto") == true, "a track read in the encoding picked for it: \(picked?.first?.text ?? "nil")")
    } else {
        check(false, "the MKV with an old track was made")
    }
    // The same file read again in another encoding isn't the one kept from before.
    let first = try? await_ { try await SubtitleLoader.shared.cues(for: .external(raw), media: mkv) }.get()
    let second = try? await_ { try await SubtitleLoader.shared.cues(for: .external(raw), media: mkv, encoding: "WINDOWS-1252") }.get()
    check(first?.first?.text.contains("Što ćeš") == true && second?.first?.text.contains("Što æeš") == true,
          "a change of encoding reads the file again (\(first?.first?.text ?? "nil") / \(second?.first?.text ?? "nil"))")

    MainActor.assumeIsolated {
        let store = folder.appendingPathComponent("library.json")
        let video = folder.appendingPathComponent("Film.mkv"), other = folder.appendingPathComponent("Other.mkv")
        let item = "{\"id\":\"\(UUID())\",\"url\":\"\(video.absoluteString)\"}"
        try! Data("{\"playlists\":[{\"id\":\"\(UUID())\",\"name\":\"Films\",\"items\":[\(item)]}],\"progress\":{}}".utf8).write(to: store)
        let library = Library(storeURL: store)
        let choice = SubtitleChoice.external(raw)
        library.setSubtitleEncoding("WINDOWS-1250", of: choice, for: video)
        library.setSubtitleEncoding("ISO-8859-2", of: choice, for: other)
        library.saveNow()
        let again = Library(storeURL: store)
        check(again.subtitleEncoding(of: choice, for: video) == "WINDOWS-1250" && again.subtitleEncoding(of: .external(plain), for: video) == nil
              && again.subtitleEncoding(of: choice, for: other) == nil, "a subtitle's encoding is saved, for that subtitle and a listed video alone")
        again.setSubtitleEncoding(nil, of: choice, for: video)
        check(again.subtitleEncodings.isEmpty, "back to Automatic, nothing is kept")
        again.saveNow()
    }
}
