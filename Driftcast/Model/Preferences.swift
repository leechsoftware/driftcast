import Foundation

/// UserDefaults keys and typed accessors. Views bind to these keys with @AppStorage.
enum Prefs {
    static let ffmpegDirectory = "ffmpegDirectory"
    static let hardwareEncoding = "hardwareEncoding"
    static let videoBitrate = "videoBitrateMbps"
    static let maxResolution = "maxResolution"
    /// "Always convert video": read by nothing since 2026-12-02, when the switch was replaced
    /// by Convert This Video (per video) and converting after a failure untouched; kept so the
    /// key is known.
    static let forceTranscode = "forceTranscode"
    static let castHEVC = "castHEVC"
    static let castAudioCodec = "castAudioCodec"
    static let castPassthrough = "castSurroundPassthrough"
    static let appleSurround = "appleSurround"
    static let audioLanguage = "preferredAudioLanguage"
    static let subtitleLanguage = "preferredSubtitleLanguage"
    /// Until 2026-11-07 the "audio in another language" rule was this toggle; it is migrated into `subtitleAuto`.
    static let autoSubtitles = "autoEnableSubtitles"
    /// When subtitles come on by themselves: a `SubtitleAuto` raw value.
    static let subtitleAuto = "turnOnSubtitles"
    /// Read by nothing since its switch, "Search OpenSubtitles when the video has none in this
    /// language", was taken out at the user's word (2026-12-01): "Automatically install
    /// subtitles" does the job without holding up the start. Kept so the key is known.
    static let autoSearchSubtitles = "searchSubtitlesAutomatically"
    /// "Automatically install subtitles": when the lookup finds subtitles on OpenSubtitles that
    /// should be in sync with the file (an exact or same-release match), they are downloaded and
    /// added to the video by themselves, instead of being offered with "Add now". On unless
    /// turned off (the user's request, 2026-12-01).
    static let autoInstallSubtitles = "installSubtitlesAutomatically"
    /// "I don't care about subtitles": nothing comes on or is searched for by itself (see
    /// `SubtitleAuto.current`), the closed-caption notices are hidden (video window bar, details
    /// panel section), and the other subtitle settings are grayed out.
    static let hideSubtitleNotices = "hideSubtitleNotices"
    static let subtitleScale = "subtitleScale"
    /// How a Chromecast draws subtitles: a `CastSubtitleStyle` raw value (2026-12-04).
    static let castSubtitleStyle = "castSubtitleStyle"
    /// The text encoding of subtitles that aren't Unicode: a `SubtitleEncoding.id`, or empty for
    /// Automatic (a user's request by email, 2027-01-01).
    static let subtitleEncoding = "subtitleTextEncoding"
    static let openSubtitlesKey = "openSubtitlesAPIKey"
    /// "Resume videos where you left off": read by nothing since 2026-12-02, when the switch was
    /// taken out and resuming became always on; kept so the key is known.
    static let resumePlayback = "resumePlayback"
    /// Read by nothing since 1.1.3, when playing on became always on; kept so the key is known.
    static let autoPlayNext = "autoPlayNext"
    /// "Convert picture subtitles to text": read by nothing since 2026-12-02, when the switch
    /// was taken out and OCR became always on (a subtitle it can't read is drawn into the
    /// picture by itself); kept so the key is known.
    static let ocrSubtitles = "ocrPictureSubtitles"
    static let autoUpdateCheck = "checkForUpdatesAutomatically"
    /// Posters, plot, people and ratings from Wikipedia, Wikidata and TVmaze.
    static let onlineDetails = "lookUpDetailsOnline"
    /// A few seconds of poster and title before a video starts.
    static let titleCard = "showTitleCard"
    /// Whether the details panel beside the playlist is open.
    static let showDetails = "showDetails"
    /// Which Settings tab is showing, so menus can open Settings on a particular one.
    static let settingsTab = "settingsTab"
    /// Whether each video played is added to the list kept in the app's data folder (WatchedList).
    static let watchedList = "keepWatchedList"
    /// The Chromecast picked last (its id), put back when Driftcast next finds it; empty for
    /// this Mac or AirPlay (2026-12-04).
    static let lastCastDevice = "lastCastDevice"
    /// The audio delay, downmix and volume booster for each screen (`screenKey`), as JSON, so
    /// Bluetooth speakers' delay isn't set again at every launch (2026-12-04).
    static let audioAdjustments = "audioAdjustmentsByScreen"
    /// Playback > Repeat Playlist: after the last video, the first plays again (2026-12-04).
    static let repeatPlaylist = "repeatPlaylist"

