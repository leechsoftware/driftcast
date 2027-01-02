import SwiftUI

/// The details panel beside the playlist: poster, plot, people and ratings for the selected
/// (or playing) video, then what is in the file and how it would be sent to the current device.
struct DetailsView: View {
    /// The video a Details window is about (`DetailsWindow`). The panel beside the playlist
    /// has none and follows the selection.
    var pinned: MediaItem? = nil
    @EnvironmentObject private var player: PlaybackController
    @EnvironmentObject private var library: Library
    @AppStorage(Prefs.onlineDetails) private var onlineDetails = true
    @AppStorage(Prefs.showDetails) private var showDetails = true
    @AppStorage(Prefs.hideSubtitleNotices) private var hideNotices = false
    /// Where the panel is scrolled, for the floating arrow.
    @State private var scroll = ScrollPosition()
    /// Until when the panel keeps to its foot after "Show" on the captions line (see
    /// `scrollToCaptions`).
    @State private var captionsWantedUntil = Date.distantPast
    /// The language captions should be in (Settings > Subtitles); the crossed-out mark reports its absence.
    @AppStorage(Prefs.subtitleLanguage) private var captionLanguage = ""
    /// Observed for the captions line: what is being installed, and what was installed by itself.
    @ObservedObject private var online = OnlineSubtitleLookup.shared
    /// The OpenSubtitles sheet, opened from the captions line or the section.
    @State private var searching = false
    @State private var details: MovieDetails?
    /// For the details shown: "More details…"'s page, and Wikipedia's opening paragraphs (the
    /// show's or film's, and the episode's), which take the place of TVmaze's words
    /// when there are any.
    @State private var leads: (for: MovieDetails, link: URL?, show: String?, episode: String?)?
    @State private var poster: NSImage?
    /// True when `poster` is a picture taken from the video file itself, no poster having
    /// been found online.
    @State private var posterIsCapture = false
    /// The panel shows a frame from the video (a plain video, or a film with no poster), and
    /// asks the window for more room (`DetailsShowsFrame`). Kept from one video to the next
    /// until the next one's picture is known, so going from one such video to another doesn't
    /// narrow the panel and widen it again.
    @State private var showsFrame = false
    @State private var still: NSImage?
    /// A frame is being taken from the file for the top of the panel: its place shows that
    /// one is coming, in the frame's own shape.
    @State private var takingFrame = false
    /// True when an episode's picture was asked for and didn't come.
    @State private var stillLoadFailed = false
    @State private var info: MediaInfo?
    @State private var infoError: String?
    @State private var looking = false
    @State private var parsed: MediaTitle?
    /// The captions the file and its folder hold, found once when the file has been read (and
    /// again when a subtitle file is attached). Worked out on every redraw, the folder was
    /// listed from the disk each time the panel drew.
    @State private var fileChoices: [SubtitleChoice] = []
    /// The listing started by a subtitle file attached to the video, which the next one replaces.
    @State private var relisting: Task<Void, Never>?

    private var item: MediaItem? { pinned ?? player.infoItem ?? player.nowPlaying }

    /// Whether the panel still shows `item`. What a lookup brings back after another video was
    /// picked belongs to the old one, and isn't written over the new one's details.
    private func isShowing(_ item: MediaItem) -> Bool { !Task.isCancelled && self.item?.url == item.url }

    /// The library's copy of the panel's video, which carries subtitle files attached later.
    private func current(_ item: MediaItem) -> MediaItem {
        library.playlists.lazy.flatMap(\.items).first { $0.url == item.url } ?? item
    }

    /// The captions the video has: the player's list while it plays (files added during
    /// playback show up), else what the file and its neighbors hold.
    private var captionChoices: [SubtitleChoice] {
        guard let item else { return [] }
        if player.nowPlaying?.url == item.url { return player.subtitleChoices }
        return fileChoices
    }
    private var captionsProbing: Bool { info == nil && infoError == nil && player.nowPlaying?.url != item?.url }
    /// Nothing at all in the Settings language (a forced track in it counts as something).
    private var captionsMissing: Bool {
        !captionsProbing && !captionLanguage.isEmpty && !SubtitleChoice.hasAny(captionChoices, in: captionLanguage)
    }

    /// The subtitle that is on, while the panel's video plays: with one on the captions mark isn't
    /// crossed out, whatever its language (the user's report, 2027-01-01).
    private var captionOn: SubtitleChoice? { player.nowPlaying?.url == item?.url ? player.subtitle : nil }

    var body: some View {
        VStack(spacing: 0) {
            if pinned == nil { panelHeader }
            content
        }
        .preference(key: DetailsShowsFrame.self, value: item != nil && showsFrame)
        // Kept from one video to the next, not across an empty panel: the next video shown
        // (a film, say) would ask for the wider panel until its poster came.
        .onChange(of: item == nil) { empty in if empty { showsFrame = false } }
    }

