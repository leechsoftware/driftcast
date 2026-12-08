import Foundation

/// Looks on OpenSubtitles, by itself, for a video shown in the details panel that has no
/// captions in the subtitle language, so the panel can say a subtitle was found online and
/// offer it (the user's request, 2026-11-21).
///
/// Searches cost nothing. Downloads are limited to a few a day, so one is made only when the
/// person asks for it, or, with "Automatically install subtitles" on (Settings > Subtitles, and
/// Install Automatically in the subtitle menus), for a found subtitle that should be in sync:
/// one made from this very file or for the same release. That is downloaded and added to the
/// video by itself, once a run per video (the user's request, 2026-12-01), and only to the video
/// playing or opening to play. For one only selected in the list the match is shown, and installed
/// when it is played: arrowing down a folder spent the day's downloads before the film that was
/// then played (2026-12-04). Nothing is installed by itself once the day's downloads are known to
/// be used up.
///
/// What a lookup found is kept on disk (`online-subtitles.json`), so a video already looked up
/// isn't searched again, even after a restart: a subtitle worth offering for 30 days, nothing or
/// nothing worth offering for 3 (new subtitles are uploaded all the time). A failed search isn't
/// kept, so it is tried again. A lookup is for the file as it was: one replaced in place (another
/// size or date) is looked up afresh, or a match made from the old file went onto the new one.
@MainActor
final class OnlineSubtitleLookup: ObservableObject {
    static let shared = OnlineSubtitleLookup()

    enum State: Equatable {
        case looking
        /// The best result, and how many there were.
        case found(OpenSubtitlesClient.Result, count: Int)
        /// Looked, and OpenSubtitles has nothing. Not called "none": `x ?? .none` is read as
        /// an empty optional, which cleared the state instead of setting it.
        case nothing
        /// The search failed (no network, OpenSubtitles down); the panel says nothing.
        case failed
        /// The found subtitle is being downloaded.
        case downloading(OpenSubtitlesClient.Result)
        /// Downloaded and attached to the video: nothing more to offer or look up.
        case used
    }

    @Published private(set) var states: [String: State] = [:]

    /// One finished lookup as it is kept on disk.
    struct Saved: Codable {
        var best: OpenSubtitlesClient.Result?
        var count: Int
        var checked: Date
        /// The video file as it was looked up. Nil in lookups kept before 2026-12-04.
        var file: FileStamp? = nil
    }
    private var saved: [String: Saved] = [:]
    /// The video file as it was when its lookup in `states` was made, by lookup.
    private var stamps: [String: FileStamp] = [:]

    /// A file's size and modification date: a file replaced in place under the same name changes
    /// one or both.
    struct FileStamp: Codable, Equatable {
        var size: Int64
        var modified: Date

        /// The file as it is now on disk (not a URL's cached values), or nil if it can't be read.
        static func of(_ url: URL) -> FileStamp? {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = (attributes[.size] as? NSNumber)?.int64Value,
                  let modified = attributes[.modificationDate] as? Date else { return nil }
            return FileStamp(size: size, modified: modified)
        }

        /// The same file, its date within a millisecond: a date read back from JSON may differ in its last digit.
        func same(as other: FileStamp) -> Bool {
            size == other.size && abs(modified.timeIntervalSince(other.modified)) < 0.001
        }
    }

