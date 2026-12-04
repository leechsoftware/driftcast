import CryptoKit
import Foundation

/// Looks up posters, plot, director, cast and ratings for the videos in the library.
///
/// Films come from Wikipedia (poster, plot) and Wikidata (director, writers, cast, genres,
/// running time, IMDb link, and the IMDb, Rotten Tomatoes and Metacritic ratings it holds),
/// shows and episodes from TVmaze; none needs an account or key. Everything is cached on disk, the services are asked no faster than
/// they allow, and nothing is looked up when "Look up posters and details online" is off.
actor MetadataLookup {
    static let shared = MetadataLookup()

    private struct Entry: Codable {
        var details: MovieDetails?
        var fetched: Date
        /// A request after the first one failed (a timeout, a busy service), so the details lack
        /// what it would have brought (an episode's name, a film's people). Asked again after
        /// `partialRetry`; kept for good, such a film never got its cast.
        var partial: Bool?
        /// The shape of the details when they were found (`schema`); nil before there was one.
        var schema: Int?
    }

    /// What details hold now. 2 (1.1.5 build 15): a show's or film's IMDb number, its Wikipedia
    /// article, an episode's page, the directors' articles. An entry found before is asked for
    /// once more, so that "More details…", Wikipedia's words and the directors' links can be
    /// had for it. Once, whatever it then holds: a field asked for that stays empty (a film
    /// with no Wikidata entry has no directors' articles) must not bring it back every time.
    /// 3 (1.1.6 build 17): details from a ratings service that is no longer asked are
    /// replaced, so the panel doesn't go on naming it as where they came from.
    static let schema = 3

    enum Fetched {
        case data(Data)
        case notFound
        case failed
    }

    private enum Outcome {
        case found(MovieDetails, partial: Bool)
        case none
        case failed
    }

    /// What a lookup came to.
    private struct Lookup {
        var outcome: Outcome
    }

    /// How soon a lookup's requests are wanted. The selected video's and the playing one's are
    /// urgent and go before the rest (`waitTurn`): a season's rows, appearing together, used to
    /// fill the queue ahead of the video the person was looking at (2026-12-04). Shared by
    /// whoever waits on one lookup, so one that turns out to be wanted urgently is hurried
    /// along (`hurry`). Only touched on the actor.
    private final class Urgency: @unchecked Sendable {
        var isUrgent: Bool
        /// The lookup this one is waiting for the answer of: a show's search, shared.
        var waitingOn: Urgency?
        init(_ urgent: Bool) { isUrgent = urgent }
    }

    /// The urgency of the lookup a request is made for.
    @TaskLocal private static var urgency: Urgency?

    private var memory: [String: Entry] = [:]
    private var inFlight: [String: (task: Task<Lookup, Never>, urgency: Urgency)] = [:]
    private var artworkMemory: [URL: Data] = [:]
    private var artworkOrder: [URL] = []
    private var nextAllowed: [String: Date] = [:]

    /// A request waiting for its turn at a service (`waitTurn`).
    private struct Waiter {
        let urgency: Urgency?
        let go: CheckedContinuation<Void, Never>
    }
    private var waiting: [String: [Waiter]] = [:]
    /// Services whose waiting requests are being let through (`letThrough`).
    private var pacing: Set<String> = []

    static var isEnabled: Bool { Prefs.bool(Prefs.onlineDetails) }

    /// A title that found nothing is asked about again after this long.
    private static let retryAfter: TimeInterval = 3 * 86_400
    /// Details that came back without a part of them (`Entry.partial`) are asked for again
    /// after this long.
    private static let partialRetry: TimeInterval = 3600
    /// Details found are asked for again after this long, for what the services have learned
    /// since (2026-12-04): before, found was found for good.
    private static let foundRetry: TimeInterval = 30 * 86_400

    /// Smallest gap between requests to one service.
    private static let spacing: [String: TimeInterval] = [
        "en.wikipedia.org": 0.35,
        "www.wikidata.org": 0.35,
        "api.tvmaze.com": 0.6,
    ]

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 25
        return URLSession(configuration: config)
    }()

    /// Who is asking, as Wikimedia's policy wants it said: the app, its version and where to
    /// find out about it, without which a client can be blocked (2026-12-04). Never an email
    /// address.
    static var userAgent: String {
        "Driftcast/\(AppVersion.installed) (https://github.com/\(UpdateConfig.repository))"
    }

    private static func directory(_ name: String, in base: FileManager.SearchPathDirectory) -> URL {
        let dir = FileManager.default.urls(for: base, in: .userDomainMask)[0]
            .appendingPathComponent("Driftcast/\(name)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var cacheDirectory: URL { directory("Metadata", in: .cachesDirectory) }
    private static var artworkDirectory: URL { directory("Artwork", in: .cachesDirectory) }

    private static func hash(_ s: String) -> String {
        String(SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined().prefix(32))
    }

    static func key(_ t: MediaTitle) -> String {
        "\(TitleMatch.normalize(t.title))|\(t.year ?? 0)|\(t.season ?? 0)|\(t.episode ?? 0)" + (t.country.map { "|\($0)" } ?? "")
            + (t.pick.map { "|pick=\($0)" } ?? "")
    }

    /// Sound files: songs and recordings, not films.
    static let audioExtensions: Set<String> = ["mp3", "m4a", "flac", "wav", "aac", "ogg", "opus"]

    /// Whether a file is looked up online by itself, as its row appears, it is selected or it
    /// starts to play. Not a sound file ("Yesterday.mp3" was given a film's poster and plot),
    /// nor a video a camera, a phone, the screen recorder or a messaging app named
    /// ("IMG_2019.MOV", "Screen Recording …", "WhatsApp Video …"): their names say nothing a
    /// film database knows, and sending them sends a person's own recordings out. A title
    /// corrected by hand (Search by Title…, in the app until 1.1.5 build 15) is still looked up.
    ///
    /// Since 2026-12-04 not a name without a letter in it either ("20240102_103015", "0001
    /// 0002"), a date, a time or a counter, unless it is a release name's number: a year
    /// follows ("1917.2019.1080p"), it is an episode's show ("24.S01E01"), or it is one number
    /// of up to four digits ("1917", "300"), which says nothing about anyone. Nor a name that
    /// is only an episode's number ("S01E01 - Pilot") in a folder that doesn't name its show.
    static func looksUpByItself(_ url: URL) -> Bool {
        if TitleOverrides.title(for: url) != nil { return true }
        if audioExtensions.contains(url.pathExtension.lowercased()) { return false }
        let name = url.deletingPathExtension().lastPathComponent
        if MediaTitle.isDeviceRecording(fileName: name) { return false }
        let title = MediaTitle.parse(url: url)
        if !title.title.contains(where: \.isLetter), title.year == nil, !title.isEpisode,
           !(title.title.count <= 4 && title.title.allSatisfy(\.isNumber)) { return false }
        if MediaTitle.startsWithEpisode(fileName: name), !title.isEpisode { return false }
        return true
    }

    // MARK: Titles

    /// What the file is about: the title the person corrected by hand, else what the file name
    /// (and for an episode named by its number alone, its folder) says.
    func title(for url: URL) -> MediaTitle {
        TitleOverrides.title(for: url) ?? MediaTitle.parse(url: url)
    }

    /// Remembers a corrected title for a file (nil goes back to the file name).
    func setTitle(_ title: MediaTitle?, for url: URL) {
        TitleOverrides.set(title, for: url)
    }

    // MARK: Details

    /// Details already on disk or in memory, without going online. None for a file that isn't
    /// looked up by itself (`looksUpByItself`), so a film found for "Birthday Party.mov" before
    /// that rule doesn't stay on its row.
    func cached(for url: URL) -> MovieDetails? {
        guard Self.looksUpByItself(url) else { return nil }
        return entry(for: Self.key(title(for: url)))?.details
    }

    /// Details for a file. `refresh` asks the services again even when an answer is cached
    /// (a Refresh the person chose), and for a file that isn't looked up by itself too.
    /// `urgent` is for the video selected or playing, whose requests go before the rows'
    /// (`Urgency`); a refresh is urgent too.
    func details(for url: URL, refresh: Bool = false, urgent: Bool = false) async -> MovieDetails? {
        guard refresh || Self.looksUpByItself(url) else { return nil }
        return await details(for: title(for: url), refresh: refresh, urgent: urgent)
    }

    /// Details for a title, from the cache or the services. `refresh` asks again even when an
    /// answer is cached.
    func details(for title: MediaTitle, refresh: Bool = false, urgent: Bool = false) async -> MovieDetails? {
        let key = Self.key(title)
        let cached = entry(for: key)
        if !refresh, let cached, !isStale(cached) { return cached.details }
        guard Self.isEnabled else { return cached?.details }
        if let running = inFlight[key] {
            if urgent || refresh { hurry(running.urgency) }
            if case .found(let d, _) = await running.task.value.outcome { return d }
            return cached?.details
        }
        // Asked again by the person: the show is searched for again too.
        if refresh { forgetShow(title) }
        let urgency = Urgency(urgent || refresh)
        let task = Task { await Self.$urgency.withValue(urgency) { await self.lookup(title) } }
        inFlight[key] = (task, urgency)
        let result = await task.value
        inFlight[key] = nil
        func made(_ details: MovieDetails?, partial: Bool) -> Entry {
            Entry(details: details, fetched: Date(), partial: partial ? true : nil, schema: Self.schema)
        }
        switch result.outcome {
        case .found(let d, let partial):
            store(made(d, partial: partial), for: key)
            return d
        case .none:
            // Asked again by itself (a part was missing, an older shape): what was found before
            // stays, and with nothing more to be had it isn't asked for again. Asked again by
            // the person, the answer stands.
            if !refresh, let earlier = cached?.details {
                store(made(earlier, partial: false), for: key)
                return earlier
            }
            store(made(nil, partial: false), for: key)
            return nil
        case .failed:
            return cached?.details
        }
    }

    /// Whether a cached answer is to be asked for again: nothing was found a while ago, a part
    /// was missing an hour ago, it was found before the details held what they hold now, or it
    /// was found a month ago (three days ago for an episode the service didn't list yet).
    private func isStale(_ e: Entry) -> Bool {
        Self.isStale(details: e.details, fetched: e.fetched, partial: e.partial == true, schema: e.schema)
    }

    static func isStale(details: MovieDetails?, fetched: Date, partial: Bool, schema: Int?, now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(fetched)
        // Found before the details held what they hold now: once more (`schema`). Asked by
        // whether a field was empty, a film with no Wikidata entry, which never has its
        // directors' articles, was asked for again every minute it was on show.
        if details != nil, (schema ?? 1) < Self.schema { return true }
        if details == nil, age >= Self.retryAfter { return true }
        if let details {
            // Found ages out too (2026-12-04): an episode TVmaze hadn't listed yet (a 404) was
            // kept as the show alone for good. Its own name and date are asked for again after
            // three days; anything found, after a month.
            if age >= Self.foundRetry { return true }
            if details.isEpisode, (details.episodeTitle ?? "").isEmpty, details.airDate == nil, age >= Self.retryAfter { return true }
        }
        return partial && age >= Self.partialRetry
    }

    private func entry(for key: String) -> Entry? {
        if let e = memory[key] { return e }
        let file = Self.cacheDirectory.appendingPathComponent(Self.hash(key) + ".json")
        guard let data = try? Data(contentsOf: file), let e = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        memory[key] = e
        return e
    }

    private func store(_ entry: Entry, for key: String) {
        memory[key] = entry
        let file = Self.cacheDirectory.appendingPathComponent(Self.hash(key) + ".json")
        if let data = try? JSONEncoder().encode(entry) { try? data.write(to: file, options: .atomic) }
    }

    private func lookup(_ t: MediaTitle) async -> Lookup {
        // A title picked by its IMDb number in an older version is looked up by its name instead.
        if let pick = t.pick, !pick.hasPrefix("imdb:") { return Lookup(outcome: await lookupPicked(t, pick: pick)) }
        return Lookup(outcome: await lookupByName(t))
    }

    /// Wikipedia, Wikidata and TVmaze, which need no key.
    private func lookupByName(_ t: MediaTitle) async -> Outcome {
        var failed = false
        if t.isEpisode {
            switch await tvmaze(t) {
            case .found(let d, let partial): return .found(d, partial: partial)
            case .failed: return .failed
            case .none: return failed ? .failed : .none
            }
        }
        var fromWikipedia: (details: MovieDetails, partial: Bool)?
        switch await wikipedia(t) {
        case .found(let d, let partial):
            // A show found on Wikipedia is better served by TVmaze (rating, episodes), with
            // Wikipedia's people kept if TVmaze has none.
            if d.showTitle == nil { return .found(d, partial: partial) }
            fromWikipedia = (d, partial)
        case .failed: failed = true
        case .none: break
        }
        // A title without episode markers can still be a show ("Planet Earth").
        switch await tvmaze(t) {
        case .found(var d, let partial):
            if let w = fromWikipedia?.details {
                if d.cast.isEmpty { d.cast = w.cast }
                if d.directors.isEmpty { d.directors = w.directors }
                if d.writers.isEmpty { d.writers = w.writers }
            }
            // Wikipedia that couldn't be asked (a timeout, a busy service) makes what TVmaze
            // found a partial answer, asked for again later (2026-12-04): for a film, TVmaze's
            // show of a like name was kept as its details for good.
            return .found(d, partial: partial || failed || fromWikipedia?.partial == true)
        case .failed:
            // What Wikipedia found stands for now, and TVmaze is asked again later.
            return fromWikipedia.map { .found($0.details, partial: true) } ?? .failed
        case .none:
            return fromWikipedia.map { .found($0.details, partial: $0.partial) } ?? (failed ? .failed : .none)
        }
    }

    // MARK: Services

    /// Wikipedia's article for the film (poster, plot), then its Wikidata entry (people,
    /// genres, running time, IMDb link). Four small requests, all cached afterwards. When one
    /// of the last two fails, what the first two found is a partial answer.
    private func wikipedia(_ t: MediaTitle) async -> Outcome {
        guard let searchURL = Wikipedia.searchURL(t) else { return .none }
        let pages: [String]
        switch await fetch(searchURL) {
        case .failed: return .failed
        case .notFound: return .none
        case .data(let data):
            // An answer that isn't a search's ("search too busy" comes as 200 with an error in
            // it) is a failure, asked again soon, not "no such film" for three days (2026-12-04).
            guard Wikipedia.isSearchAnswer(data) else { return .failed }
            pages = Wikipedia.pickPages(data, wanted: t)
        }
        // The best by name first; when its article turns out not to fit (another year), the next.
        // Only the first was tried, and "Face Off (American TV series)", from 2011, scored above
        // "Face/Off" (1997) for its "(TV series)" and left the film with nothing.
        for page in pages.prefix(3) {
            let outcome = await wikipediaArticle(page, wanted: t)
            if case .none = outcome { continue }
            return outcome
        }
        return .none
    }

    /// One article's summary and its Wikidata facts.
    private func wikipediaArticle(_ page: String, wanted t: MediaTitle) async -> Outcome {
        guard let summaryURL = Wikipedia.summaryURL(pageTitle: page) else { return .none }
        var details: MovieDetails
        var qid: String?
        switch await fetch(summaryURL) {
        case .failed: return .failed
        case .notFound: return .none
        case .data(let data):
            guard let parsed = Wikipedia.parseSummary(data, wanted: t) else { return .none }
            details = parsed.details
            qid = parsed.qid
        }
        var partial = false
        if let qid, let entityURL = Wikidata.entityURL(qid) {
            switch await fetch(entityURL) {
            case .data(let entityData):
                let claims = Wikidata.parseEntity(entityData, qid: qid)
                var labels: [String: String] = [:]
                var articles: [String: URL] = [:]
                let ids = claims.labelIDs
                if !ids.isEmpty, let labelsURL = Wikidata.labelsURL(ids) {
                    switch await fetch(labelsURL) {
                    case .data(let labelData) where !MediaWiki.isError(labelData):
                        labels = Wikidata.parseLabels(labelData)
                        articles = Wikidata.parseArticles(labelData)
                    case .notFound: break
                    case .data, .failed: partial = true
                    }
                }
                details = Wikidata.apply(claims, labels: labels, articles: articles, to: details)
            case .notFound: break
            case .failed: partial = true
            }
        }
        return .found(details, partial: partial)
    }

    private enum ShowFound {
        case show(MovieDetails, id: Int)
        case none
        case failed
    }

    /// The show on TVmaze, then the episode. A show whose name ends in a year ("Space 1999")
    /// that isn't found as "Space" first shown in 1999 is looked for by its whole name.
    private func tvmaze(_ t: MediaTitle) async -> Outcome {
        var found = await tvmazeShow(t, exactOnly: false)
        if case .none = found, let written = t.asWritten { found = await tvmazeShow(written, exactOnly: true) }
        switch found {
        case .failed: return .failed
        case .none: return .none
        case .show(let show, let id):
            return await withEpisode(show, showID: id, t)
        }
    }

    /// Shows found, by `showKey`, and when. Kept in memory a while: a season's episodes all
    /// ask for the one show, and each made its own search before (2026-12-04), twenty
    /// identical requests for twenty rows, 0.6 seconds apart.
    private var shows: [String: (found: ShowFound, at: Date)] = [:]
    private var showsInFlight: [String: (task: Task<ShowFound, Never>, urgency: Urgency)] = [:]
    private static let showKeptFor: TimeInterval = 3600

    /// A show's search is the same for every episode: by its name, year and country, and the
    /// way it is matched.
    private static func showKey(_ t: MediaTitle, exactOnly: Bool) -> String {
        "\(TitleMatch.normalize(t.title))|\(t.year ?? 0)|\(t.country ?? "")|\(exactOnly)|\(t.isEpisode)"
    }

    private func forgetShow(_ t: MediaTitle) {
        let names = [t.title, t.writtenTitle].compactMap { $0.map { TitleMatch.normalize($0) + "|" } }
        shows = shows.filter { key, _ in !names.contains { key.hasPrefix($0) } }
    }

    private func tvmazeShow(_ t: MediaTitle, exactOnly: Bool) async -> ShowFound {
        let key = Self.showKey(t, exactOnly: exactOnly)
        if let known = shows[key], Date().timeIntervalSince(known.at) < Self.showKeptFor { return known.found }
        let mine = Self.urgency
        if let running = showsInFlight[key] {
            if mine?.isUrgent == true { hurry(running.urgency) }
            mine?.waitingOn = running.urgency
            let found = await running.task.value
            mine?.waitingOn = nil
            return found
        }
        let urgency = Urgency(mine?.isUrgent ?? false)
        let task = Task { await Self.$urgency.withValue(urgency) { await self.searchShow(t, exactOnly: exactOnly) } }
        showsInFlight[key] = (task, urgency)
        mine?.waitingOn = urgency
        let found = await task.value
        mine?.waitingOn = nil
        showsInFlight[key] = nil
        // A search that failed is made again next time. Those kept their while go.
        if case .failed = found {} else {
            let now = Date()
            shows = shows.filter { now.timeIntervalSince($0.value.at) < Self.showKeptFor }
            shows[key] = (found, now)
        }
        return found
    }

    private func searchShow(_ t: MediaTitle, exactOnly: Bool) async -> ShowFound {
        guard let url = TVmaze.searchURL(t.title) else { return .none }
        switch await fetch(url) {
        case .failed: return .failed
        case .notFound: return .none
        case .data(let data):
            // Not a list of shows (an error, a page cut short): asked again, not "no such
            // show" for three days (2026-12-04).
            guard TVmaze.isSearchAnswer(data) else { return .failed }
            guard let (show, id) = TVmaze.pickShow(data, wanted: t, exactOnly: exactOnly) else { return .none }
            return .show(show, id: id)
        }
    }

    // MARK: More details

    private var wikipediaLinks: [String: URL?] = [:]

    /// Where the details panel's "More details…" goes (the user's requests, 2026-11-29): for an
    /// episode, its own Wikipedia article, else its page at the source (TVmaze's); for a film
    /// or show, or an episode with neither, its Wikipedia article, else its page at the
    /// source. Only an article that is exactly the title counts (`wikipediaTitle`,
    /// `wikipediaEpisode`): "if wikipedia is not an EXACT match, use tv maze".
    func moreDetailsLink(for details: MovieDetails) async -> URL? {
        if details.isEpisode, let article = await wikipediaEpisode(details) { return article }
        if details.isEpisode, let page = details.episodeLink { return page }
        return await wikipediaTitle(details) ?? details.link
    }

    /// Wikipedia's opening paragraph about the film or show in `details` and, for an episode,
    /// about the episode, in place of the source's own words (the user's call, 2026-11-29: "the
    /// first paragraph of the wikipedia page is better than the tvmaze description"). Each is
    /// nil when there is no exact article (the source's words stay), or when the details are
    /// Wikipedia's already (a film's).
    func wikipediaLeads(for details: MovieDetails) async -> (show: String?, episode: String?) {
        var episode: String?
        if let article = await wikipediaEpisode(details) { episode = await lead(of: article) }
        var show: String?
        if details.source != "Wikipedia", let article = await wikipediaTitle(details) { show = await lead(of: article) }
        return (show, episode)
    }

    private var leads: [URL: String] = [:]

    /// "More details…"'s page and Wikipedia's words together, one after the other, so the two
    /// don't ask the same questions at once the first time a title is shown (the second finds
    /// the first's answers kept).
    func moreDetails(for details: MovieDetails) async -> (link: URL?, show: String?, episode: String?) {
        // Asked for the selected video alone, so urgent (`Urgency`).
        await Self.$urgency.withValue(Urgency(true)) {
            let link = await moreDetailsLink(for: details)
            let words = await wikipediaLeads(for: details)
            return (link, words.show, words.episode)
        }
    }

    /// An article's opening paragraph, from its summary; kept in memory and on disk.
    private func lead(of article: URL) async -> String? {
        if let known = leads[article] { return known }
        let file = Self.cacheDirectory.appendingPathComponent(Self.hash("wikipedia-lead|" + article.absoluteString) + ".lead")
        if let saved = try? String(contentsOf: file, encoding: .utf8), !saved.isEmpty {
            leads[article] = saved
            return saved
        }
        guard Self.isEnabled, let page = Wikipedia.pageTitle(of: article),
              let url = Wikipedia.summaryURL(pageTitle: page), case .data(let data) = await fetch(url),
              let r = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], (r["type"] as? String) == "standard",
              let extract = (r["extract"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !extract.isEmpty else { return nil }
        leads[article] = extract
        try? extract.write(to: file, atomically: true, encoding: .utf8)
        return extract
    }

    /// The film's or show's article, exactly: the one the details came from, or the one
    /// Wikidata ties to the same IMDb number. A name alone isn't enough ("The Office" is the
    /// article about every version), so without an IMDb number there is none.
    func wikipediaTitle(_ details: MovieDetails) async -> URL? {
        if let article = details.wikipediaURL ?? details.link.flatMap({ $0.host?.hasSuffix("wikipedia.org") == true ? $0 : nil }) {
            return article
        }
        let imdb = details.imdbID.flatMap { $0.isEmpty ? nil : $0 } ?? Self.imdbID(in: details.link)
        guard let imdb else { return nil }
        return await remembered("wikipedia-imdb|\(imdb)") {
            guard let searchURL = Wikidata.imdbSearchURL(imdb) else { return .some(nil) }
            guard case .data(let found) = await self.fetch(searchURL), !MediaWiki.isError(found) else { return nil }
            guard let qid = Wikidata.firstItem(found) else { return .some(nil) }
            guard let linksURL = Wikidata.enwikiURL(qid), case .data(let links) = await self.fetch(linksURL),
                  !MediaWiki.isError(links) else { return nil }
            return .some(Wikidata.enwikiArticle(links, qid: qid))
        }
    }

    /// "tt0903747" from an IMDb address.
    static func imdbID(in url: URL?) -> String? {
        guard let url, url.host?.hasSuffix("imdb.com") == true else { return nil }
        return url.pathComponents.first { $0.hasPrefix("tt") }
    }

    /// The episode's article, exactly: named as the episode, and described as that episode of
    /// that season of that show ("7th episode of the 4th season of The Sopranos").
    func wikipediaEpisode(_ details: MovieDetails) async -> URL? {
        guard details.isEpisode, let name = details.episodeTitle, !name.isEmpty,
              let season = details.season, let number = details.episode else { return nil }
        let show = details.showTitle ?? details.title
        let episode = TitleMatch.normalize(name), series = TitleMatch.normalize(show)
        return await remembered("wikipedia-episode|\(series)|\(season)|\(number)|\(episode)") {
            guard let url = Wikipedia.candidatesURL("\"\(name)\" \(show)") else { return .some(nil) }
            guard case .data(let data) = await self.fetch(url), !MediaWiki.isError(data) else { return nil }
            return .some(Wikipedia.episodeArticle(data, named: episode, show: series, season: season, episode: number))
        }
    }

    /// A page found once, remembered under `key` in memory and on disk, found or not (asked
    /// again after `retryAfter` when not). `find` answers nil when the services couldn't be
    /// asked (nothing is kept then), `.some(nil)` when there is no such page.
    private func remembered(_ key: String, find: () async -> URL??) async -> URL? {
        if let known = wikipediaLinks[key] { return known }
        let file = Self.cacheDirectory.appendingPathComponent(Self.hash(key) + ".wiki")
        if let saved = try? String(contentsOf: file, encoding: .utf8),
           let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           !saved.isEmpty || Date().timeIntervalSince(date) < Self.retryAfter {
            let url = URL(string: saved)
            wikipediaLinks[key] = .some(url)
            return url
        }
        guard Self.isEnabled, let answer = await find() else { return nil }
        wikipediaLinks[key] = .some(answer)
        try? (answer?.absoluteString ?? "").write(to: file, atomically: true, encoding: .utf8)
        return answer
    }

    // MARK: Picked titles

    /// The entry the person picked, and for an episode that episode. Picks were made in Search
    /// by Title's list for one evening (2026-11-29); one saved then is still looked up by it.
    private func lookupPicked(_ t: MediaTitle, pick: String) async -> Outcome {
        guard let colon = pick.firstIndex(of: ":") else { return .none }
        let service = pick[..<colon], id = String(pick[pick.index(after: colon)...])
        switch service {
        case "tvmaze":
            guard let showID = Int(id), let url = TVmaze.showURL(id: showID) else { return .none }
            switch await fetch(url) {
            case .failed: return .failed
            case .notFound: return .none
            case .data(let data):
                guard let (show, _) = TVmaze.parseShowByID(data) else { return .none }
                return await withEpisode(show, showID: showID, t)
            }
        case "wikipedia":
            // Wanted by the article's own name, so its summary is taken whatever year it gives.
            let wanted = MediaTitle(title: Wikipedia.split(id).base)
            let outcome = await wikipediaArticle(id, wanted: wanted)
            // A show's episodes are TVmaze's: asked for by the show's name and year.
            guard case .found(let d, let partial) = outcome, d.showTitle != nil, t.isEpisode else { return outcome }
            var named = MediaTitle(title: d.title, year: d.year)
            named.season = t.season
            named.episode = t.episode
            if case .found(var e, let episodePartial) = await tvmaze(named) {
                if e.cast.isEmpty { e.cast = d.cast }
                if e.directors.isEmpty { e.directors = d.directors }
                if e.writers.isEmpty { e.writers = d.writers }
                return .found(e, partial: partial || episodePartial)
            }
            return outcome
        default:
            return .none
        }
    }

    /// A show found on TVmaze, with the file's episode when it has one.
    private func withEpisode(_ show: MovieDetails, showID: Int, _ t: MediaTitle) async -> Outcome {
        guard let episode = t.episode, let episodeURL = TVmaze.episodeURL(showID: showID, season: t.season ?? 1, episode: episode) else {
            return .found(show, partial: false)
        }
        let partial: Bool
        switch await fetch(episodeURL) {
        case .data(let episodeData) where TVmaze.isEpisodeAnswer(episodeData):
            return .found(TVmaze.parseEpisode(episodeData, into: show), partial: false)
        case .notFound: partial = false
        case .data, .failed: partial = true
        }
        var withNumbers = show
        withNumbers.season = t.season
        withNumbers.episode = episode
        return .found(withNumbers, partial: partial)
    }

    /// One request, paced per service. 404 means "nothing there", any other trouble "failed".
    private func fetch(_ url: URL, accept: String = "application/json") async -> Fetched {
        guard let (status, data) = await fetchResponse(url, accept: accept) else { return .failed }
        if status == 404 { return .notFound }
        guard (200...299).contains(status) else { return .failed }
        return .data(data)
    }

    /// One request, paced per service: the status and the body, or nil when no answer came.
    private func fetchResponse(_ url: URL, accept: String = "application/json") async -> (Int, Data)? {
        await waitTurn(url.host ?? "")
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await Self.session.data(for: request),
              let http = response as? HTTPURLResponse else { return nil }
        return (http.statusCode, data)
    }

    // MARK: Taking turns

    /// Waits until a request to `host` may go: no sooner than `spacing` after the one before.
    /// The urgent go first (`Urgency`), then the rest in the order they came (2026-12-04).
    /// Until then each request was given its time as it came, and the selected video's waited
    /// behind every row that had asked before it.
    private func waitTurn(_ host: String) async {
        let now = Date()
        if waiting[host, default: []].isEmpty, (nextAllowed[host] ?? .distantPast) <= now {
            nextAllowed[host] = now.addingTimeInterval(Self.spacing[host] ?? 0.5)
            return
        }
        let urgency = Self.urgency
        await withCheckedContinuation { (go: CheckedContinuation<Void, Never>) in
            waiting[host, default: []].append(Waiter(urgency: urgency, go: go))
            if pacing.insert(host).inserted { Task { await self.letThrough(host) } }
        }
    }

    /// Lets the requests waiting for `host` go, one each `spacing`, the urgent first.
    private func letThrough(_ host: String) async {
        while true {
            let wait = (nextAllowed[host] ?? .distantPast).timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard var queue = waiting[host], !queue.isEmpty else {
                pacing.remove(host)
                return
            }
            let next = queue.remove(at: queue.firstIndex { $0.urgency?.isUrgent == true } ?? 0)
            waiting[host] = queue
            nextAllowed[host] = Date().addingTimeInterval(Self.spacing[host] ?? 0.5)
            next.go.resume()
        }
    }

    /// A lookup is wanted urgently after all (the row's video was selected): its requests still
    /// waiting go first, and so do those of the show's search it waits on.
    private func hurry(_ urgency: Urgency?) {
        var next = urgency
        for _ in 0..<4 {
            guard let u = next else { return }
            u.isUrgent = true
            next = u.waitingOn
        }
    }

    // MARK: Artwork

    /// The image at `url`, from the cache or downloaded (unless `allowNetwork` is false).
    func artwork(_ url: URL, allowNetwork: Bool = true) async -> Data? {
        if let d = artworkMemory[url] { return d }
        let file = Self.artworkDirectory.appendingPathComponent(Self.hash(url.absoluteString) + ".img")
        if let d = try? Data(contentsOf: file) {
            remember(d, for: url)
            return d
        }
        guard allowNetwork, Self.isEnabled, case .data(let d) = await fetch(url, accept: "image/*"), !d.isEmpty else { return nil }
        try? d.write(to: file, options: .atomic)
        remember(d, for: url)
        return d
    }

    private func remember(_ data: Data, for url: URL) {
        artworkMemory[url] = data
        artworkOrder.append(url)
        if artworkOrder.count > 60 { artworkMemory[artworkOrder.removeFirst()] = nil }
    }

    // MARK: Clearing

    /// What Settings > General's Clear Cached Details and Pictures empties (2026-12-04), all
    /// of it found or made again when wanted: the details found online with Wikipedia's words
    /// and links (Metadata), the posters and stills downloaded (Artwork), and the frames taken
    /// from the videos for their rows (Posters, `Thumbnailer`'s). Not the keyframes beside them
    /// (Keyframes), which a video's next start would wait to read again, nor the text read
    /// from picture subtitles (Application Support/Driftcast/OCR), minutes of work for each.
    /// The library, subtitle files and the subtitles downloaded are elsewhere and untouched.
    nonisolated static var clearableFolders: [URL] {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Driftcast", isDirectory: true)
        return ["Metadata", "Artwork", "Posters"].map { caches.appendingPathComponent($0, isDirectory: true) }
    }

    /// How much the folders hold, in bytes on disk. Reads every file's size: off the main thread.
    nonisolated static func cacheSize(of folders: [URL] = clearableFolders) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey]
        var total: Int64 = 0
        for folder in folders {
            guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { continue }
            for case let file as URL in files {
                guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
                total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            }
        }
        return total
    }

    /// Empties the folders and forgets what is held in memory, so that details are looked up
    /// again as they are wanted. The files go and the folders stay: a poster being saved as
    /// this runs is written all the same. A lookup under way still lands its answer.
    func clearCache(_ folders: [URL] = MetadataLookup.clearableFolders) {
        memory = [:]
        artworkMemory = [:]
        artworkOrder = []
        wikipediaLinks = [:]
        leads = [:]
        shows = [:]
        let fm = FileManager.default
        for folder in folders {
            for file in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                try? fm.removeItem(at: file)
            }
        }
    }

    // MARK: With a deadline

    /// `details(for:)` that gives up waiting after `seconds`, for a video that is about to play,
    /// and so urgent. The lookup itself carries on and lands in the cache for the playlist row
    /// and next time.
    nonisolated func details(for url: URL, within seconds: Double) async -> MovieDetails? {
        await Deadline.first(within: seconds) { await self.details(for: url, urgent: true) }
    }

    /// `artwork(_:)` that gives up waiting after `seconds`; the download carries on regardless.
    nonisolated func artwork(_ url: URL, within seconds: Double) async -> Data? {
        await Deadline.first(within: seconds) { await self.artwork(url) }
    }
}