    /// The panel's header, with the control that folds the panel away (the toolbar button and
    /// View > Show Details do the same). A Details window has its title bar instead.
    private var panelHeader: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Details").font(.headline)
                Spacer()
                Button {
                    showDetails = false
                } label: {
                    Image(systemName: "sidebar.trailing")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Hide Details (⌥⌘I)")
                .accessibilityLabel("Hide Details")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            Divider()
        }
    }

    @ViewBuilder private var content: some View {
        if let item {
            ScrollViewReader { proxy in
                ScrollView {
                        VStack(spacing: 0) {
                            VStack(alignment: .leading, spacing: 14) {
                                artwork
                                heading(item)
                                // A film: Play under the genres, the marks under it and the ratings
                                // under those (the user's placing, 2026-12-12; for an hour the
                                // ratings came before the marks). An episode has Play and the marks
                                // in its heading, above the show's poster (`playAboveFacts`).
                                if !playAboveFacts {
                                    playButton(item)
                                    featureBadges
                                }
                                ratingsRow
                                if !hideNotices { captionsLine(proxy) }
                                if let found = details {
                                    // Wikipedia's words, once they are in (`leads`).
                                    let details = withLeads(found)
                                    facts(details)
                                    // (Not when it has nothing to say, or it leaves a gap.)
                                    if details.isEpisode, details.episodeSynopsis?.isEmpty == false || details.synopsis != nil {
                                        episodeBlock(details)
                                    }
                                    if let synopsis = details.synopsis, !synopsis.isEmpty {
                                        Text(synopsis)
                                            .font(.callout)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .textSelection(.enabled)
                                    }
                                    attribution(found)
                                } else if looking {
                                    HStack(spacing: 8) {
                                        ProgressView().controlSize(.small)
                                        Text("Looking up details…").font(.callout).foregroundStyle(.secondary)
                                    }
                                }
                                // Nothing found, or online details off: nothing is said (the user's
                                // word, 2026-11-29; "No details were found for this title." stood
                                // here, and a line pointing to Settings until 2026-11-20).
                                // "Not this title? Search again…" (and "Search by Title…") was
                                // here; taken out with its search at the user's word, 2026-11-29.
                                Divider()
                                // The library's copy, as below: in the Details window `item` is the
                                // video as it was when the window opened, without a subtitle file
                                // added since, and the notes then spoke of other opening captions
                                // than the section under them.
                                FileInfoSection(item: current(item), info: info, error: infoError, choices: captionChoices)
                                actions(item)
                                if !hideNotices {
                                    // Each video its own: what the card holds (a failed
                                    // download's words) isn't carried over to the next one.
                                    OnlineSubtitlesCard(item: current(item),
                                                        language: captionsMissing ? captionLanguage : nil,
                                                        seeAll: { searching = true })
                                        .id(item.url)
                                    SubtitleSection(item: current(item), choices: captionChoices,
                                                    audio: info.flatMap { PlaybackController.preferredAudio($0) },
                                                    probing: captionsProbing,
                                                    missingLanguage: captionsMissing ? captionLanguage : nil,
                                                    searching: $searching)
                                        .id("captions")
                                }
                            }
                            .padding(16)
                            // Never wider than the panel (2026-12-05: a row of buttons wider
                            // than the panel made the whole column wider, and it spilled over
                            // the list and past the window's edge).
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            .id("top")
                            // Room for the floating arrow under the last line, so at the foot
                            // it doesn't sit on the captions section.
                            Color.clear.frame(height: scroll.overflows ? 34 : 1).id("bottom")
                        }
                        .background(ScrollObserver { scroll = $0 })
                }
                .overlay(alignment: .bottom) { scrollArrow(proxy) }
                // The foot moved after "Show" was pressed: go with it.
                .onChange(of: scroll.height) { _ in
                    if Date() < captionsWantedUntil { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            .sheet(isPresented: $searching) { SubtitleSearchView(item: current(item)) }
            .task(id: item.url) { await load(item) }
            .task(id: details) {
                guard let wanted = details else { return }
                let found = await MetadataLookup.shared.moreDetails(for: wanted)
                if wanted == details { leads = (wanted, found.link, found.show, found.episode) }
            }
            .onChange(of: onlineDetails) { on in if on { Task { await load(item) } } }
            // A subtitle file attached to the video (downloaded, or chosen from the disk). Its
            // folder is listed away from the main thread, as in `loadInfo`.
            .onChange(of: current(item).extraSubtitles) { _ in relistSubtitles(item) }
        } else {
            EmptyStateView(title: "No Video Selected", systemImage: "info.circle",
                           message: "Select a video to see its poster, plot, ratings and what's in the file.")
        }
    }

    // MARK: Pieces

    /// A floating arrow at the foot of the panel when the details run past the window: one
    /// click scrolls smoothly to the end, and from there back to the top. The window itself
    /// never has to grow.
    @ViewBuilder private func scrollArrow(_ proxy: ScrollViewProxy) -> some View {
        if scroll.overflows {
            let atBottom = scroll.atEnd
            Button {
                withAnimation(.easeInOut(duration: 0.8)) {
                    if atBottom { proxy.scrollTo("top", anchor: .top) } else { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            } label: {
                Image(systemName: atBottom ? "chevron.up" : "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(.quaternary, lineWidth: 1))
                    .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 10)
            .help(atBottom ? "Back to the top" : "Scroll down through the details")
            .accessibilityLabel(atBottom ? "Scroll to top" : "Scroll to bottom")
        }
    }

    /// One line under the title about closed captions, in the section's tint: which languages
    /// the video has, or just "No English captions" with the crossed-out mark when none is in
    /// the Settings language. "Show" (or the line itself) scrolls to the captions section; when
    /// an exact or same-release match was found online, "Add now" stands in its place and adds it. Once
    /// subtitles from OpenSubtitles are on the video, by "Add now" or installed by themselves,
    /// "Remove" stands there instead, and a pill says when they came by themselves.
    /// Its spacing is tight on purpose: the panel's content is 283 points beside its scroll bar,
    /// and the line with both stars and "Add now" needs about 271 of them (measured,
    /// 2026-11-29). Anything wider pushes the whole panel past its edge.
    private func captionsLine(_ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 6) {
            if captionsProbing {
                ProgressView().controlSize(.mini).frame(width: 20, height: 20)
            } else {
                CaptionsIcon(missing: captionsMissing && captionOn == nil, filled: !captionChoices.isEmpty)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(captionsText)
                    .font(.callout)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if captionsMissing, let item {
                    // Under "No closed captions", on a line of its own (the user's layout,
                    // 2026-11-21), when OpenSubtitles has some. Its bubble opens by itself here
                    // only for a video that isn't playing; the video window has it then.
                    // (While casting, that window shows the casting controls, so it is here again.)
                    // Without its checkmark here (`compact`): with both stars and the button at the
                    // end, the line was wider than the panel and pushed the picture and the ratings
                    // past its edge (the user's report from a MacBook, 2026-11-29).
                    FoundSubtitlesBadge(item: current(item), language: captionLanguage,
                                        announces: player.nowPlaying?.url != item.url || player.remoteDeviceName != nil,
                                        compact: true,
                                        seeAll: { searching = true })
                        .id(item.url)
                } else if let file = downloadedSubtitle, online.installedByItself(file) {
                    // Where the found pill was (the user's request, 2026-12-01).
                    AutoInstalledPill()
                }
            }
            .layoutPriority(1)   // the text wraps; the button keeps its own width
            Spacer(minLength: 4)
            if captionsMissing, let item {
                // "Add now" in its place when an exact or same-release match was found online. First, so a
                // subtitle downloaded in another language doesn't put "Remove" in its place.
                CaptionsLineButton(item: current(item), language: captionLanguage) { scrollToCaptions(proxy) }
                    .id(item.url)
            } else if let file = downloadedSubtitle, let item {
                // "Add now" turns into "Remove" once they are on, added by hand or by themselves
                // (the user's request, 2026-12-01). Removed, they aren't put back by themselves.
                Button("Remove") { player.removeSubtitleFile(file, from: current(item)) }
                    .fixedSize()
                    .help("Takes these subtitles off the video, for ones that aren't in sync. The next ones found aren't added by themselves.")
            } else {
                Button("Show") { scrollToCaptions(proxy) }
                    .fixedSize()
            }
        }
        .controlSize(.small)
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture { scrollToCaptions(proxy) }
        .help("Closed captions for this video; click to jump to the captions section")
    }

    /// The subtitle file from OpenSubtitles on the panel's video, whether added by hand or
    /// installed by itself: the last one, while it is among the video's captions.
    private var downloadedSubtitle: URL? {
        guard let item, !captionsProbing else { return nil }
        return player.removableSubtitles(for: current(item)).last { file in
            OpenSubtitlesClient.fileID(ofDownloaded: file) != nil && captionChoices.contains(.external(file))
        }
    }

    private var captionsText: String {
        if captionsProbing { return "Checking closed captions…" }
        let summary = SubtitleChoice.languageSummary(captionChoices)
        if captionChoices.isEmpty { return "No closed captions" }
        // Just the fact; the section below lists what the video does have.
        if captionsMissing, let captionOn { return "Closed Captions: \(Lang.name(captionOn.language) ?? "On")" }
        if captionsMissing { return "No \(Lang.name(captionLanguage) ?? captionLanguage) captions" }
        return "Closed Captions: \(summary)"
    }

    /// To the foot of the panel, where the captions section is, and kept there for a few
    /// seconds while the panel is still growing. Pressed soon after a video was picked, the
    /// scroll was aimed at the foot as it was then; the details, the poster and an episode's
    /// screenshot arrived after it and pushed the captions out of sight again (the user's
    /// report, 2026-11-21: "no longer scrolls to the bottom"; seen stopping at 85%).
    private func scrollToCaptions(_ proxy: ScrollViewProxy) {
        captionsWantedUntil = Date().addingTimeInterval(4)
        withAnimation(.easeInOut(duration: 0.6)) { proxy.scrollTo("bottom", anchor: .bottom) }
    }

    @ViewBuilder private var artwork: some View {
        // An episode's own picture first, always (the user's call, 2026-11-20); it was further
        // down, with the episode's air date and synopsis. It is the one big picture: the
        // show's poster, which stood under it at full width, is small under the episode's
        // name (`posterBesideTitle`; two days later, the pair "looked a little weird").
        if let still {
            Image(nsImage: still)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(radius: 4, y: 2)
        } else if awaitingStill {
            // Its place kept while it loads, so the panel doesn't jump when it arrives.
            RoundedRectangle(cornerRadius: 8).fill(.quaternary).aspectRatio(16.0 / 9, contentMode: .fit)
        }
        if let poster {
            // A poster, or for a plain video (or a film with no poster) a frame from the file:
            // the one its row in the list shows. At the top either way, with the title and the
            // captions line under it (the user's call, 2026-12-05; a film's frame went under
            // the captions line from 2026-11-22). With an episode's own picture, a poster is
            // beside the title and a frame isn't needed.
            if !episodeHasPicture { picture(poster) }
        } else if episodeHasPicture {
            EmptyView()
        } else if takingFrame, let shape = frameShape {
            // The frame's place while it is taken from the file (a second or two; longer from
            // a slow disk), in its shape and with the picture's own limits, so the panel
            // doesn't jump when it comes. Until 1.1.7 build 24 the film icon below stood
            // here meanwhile, which is also what a video with nothing to show keeps.
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                ProgressView().controlSize(.small)
            }
            .aspectRatio(shape, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .frame(maxHeight: 300)
            .accessibilityLabel("Loading a picture from the video")
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                Image(systemName: "film").font(.system(size: 36)).foregroundStyle(.secondary)
            }
            .frame(height: 150)
        }
    }

    /// The video's picture as wide to tall, once the file has been read.
    private var frameShape: CGFloat? {
        guard let v = info?.video, v.width > 0, v.height > 0 else { return nil }
        return CGFloat(v.width) / CGFloat(v.height)
    }

    private func picture(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: .infinity)
            .frame(maxHeight: 300)   // a portrait poster must leave the title and plot in view
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .shadow(radius: 4, y: 2)
    }

    /// An episode's own picture is on its way.
    private var awaitingStill: Bool { still == nil && details?.episodeImageURL != nil && !stillLoadFailed }

    /// The top of the panel is, or is about to be, an episode's own picture.
    private var episodeHasPicture: Bool { still != nil || awaitingStill }

    /// The show's poster goes small, under the episode's name, when the episode's picture has the top.
    private var posterBesideTitle: Bool { episodeHasPicture && poster != nil && !posterIsCapture }

    /// The picture at the top is a frame from the video.
    private var frameOnTop: Bool { poster != nil && posterIsCapture && !episodeHasPicture }

    /// ...and it is wider than tall. A phone video held upright is no bigger in a wider panel
    /// (the picture's height is what is limited), so the panel keeps a poster's width for it.
    private var frameWantsRoom: Bool { frameOnTop && (poster.map { $0.size.width > $0.size.height } ?? false) }

    /// The panel's heading: the film or show as it was found online. With nothing found, the
    /// name the person gave the video in the list, else the one its file gives.
    private func headingTitle(_ item: MediaItem) -> String {
        if let details {
            if details.isEpisode, let show = details.showTitle { return show }
            return details.title
        }
        if let given = item.givenName { return given }
        return parsed?.shownTitle ?? item.parsedTitle.shownTitle
    }

    private func heading(_ item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(headingTitle(item))
                // Three points above the title-2 size (17 points on macOS, so 20): the user asked
                // for one point more three times, 2026-11-28 and 29.
                .font(.system(size: NSFont.preferredFont(forTextStyle: .title2).pointSize + 3, weight: .semibold))
                // One line, the type made smaller until a long name fits (the user's request,
                // 2026-11-29; it wrapped onto more lines). Down to half size, then cut short.
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .textSelection(.enabled)
                .help(headingTitle(item))
            if let details, let label = details.episodeLabel {
                // The season and episode on one line and the episode's name under it. Joined
                // with a colon they broke in the middle of the name in a panel this narrow.
                Text(label)
                    .font(.headline)
                if let name = details.episodeTitle, !name.isEmpty {
                    Text(name)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if playAboveFacts {
                // An episode's Play and marks under its name, above the show's poster and the
                // year and genres (the user's placing, 2026-12-12).
                VStack(alignment: .leading, spacing: 14) {
                    playButton(item)
                    featureBadges
                }
                .padding(.top, 14)
            }
            let year = details?.year.map(String.init) ?? parsed?.year.map(String.init)
            let line = [
                details?.runtimeText ?? info.flatMap { $0.duration > 0 ? formatTime($0.duration) : nil },
                // (The age rating is a gray box in the marks under this, `featureBadges`.)
                details?.network,
            ].compactMap { $0 }
            // The year (in black), length and genres; the ratings are a row of their own under Play.
            let genres = details.flatMap { $0.genres.isEmpty ? nil : $0.genres.joined(separator: ", ") }
            // An episode's air date is the line under the genres (it was under the cast).
            let aired = details.flatMap { $0.isEpisode ? $0.airDate : nil }
            let hasFacts = year != nil || !line.isEmpty || genres != nil || aired != nil
            // With an episode's picture at the top, the show's poster is here, small, under
            // the episode's name and beside the year and genres (the user's placing).
            HStack(alignment: .top, spacing: 10) {
                if posterBesideTitle, let poster {
                    Image(nsImage: poster)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .shadow(radius: 2, y: 1)
                        .padding(.top, 4)
                }
                if hasFacts {
                    TitleFactsRow(year: year, facts: line.isEmpty ? nil : line.joined(separator: " · "), genres: genres,
                                  aired: aired)
                        // Beside the poster, an empty line above the year (the user's
                        // request, 2026-11-22): flush with the poster's top it sat too high.
                        .padding(.top, posterBesideTitle ? 20 : 0)
                }
            }
            // An empty line between the episode's name and the poster's row (the user's
            // request, 2026-11-22).
            .padding(.top, posterBesideTitle ? 14 : 0)
        }
    }

    private func facts(_ details: MovieDetails) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !details.directors.isEmpty { directorsFact(details) }
            if !details.writers.isEmpty { fact(details.writers.count == 1 ? "Writer" : "Writers", details.writers.joined(separator: ", ")) }
            if !details.cast.isEmpty { fact("Starring", details.cast.joined(separator: ", ")) }
        }
    }

    /// The directors, each whose Wikipedia article Wikidata names a blue underlined link to it
    /// (the user's request, 2026-11-29); a name with no article stays plain.
    private func directorsFact(_ details: MovieDetails) -> some View {
        var names = AttributedString()
        for (index, name) in details.directors.enumerated() {
            if index > 0 { names += AttributedString(", ") }
            var run = AttributedString(name)
            if let url = details.directorLinks?[name] {
                run.link = url
                run.foregroundColor = Color(nsColor: .linkColor)
                run.underlineStyle = .single
            }
            names += run
        }
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(details.directors.count == 1 ? "Director" : "Directors").font(.callout.weight(.medium)).frame(width: 64, alignment: .leading)
            // Not selectable: links in selectable text don't always open on macOS.
            Text(names).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name).font(.callout.weight(.medium)).frame(width: 64, alignment: .leading)
            Text(value).font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }

    /// The details with Wikipedia's opening paragraphs in place of the source's words.
    private func withLeads(_ details: MovieDetails) -> MovieDetails {
        guard let leads, leads.for == details else { return details }
        var shown = details
        if let show = leads.show { shown.synopsis = show }
        if let episode = leads.episode { shown.episodeSynopsis = episode }
        return shown
    }

    private func episodeBlock(_ details: MovieDetails) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let synopsis = details.episodeSynopsis, !synopsis.isEmpty {
                Text(synopsis).font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if details.synopsis != nil {
                Text("About the show").font(.callout.weight(.medium)).padding(.top, 4)
            }
        }
    }

    /// Under the details, "More details…" alone (the user's request, 2026-11-29). It was "Details
    /// from TVmaze", a gray "Open page" and Refresh. Where the details came from is in the
    /// link's tooltip; details are still asked for again by themselves as they age.
    private func attribution(_ details: MovieDetails) -> some View {
        MoreDetailsLink(details: details, found: leads?.for == details ? leads?.link : nil)
            .font(.caption)
    }

    /// An episode's Play button and marks go under its name, above the show's poster and the
    /// facts beside it; a film's go under the genres. Until the details come in, an episode is
    /// laid out as a film.
    private var playAboveFacts: Bool { details?.isEpisode == true }

    /// The review scores, a row of their own under the Play button and the marks (`RatingBadges`;
    /// until after 1.1.8 they were beside the year and genres, or under them).
    @ViewBuilder private var ratingsRow: some View {
        if let ratings = details?.ratings, !ratings.isEmpty { RatingBadges(ratings: ratings) }
    }

    /// Marks under the title, drawn like Netflix's (`FeatureBadgeRow`): the age rating in a
    /// gray box (it was in the line under the title, "1h 0m · TV-MA · AMC", until 2026-12-12),
    /// then what the file holds, "4K", "Dolby Vision", "5.1"... (`FeatureBadge`). The captions
    /// mark is left out with "I don't care about subtitles" on, as the captions line is.
    @ViewBuilder private var featureBadges: some View {
        let rating = details?.certificate.flatMap { $0.isEmpty ? nil : FeatureBadge(text: $0, help: "Rated \($0)", look: .filled) }
        // The captions mark gets a green checkmark for subtitles that installed themselves, as
        // the "Installed automatically" pill on the captions line says.
        let byThemselves = downloadedSubtitle.map { online.installedByItself($0) } ?? false
        let badges = [rating].compactMap { $0 }
            + (info?.featureBadges(subtitles: hideNotices ? 0 : captionChoices.count, subtitlesInstalledByThemselves: byThemselves) ?? [])
        if !badges.isEmpty { FeatureBadgeRow(badges: badges) }
    }

    /// A big Play button under the title, like a streaming service's (the user's request,
    /// 2026-12-12, reversing their earlier "no Play here"). "Resume" for a video started
    /// before, which goes on where it was left; for the video playing, Pause and Resume.
    private func playButton(_ item: MediaItem) -> some View {
        let isCurrent = player.nowPlaying?.url == item.url
        let resume = isCurrent ? nil : library.resumePosition(for: item.url)
        let title = isCurrent ? (player.isPlaying ? "Pause" : "Resume") : (resume != nil ? "Resume" : "Play")
        let help = isCurrent ? (player.isPlaying ? "Pause the video" : "Go on playing")
            : resume.map { "Resume from \(formatTime($0))" } ?? "Play the video"
        return PlayPillButton(title: title, systemImage: isCurrent && player.isPlaying ? "pause.fill" : "play.fill") {
            if isCurrent {
                player.togglePause()
            } else {
                // In the playlist on show when the video is in it, else the first that has it,
                // so Next goes on through that list.
                let list = [library.selectedPlaylist].compactMap { $0 }.first { $0.items.contains { $0.url == item.url } }
                    ?? library.playlists.first { $0.items.contains { $0.url == item.url } }
                let entry = list?.items.first { $0.url == item.url } ?? item
                player.play(entry, queue: list?.items ?? [entry])
            }
        }
        // A file that couldn't be read (gone, or not a video) has nothing to play.
        .disabled(infoError != nil)
        .help(help)
    }

    /// Show in Finder; Play is the big button under the title (2026-12-12; until then playing
    /// was the row's and the bar's job alone, at the user's word).
    private func actions(_ item: MediaItem) -> some View {
        HStack {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Spacer()
        }
        .controlSize(.small)
        .padding(.top, 4)
    }

    // MARK: Loading

    /// `refresh` is the Refresh button: the services are asked again, and what was shown
    /// stays until they answer (and if they don't).
    private func load(_ item: MediaItem, refresh: Bool = false) async {
        if !refresh {
            details = nil; poster = nil; posterIsCapture = false; still = nil; stillLoadFailed = false; info = nil; infoError = nil; fileChoices = []
            takingFrame = false
            parsed = nil   // or the last video's name headed this one until its own was read
            captionsWantedUntil = .distantPast   // another video: its panel starts at rest
        }
        let title = await MetadataLookup.shared.title(for: item.url)
        guard isShowing(item) else { return }
        parsed = title
        looking = onlineDetails
        async let probe: Void = refresh ? () : loadInfo(item)
        if !refresh, let cached = await MetadataLookup.shared.cached(for: item.url) {
            guard isShowing(item) else { return }
            details = cached
            await loadImages(cached, item: item)
        }
        // Asked even with details on show from the cache: fresh ones come straight back from it,
        // and ones due again are looked up and take their place. Until 1.1.5 build 15 the panel
        // kept what the cache had, so details due again (a director's link added, say) never
        // reached it (the user's report, 2026-11-29: "the director name is not linked").
        if onlineDetails {
            let found = await MetadataLookup.shared.details(for: item.url, refresh: refresh, urgent: true)
            guard isShowing(item) else { return }
            if found != details, found != nil || !refresh {
                details = found
                if let found { await loadImages(found, item: item) }
            }
        }
        guard isShowing(item) else { return }
        looking = false
        // The file read first, so the frame is taken where the list's is, about 10% in. Twice
        // the list's size: the panel shows it up to about 390 points wide.
        await probe
        // Not for a sound file with no cover, which has no frame (`MediaInfo.hasPicture`); a
        // file that couldn't be read is still tried.
        if poster == nil, isShowing(item), info?.hasPicture != false {
            takingFrame = true
            let data = await Thumbnailer.shared.poster(for: item.url, duration: info?.duration ?? 0, width: 800)
            if isShowing(item) {
                takingFrame = false
                if poster == nil, let data { poster = NSImage(data: data); posterIsCapture = poster != nil }
            }
        }
        if isShowing(item) { showsFrame = frameWantsRoom }
    }

    private func loadInfo(_ item: MediaItem) async {
        do {
            let probed = try await MediaProbe.shared.probe(item.url)
            guard isShowing(item) else { return }
            let choices = await Self.subtitleChoices(for: current(item), info: probed)
            guard isShowing(item) else { return }
            // Together, so the captions line never says "No closed captions" in between.
            info = probed
            fileChoices = choices
        } catch {
            if isShowing(item) { infoError = error.localizedDescription }
        }
    }

    /// The video's subtitles listed again, after a file was attached or a folder allowed.
    private func relistSubtitles(_ item: MediaItem) {
        guard let info else { return }
        let shown = current(item)
        relisting?.cancel()
        relisting = Task { @MainActor in
            let choices = await Self.subtitleChoices(for: shown, info: info)
            if isShowing(shown), self.info == info { fileChoices = choices }
        }
    }

    /// The captions in the file and beside it, listed away from the main thread: the video's
    /// folder is read for subtitle files, and on the main thread a disk that had stopped
    /// answering (a NAS asleep) froze the window each time another video was picked (2026-12-04).
    private nonisolated static func subtitleChoices(for item: MediaItem, info: MediaInfo) async -> [SubtitleChoice] {
        await Task.detached(priority: .utility) { SubtitleChoice.available(for: item, info: info) }.value
    }

    private func loadImages(_ details: MovieDetails, item: MediaItem) async {
        if let url = details.posterURL, let data = await MetadataLookup.shared.artwork(url), let image = NSImage(data: data) {
            if isShowing(item) { poster = image; posterIsCapture = false; showsFrame = false }
        }
        if let url = details.episodeImageURL {
            if let data = await MetadataLookup.shared.artwork(url), let image = NSImage(data: data) {
                if isShowing(item) { still = image; showsFrame = false }
            } else if isShowing(item) {
                stillLoadFailed = true   // the poster takes the top again
            }
        }
    }
}