    /// Whether a kept lookup is still for the file as it is now (`file`). One kept before files were
    /// stamped can't say: its exact match (made from the file's contents) is looked up again, in
    /// case the file was replaced since; a verdict on the name still holds, the name being the same.
    /// A file that can't be read now has nothing to compare with.
    nonisolated static func fits(_ entry: Saved, file: FileStamp?) -> Bool {
        guard let file else { return true }
        guard let kept = entry.file else { return entry.best?.hashMatch != true }
        return kept.same(as: file)
    }
    /// By video path, the OpenSubtitles results that were added and then taken off again
    /// (out of sync, most likely): never offered or fetched for that video again.
    private var rejected: [String: Set<Int>] = [:]
    /// Subtitle files that were installed by themselves, by path: the details panel says so
    /// beside them. They come on as ones added by hand do.
    @Published private(set) var automatic: Set<String> = []
    /// Lookups whose subtitle is being downloaded to be installed by itself.
    @Published private(set) var installing: Set<String> = []
    /// Lookups an automatic install was tried for this run. One that failed (no downloads left
    /// today, no network, a firewall) isn't tried again on every redraw; the offer stays, for a
    /// click, until the video is shown or opened again (`autoFailedAt`).
    private var autoTried: Set<String> = []
    /// When an automatic install last failed, by lookup. Tried again when the video is next
    /// shown or opened in the player, if a little time has passed: once a run left the offer
    /// behind for good (the user's report from a MacBook, 2026-12-02).
    private var autoFailedAt: [String: Date] = [:]
    nonisolated static let autoRetryAfter: TimeInterval = 20

    /// The file as written since Remove Subtitle came in. 1.1.4 wrote the lookups alone, and
    /// files from before "Automatically install subtitles" have no `automatic`.
    struct Store: Codable {
        var lookups: [String: Saved]
        var rejected: [String: Set<Int>]
        var automatic: Set<String>?

        init(lookups: [String: Saved], rejected: [String: Set<Int>], automatic: Set<String>?) {
            self.lookups = lookups
            self.rejected = rejected
            self.automatic = automatic
        }

        /// The lookups are a cache; what was taken off a video ("don't offer it again") and what
        /// was installed by itself are not. A lookup this build can't read is dropped alone:
        /// read all or nothing, one such entry lost the other two lists with it (until 1.1.7).
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            rejected = try c.decode([String: Set<Int>].self, forKey: .rejected)
            automatic = try c.decodeIfPresent(Set<String>.self, forKey: .automatic)
            lookups = try c.decode([String: Readable<Saved>].self, forKey: .lookups).compactMapValues(\.value)
        }