/// Runs work that must not be canceled (its result is cached for later) but that a caller
/// will only wait so long for.
enum Deadline {
    static func first<T: Sendable>(within seconds: Double, _ operation: @escaping @Sendable () async -> T?) async -> T? {
        let once = Once()
        return await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            Task {
                let value = await operation()
                if once.claim() { continuation.resume(returning: value) }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
                if once.claim() { continuation.resume(returning: nil) }
            }
        }
    }

    /// Lets exactly one of two racing tasks deliver the answer.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false
        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if claimed { return false }
            claimed = true
            return true
        }
    }
}

/// Decides whether a search result is the title the file name describes.
enum TitleMatch {
    /// Lower case, no accents or punctuation, no leading article.
    static func normalize(_ s: String) -> String {
        var t = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        t = t.replacingOccurrences(of: "&", with: " and ")
        t = String(t.map { $0.isLetter || $0.isNumber ? $0 : " " })
        var words = t.split(separator: " ").map(String.init)
        if let first = words.first, ["the", "a", "an"].contains(first), words.count > 1 { words.removeFirst() }
        return words.joined(separator: " ")
    }

    /// 0 for no match; higher is better. A year that is known on both sides must agree
    /// (give or take one, for festival releases).
    ///
    /// Names are compared by whole words: "In the Heat of the Night" holds "Heat", but "Cheat
    /// Sheet" doesn't, nor "Mother Father Son" "Her".
    static func score(candidate: String, year: Int?, wanted: MediaTitle) -> Int {
        let a = normalize(candidate), b = normalize(wanted.title)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let aw = a.split(separator: " "), bw = b.split(separator: " ")
        var score: Int
        if a == b {
            score = 3
        } else if aw.starts(with: bw) || bw.starts(with: aw) || contains(aw, bw) {
            score = 1
        } else {
            return 0
        }
        if let y = year, let w = wanted.year {
            if abs(y - w) <= 1 { score += 2 } else { return 0 }
        }
        return score
    }