/// Whether the details panel shows a frame from a plain video, which wants a wider panel than
/// a film's or show's poster (the user's request, 2026-12-05). Read by `ContentView`.
struct DetailsShowsFrame: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// "More details…", blue and underlined like a web link (the user's requests, 2026-11-29): for
/// an episode its own Wikipedia article, else its page at TVmaze; for a film or show its
/// Wikipedia article, else its page where the details came from (`moreDetailsLink`). It was
/// a gray "Open page" ("IMDb page" for IMDb) to the details' source.
private struct MoreDetailsLink: View {
    let details: MovieDetails
    /// The page `MetadataLookup.moreDetails` found for these details, once it has.
    let found: URL?

    private var source: String {
        details.source == "Wikipedia" ? "Wikipedia and Wikidata" : details.source
    }

    var body: some View {
        // Until the page is found, the best known already: a film's own article (its `link` is
        // IMDb's), an episode's page, the details' page.
        if let link = found ?? details.wikipediaURL ?? (details.isEpisode ? details.episodeLink : nil) ?? details.link {
            Link(destination: link) {
                Text("More details\u{2026}")
                    .underline()
                    .foregroundColor(Color(nsColor: .linkColor))
            }
            .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
            .help("Opens \(Self.site(link)) in your browser. Details from \(source).")
        }
    }

