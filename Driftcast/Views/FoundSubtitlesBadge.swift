import SwiftUI

/// A green mark beside "No closed captions" when OpenSubtitles has subtitles for the video
/// (`OnlineSubtitleLookup`), with a bubble that offers them. The bubble opens by itself the
/// first time they are found for a video, and again whenever the mark is clicked (the user's
/// request, 2026-11-21). Nothing shows when Settings say "I don't care about subtitles".
/// A match that is being installed by itself ("Automatically install subtitles") isn't offered:
/// "Installing automatically…" stands in its place until it is on the video.
struct FoundSubtitlesBadge: View {
    let item: MediaItem
    let language: String
    /// Whether this mark may open the bubble by itself. Only one place does, once a video: the
    /// video window for the video playing, the details panel for one only selected.
    var announces = true
    /// In the video window's captions bar the words say what was found, "Found English
    /// subtitles", and an exact or same-release match has an "Add now" button beside the pill
    /// that adds it at once, as the details panel's does (the user's request, 2026-12-02; from
    /// 2026-11-28 the pill read "…, add now" and its own click added it). The pill opens the
    /// bubble, which says how near the match is (close matches were given the one click too on
    /// 2026-11-28, then taken back at the user's word the same evening).
    var inPlayer = false
    /// Without the checkmark when the stars are there, for the details panel's narrow line: with
    /// both stars and "Add now" beside it, the pill was too wide for the panel (2026-11-29).
    var compact = false
    /// The full search; the window it opens over depends on where the mark is.
    var seeAll: () -> Void

    @ObservedObject private var online = OnlineSubtitleLookup.shared
    @EnvironmentObject private var player: PlaybackController
    @AppStorage(Prefs.hideSubtitleNotices) private var hideNotices = false
    // Read so the pill comes back at once when the setting is turned off.
    @AppStorage(Prefs.autoInstallSubtitles) private var autoInstall = true
    @State private var open = false
    @State private var error: String?

    private var best: OpenSubtitlesClient.Result? { online.offer(for: item.url, language: language) }
    private var adding: Bool {
        if case .downloading = online.state(for: item.url, language: language) { return true } else { return false }
    }

    /// In the player: "Found English subtitles" for an exact or same-release match, with an
    /// "Add now" button beside the pill (the user's request, 2026-12-02; until then the words
    /// ended in ", add now" and the pill's own click added them). A close match says it isn't
    /// exact but should work (the user's wording, 2026-12-02): it is for another release of the
    /// film, and its click opens the bubble. The color, and the stars for an exact one, say how
    /// good it is, and the bubble says how near it is.
    private func words(_ match: OnlineSubtitleLookup.Match) -> String {
        guard inPlayer else { return match.found }
        let subtitles = Lang.name(language).map { "\($0) subtitles" } ?? "subtitles"
        if adding { return "Adding \(subtitles)\u{2026}" }
        if match.inSync { return "Found \(subtitles)" }
        // Only close matches are left: one for the same title only gets no pill (isOffered).
        return "Found \(subtitles), not exact but should work"
    }