    /// Whether `words` holds `run`, word for word and in a row.
    private static func contains(_ words: [Substring], _ run: [Substring]) -> Bool {
        guard !run.isEmpty, run.count <= words.count else { return false }
        return (0...(words.count - run.count)).contains { words[$0..<($0 + run.count)].elementsEqual(run) }
    }
}

/// Wikipedia's and Wikidata's api.php (MediaWiki) answer some trouble, "search too busy"
/// among it, with HTTP 200 and an "error" object where the answer would be. Such an answer,
/// or one that isn't JSON at all, is a failure to ask about again, not "nothing found"
/// (2026-12-04).
enum MediaWiki {
    static func isError(_ data: Data) -> Bool {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return true }
        return root["error"] != nil
    }
}

/// Wikipedia: the article about a film gives its poster and lead paragraph, and names the
/// Wikidata entry that holds the facts. No key is needed; the text is CC BY-SA, so the details
/// panel links back to the article.
enum Wikipedia {
    static func searchURL(_ t: MediaTitle) -> URL? {
        var components = URLComponents(string: "https://en.wikipedia.org/w/api.php")
        let words = t.year.map { "\(t.title) \($0) film" } ?? "\(t.title) film"
        components?.queryItems = [
            URLQueryItem(name: "action", value: "query"), URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: words), URLQueryItem(name: "srlimit", value: "8"),
            URLQueryItem(name: "format", value: "json"), URLQueryItem(name: "utf8", value: "1"),
        ]
        return components?.url
    }

    /// "Face/Off" from https://en.wikipedia.org/wiki/Face/Off: everything after "/wiki/", a
    /// slash included (the last part of the address alone was "Off", another article).
    static func pageTitle(of article: URL) -> String? {
        let path = article.path   // percent-decoded
        guard let wiki = path.range(of: "/wiki/") else { return nil }
        let title = String(path[wiki.upperBound...]).replacingOccurrences(of: "_", with: " ")
        return title.isEmpty ? nil : title
    }

    static func summaryURL(pageTitle: String) -> URL? {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))
        guard let encoded = pageTitle.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(encoded)")
    }

    /// "Heat (1995 film)" -> ("Heat", 1995, true).
    static func split(_ pageTitle: String) -> (base: String, year: Int?, suffix: String) {
        guard let open = pageTitle.lastIndex(of: "("), pageTitle.hasSuffix(")") else { return (pageTitle, nil, "") }
        let base = String(pageTitle[..<open]).trimmingCharacters(in: .whitespaces)
        let suffix = String(pageTitle[pageTitle.index(after: open)...].dropLast()).lowercased()
        let year = suffix.range(of: #"\b(19|20)\d\d\b"#, options: .regularExpression).flatMap { Int(suffix[$0]) }
        return (base, year, suffix)
    }

    private static let notFilms = ["disambiguation", "soundtrack", "novel", "song", "album", "video game", "character", "band", "comics", "play", "musical", "book", "magazine", "company"]

    /// The search result that is the wanted title, as a page title, or nil.
    static func pickPage(_ data: Data, wanted: MediaTitle) -> String? { pickPages(data, wanted: wanted).first }

    /// Whether a search (`searchURL`) was answered: a list of results, empty or not, and no
    /// error. `pickPages` reads anything else as no results.
    static func isSearchAnswer(_ data: Data) -> Bool {
        guard !MediaWiki.isError(data), let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return (root["query"] as? [String: Any])?["search"] is [Any]
    }

    /// The search results that are the wanted title by name, best first (the service's order
    /// settles a tie), as page titles.
    static func pickPages(_ data: Data, wanted: MediaTitle) -> [String] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let results = (root["query"] as? [String: Any])?["search"] as? [[String: Any]] else { return [] }
        var fitting: [(title: String, score: Int, rank: Int)] = []
        for (rank, r) in results.enumerated() {
            guard let title = r["title"] as? String else { continue }
            let parts = split(title)
            if notFilms.contains(where: { parts.suffix.contains($0) }) { continue }
            // Article titles are canonical, so only the same title counts: "Heat 2" or "In the
            // Heat of the Night" must not stand in for "Heat", nor "Face" (1997) for "Face Off"
            // (1997): the same year had lifted a name that only begins the same to a full score.
            guard TitleMatch.score(candidate: parts.base, year: nil, wanted: MediaTitle(title: wanted.title)) >= 3 else { continue }
            var score = TitleMatch.score(candidate: parts.base, year: parts.year, wanted: wanted)
            guard score >= 3 else { continue }
            if parts.suffix.contains("film") || parts.suffix.contains("series") || parts.suffix.contains("miniseries") { score += 1 }
            fitting.append((title, score, rank))
        }
        return fitting.sorted { ($0.score, -$0.rank) > ($1.score, -$1.rank) }.map(\.title)
    }

    private static let filmWords = ["film", "movie", "television", "tv series", "miniseries", "documentary", "anime", "series", "special"]

    /// The articles for some words, with each one's short description and address, in one
    /// request: how "More details…" finds an episode's article (`episodeArticle`).
    static func candidatesURL(_ words: String) -> URL? {
        var components = URLComponents(string: "https://en.wikipedia.org/w/api.php")
        components?.queryItems = [
            URLQueryItem(name: "action", value: "query"), URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrsearch", value: words), URLQueryItem(name: "gsrlimit", value: "15"),
            URLQueryItem(name: "prop", value: "description|info"), URLQueryItem(name: "inprop", value: "url"),
            URLQueryItem(name: "format", value: "json"), URLQueryItem(name: "formatversion", value: "2"),
        ]
        return components?.url
    }

    /// The article about an episode among a search's answers (`candidatesURL`), exactly: its
    /// name the episode's (both `TitleMatch.normalize`d), "(Show)" after it or not, and its
    /// description that episode of that season of that show: "7th episode of the 4th season
    /// of The Sopranos". One described any other way doesn't count.
    static func episodeArticle(_ data: Data, named episode: String, show: String, season: Int, episode number: Int) -> URL? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let pages = (root["query"] as? [String: Any])?["pages"] as? [[String: Any]] else { return nil }
        let page = pages.sorted { ($0["index"] as? Int ?? 0) < ($1["index"] as? Int ?? 0) }.first { page in
            guard let title = page["title"] as? String, let description = page["description"] as? String,
                  TitleMatch.normalize(split(title).base) == episode,
                  let numbers = episodeNumbers(description), numbers == (season, number) else { return false }
            // The show named after "season of", whole: "of The Sopranos", not "of The Sopranos Club".
            guard let of = description.range(of: "season of ", options: .caseInsensitive) else { return false }
            return TitleMatch.normalize(String(description[of.upperBound...])) == show
        }
        return (page?["fullurl"] as? String).flatMap(URL.init)
    }

    /// (4, 7) from "7th episode of the 4th season of The Sopranos".
    static func episodeNumbers(_ description: String) -> (season: Int, episode: Int)? {
        let pattern = #"(\d+)(?:st|nd|rd|th) episode of the (\d+)(?:st|nd|rd|th) season"#
        guard let match = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
                .firstMatch(in: description, range: NSRange(description.startIndex..., in: description)),
              let e = Range(match.range(at: 1), in: description), let s = Range(match.range(at: 2), in: description),
              let episode = Int(description[e]), let season = Int(description[s]) else { return nil }
        return (season, episode)
    }

    /// The article's summary as details, when it is about a film or show that fits the title.
    static func parseSummary(_ data: Data, wanted: MediaTitle) -> (details: MovieDetails, qid: String?)? {
        guard let r = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (r["type"] as? String) == "standard", let pageTitle = r["title"] as? String else { return nil }
        let description = (r["description"] as? String ?? "").lowercased()
        let extract = r["extract"] as? String ?? ""
        guard filmWords.contains(where: { description.contains($0) }) || extract.lowercased().prefix(200).contains(" film") else { return nil }
        let parts = split(pageTitle)
        func year(in text: String) -> Int? {
            text.range(of: #"\b(19[2-9]\d|20\d\d)\b"#, options: .regularExpression).flatMap { Int(text[$0]) }
        }
        let foundYear = parts.year ?? year(in: description) ?? year(in: String(extract.prefix(300)))
        guard TitleMatch.score(candidate: parts.base, year: foundYear, wanted: wanted) > 0 else { return nil }
        var d = MovieDetails(title: parts.base, source: "Wikipedia")
        d.year = foundYear
        d.synopsis = extract.isEmpty ? nil : extract
        let original = r["originalimage"] as? [String: Any]
        let thumbnail = r["thumbnail"] as? [String: Any]
        let image = ((original?["width"] as? Int ?? 0) <= 1200 ? original : nil) ?? thumbnail
        d.posterURL = (image?["source"] as? String).flatMap(URL.init)
        d.link = ((r["content_urls"] as? [String: Any])?["desktop"] as? [String: Any])?["page"].flatMap { $0 as? String }.flatMap(URL.init)
        d.wikipediaURL = d.link
        if description.contains("series") || description.contains("television") { d.showTitle = parts.base }
        // "1995 crime drama film by Michael Mann": the director, until Wikidata says more.
        if let by = description.range(of: " by ") {
            let name = String(description[by.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, !name.contains(" and "), d.showTitle == nil {
                d.directors = [name.capitalized]
            }
        }
        return (d, r["wikibase_item"] as? String)
    }
}

/// Wikidata: the structured facts behind a Wikipedia article.
enum Wikidata {
    struct Claims {
        var directors: [String] = []
        var writers: [String] = []
        var cast: [String] = []
        var genres: [String] = []
        var certificate: String?
        var durationMinutes: Int?
        var year: Int?
        var imdbID: String?
        var isSeries = false
        var ratings: [MovieDetails.Rating] = []

        /// Every entity whose English label is needed.
        var labelIDs: [String] {
            var ids = directors + writers + cast + genres
            if let certificate { ids.append(certificate) }
            return Array(NSOrderedSet(array: ids)) as? [String] ?? ids
        }
    }

    /// The item whose IMDb number (P345) is `imdb`.
    static func imdbSearchURL(_ imdb: String) -> URL? {
        var components = URLComponents(string: "https://www.wikidata.org/w/api.php")
        components?.queryItems = [
            URLQueryItem(name: "action", value: "query"), URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: "haswbstatement:P345=\(imdb)"), URLQueryItem(name: "srlimit", value: "1"),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components?.url
    }

    /// The first item a search (`imdbSearchURL`) found: "Q1079".
    static func firstItem(_ data: Data) -> String? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let results = (root["query"] as? [String: Any])?["search"] as? [[String: Any]] else { return nil }
        return results.first?["title"] as? String
    }

    /// An item's English Wikipedia article.
    static func enwikiURL(_ qid: String) -> URL? {
        var components = URLComponents(string: "https://www.wikidata.org/w/api.php")
        components?.queryItems = [
            URLQueryItem(name: "action", value: "wbgetentities"), URLQueryItem(name: "ids", value: qid),
            URLQueryItem(name: "props", value: "sitelinks/urls"), URLQueryItem(name: "sitefilter", value: "enwiki"),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components?.url
    }

    static func enwikiArticle(_ data: Data, qid: String) -> URL? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entity = (root["entities"] as? [String: Any])?[qid] as? [String: Any],
              let enwiki = (entity["sitelinks"] as? [String: Any])?["enwiki"] as? [String: Any] else { return nil }
        return (enwiki["url"] as? String).flatMap(URL.init)
    }

    static func entityURL(_ qid: String) -> URL? {
        URL(string: "https://www.wikidata.org/wiki/Special:EntityData/\(qid).json")
    }

    static func labelsURL(_ ids: [String]) -> URL? {
        var components = URLComponents(string: "https://www.wikidata.org/w/api.php")
        components?.queryItems = [
            URLQueryItem(name: "action", value: "wbgetentities"), URLQueryItem(name: "ids", value: ids.prefix(50).joined(separator: "|")),
            // Names that are the same in every language now live under "mul", not "en". The
            // English article of each, for a director's name to link to.
            URLQueryItem(name: "props", value: "labels|sitelinks/urls"), URLQueryItem(name: "languages", value: "en|mul"),
            URLQueryItem(name: "sitefilter", value: "enwiki"),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components?.url
    }

    static func parseEntity(_ data: Data, qid: String) -> Claims {
        var c = Claims()
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entity = (root["entities"] as? [String: Any])?[qid] as? [String: Any],
              let claims = entity["claims"] as? [String: Any] else { return c }
        func statements(_ property: String) -> [[String: Any]] { claims[property] as? [[String: Any]] ?? [] }
        func value(_ statement: [String: Any]) -> Any? {
            ((statement["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?["value"]
        }
        func items(_ property: String) -> [String] {
            statements(property).compactMap { (value($0) as? [String: Any])?["id"] as? String }
        }
        // Cast in billing order where Wikidata records it (series ordinal), else as listed.
        let castStatements = statements("P161")
        func ordinal(_ statement: [String: Any]) -> Int {
            let q = ((statement["qualifiers"] as? [String: Any])?["P1545"] as? [[String: Any]])?.first
            return Int(((q?["datavalue"] as? [String: Any])?["value"] as? String) ?? "") ?? Int.max
        }
        c.cast = castStatements.sorted { ordinal($0) < ordinal($1) }.compactMap { (value($0) as? [String: Any])?["id"] as? String }.prefix(8).map { $0 }
        c.directors = items("P57")
        c.writers = Array(items("P58").prefix(4))
        c.genres = Array(items("P136").prefix(4))
        c.certificate = items("P1657").first
        c.isSeries = items("P31").contains { ["Q5398426", "Q1259759", "Q15416", "Q117467246"].contains($0) }
        c.durationMinutes = statements("P2047").compactMap { statement -> Int? in
            guard let v = value(statement) as? [String: Any], let amount = v["amount"] as? String else { return nil }
            let unit = v["unit"] as? String ?? ""
            guard let n = Double(amount) else { return nil }
            // Int(exactly:): a value too large for an Int (a vandalized entry) is nil, where
            // Int() stopped the app, at every launch while that film's row was on screen.
            return unit.hasSuffix("Q7727") ? Int(exactly: n.rounded()) : (unit.hasSuffix("Q11574") ? Int(exactly: (n / 60).rounded()) : nil)
        }.first
        c.year = statements("P577").compactMap { statement -> Int? in
            guard let v = value(statement) as? [String: Any], let time = v["time"] as? String else { return nil }
            return Int(time.dropFirst().prefix(4))
        }.min()
        c.imdbID = statements("P345").compactMap { value($0) as? String }.first
        // Review scores (P444) and who gave them (P447). Rotten Tomatoes records both its
        // percentage and an average mark; the percentage is the one people know.
        let reviewers = ["Q37312": "IMDb", "Q105584": "Rotten Tomatoes", "Q150248": "Metacritic"]
        var scores: [String: String] = [:]
        for statement in statements("P444") {
            guard (statement["rank"] as? String) != "deprecated", let score = value(statement) as? String,
                  let qualifier = ((statement["qualifiers"] as? [String: Any])?["P447"] as? [[String: Any]])?.first,
                  let id = ((qualifier["datavalue"] as? [String: Any])?["value"] as? [String: Any])?["id"] as? String,
                  let name = reviewers[id] else { continue }
            if let existing = scores[name] {
                let better = (score.hasSuffix("%") && !existing.hasSuffix("%")) || (statement["rank"] as? String) == "preferred"
                if better { scores[name] = score }
            } else {
                scores[name] = score
            }
        }
        c.ratings = ["IMDb", "Rotten Tomatoes", "Metacritic"].compactMap { name in scores[name].map { MovieDetails.Rating(source: name, value: $0) } }
        return c
    }

    static func parseLabels(_ data: Data) -> [String: String] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entities = root["entities"] as? [String: Any] else { return [:] }
        var labels: [String: String] = [:]
        for (id, entity) in entities {
            guard let byLanguage = (entity as? [String: Any])?["labels"] as? [String: Any] else { continue }
            let preferred = (byLanguage["en"] ?? byLanguage["mul"] ?? byLanguage.values.first) as? [String: Any]
            if let label = preferred?["value"] as? String { labels[id] = label }
        }
        return labels
    }

    /// Each entity's English Wikipedia article, from the same answer as `parseLabels`.
    static func parseArticles(_ data: Data) -> [String: URL] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entities = root["entities"] as? [String: Any] else { return [:] }
        var articles: [String: URL] = [:]
        for (id, entity) in entities {
            let enwiki = ((entity as? [String: Any])?["sitelinks"] as? [String: Any])?["enwiki"] as? [String: Any]
            if let url = (enwiki?["url"] as? String).flatMap(URL.init) { articles[id] = url }
        }
        return articles
    }

    static func apply(_ c: Claims, labels: [String: String], articles: [String: URL] = [:], to details: MovieDetails) -> MovieDetails {
        var d = details
        func names(_ ids: [String]) -> [String] { ids.compactMap { labels[$0] } }
        // The director read from the article's description stands when Wikidata has no name.
        let directors = names(c.directors)
        if !directors.isEmpty { d.directors = directors }
        // Each director's own article, as Wikidata links it: exactly that person.
        var links: [String: URL] = [:]
        for id in c.directors { if let name = labels[id], let url = articles[id] { links[name] = url } }
        d.directorLinks = links
        d.writers = names(c.writers)
        d.cast = names(c.cast)
        if !c.genres.isEmpty { d.genres = names(c.genres).map { $0.replacingOccurrences(of: " film", with: "").capitalized } }
        if let certificate = c.certificate, let label = labels[certificate] { d.certificate = label }
        if let minutes = c.durationMinutes, minutes > 0 { d.runtimeMinutes = minutes }
        if d.year == nil { d.year = c.year }
        if let imdb = c.imdbID { d.link = URL(string: "https://www.imdb.com/title/\(imdb)/") }
        d.imdbID = c.imdbID ?? ""
        if c.isSeries, d.showTitle == nil { d.showTitle = d.title }
        if d.ratings.isEmpty { d.ratings = c.ratings }
        return d
    }
}

/// TVmaze: shows and episodes with poster, rating, network, genres and synopses. No key is
/// needed; TVmaze asks only for a link back, which the details view shows.
enum TVmaze {
    /// The search that answers with every show that fits, best first. Its single-answer form
    /// gave one show for a name: there are three called "Doctor Who", and only the year a file
    /// names tells which.
    static func searchURL(_ name: String) -> URL? {
        var components = URLComponents(string: "https://api.tvmaze.com/search/shows")
        components?.queryItems = [URLQueryItem(name: "q", value: name)]
        return components?.url
    }

    static func episodeURL(showID: Int, season: Int, episode: Int) -> URL? {
        URL(string: "https://api.tvmaze.com/shows/\(showID)/episodebynumber?season=\(season)&number=\(episode)")
    }

    /// One show by its number, as a pick names it (`MediaTitle.pick`).
    static func showURL(id: Int) -> URL? { URL(string: "https://api.tvmaze.com/shows/\(id)") }

    /// The show `showURL` answers with, whatever its name.
    static func parseShowByID(_ data: Data) -> (MovieDetails, Int)? {
        guard let r = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return details(of: r)
    }

    /// One show, as TVmaze describes it, when it is the one wanted.
    static func parseShow(_ data: Data, wanted: MediaTitle) -> (MovieDetails, Int)? {
        guard let r = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return pick([r], wanted: wanted, exactOnly: false)
    }

    /// The show wanted among a search's answers (`searchURL`), best first. With a year or a
    /// country to go by, the name that fits best and, among shows of one name, the one first
    /// shown in that year (a year more or less is allowed) or made in that country; the
    /// service's order settles a tie. Without, the first answer when it fits. With
    /// `exactOnly`, and for a title that isn't an episode (2026-12-04), only the very name counts.
    static func pickShow(_ data: Data, wanted: MediaTitle, exactOnly: Bool = false) -> (MovieDetails, Int)? {
        guard let results = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        return pick(results.compactMap { $0["show"] as? [String: Any] }, wanted: wanted, exactOnly: exactOnly)
    }

    /// Whether a search (`searchURL`) was answered: a list, empty or not. TVmaze's errors are
    /// an object; `pickShow` reads anything but a list as no show.
    static func isSearchAnswer(_ data: Data) -> Bool {
        (try? JSONSerialization.jsonObject(with: data)) is [Any]
    }

    /// Whether `episodeURL` was answered with an episode: an object with its number.
    static func isEpisodeAnswer(_ data: Data) -> Bool {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["number"] != nil
    }

    /// TVmaze's code for the countries `MediaTitle.country` reads from file names.
    private static let countryCodes = ["US": "US", "UK": "GB", "AU": "AU"]

    private static func pick(_ shows: [[String: Any]], wanted: MediaTitle, exactOnly: Bool) -> (MovieDetails, Int)? {
        // A file with no episode's number is a film more often than a show, and only a show of
        // its very name counts, as with Wikipedia's articles (2026-12-04): "Christmas 2019.mp4"
        // was given whichever "Christmas …" show began within a year of 2019, the year lifting
        // a name that only began the same to a full score. An episode's show is matched as
        // before.
        let exact = exactOnly || !wanted.isEpisode
        // With no year or country to choose by, the first answer or none, as before.
        let choosing = exact || wanted.year != nil || wanted.country != nil
        var best: (show: [String: Any], score: Int)?
        for show in choosing ? shows : Array(shows.prefix(1)) {
            guard let name = show["name"] as? String else { continue }
            if exact, TitleMatch.normalize(name) != TitleMatch.normalize(wanted.title) { continue }
            // An episode's name has a year only when the file gave its show one (the year it
            // was first shown); otherwise the premiere year is held against nothing.
            var score = TitleMatch.score(candidate: name, year: premiered(show), wanted: wanted)
            if exactOnly, score < 3 { continue }
            if let wantedCountry = wanted.country.flatMap({ countryCodes[$0] }), let country = country(of: show) {
                guard country == wantedCountry else { continue }
                score += 1
            }
            if score > (best?.score ?? 0) { best = (show, score) }
        }
        return best.flatMap { details(of: $0.show) }
    }

    private static func premiered(_ show: [String: Any]) -> Int? {
        (show["premiered"] as? String).flatMap { Int($0.prefix(4)) }
    }

    /// Where the show was made, as its channel's country says: "US", "GB".
    private static func country(of show: [String: Any]) -> String? {
        let channel = (show["network"] as? [String: Any]) ?? (show["webChannel"] as? [String: Any])
        return (channel?["country"] as? [String: Any])?["code"] as? String
    }

    private static func details(of r: [String: Any]) -> (MovieDetails, Int)? {
        guard let id = r["id"] as? Int, let name = r["name"] as? String else { return nil }
        let year = premiered(r)
        var d = MovieDetails(title: name, source: "TVmaze")
        d.showTitle = name
        d.year = year
        d.genres = r["genres"] as? [String] ?? []
        if let average = (r["rating"] as? [String: Any])?["average"] as? Double {
            d.ratings = [MovieDetails.Rating(source: "TVmaze", value: String(format: "%.1f/10", average))]
        }
        d.network = ((r["network"] as? [String: Any]) ?? (r["webChannel"] as? [String: Any]))?["name"] as? String
        d.synopsis = (r["summary"] as? String).map(stripHTML)
        d.posterURL = imageURL(r["image"])
        d.link = (r["url"] as? String).flatMap(URL.init)
        d.imdbID = (r["externals"] as? [String: Any])?["imdb"] as? String ?? ""
        d.runtimeMinutes = (r["averageRuntime"] as? Int) ?? (r["runtime"] as? Int)
        return (d, id)
    }

    static func parseEpisode(_ data: Data, into show: MovieDetails) -> MovieDetails {
        var d = show
        guard let r = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return d }
        d.season = r["season"] as? Int
        d.episode = r["number"] as? Int
        d.episodeTitle = r["name"] as? String
        d.airDate = r["airdate"] as? String
        d.episodeSynopsis = (r["summary"] as? String).map(stripHTML)
        d.episodeImageURL = imageURL(r["image"])
        d.episodeLink = (r["url"] as? String).flatMap(URL.init)
        if let runtime = r["runtime"] as? Int { d.runtimeMinutes = runtime }
        return d
    }

    private static func imageURL(_ value: Any?) -> URL? {
        guard let image = value as? [String: Any] else { return nil }
        return ((image["original"] as? String) ?? (image["medium"] as? String)).flatMap(URL.init)
    }

    /// TVmaze summaries are HTML paragraphs.
    static func stripHTML(_ html: String) -> String {
        var s = html.replacingOccurrences(of: #"</p>\s*<p>"#, with: "\n\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let entities = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " ", "&hellip;": "…", "&mdash;": "—", "&ndash;": "–"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