    /// "Wikipedia", "TVmaze", "IMDb", or the site's address.
    static func site(_ url: URL) -> String {
        let host = url.host ?? ""
        if host.hasSuffix("wikipedia.org") { return "Wikipedia" }
        if host.hasSuffix("tvmaze.com") { return "TVmaze" }
        if host.hasSuffix("imdb.com") { return "IMDb" }
        return host.replacingOccurrences(of: "www.", with: "")
    }
}

/// Streams in a file and how each would be sent to the current output.
struct FileInfoSection: View {
    let item: MediaItem
    let info: MediaInfo?
    let error: String?
    /// The video's captions, as the panel found them.
    var choices: [SubtitleChoice] = []
    @EnvironmentObject private var player: PlaybackController
    @EnvironmentObject private var library: Library
    /// What the disk says about the file, asked once per video away from the main thread, the
    /// way `MediaRow` asks whether its file is there. Asked as the section drew, it was asked
    /// again on every change to the library (the playing video's place is saved every five
    /// seconds), and a disk that had stopped answering froze the window (2026-12-04).
    @State private var disk: DiskFacts?

    private struct DiskFacts {
        let url: URL
        let exists: Bool
        let size: Int?
        let added: Date?
    }

    /// The facts for the video shown; none while they are being asked for.
    private var facts: DiskFacts? { disk?.url == item.url ? disk : nil }