        private struct Readable<Value: Decodable>: Decodable {
            let value: Value?
            init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
        }
    }
    /// Videos whose bubble has already opened by itself this run, so it pops up once only.
    private var announced: Set<String> = []

    nonisolated static let foundKeptFor: TimeInterval = 30 * 24 * 3600
    nonisolated static let noneKeptFor: TimeInterval = 3 * 24 * 3600

    nonisolated static var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Driftcast", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("online-subtitles.json")
    }

    init() {
        // A cache: a file that can't be read is just started again.
        guard let data = try? Data(contentsOf: Self.file) else { return }
        if let store = try? JSONDecoder().decode(Store.self, from: data) {
            saved = store.lookups.filter { Self.isFresh($0.value) }
            rejected = store.rejected
            automatic = store.automatic ?? []
        } else if let entries = try? JSONDecoder().decode([String: Saved].self, from: data) {
            saved = entries.filter { Self.isFresh($0.value) }
        }
    }

    nonisolated static func isFresh(_ entry: Saved, now: Date = Date()) -> Bool {
        // One that isn't offered (same title only) counts as nothing: a better one may be uploaded.
        let offered = entry.best.map(isOffered) ?? false
        return now.timeIntervalSince(entry.checked) < (offered ? foundKeptFor : noneKeptFor)
    }

    /// One queue, so two saves close together land in the order they were made.
    private nonisolated static let writes = DispatchQueue(label: "com.leechsoftware.driftcast.online-subtitles", qos: .utility)

    private func remember(_ key: String, _ entry: Saved?) {
        saved[key] = entry
        write()
    }

    private func write() {
        let store = Store(lookups: saved, rejected: rejected, automatic: automatic)
        Self.writes.async {
            guard let data = try? JSONEncoder().encode(store) else { return }
            try? data.write(to: Self.file, options: .atomic)
        }
    }

    /// The player whose video is the one playing, from the last lookup asked with one.
    private weak var player: PlaybackController?

    /// The results taken off this video before, which are passed over for it.
    func rejectedResults(for url: URL) -> Set<Int> { rejected[url.path] ?? [] }

    /// A subtitle file was taken off the video. When it came from OpenSubtitles it is not
    /// offered for that video again, and the video is looked up afresh, so the next best can be.
    func subtitleRemoved(_ file: URL, from video: URL) {
        if let id = OpenSubtitlesClient.fileID(ofDownloaded: file) {
            rejected[video.path, default: []].insert(id)
        }
        automatic.remove(file.path)
        let prefix = video.path + "|"
        for key in Set(states.keys).union(saved.keys) where key.hasPrefix(prefix) {
            states[key] = nil
            saved[key] = nil
        }
        write()
    }

    private static func key(_ url: URL, _ language: String) -> String { url.path + "|" + language.lowercased() }

    func state(for url: URL, language: String) -> State? { states[Self.key(url, language)] }

    /// The found subtitle when it is likely to fit the file: an exact match, the same release, or
    /// a close one. One for the same title only isn't offered anywhere; it may well be out of
    /// sync, and Find Subtitles Online still lists it (the user's call, 2026-11-21).
    func offer(for url: URL, language: String) -> OpenSubtitlesClient.Result? {
        // One being installed by itself isn't offered: it is on its way.
        if installsByItself(url, language: language) { return nil }
        switch states[Self.key(url, language)] {
        case .found(let best, _), .downloading(let best): return Self.isOffered(best) ? best : nil
        default: return nil
        }
    }

    nonisolated static func isOffered(_ result: OpenSubtitlesClient.Result) -> Bool { Match(result) != .titleOnly }

    /// True the first time it is asked for a video, after which the bubble only opens when clicked.
    func firstAnnouncement(for url: URL, language: String) -> Bool {
        announced.insert(Self.key(url, language)).inserted
    }

    /// Searches for the video once; a second call for the same video and language does nothing
    /// (unless the first failed). With `player`, a subtitle found that should be in sync is
    /// installed by itself when Settings say so (`installIfWanted`).
    func look(for item: MediaItem, language: String, player: PlaybackController? = nil) async {
        if let player { self.player = player }
        let key = Self.key(item.url, language)
        let file = FileStamp.of(item.url)
        // The file was replaced in place since it was looked up: what was found was for the old one.
        if let was = stamps[key], let file, !was.same(as: file) {
            switch states[key] {
            case .found, .nothing:
                states[key] = nil
                stamps[key] = nil
                remember(key, nil)
            default:
                break
            }
        }
        // Found already (shown elsewhere, or before the setting was turned on, or while the video
        // was only selected): installed now, if wanted. Otherwise the offer stayed hidden, waiting
        // for an install nobody started.
        if case .found = states[key] {
            if let player { installIfWanted(for: item, language: language, player: player) }
            return
        }
        // "I don't care about subtitles": no looking, no offers.
        // A search that failed (no network) is tried again the next time the video is shown.
        guard states[key] == nil || states[key] == .failed, OpenSubtitlesClient.hasKey, !language.isEmpty,
              !Prefs.bool(Prefs.hideSubtitleNotices) else { return }
        if let entry = saved[key], Self.isFresh(entry), Self.fits(entry, file: file) {
            states[key] = entry.best.map { State.found($0, count: entry.count) } ?? State.nothing
            stamps[key] = file
            if let player { installIfWanted(for: item, language: language, player: player) }
            return
        }
        states[key] = .looking
        // Its own task, so a search once begun finishes and is kept even when the view that asked
        // goes away meanwhile (the video window closing at the end of a short video). Tied to the
        // view, it was cancelled and nothing was kept.
        let search = Task { try await OpenSubtitlesClient.searchVideo(item, language: language) }
        do {
            let found = try await search.value
            // One that only covers the foreign-language lines isn't the film's subtitles.
            let passedOver = rejectedResults(for: item.url)
            let best = found.first(where: { !$0.foreignPartsOnly && !passedOver.contains($0.fileID) })
            states[key] = best.map { State.found($0, count: found.count) } ?? State.nothing
            stamps[key] = file
            remember(key, Saved(best: best, count: found.count, checked: Date(), file: file))
            if let player { installIfWanted(for: item, language: language, player: player) }
        } catch {
            states[key] = .failed
        }
    }

    // MARK: Installing by itself

    /// Whether a found subtitle is installed without being asked for, with "Automatically install
    /// subtitles" on: one that should be in sync, made from this very file or for the same
    /// release (the green ones). A close match may drift, so it stays an offer.
    nonisolated static func installsByItself(_ result: OpenSubtitlesClient.Result) -> Bool { Match(result).inSync }

    /// True while the video's found subtitle is being installed by itself, or is about to be.
    /// It isn't offered then: the match is shown only to people with the setting off (the
    /// user's request, 2026-12-01), and for a video only selected, which isn't installed until it
    /// is played (2026-12-04).
    func installsByItself(_ url: URL, language: String) -> Bool {
        let key = Self.key(url, language)
        if installing.contains(key) { return true }
        guard case .found(let best, _) = states[key] else { return false }
        return wantsInstall(best, video: url) && !autoTried.contains(key)
            && Self.mayInstallByItself(url, playing: player?.nowPlaying?.url, downloadsLeft: OpenSubtitlesClient.quota?.remaining)
    }

    /// Whether a video's match may be downloaded without being asked for: only for the video
    /// playing (or opening to play), and not once the day's downloads are known to be used up.
    /// Every video selected in the list used to get its match, spending the day's few downloads
    /// on videos passed on the way to the one played (2026-12-04).
    nonisolated static func mayInstallByItself(_ video: URL, playing: URL?, downloadsLeft: Int?) -> Bool {
        playing == video && (downloadsLeft ?? 1) > 0
    }

    private func wantsInstall(_ best: OpenSubtitlesClient.Result, video: URL) -> Bool {
        Prefs.bool(Prefs.autoInstallSubtitles) && !Prefs.bool(Prefs.hideSubtitleNotices)
            && Self.installsByItself(best)
            // One was taken off this video before (out of sync): the next isn't put on by itself.
            && rejectedResults(for: video).isEmpty
    }

    /// Downloads the found subtitle and adds it to the video by itself, when Settings say to
    /// and it should be in sync, and the video is the one playing. Once a run per video; a failed
    /// download leaves the offer. Called when a lookup finds one, when the setting is turned on,
    /// and when a video whose match was found while it was only selected starts to play (the
    /// player's lookup, `look`, finds it already `.found`).
    func installIfWanted(for item: MediaItem, language: String, player: PlaybackController) {
        let key = Self.key(item.url, language)
        guard case .found(let best, _) = states[key], wantsInstall(best, video: item.url),
              Self.mayInstallByItself(item.url, playing: player.nowPlaying?.url,
                                      downloadsLeft: OpenSubtitlesClient.quota?.remaining) else { return }
        if autoTried.contains(key) {
            guard let failed = autoFailedAt[key], Date().timeIntervalSince(failed) > Self.autoRetryAfter else { return }
        }
        autoTried.insert(key)
        installing.insert(key)
        // Its own task, so the download finishes even if the view that started it goes away.
        Task {
            let (file, _) = await download(for: item, language: language)
            if let file {
                autoFailedAt[key] = nil
                noteInstalledByItself(file)
                player.addSubtitleFile(file, to: item)
            } else {
                autoFailedAt[key] = Date()
            }
            installing.remove(key)
        }
    }

    /// Whether a subtitle file attached to a video was installed by itself.
    func installedByItself(_ file: URL) -> Bool { automatic.contains(file.path) }

    /// Notes a subtitle file as installed by itself.
    private func noteInstalledByItself(_ file: URL) {
        automatic.insert(file.path)
        write()
    }

    /// Downloads the found subtitle. The caller attaches it to the video. Nil, with the error
    /// logged and the offer left in place, when the download fails.
    func download(for item: MediaItem, language: String) async -> (URL?, Error?) {
        let key = Self.key(item.url, language)
        guard case .found(let best, let count) = states[key] else { return (nil, nil) }
        states[key] = .downloading(best)
        do {
            let file = try await OpenSubtitlesClient.fromSettings().download(best, for: item.url)
            // Attached to the video now, so there is nothing left to offer.
            states[key] = .used
            remember(key, nil)
            return (file, nil)
        } catch {
            ErrorLog.record("Subtitle download", item.url.lastPathComponent, error: error)
            // The offer stays for another try; the kept lookup doesn't, in case the subtitle
            // has been taken off OpenSubtitles since.
            states[key] = .found(best, count: count)
            remember(key, nil)
            return (nil, error)
        }
    }

    /// How good a match a found subtitle is, in words a person reads at a glance. A bare mark
    /// beside "No closed captions" didn't say what had been found (the user's report, 2026-11-21).
    enum Match {
        /// Made from this very file.
        case exact
        /// Made for the same release (same group and source).
        case sameRelease
        /// Another release, but from the same kind of source or with much the same name.
        case close
        /// Only the same title: it may well be out of sync.
        case titleOnly

        nonisolated init(_ result: OpenSubtitlesClient.Result) {
            self = result.hashMatch ? .exact : result.releaseMatch ? .sameRelease : result.isClose ? .close : .titleOnly
        }

        /// Made from this very file or for its release, so it should be in sync (the green ones):
        /// added in one click ("Add now") and, with the setting on, installed by itself.
        nonisolated var inSync: Bool { self == .exact || self == .sameRelease }

        /// The pill beside "No closed captions". A same-release match says "MATCH Found online"
        /// (the user's wording, 2026-12-01; it said "Same release found" before).
        nonisolated var found: String {
            switch self {
            case .exact: return "Exact match found"
            case .sameRelease: return "MATCH Found online"
            case .close: return "Close match found"
            case .titleOnly: return "Subtitles found online"
            }
        }

        /// In a menu item's title.
        nonisolated var short: String {
            switch self {
            case .exact: return "Exact Match"
            case .sameRelease: return "Same Release"
            case .close: return "Close Match"
            case .titleOnly: return "Same Title Only"
            }
        }

        /// The tag in the bubble.
        nonisolated var tag: String {
            switch self {
            case .exact: return "EXACT MATCH"
            case .sameRelease: return "SAME RELEASE"
            case .close: return "CLOSE MATCH"
            case .titleOnly: return "SAME TITLE ONLY"
            }
        }
    }

    /// The subtitle menus' item that adds a found subtitle, so it can be taken from where
    /// subtitles are chosen and not only from the bubble (the user's request, 2026-11-22):
    /// "Add English Subtitles Found Online (Close Match)". A same-release match has no
    /// "(Same Release)" after it (the user's request, 2026-12-01).
    nonisolated static func menuTitle(_ result: OpenSubtitlesClient.Result, language: String) -> String {
        let title = "Add \(Lang.name(language) ?? language) Subtitles Found Online"
        let match = Match(result)
        return match == .sameRelease ? title : "\(title) (\(match.short))"
    }

    /// What the panel says about a found subtitle: how near it is to the file.
    nonisolated static func describe(_ result: OpenSubtitlesClient.Result) -> String {
        if result.hashMatch { return "Made from this exact file." }
        if result.releaseMatch { return "Made for this release, so it should be in sync." }
        if result.isClose { return "Close to this file, so it is likely in sync." }
        return "For this title, not this file, so it may be out of sync."
    }
}

extension OpenSubtitlesClient {
    /// Every subtitle OpenSubtitles has for the video in `language`, best first: by the file's
    /// fingerprint first, then by its title (with the season and episode for a show).
    static func searchVideo(_ item: MediaItem, language: String) async throws -> [Result] {
        let client = try fromSettings()
        let title = await MetadataLookup.shared.title(for: item.url)
        let hash = await Task.detached { movieHash(for: item.url) }.value
        var found = try await client.search(query: title.searchQuery, languages: language, movieHash: hash,
                                            season: title.season, episode: title.episode, videoName: item.baseName)
        if found.isEmpty, hash != nil {
            found = try await client.search(query: title.searchQuery, languages: language, movieHash: nil,
                                            season: title.season, episode: title.episode, videoName: item.baseName)
        }
        return found
    }
}