    static func register() {
        // The language macOS runs in, for the caption and audio defaults. Not Locale.current: the
        // app is in English only, so that reports "en" on a French or German Mac (checked
        // 2026-12-02 with an English-only bundle run as fr-FR, de-DE, pt-BR and zh-Hans-CN).
        let systemLanguage = Locale.preferredLanguages.first
            .flatMap { Locale.Language(identifier: $0).languageCode?.identifier } ?? "en"
        // Before the registered defaults exist, object(forKey:) tells a stored value from none.
        if UserDefaults.standard.object(forKey: subtitleAuto) == nil, UserDefaults.standard.bool(forKey: autoSubtitles) {
            UserDefaults.standard.set(SubtitleAuto.foreign.rawValue, forKey: subtitleAuto)
        }
        UserDefaults.standard.register(defaults: [
            hardwareEncoding: true,
            videoBitrate: 12,
            maxResolution: 2160,
            castHEVC: EncoderSettings.CastHEVC.auto.rawValue,
            castAudioCodec: EncoderSettings.CastAudio.aac.rawValue,
            castPassthrough: false,
            appleSurround: EncoderSettings.AppleSurround.eac3.rawValue,
            audioLanguage: systemLanguage,
            subtitleLanguage: systemLanguage,
            autoSubtitles: false,
            // "Turn on closed captions: When the audio is in another language" by default (the user's
            // word, 2026-12-02); it was Never. A stored choice, including "Always", still wins.
            subtitleAuto: SubtitleAuto.foreign.rawValue,
            autoSearchSubtitles: false,
            autoInstallSubtitles: true,
            hideSubtitleNotices: false,
            subtitleScale: 1.0,
            castSubtitleStyle: CastSubtitleStyle.outline.rawValue,
            autoPlayNext: true,
            autoUpdateCheck: true,
            onlineDetails: true,
            titleCard: true,
            watchedList: true,
        ])
    }

    static var defaults: UserDefaults { .standard }
    static func bool(_ key: String) -> Bool { defaults.bool(forKey: key) }
    static func int(_ key: String) -> Int { defaults.integer(forKey: key) }
    static func double(_ key: String) -> Double { defaults.double(forKey: key) }
    static func string(_ key: String) -> String { defaults.string(forKey: key) ?? "" }
}

/// When subtitles come on without being asked for (Settings > Subtitles > Turn on subtitles).
enum SubtitleAuto: String, CaseIterable {
    case never
    /// When the audio isn't in the preferred subtitle language.
    case foreign
    case always

    /// The rule in force. "I don't care about subtitles" overrides the rule that is set, which
    /// is kept and counts again when that is turned off.
    static var current: SubtitleAuto {
        if Prefs.bool(Prefs.hideSubtitleNotices) { return .never }
        return SubtitleAuto(rawValue: Prefs.string(Prefs.subtitleAuto)) ?? .never
    }
}

/// How a Chromecast draws subtitles (Settings > Subtitles), added 2026-12-04. Only for
/// Chromecast: an AirPlay TV draws subtitles in its own caption style, and this Mac in its own.
enum CastSubtitleStyle: String, CaseIterable {
    /// White text with a black outline: the look before there was a choice, and the default.
    case outline
    /// White text on a translucent black box, easier to read over a bright picture.
    case darkBox

    static var current: CastSubtitleStyle {
        CastSubtitleStyle(rawValue: Prefs.string(Prefs.castSubtitleStyle)) ?? .outline
    }
}

/// Formats seconds as 1:02:03 or 2:03.
func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "--:--" }
    let total = Int(seconds.rounded(.down))
    let h = total / 3600, m = (total / 60) % 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}