    /// "1.42 GB", from the disk.
    private var size: String? {
        facts?.size.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
    }

    /// When the file arrived in its folder: "Nov 18, 2026 at 9:41 PM".
    private var added: String? {
        facts?.added?.formatted(date: .abbreviated, time: .shortened)
    }

    private nonisolated static func readDisk(_ url: URL) async -> DiskFacts {
        await Task.detached(priority: .utility) {
            DiskFacts(url: url, exists: FileManager.default.fileExists(atPath: url.path),
                      size: (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
                      added: Library.dateAdded(url))
        }.value
    }

    /// How far it has been watched, as the list's bar shows it.
    private var watchedText: String {
        if library.watched.contains(item.url.path) { return "Finished" }
        guard let p = library.progress[item.url.path] else { return "Not yet" }
        return "\(formatTime(p.position)) of \(formatTime(p.duration)) (\(Int((p.fraction * 100).rounded()))%)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("File").font(.headline)
            Text(item.url.lastPathComponent)
                .font(.callout)
                .textSelection(.enabled)
                .lineLimit(2)
            Text(item.url.deletingLastPathComponent().path)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(2)
            if let info {
                row("Duration", formatTime(info.duration))
                row("Watched", watchedText)
                if let size { row("Size", size) }
                if let added { row("Added", added) }
                row("Container", MediaInfo.containerName(formatName: info.formatName, file: item.url))
                if let br = info.bitRate { row("Bit rate", String(format: "%.1f Mbps", Double(br) / 1_000_000)) }
                if let v = info.video { row("Video", videoLine(v)) }
                row(info.audio.count == 1 ? "Audio" : "Audio tracks", info.audio.isEmpty ? "None" : info.audio.map(\.label).joined(separator: "\n"))
                // Subtitles have their own section at the foot of the panel.
                // The heading naming the device ("On This Mac") was taken out at the user's
                // word, 2026-11-21; its line is kept blank, to set the notes apart from the rows.
                Text(" ").font(.callout.weight(.medium)).padding(.top, 4).accessibilityHidden(true)
                ForEach(planNotes(info), id: \.self) { note in
                    Text(note).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            } else if facts?.exists == false {
                // Before the probe's own words: for a file that is gone ffprobe fails at once,
                // and its raw message stood here instead of this line.
                Text("The file couldn't be found. It may have been moved or deleted.").font(.callout).foregroundStyle(.secondary)
            } else if let error {
                Text(error).font(.callout).foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: item.url) {
            let read = await Self.readDisk(item.url)
            if !Task.isCancelled { disk = read }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name).font(.callout.weight(.medium)).frame(width: 90, alignment: .leading)
            Text(value).font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }

    /// "HEVC Main 10, 3840 x 2160, 23.976 fps, HDR10".
    private func videoLine(_ v: MediaInfo.Video) -> String {
        var video = "\(Codecs.videoName(v.codec))\(v.profile.map { " \($0)" } ?? ""), \(v.width) x \(v.height)"
        if v.fps > 0 { video += String(format: ", %.5g fps", v.fps) }
        if let hdr = v.hdrName { video += ", \(hdr)" } else if v.bitDepth > 8 { video += ", \(v.bitDepth)-bit" }
        return video
    }

    private func planNotes(_ info: MediaInfo) -> [String] {
        let settings = player.encoderSettings(for: item)
        let profile = player.deviceProfile(settings)
        let audio = PlaybackController.preferredAudio(info)
        let sub = PlaybackController.openingSubtitle(choices, audio: audio, added: item.extraSubtitles,
                                                     pick: library.subtitlePick(for: item.url))
        return StreamPlanner.plan(info: info, file: item.url, profile: profile, settings: settings,
                                  audioIndex: audio?.index, subtitle: sub,
                                  subtitleIsText: sub.map { $0.isPicture && PictureSubtitleOCR.supports($0, media: item.url) } ?? false,
                                  options: player.options).notes
    }
}

/// The foot of the panel, in its own tint so it stands out: which closed captions the video
/// has (with the crossed-out mark when none is in the Settings language), a menu to pick one
/// and a button to turn it on (or start the video with it), then "Find Subtitles Online…" —
/// one step: search, pick, it downloads and comes on — beside "Add Subtitle File…".
struct SubtitleSection: View {
    /// The library's copy of the video, which carries subtitle files attached later.
    let item: MediaItem
    let choices: [SubtitleChoice]
    /// The sound track the video would start with, which decides whether captions come on by
    /// themselves ("only when the sound isn't in my language").
    var audio: MediaInfo.Audio? = nil
    /// True while the file is still being read; a file that can't be read shows "None" rather than a spinner.
    let probing: Bool
    /// The Settings language when the video has no full captions in it.
    let missingLanguage: String?
    @Binding var searching: Bool
    @EnvironmentObject private var player: PlaybackController
    @EnvironmentObject private var library: Library
    /// What OpenSubtitles has for a video with no captions in the subtitle language, looked up
    /// by itself (the user's request, 2026-11-21).
    @ObservedObject private var online = OnlineSubtitleLookup.shared
    @AppStorage(Prefs.autoInstallSubtitles) private var autoInstall = true
    @AppStorage(Prefs.hideSubtitleNotices) private var hideNotices = false
    /// The menu's choice once the user has changed it; until then it mirrors what is on.
    @State private var pick: SubtitleChoice?
    @State private var userPicked = false

    private var current: MediaItem { item }
    private var isPlaying: Bool { player.nowPlaying?.url == item.url }
    /// What is on now, or for a video that isn't playing, what would come on when it is.
    private var active: SubtitleChoice? {
        if isPlaying { return player.subtitle }
        // By the sound track it would start with. With none given, every video's sound
        // counted as foreign, and the panel said captions would come on for films in the
        // Settings language, where they don't.
        return PlaybackController.openingSubtitle(choices, audio: audio, added: item.extraSubtitles,
                                                  pick: library.subtitlePick(for: item.url))
    }
    private var shown: SubtitleChoice? { userPicked ? pick : active }

    /// Each button at its full width: offered the space left over, the first one was cut to
    /// "Find Subtitles Onli…" though the row had room (the user's report, 2026-11-21).
    @ViewBuilder private var waysToGetCaptions: some View {
        Button("Find Subtitles Online…") { findOnline() }
            .buttonStyle(.borderedProminent)
            .fixedSize()
            .help("Searches OpenSubtitles for this video; pick a result and it downloads and comes on")
        Button("Add Subtitle File…") { player.chooseSubtitleFile(for: current) }
            .fixedSize()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let checking = probing && !isPlaying
            HStack(spacing: 8) {
                if checking {
                    ProgressView().controlSize(.mini).frame(width: 20, height: 20)
                } else {
                    // Crossed out only when the video has no captions at all.
                    CaptionsIcon(missing: choices.isEmpty, filled: true)
                }
                Text("Closed Captions").font(.headline)
            }
            if !checking {
                if choices.isEmpty {
                    Text("Find them online or add a subtitle file.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(SubtitleChoice.languageSummary(choices))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    if let missingLanguage {
                        HStack(spacing: 6) {
                            if !(isPlaying && player.subtitle != nil) { NoCaptionsIcon(size: 14) }
                            Text("None in \(Lang.name(missingLanguage) ?? missingLanguage).")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    // A choice only when there is something to choose.
                    HStack(spacing: 8) {
                        trackMenu
                        Button(buttonTitle) { apply() }
                            .help(isPlaying
                                  ? (player.subtitle == nil ? "Turns the chosen captions on" : "Turns the captions off")
                                  : "Plays this video with the chosen captions")
                            .fixedSize()
                        // For a subtitle file added to the video (from OpenSubtitles or the
                        // disk) that isn't in sync: off alone left it attached for good.
                        if case .external(let file, _)? = shown, player.removableSubtitles(for: current).contains(file) {
                            Button("Remove") {
                                player.removeSubtitleFile(file, from: current)
                                userPicked = false
                            }
                            .fixedSize()
                            .help("Takes this subtitle file off the video, for one that isn't in sync. The file stays on your Mac.")
                        }
                    }
                    .controlSize(.small)
                }
            }
            if !checking { onlineFinding }
            // Ways to get captions, only when the video has none (the track menu offers them otherwise).
            if !checking, choices.isEmpty {
                // Side by side when they fit, else one under the other: together they are wider
                // than the narrow panel, and side by side they pushed it past the window's edge
                // (2026-12-05).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        waysToGetCaptions
                        Spacer(minLength: 0)
                    }
                    VStack(alignment: .leading, spacing: 6) { waysToGetCaptions }
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 1))
        .task(id: lookupKey) {
            guard let language = missingLanguage, !probing else { return }
            // While it plays, its list is only known once the player has read the file.
            if isPlaying, player.info == nil { return }
            // A moment first, so arrowing down the list doesn't search for every row passed.
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            // With the player, a match that should be in sync is installed by itself.
            await online.look(for: current, language: language, player: player)
        }
        .onChange(of: item.url) { _ in userPicked = false }
        // A choice made while the video wasn't playing was for starting it from here. Started
        // some other way (a double-click), it plays with its own captions, and the menu said
        // "Off" beside a button reading "Turn Off".
        .onChange(of: isPlaying) { _ in userPicked = false }
        .onChange(of: choices) { now in
            // A track that is no longer there (the video changed) can't stay picked.
            if userPicked, let pick, !now.contains(pick) { userPicked = false }
        }
    }

    /// With the setting in it, so turning "Automatically install subtitles" on installs what was found.
    private var lookupKey: String { "\(item.url.path)|\(missingLanguage ?? "")|\(probing)|\(player.info == nil)|\(autoInstall)" }

    private var onlineState: OnlineSubtitleLookup.State? {
        guard let language = missingLanguage, !probing else { return nil }
        return online.state(for: item.url, language: language)
    }

    /// The line about the lookup while it runs, or when it found nothing.
    @ViewBuilder private var onlineFinding: some View {
        if let state = onlineState {
            switch state {
            case .looking:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Looking on OpenSubtitles…").font(.callout).foregroundStyle(.secondary)
                }
            case .nothing:
                Text("None on OpenSubtitles either.").font(.caption).foregroundStyle(.secondary)
            case .found, .downloading, .failed, .used:
                // Found: the card above this section offers it.
                EmptyView()
            }
        }
    }

    private var trackMenu: some View {
        Menu {
            Button { choose(nil) } label: {
                if shown == nil { Label("Off", systemImage: "checkmark") } else { Text("Off") }
            }
            if !choices.isEmpty { Divider() }
            ForEach(choices) { choice in
                Button { choose(choice) } label: {
                    if choice == shown { Label(choice.label, systemImage: "checkmark") } else { Text(choice.label) }
                }
            }
            Divider()
            if missingLanguage != nil { FoundSubtitleMenuItem(item: current) }
            Button("Find Subtitles Online…") { findOnline() }
            Button("Add Subtitle File…") { player.chooseSubtitleFile(for: current) }
            RemoveSubtitleMenu(item: current)
            SubtitleEncodingMenu(player: player, item: current, choice: shown)
            Divider()
            // Grayed out where it does nothing, as in the other subtitle menus (2026-12-04).
            Toggle("Install Automatically", isOn: $autoInstall)
                .disabled(hideNotices || !OpenSubtitlesClient.hasKey)
        } label: {
            Text(shown?.label ?? "Off").lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("Closed captions for this video")
    }

    private var buttonTitle: String {
        guard isPlaying else { return "Play" }
        return player.subtitle == nil ? "Turn On" : "Turn Off"
    }

    /// While the video plays a choice applies at once; otherwise it waits for Play.
    private func choose(_ choice: SubtitleChoice?) {
        pick = choice
        userPicked = true
        if isPlaying {
            player.selectSubtitle(choice)
            userPicked = false
        }
    }

    /// The track "Turn On" picks when nothing is on: the last choice, else a full track in the
    /// Settings language, else the first one.
    private var trackToTurnOn: SubtitleChoice? {
        if let pick, choices.contains(pick) { return pick }
        let language = Prefs.string(Prefs.subtitleLanguage)
        return choices.first { Lang.matches($0.language, language) && !$0.isForced } ?? choices.first
    }

    private func findOnline() { searching = true }

    /// Toggles the playing video's captions, or starts this video with the chosen ones.
    private func apply() {
        if isPlaying {
            player.selectSubtitle(player.subtitle == nil ? trackToTurnOn : nil)
        } else {
            // The row of the playlist on screen when it has the file, else the first playlist's:
            // a file in two playlists has a row in each, and playing the other one's went on
            // through that playlist and left the row on screen without its speaker.
            let has: (Playlist) -> Bool = { $0.items.contains { $0.url == item.url } }
            let home = library.selectedPlaylist.flatMap { has($0) ? $0 : nil } ?? library.playlists.first(where: has)
            let row = home?.items.first { $0.url == item.url } ?? current
            let start: PlaybackController.SubtitleStart = userPicked ? (pick.map { .use($0) } ?? .off) : .automatic
            player.play(row, queue: home?.items ?? [row], subtitle: start)
        }
        userPicked = false
    }
}