    var body: some View {
        if !hideNotices, online.installsByItself(item.url, language: language) {
            AutoInstalledPill(installing: true)
        } else if !hideNotices, let best {
            let match = OnlineSubtitleLookup.Match(best)
            // Exact and same-release (the green ones) get "Add now" beside the pill in the
            // player, as the details panel has; the pill itself opens the bubble, as for any match.
            let addButton = inPlayer && match.inSync
            HStack(spacing: 6) {
                pill(match)
                if addButton {
                    Button("Add now") { add() }
                        .buttonStyle(.borderedProminent)
                        .tint(match.color)
                        .controlSize(.small)
                        .disabled(adding)
                        .fixedSize()
                        .help("Downloads them from OpenSubtitles and adds them to the video. \(OnlineSubtitleLookup.describe(best))")
                }
            }
            // A second popover on a view of its own: two on one view don't both work.
            .background(Color.clear.popover(isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } }),
                                            arrowEdge: .bottom) { AddFailedNote(error: error ?? "") })
            .onAppear {
                // Not for a match that installs by itself: shown only because its download
                // failed, it is tried again, and a bubble asking about it was the "match found,
                // add it?" message the user didn't want with automatic installing (2026-12-02).
                guard announces, !(autoInstall && match.inSync),
                      online.firstAnnouncement(for: item.url, language: language) else { return }
                // After the window has settled, or the bubble points at where the mark was.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { open = true }
            }
        }
    }

    /// The mark with words, in a pill, opening the bubble: what was found and how good a match it is.
    private func pill(_ match: OnlineSubtitleLookup.Match) -> some View {
        Button { open.toggle() } label: {
            // An exact match has a gold star on each side of its words.
            HStack(spacing: 4) {
                if !(compact && match == .exact) { Image(systemName: "checkmark.bubble.fill") }
                if match == .exact { GoldStar() }
                Text(words(match))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                if match == .exact { GoldStar() }
            }
            .foregroundStyle(match.color)
            .padding(.horizontal, compact ? 5 : 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(match.color.opacity(0.16)))
            .overlay(Capsule().strokeBorder(match.color.opacity(0.45), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(adding)
        .help("Click to add them, or see everything OpenSubtitles has for this video")
        .accessibilityLabel(words(match))
        .popover(isPresented: $open, arrowEdge: .bottom) {
            FoundSubtitlesBubble(item: item, language: language, close: { open = false },
                                 seeAll: { open = false; seeAll() })
                .environmentObject(player)
        }
    }

    private func add() {
        error = nil
        let video = item
        Task {
            if let failure = await online.addFound(to: video, language: language, player: player) {
                error = failure.localizedDescription
            }
        }
    }
}

/// Why a one-click add didn't work, in a small popover by the button that was clicked.
struct AddFailedNote: View {
    let error: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("The subtitles couldn't be added.").font(.headline)
            Text(error).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
    }
}

/// "Installed automatically" in a green pill, where the found pill was, for subtitles from
/// OpenSubtitles that were added to the video by themselves; "Installing automatically…" while
/// they download (the user's wording, 2026-12-01). Green, as a match that should be in sync is.
struct AutoInstalledPill: View {
    var installing = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: installing ? "arrow.down.circle.fill" : "checkmark.circle.fill")
            Text(installing ? "Installing automatically\u{2026}" : "Installed automatically")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(.green)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.green.opacity(0.16)))
        .overlay(Capsule().strokeBorder(Color.green.opacity(0.45), lineWidth: 1))
        .help(installing ? "Downloading subtitles made for this video from OpenSubtitles"
                         : "Found on OpenSubtitles, made for this video, and added by themselves. Turn this off in Settings > Subtitles.")
        .accessibilityElement(children: .combine)
    }
}

/// A gold star with an orange edge, drawn to look like the star emoji, which this Mac app
/// can't count on (an emoji shows as a box where the font lacks it). Around "Exact match found"
/// in the pill (the user's request, 2026-11-28).
struct GoldStar: View {
    var body: some View {
        Image(systemName: "star.fill")
            .foregroundStyle(Color(red: 1.0, green: 0.80, blue: 0.10))
            .overlay(Image(systemName: "star").foregroundStyle(Color(red: 0.85, green: 0.45, blue: 0.0)))
            .font(.caption2.weight(.semibold))
            .accessibilityHidden(true)
    }
}

/// What the bubble says. An exact match (made from this very file) is simply offered; any
/// other says how near it is, and the full search is a click away. The same words make the
/// details panel's card (`inCard`), which has no Not Now and doesn't take the Return key.
struct FoundSubtitlesBubble: View {
    let item: MediaItem
    let language: String
    var close: () -> Void = {}
    var seeAll: () -> Void
    var inCard = false

    @ObservedObject private var online = OnlineSubtitleLookup.shared
    @EnvironmentObject private var player: PlaybackController
    @State private var error: String?

    private var state: OnlineSubtitleLookup.State? { online.state(for: item.url, language: language) }
    private var best: OpenSubtitlesClient.Result? { online.offer(for: item.url, language: language) }
    private var downloading: Bool { if case .downloading = state { return true } else { return false } }
    /// "movie" or "show", as the user put it.
    private var kind: String { MediaTitle.parse(fileName: item.baseName).isEpisode ? "show" : "movie" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.bubble.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(best.map { OnlineSubtitleLookup.Match($0).color } ?? .green)
                VStack(alignment: .leading, spacing: 4) {
                    if let best { MatchTagView(match: OnlineSubtitleLookup.Match(best)) }
                    if let best, best.hashMatch {
                        Text("Found subtitles for this \(kind).").font(.headline)
                        Text("Would you like to add them?").font(.callout)
                    } else {
                        Text("Found \(Lang.name(language) ?? language) subtitles for this \(kind) online.")
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        if let best {
                            Text(OnlineSubtitleLookup.describe(best))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Button(downloading ? "Adding…" : "Add Them") { add() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(inCard ? nil : .defaultAction)
                    .disabled(best == nil || downloading)
                    .help("Downloads them from OpenSubtitles and adds them to the video")
                if !inCard { Button("Not Now") { close() } }
                Spacer(minLength: 12)
                Button { seeAll() } label: {
                    Text("See all on OpenSubtitles…")
                        .underline()
                        .foregroundStyle(Color(nsColor: .linkColor))
                }
                .buttonStyle(.plain)
                .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
            }
            .controlSize(.small)
            if let error {
                Text(error).font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(inCard ? 0 : 16)
        .frame(width: inCard ? nil : 380, alignment: .leading)
    }

    private func add() {
        error = nil
        let video = item
        Task {
            if let failure = await online.addFound(to: video, language: language, player: player) {
                error = failure.localizedDescription
            } else {
                close()
            }
        }
    }
}

extension OnlineSubtitleLookup {
    /// Downloads the found subtitle and adds it to the video, as Add Them and "Add now"
    /// do. The error when the download failed; nil when it was added (or there was nothing to add).
    func addFound(to video: MediaItem, language: String, player: PlaybackController) async -> Error? {
        let (file, failure) = await download(for: video, language: language)
        if let file { player.addSubtitleFile(file, to: video) }
        return failure
    }
}

/// The button at the end of the details panel's captions line for a video with no captions in
/// the subtitle language. When OpenSubtitles has an exact match for the file (made from this
/// very file), it is "Add now" ("Add match now!" until the line proved too wide for the
/// panel), which downloads it and adds it in one click, with no bubble (the user's request
/// and wording, 2026-11-28 and 29); since 2026-12-01 a same-release match ("MATCH Found
/// online") has it too, in place of "Show". Otherwise it is "Show", which scrolls to the
/// captions section: a close match stays a choice made in the bubble, since it may be out of
/// sync (close matches had the button for a few minutes on 2026-11-28; the user took it back).
struct CaptionsLineButton: View {
    let item: MediaItem
    let language: String
    var show: () -> Void

    @ObservedObject private var online = OnlineSubtitleLookup.shared
    @EnvironmentObject private var player: PlaybackController
    @AppStorage(Prefs.hideSubtitleNotices) private var hideNotices = false
    @State private var error: String?

    private var state: OnlineSubtitleLookup.State? { online.state(for: item.url, language: language) }
    private var found: OpenSubtitlesClient.Result? {
        guard !hideNotices, let best = online.offer(for: item.url, language: language),
              OnlineSubtitleLookup.Match(best).inSync else { return nil }
        return best
    }
    private var adding: Bool { if case .downloading = state { return true } else { return false } }

    var body: some View {
        if let found {
            // "Add now", not "Add match now!": the longer words made the line wider than the
            // details panel (the user's choice, 2026-11-29).
            // "Add now", without the "!" since 2026-12-01 (the user's wording).
            Button(adding ? "Adding\u{2026}" : "Add now") { add() }
                .buttonStyle(.borderedProminent)
                .tint(OnlineSubtitleLookup.Match(found).color)
                .disabled(adding)
                .fixedSize()
                .help("Downloads them from OpenSubtitles and adds them to the video. \(OnlineSubtitleLookup.describe(found))")
                .popover(isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } }),
                         arrowEdge: .bottom) { AddFailedNote(error: error ?? "") }
        } else {
            Button("Show", action: show)
                .fixedSize()
        }
    }

    private func add() {
        error = nil
        let video = item
        Task {
            if let failure = await online.addFound(to: video, language: language, player: player) {
                error = failure.localizedDescription
            }
        }
    }
}

extension OnlineSubtitleLookup.Match {
    /// Green when it should be in sync, blue when likely, orange when it may well not be.
    var color: Color {
        switch self {
        case .exact, .sameRelease: return .green
        case .close: return .blue
        case .titleOnly: return .orange
        }
    }
}

/// The match's tag in the bubble, in the style of the search window's EXACT, MATCH and CLOSE.
struct MatchTagView: View {
    let match: OnlineSubtitleLookup.Match

    var body: some View {
        Text(match.tag)
            .font(.caption2.weight(.bold))
            .foregroundStyle(match.color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(match.color.opacity(0.18)))
            .fixedSize()
    }
}

/// The details panel's card for subtitles found online: the bubble's words and buttons in a
/// box of their own, tinted by how good the match is, above the Closed Captions section, so
/// the offer stands apart from the video's own captions (the user's request, 2026-11-21).
struct OnlineSubtitlesCard: View {
    let item: MediaItem
    /// The subtitle language when the video has none in it; nil shows nothing.
    let language: String?
    var seeAll: () -> Void

    @ObservedObject private var online = OnlineSubtitleLookup.shared

    private var best: OpenSubtitlesClient.Result? { language.flatMap { online.offer(for: item.url, language: $0) } }

    var body: some View {
        if let language, let best {
            let color = OnlineSubtitleLookup.Match(best).color
            FoundSubtitlesBubble(item: item, language: language, seeAll: seeAll, inCard: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color.opacity(0.4), lineWidth: 1))
        }
    }
}
