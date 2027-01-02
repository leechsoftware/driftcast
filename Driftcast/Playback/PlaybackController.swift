import AppKit
import Combine
import MediaPlayer
import SwiftUI

enum PlaybackOutput: Hashable {
    case local
    case cast(CastDeviceInfo)
}

/// The values that change several times a second, kept apart so that only the timeline
/// redraws for them and not every view that looks at the player.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var position: Double = 0
    /// File-time range the device can seek within without restarting the converter.
    @Published var seekableRange: ClosedRange<Double> = 0...0
}

/// The app's single source of truth for what's playing and where.
///
/// Positions shown in the UI are always file positions. A converted (HLS) stream may start
/// part-way into the file after a seek past what's been converted, so device time is offset
/// by `StreamSession.offset`.
@MainActor
final class PlaybackController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case preparing(String)
        case buffering
        case playing
        case paused
        case failed(String)
    }

    let library: Library
    let localTarget = AVPlayerTarget()
    /// The silent picture in the video window while a TV plays the video.
    let mirror = CastingMirror()
    /// What the device was given to play, which the mirror plays too.
    private var streamURL: URL?

    let clock = PlaybackClock()
    var position: Double {
        get { clock.position }
        set { clock.position = newValue }
    }
    private var seekableRange: ClosedRange<Double> {
        get { clock.seekableRange }
        set { if clock.seekableRange != newValue { clock.seekableRange = newValue } }
    }

    @Published private(set) var output: PlaybackOutput = .local
    @Published private(set) var phase: Phase = .idle {
        didSet { if (phase == .paused) != (oldValue == .paused) { keepAwakeAsNeeded() } }
    }
    @Published private(set) var nowPlaying: MediaItem?
    @Published private(set) var info: MediaInfo?
    @Published private(set) var plan: StreamPlan?
    @Published private(set) var duration: Double = 0
    @Published private(set) var volume: Double = 1
    /// The device's own mute (a TV muted with its remote, this Mac's player muted from the
    /// bar), which the bar's speaker shows.
    @Published private(set) var deviceMuted = false
    /// The connection to the Chromecast dropped and is being remade; the bar says so.
    @Published private(set) var castReconnecting = false
    @Published private(set) var audioIndex: Int?
    @Published private(set) var subtitleChoices: [SubtitleChoice] = []
    @Published private(set) var subtitle: SubtitleChoice?
    @Published private(set) var options = PlaybackOptions()
    /// The screen (`screenKey`) whose saved audio adjustments `options` holds: they are kept
    /// for each screen and taken up when a video next loads there (2026-12-04).
    private var optionsKey: String?
    /// Set once an output is picked by hand, the remembered Chromecast is put back, or a video
    /// plays, so the Chromecast picked last time is only chosen again at the start (2026-12-04).
    private var outputSettled = false
    @Published private(set) var isAirPlaying = false
    /// Set when an AirPlay TV has connected but never asks this Mac for the video.
    @Published private(set) var airPlayProblem: String?
    /// The poster or a frame of what's playing, behind the watermark while casting.
    @Published private(set) var artwork: NSImage?
    /// Incremented when local playback starts so the UI opens the video window.
    @Published private(set) var videoWindowRequest = 0 {
        didSet { videoWindowShut = false }
    }
    /// The user closed the video window, and it hasn't been asked to open since. Read together
    /// with `videoWindowIsOpen` (the Window menu can open it too): a window asked for a moment
    /// ago may not be on the screen yet.
    private var videoWindowShut = false
    var isScrubbing = false
    /// Whether a Chromecast link that comes back starts the video again (`handle`).
    private var resumeOnReconnect = true
    /// What the TV's pause and seek panel shows for the video playing (`MediaItem.tvLines`).
    private var tvLines: (title: String, subtitle: String?)?
    /// Whether those lines were made for a film found online with its poster card on.
    private var tvLookedUp = false
    /// Set by the Subtitles menu or the bar's subtitle button to open the online search sheet.
    @Published var showSubtitleSearch = false
    /// The video whose Media Info sheet should be open (File menu and right-click menu).
    @Published var infoItem: MediaItem?
    @Published private(set) var queue: [MediaItem] = []
    @Published private(set) var queueIndex = 0

    private var castTarget: CastTarget?
    /// The subtitle size the output was last told about, so a change in Settings or the
    /// Subtitles menu is passed on once, as it happens.
    private var appliedSubtitleScale = SubtitleSize.current
    private var session: StreamSession?
    private var loadToken = 0
    /// The load under way. A newer one, Stop and a change of screen cancel it, so that what it
    /// was waiting for (ffmpeg reading the file, a lookup) ends now and not when it would have.
    private var loadTask: Task<Void, Never>?
    /// The video whose sound track and first subtitle haven't been chosen yet. A load started
    /// again before it got that far (a seek while the video was opening, a setting changed)
    /// still owes it; without this the video came up with the last video's choices.
    private var tracksOwed: MediaItem.ID?
    /// The video that hasn't yet been entered in the watched list or shown its poster card.
    /// Owed across a restarted load in the same way, and gone once the video has started, so
    /// that a seek or a change of track mid-film brings no second card.
    private var firstStartOwed: MediaItem.ID?
    /// The video window was closed while the video was still loading on this Mac: it comes up
    /// paused when it is ready, and the window isn't opened again for it.
    private var pauseWhenLoaded = false
    /// The current load opens no window: one loaded again while its window was closed, or whose
    /// window was closed while it loaded, on this Mac or casting (2026-12-04).
    private var windowStaysClosed = false
    /// When the device took the current load, on the uptime clock (which a change of the Mac's
    /// clock doesn't move): the device refusing the video soon after, sent untouched, has it
    /// tried again converted.
    private var loadedAt: TimeInterval?
    /// The screen the current load went to (`screenKey` then): a failure is kept for that
    /// screen, though AirPlay may have dropped by the time it is reported.
    private var loadScreen: String?
    /// The current load was asked to come up paused, so a converted retry does too.
    private var loadPaused = false
    /// A video being tried converted after the device refused it untouched (`Library.conversionKey`):
    /// converted for this try only, and kept in the library once it plays. When the converted
    /// try fails as well, converting didn't help and nothing is kept (2026-12-03).
    private var convertingOnTrial: String?
    /// A video marked watched or unwatched by hand while it plays. The mark is the last word:
    /// where the video had got to isn't saved over it five seconds later.
    private var progressSetByHand: URL?
    private var librarySync: AnyCancellable?
    private var lastProgressSave = Date.distantPast
    private var lastVolumeChange = Date.distantPast
    private var housekeeping: Timer?
    /// When the AirPlay device should have started fetching the current stream.
    private var airPlayExpectedSince: Date?
    private var syncWork: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    private var settingsWork: Task<Void, Never>?
    private var plannedSettings: EncoderSettings?
    /// Settings' text encoding for subtitles when the video was loaded.
    private var plannedEncoding = ""
    /// The subtitle a video starts with when the details panel picked one before pressing Play,
    /// and the video it was picked for (2026-12-04): Off picked for a video whose file turned out
    /// to be missing, so its tracks were never chosen, went on to the next video played.
    private var startSubtitle: (item: MediaItem.ID, start: SubtitleStart)?

    /// How a video's first subtitle is chosen: the language rules in Settings, none, or a track
    /// the user picked before playback started.
    enum SubtitleStart: Sendable {
        case automatic
        case off
        case use(SubtitleChoice)
    }

    init(library: Library) {
        self.library = library
        localTarget.onStatus = { [weak self] s in self?.handle(s, from: .local) }
        localTarget.onExternalChange = { [weak self] active in
            guard let self else { return }
            self.isAirPlaying = active
            self.keepAwakeAsNeeded()
            self.replanAfterScreenChange()
            self.airPlayExpectedSince = active ? Date() : nil
            self.airPlayProblem = nil
            // AirPlay ended (from the TV, say) and AVPlayer carries on here: with the video
            // window closed that would be sound from a video nobody can see. AirPlay can also
            // report a stop for a moment while connecting, so look again after a pause.
            if !active {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard let self, !self.localTarget.isExternal else { return }
                    self.pauseIfUnseen()
                }
            }
        }
        setupRemoteCommands()
        // Published as the list is about to change, with the list it changes to.
        librarySync = library.$playlists.sink { [weak self] playlists in self?.syncQueue(with: playlists) }
        housekeeping = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        }
    }

    /// Conversion settings changed in Settings: re-plan the current stream (debounced, since
    /// SwiftUI writes each keystroke of a text field).
    private func settingsChanged() {
        let scale = SubtitleSize.current
        if abs(scale - appliedSubtitleScale) > 0.001 {
            appliedSubtitleScale = scale
            target.setSubtitleScale(scale)
        }
        // Canceled first: a setting switched on and back off within the second left the reload
        // it had asked for to go ahead, for no change.
        settingsWork?.cancel()
        // Another text encoding counts when the subtitle that is on goes by the one in Settings.
        let encoding = Prefs.string(Prefs.subtitleEncoding)
        let rereads = encoding != plannedEncoding && nowPlaying.map { item in
            subtitle.map { $0.hasTextEncoding && library.subtitleEncoding(of: $0, for: item.url) == nil } ?? false
        } ?? false
        guard let planned = plannedSettings, EncoderSettings.current() != planned || rereads else { return }
        settingsWork = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled, let self, self.nowPlaying != nil else { return }
            self.reload()
        }
    }

    /// Keeps the Mac awake while a stream is being served to a device.
    private func setStreaming(_ on: Bool) {
        servingStream = on
        keepAwakeAsNeeded()
    }

    /// A video paused on this Mac itself needs nothing from it and lets it sleep: until 1.1.7
    /// one left paused (its window closed, say) kept the Mac awake until Stop or Quit. A TV
    /// paused on a stream from here still needs the Mac.
    private func keepAwakeAsNeeded() {
        let on = servingStream && !(phase == .paused && output == .local && !isAirPlaying)
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated], reason: "Streaming video to a device")
        } else if !on, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
    }
    private var servingStream = false

    private var target: PlaybackTarget {
        if case .cast = output, let c = castTarget { return c }
        return localTarget
    }

    var isPlaying: Bool { phase == .playing || phase == .buffering }
    var isBusy: Bool { if case .preparing = phase { return true }; return phase == .buffering }

    var outputName: String {
        switch output {
        case .local: return isAirPlaying ? "AirPlay" : "This Mac"
        case .cast(let d): return d.name
        }
    }

    /// The device a video is being sent to, when it isn't playing on this Mac.
    var remoteDeviceName: String? {
        guard nowPlaying != nil else { return nil }
        switch output {
        case .cast(let d): return d.name
        case .local: return isAirPlaying ? "AirPlay TV" : nil
        }
    }

    var outputSymbol: String {
        switch output {
        case .local: return isAirPlaying ? "airplayvideo" : "laptopcomputer"
        case .cast(let d): return d.symbol
        }
    }

    var statusText: String {
        if castReconnecting, case .cast(let d) = output { return "Reconnecting to \(d.name)…" }
        switch phase {
        // Under "Nothing playing", so it says what to do rather than the same again.
        case .idle: return nowPlaying == nil ? "Double-click a video to play it" : "Stopped"
        case .preparing(let s): return s
        case .buffering: return airPlayProblem == nil ? "Buffering on \(outputName)…" : "The TV can't reach this Mac"
        case .playing: return airPlayProblem == nil ? "Playing on \(outputName)" : "The TV can't reach this Mac"
        case .paused: return "Paused on \(outputName)"
        case .failed(let s): return s
        }
    }

    // MARK: Output selection

    /// `remember` is false when Driftcast picks the screen itself (the Chromecast from last time).
    func selectOutput(_ newOutput: PlaybackOutput, remember: Bool = true) {
        outputSettled = true
        if remember {
            if case .cast(let device) = newOutput {
                Prefs.defaults.set(device.id, forKey: Prefs.lastCastDevice)
            } else {
                Prefs.defaults.removeObject(forKey: Prefs.lastCastDevice)
            }
        }
        guard newOutput != output else {
            // The same TV chosen again after a failure: the video is tried again over the
            // connection there is, which is not closed and made afresh.
            if case .cast = output, case .failed = phase, let item = nowPlaying { start(item, at: position, fresh: false) }
            return
        }
        let resumeItem = nowPlaying
        let resumeAt = position
        // A paused video comes up paused on the new screen, which shows its window.
        let resumePaused = reloadState.paused
        loadToken += 1
        loadTask?.cancel()
        castReconnecting = false
        deviceMuted = false
        target.stop()
        teardownSession()
        if case .cast = output {
            castTarget?.disconnect()
            castTarget = nil
        }
        output = newOutput
        if case .cast(let device) = newOutput {
            let t = CastTarget(device: device)
            t.onStatus = { [weak self] s in self?.handle(s, from: newOutput) }
            castTarget = t
        }
        if let item = resumeItem {
            start(item, at: resumeAt, fresh: false, paused: resumePaused)
        } else {
            phase = .idle
        }
    }

    /// Picks the Chromecast used last time once the search finds it (2026-12-04), so Driftcast
    /// starts on the screen it was left on. Only before anything has played or another output
    /// was picked: a TV turned on later doesn't take over. Choosing it doesn't wake the TV; the
    /// connection is made when something plays.
    func restoreRememberedOutput(from devices: [CastDeviceInfo]) {
        guard !outputSettled, output == .local, !isAirPlaying, nowPlaying == nil,
              let id = Prefs.defaults.string(forKey: Prefs.lastCastDevice),
              let device = devices.first(where: { $0.id == id }) else { return }
        selectOutput(.cast(device), remember: false)
    }

    /// "This Mac" in the output menus. While an AirPlay TV shows the video the output is this
    /// Mac's player already, so until 1.1.7 build 24 the choice did nothing at all. macOS
    /// gives an app no way of its own to take a video off an AirPlay device: the system's
    /// list of devices does it, where this Mac is one of them, so that list is opened. (Not
    /// allowing the player external playback was the other candidate; it can leave the sound
    /// on the TV, and wasn't tried on one.) Not tried on a TV.
    func selectThisMac() {
        if output == .local, isAirPlaying { Self.showAirPlayList?() } else { selectOutput(.local) }
    }

    /// Ends the Chromecast session (closes the player on the TV) and returns to this Mac.
    func disconnectCast() {
        stop()
        selectOutput(.local)
    }

    // MARK: Starting playback

    func play(_ item: MediaItem, queue items: [MediaItem], fromBeginning: Bool = false, subtitle: SubtitleStart = .automatic) {
        queue = items
        queueIndex = items.firstIndex { $0.id == item.id } ?? 0
        if fromBeginning {
            library.clearProgress(item.url)
            // The video playing, started over: where it had got to isn't saved back as the
            // place to resume from (a place under ten seconds is never saved).
            if nowPlaying?.url == item.url { position = 0 }
        }
        startSubtitle = (item.id, subtitle)
        infoItem = item
        start(item, at: fromBeginning ? 0 : resumePoint(for: item), fresh: true)
    }

    /// Always where it was left off, since 2026-12-02: the "Resume videos where you left off"
    /// switch was taken out at the user's word (Play from Beginning starts one at 0).
    private func resumePoint(for item: MediaItem) -> Double {
        library.resumePosition(for: item.url) ?? 0
    }

    /// `fresh` is a video picked or reached in the playlist, not one loaded again after a seek
    /// or a change of track or screen. `paused` loads it without playing (a video that was
    /// paused, loaded again). `windowClosed` opens no window for it, and on this Mac it comes up
    /// paused (see `restart`).
    private func start(_ item: MediaItem, at time: Double, fresh: Bool, paused: Bool = false, windowClosed: Bool = false) {
        saveProgress(force: true)
        // Once something plays, the Chromecast from last time no longer takes over by itself.
        outputSettled = true
        // The details panel follows playback unless another video was picked out in the list.
        if infoItem == nil || infoItem?.id == nowPlaying?.id { infoItem = item }
        forgetSkips()
        if fresh {
            isScrubbing = false   // a drag the last video's end cut off (see `finishStop`)
            tracksOwed = item.id
            firstStartOwed = item.id
            progressSetByHand = nil
        }
        castReconnecting = false
        loadPaused = paused
        windowStaysClosed = windowClosed
        // A video on this Mac with no window to show it waits paused (the user's rule, 2026-11-29).
        pauseWhenLoaded = windowClosed && output == .local && !isAirPlaying
        loadToken += 1
        let token = loadToken
        loadTask?.cancel()
        // Now, not when the load gets going on a later turn (2026-12-04): a report the device sent
        // about the stream being replaced (a second report of the same failure, or "finished") is
        // then passed over by `handle`, as it is for the rest of the load. Taken as news of the
        // new load, a second failure undid the converted retry the first had started, and a late
        // "finished" after Next skipped a video. Whatever goes by the phase before (a retry's
        // `paused`) is read by the caller before this.
        phase = .preparing("Opening \(item.displayName)…")
        loadTask = Task { await prepareAndLoad(item, at: time, paused: paused, token: token) }
    }

    /// Loads the video playing again where it is: after a seek the stream it has can't make, a
    /// change of track, subtitle or setting, or a Chromecast that rejoined. It stays paused if it
    /// was paused, or was to come up paused, and a video window the user closed (the casting one
    /// too) stays closed (2026-12-04): each such load played a paused video again and opened its
    /// window, as when a subtitle installed by itself. A video that failed is tried afresh, playing.
    private func restart(_ item: MediaItem, at time: Double) {
        let again = reloadState
        start(item, at: time, fresh: false, paused: again.paused, windowClosed: again.windowClosed)
    }

    /// How the video playing comes back when it is loaded again (`restart`).
    private var reloadState: (paused: Bool, windowClosed: Bool) {
        switch phase {
        case .preparing: return (loadPaused, windowStaysClosed)
        case .playing, .buffering, .paused: return (phase == .paused, videoWindowShut && !Self.videoWindowIsOpen)
        case .idle, .failed: return (false, false)
        }
    }

    private func prepareAndLoad(_ item: MediaItem, at time: Double, paused: Bool, token: Int) async {
        teardownSession()
        if nowPlaying?.id != item.id {
            // Another video: the last one's length, tracks and artwork aren't shown under its
            // name while it opens, and its length can't be saved as this one's (which could
            // mark a video watched that had only just been opened).
            info = nil
            plan = nil
            duration = 0
            artwork = nil
            subtitleChoices = []
            subtitle = nil
            audioIndex = nil
        }
        nowPlaying = item
        tvLookedUp = false
        tvLines = item.tvLines(lookedUp: false)
        position = time
        seekableRange = time...time
        phase = .preparing("Opening \(item.displayName)…")
        var created: StreamSession?
        // Set once the device has been asked to play: a failure after that may be the device
        // not playing the file, which converting can fix.
        var loadSent = false
        loadedAt = nil
        loadScreen = screenKey
        // A converted try belongs to its video and screen; another load ends it unkept.
        if let trial = convertingOnTrial, trial != Library.conversionKey(item.url, screen: screenKey) { convertingOnTrial = nil }

        func stale() -> Bool {
            guard token != loadToken else { return false }
            if let created, created !== session {
                MediaServer.shared.unregister(created)
                created.stop()
            }
            return true
        }

        do {
            guard FFmpeg.isAvailable else { throw FFmpegError.notFound }
            // Asked away from the main thread, as the probe is: on a disk that has stopped
            // answering (a NAS gone to sleep) this line held the whole app, Stop included,
            // before the probe's own time limit could count.
            let exists = await Task.detached(priority: .userInitiated) { item.exists }.value
            if stale() { return }
            guard exists else { throw FFmpegError.failed("\(item.url.lastPathComponent) couldn't be found. It may have been moved or deleted.") }
            let info = try await MediaProbe.shared.probe(item.url)
            if stale() { return }
            self.info = info
            duration = info.duration
            if tracksOwed == item.id {
                // The video's folder is listed for subtitle files: off the main thread too.
                let choices = await Task.detached(priority: .userInitiated) { SubtitleChoice.available(for: item, info: info) }.value
                if stale() { return }
                subtitleChoices = choices
                audioIndex = Self.preferredAudio(info)?.index
                let audio = info.audio.first { $0.index == audioIndex }
                let automatic = Self.startingSubtitle(subtitleChoices, audio: audio, added: item.extraSubtitles)
                switch Self.subtitleStart(startSubtitle, for: item.id) {
                case .automatic:
                    // What was picked by hand for this video last time, else the rules.
                    subtitle = Self.openingSubtitle(subtitleChoices, audio: audio, added: item.extraSubtitles,
                                                    pick: library.subtitlePick(for: item.url))
                case .off:
                    subtitle = nil
                    library.rememberSubtitlePick(Library.subtitleOff, for: item.url)
                case .use(let choice):
                    subtitle = subtitleChoices.contains(choice) ? choice : automatic
                    if subtitleChoices.contains(choice) { library.rememberSubtitlePick(choice.id, for: item.url) }
                }
                startSubtitle = nil   // one video only; the next starts by the rules again
                tracksOwed = nil
                // The search made here as the video started ("Search OpenSubtitles when the video
                // has none in this language") was taken out at the user's word, 2026-12-01: the
                // lookup with "Automatically install subtitles" finds them without the wait.
            }

            plannedSettings = EncoderSettings.current()
            plannedEncoding = Prefs.string(Prefs.subtitleEncoding)
            let settings = encoderSettings(for: item)
            let profile = deviceProfile(settings)
            // Picture subtitles become text through OCR when possible (cached after the first run),
            // always since 2026-12-02: the Settings switch for it was taken out at the user's word,
            // since a subtitle OCR can't read is drawn into the picture by itself anyway.
            var cues: [SubtitleCue]?
            if let sub = subtitle, sub.isPicture, PictureSubtitleOCR.supports(sub, media: item.url) {
                phase = .preparing("Reading subtitles with OCR… (first time only)")
                do {
                    cues = try await PictureSubtitleOCR.shared.cues(
                        for: sub, media: item.url, info: info, preferredLanguage: Prefs.string(Prefs.subtitleLanguage),
                        progress: { [weak self] done, total in
                            Task { @MainActor in
                                guard let self, self.loadToken == token, total > 0, case .preparing = self.phase else { return }
                                self.phase = .preparing("Reading subtitles with OCR… \(done * 100 / total)%")
                            }
                        })
                } catch is CancellationError {
                } catch {
                    // Logged; the subtitle is then drawn into the picture instead, as one OCR
                    // can't handle (DVB, XSUB, other containers) always is.
                    ErrorLog.record("Subtitle OCR", item.url.lastPathComponent, error: error)
                }
                if stale() { return }
            }
            takeUpOptions(for: screenKey)
            var plan = StreamPlanner.plan(info: info, file: item.url, profile: profile, settings: settings,
                                          audioIndex: audioIndex, subtitle: subtitle, subtitleIsText: cues != nil,
                                          options: options)
            // The title card lives inside an HLS stream, so a file that could be played as it
            // is gets repackaged (copied, not converted) when the card is on.
            let cardWanted = Prefs.bool(Prefs.titleCard) && info.video != nil
            let isLocal = output == .local
            // So is a file with a title of its own (usually its release name): an AirPlay TV
            // reading the file itself could show that while seeking. The stream carries no title.
            let ownTitle = info.embeddedTitle.map { !$0.isEmpty && $0 != item.displayName } ?? false
            if (cardWanted || ownTitle), isLocal, plan.mode == .direct {
                plan.mode = .hls
                if !plan.notes.isEmpty { plan.notes[0] = "Repackaged for streaming, no quality loss" }
            }
            self.plan = plan
            // A stream is cut into pieces by time, and a file whose length can't be read has
            // none to plan.
            if plan.mode == .hls, info.duration <= 0 {
                throw FFmpegError.failed("Driftcast couldn't read how long \(item.url.lastPathComponent) is, so it can't be prepared for \(outputName). The file may be incomplete or damaged.")
            }

            if case .cast(let d) = output { phase = .preparing("Connecting to \(d.name)…") }
            let host = try await target.prepare()
            if stale() { return }

            if let text = plan.textSubtitle, cues == nil {
                phase = .preparing("Loading subtitles…")
                do {
                    cues = try await SubtitleLoader.shared.cues(for: text, media: item.url,
                                                                       encoding: library.subtitleEncoding(of: text, for: item.url))
                } catch is CancellationError {
                } catch {
                    // Logged, and shown as off: the menu otherwise went on saying a subtitle
                    // was on with nothing on the screen and nothing to say why.
                    let name: String
                    switch text {
                    case .embedded(let track): name = "track \(track.index)"
                    case .external(let url, _): name = url.lastPathComponent
                    }
                    ErrorLog.record("Subtitles", "\(name) for \(item.url.lastPathComponent)", error: error)
                    if token == loadToken { subtitle = nil }
                }
                if stale() { return }
            }

            var grid: SegmentGrid?
            if plan.mode == .hls {
                if let v = info.video, plan.isCopyingVideo {
                    phase = .preparing("Indexing keyframes…")
                    let keyframes = try await KeyframeIndex.shared.keyframes(for: item.url, streamIndex: v.index,
                                                                                   end: info.duration > 0 ? info.startTime + info.duration : nil)
                    if stale() { return }
                    grid = .keyframes(keyframes.map { $0 - info.startTime }, duration: info.duration)
                } else {
                    grid = .fixed(duration: info.duration)
                }
            }
            let session = StreamSession(plan: plan, source: item.url, duration: info.duration, grid: grid, cues: cues)
            created = session
            MediaServer.shared.register(session)
            setStreaming(true)

            // Film details and artwork for the card and the Chromecast's screen. They are cached
            // in most cases; a video played the moment it was added waits a few seconds for the
            // lookup its playlist row started, rather than showing a frame instead of the poster.
            var details = await MetadataLookup.shared.cached(for: item.url)
            // Stop pressed meanwhile: going on would write "Looking up details…" over the
            // stopped player, which then took neither Play nor Space.
            if stale() { return }
            if details == nil, MetadataLookup.isEnabled, cardWanted || !isLocal {
                phase = .preparing("Looking up details…")
                details = await MetadataLookup.shared.details(for: item.url, within: 6)
                if stale() { return }
            }
            // The year goes only when the poster card, which shows it, is on.
            tvLookedUp = details != nil && cardWanted
            tvLines = item.tvLines(lookedUp: tvLookedUp)

            // The card and the watched list are for a video starting, not for one loaded again
            // mid-film after a seek or a change of track or screen.
            let first = firstStartOwed == item.id
            var cardSize: CGSize?
            if cardWanted, first, isLocal, grid != nil, let size = plan.outputVideoSize, let v = info.video,
               !(v.isHDR && !plan.isTranscodingVideo) {   // an SDR card before HDR would make the TV switch modes twice
                cardSize = size
            }
            // The poster: the film's own when the lookup found one, else a frame of the video. It
            // is fetched alongside the rest of the load (2026-12-04), and waited for only by the
            // card, which is drawn with it, and a Chromecast, whose screen shows it from the start.
            // Every start waited for it, and a frame grab from a disk that stopped answering held
            // them all up; a grab now gives up after `Thumbnailer.grabTimeout`.
            let filmPoster = details?.posterURL
            let length = info.duration
            let hasPicture = info.hasPicture
            let posterGrab = Task { () -> Data? in
                if let filmPoster, let data = await MetadataLookup.shared.artwork(filmPoster, within: 4) { return data }
                // A sound file with no cover has no frame to take.
                guard hasPicture else { return nil }
                return await Thumbnailer.shared.poster(for: item.url, duration: length, forPlayback: true)
            }
            var artwork: Data?
            if cardSize != nil || !isLocal {
                artwork = await withTaskCancellationHandler { await posterGrab.value } onCancel: { posterGrab.cancel() }
                if stale() { return }
                self.artwork = artwork.flatMap { NSImage(data: $0) }
            } else {
                // Behind the watermark while AirPlay plays it, once it comes.
                Task { [weak self] in
                    guard let data = await posterGrab.value, let image = NSImage(data: data),
                          let self, self.nowPlaying?.id == item.id else { return }
                    self.artwork = image
                }
            }
            if let size = cardSize, let grid,
               let card = TitleCard.render(poster: artwork, title: item.displayName, details: details, size: size) {
                session.intro = StreamSession.Intro(card: card, size: size, atSegment: grid.index(at: time), hardware: settings.hardware,
                                                    format: TitleCard.Format(plan: plan))
            }

            if plan.mode == .hls {
                phase = .preparing(plan.isTranscodingVideo ? "Starting conversion…" : "Preparing stream…")
                try await session.start(at: time)
                if stale() { return }
            }
            self.session = session

            let path: String
            if plan.mode == .direct {
                path = session.directPath
            } else if isLocal {
                // AVPlayer takes the subtitles as an HLS rendition in the master playlist.
                path = cues != nil ? session.masterPath : session.streamPath
            } else {
                // The Cast player needs the codec attributes; subtitles go as a separate track.
                path = session.castPath
            }
            let url = try await MediaServer.shared.url(path: path, host: host)
            if stale() { return }
            streamURL = url
            var subtitleURL: URL?
            if cues != nil {
                subtitleURL = try isLocal ? url : await MediaServer.shared.url(path: session.subtitlePath, host: host)
            }
            // The Chromecast's own screen: the film's poster and name.
            var posterURL: URL?
            if !isLocal, let artwork {
                session.poster = artwork
                posterURL = try await MediaServer.shared.url(path: session.posterPath, host: host)
            }
            if stale() { return }
            let request = LoadRequest(
                url: url,
                contentType: plan.mode == .direct ? MediaServer.contentType(forExtension: item.url.pathExtension) : "application/x-mpegURL",
                isHLS: plan.mode == .hls,
                title: item.displayName,
                startTime: session.deviceStartTime(forFileTime: time),
                duration: info.duration,
                subtitleURL: subtitleURL,
                subtitleName: session.subtitleName,
                subtitleLanguage: session.subtitleLanguage,
                posterURL: posterURL,
                details: details,
                // A speaker has no screen for the poster: the sound starts at once.
                posterHoldSeconds: cardWanted && first && !isLocal && !plan.isAudioOnly ? TitleCard.seconds : 0,
                startPaused: paused || (pauseWhenLoaded && isLocal))

            phase = .preparing("Starting playback on \(outputName)…")
            if isLocal && isAirPlaying { airPlayExpectedSince = Date(); airPlayProblem = nil }
            loadSent = true
            try await target.load(request)
            if stale() { return }
            loadedAt = ProcessInfo.processInfo.systemUptime
            // Paused at once when loaded paused, not after the device's first report: a reload in
            // between (a subtitle installed by itself) took it for playing.
            phase = request.startPaused ? .paused : .buffering
            // A video picked or reached in the playlist, not one reloaded after a seek or a
            // change of screen.
            if first, Prefs.bool(Prefs.watchedList) {
                WatchedList.record(title: item.displayName, filename: item.url.lastPathComponent, path: item.url.path)
            }
            firstStartOwed = nil
            if pauseWhenLoaded, isLocal, !isAirPlaying {
                // Its window was closed while it loaded, or it was loaded again with its window
                // closed: it waits, paused, with no window.
                pauseWhenLoaded = false
                target.pause()
                phase = .paused
            } else if !windowStaysClosed {
                // Also while casting: the window then carries the "connected to" watermark.
                videoWindowRequest += 1
            }
            updateNowPlayingInfo()
        } catch {
            // A load that was overtaken or canceled still made a stream of its own: that is
            // stopped here, or its ffmpeg ran on with nothing left to end it. The one the
            // player now holds belongs to the load that overtook this one and is left alone.
            let stale = token != loadToken || error is CancellationError
            if let created, !stale || created !== session { MediaServer.shared.unregister(created); created.stop() }
            if stale { return }
            if session === created { session = nil }
            streamURL = nil   // the stream is gone; the mirror has nothing to follow
            castReconnecting = false
            // Nothing is being served any more: the Mac may sleep again.
            if session == nil { setStreaming(false) }
            // Failed before the device was asked: it still has the last video (this load took
            // that one's stream away at its start), which would play on from what it had
            // read, with the bar showing this video's error and nothing to pause it with.
            if !loadSent { target.stop() }
            ErrorLog.record("Playback", "\(item.url.lastPathComponent) on \(outputName)", error: error)
            // The device was asked and refused the video itself (its format or codec): tried
            // again converted, once. Not when it couldn't reach the stream, lost its connection
            // or was stopped from elsewhere, which converting can't fix (2026-12-03).
            if loadSent, error is CantPlayError,
               retryConverted(item, after: error.localizedDescription, paused: loadPaused, windowClosed: windowStaysClosed) { return }
            convertingOnTrial = nil   // a converted try that failed as well is not kept
            phase = .failed(error.localizedDescription)
        }
    }

    /// The screen a conversion learned from a failure is kept for: this Mac, AirPlay, or a
    /// Chromecast by its id. AirPlay devices share one: macOS doesn't say which one is in use.
    var screenKey: String {
        switch output {
        case .local: return isAirPlaying ? "airplay" : "mac"
        case .cast(let d): return "cast:\(d.id)"
        }
    }

    /// How soon after the device took a video a failure counts as it not playing the file.
    static let untouchedFailureWindow: TimeInterval = 30

    /// Whether a failed video is worth trying again converted: one whose picture was sent
    /// untouched (copied or as the file itself), not already set to be converted.
    nonisolated static func shouldRetryConverted(_ plan: StreamPlan, alreadyConverted: Bool) -> Bool {
        !alreadyConverted && plan.video != nil && !plan.isAudioOnly && !plan.isTranscodingVideo
    }

    /// A video sent untouched that the device refused: started again converted (the user's
    /// go-ahead, 2026-12-02), paused if it was to come up paused, and converted on that screen
    /// from then on once the converted try plays (2026-12-03). False when it isn't worth it, so
    /// the failure is shown.
    private func retryConverted(_ item: MediaItem, after problem: String, paused: Bool, windowClosed: Bool) -> Bool {
        let screen = loadScreen ?? screenKey
        let key = Library.conversionKey(item.url, screen: screen)
        guard nowPlaying?.id == item.id, let plan, convertingOnTrial != key,
              Self.shouldRetryConverted(plan, alreadyConverted: library.convertsVideo(item.url, on: screen)) else { return false }
        convertingOnTrial = key
        ErrorLog.record("Playback", "\(item.url.lastPathComponent) didn't play untouched on \(outputName) (\(problem)); trying it converted")
        // A video whose window was closed still comes up with none, and on this Mac paused.
        start(item, at: position, fresh: false, paused: paused, windowClosed: windowClosed)
        return true
    }

    /// The conversion settings a video is planned with on the screen in use: Settings', and
    /// converted whatever the device plays when Convert This Video is on, when it failed
    /// untouched on this screen before, or while it is tried converted. The player and the
    /// details panel's preview both use it.
    func encoderSettings(for item: MediaItem) -> EncoderSettings {
        var settings = EncoderSettings.current()
        settings.forceTranscode = library.convertsVideo(item.url, on: screenKey)
            || convertingOnTrial == Library.conversionKey(item.url, screen: screenKey)
        return settings
    }

    /// What the screen in use can play.
    func deviceProfile(_ settings: EncoderSettings) -> DeviceProfile {
        switch output {
        case .local: return .apple()
        case .cast(let d): return .chromecast(model: d.model, capabilities: d.capabilities, settings: settings)
        }
    }

    /// Convert This Video, as its menu items show it: on for this screen.
    func convertsVideo(_ item: MediaItem) -> Bool { library.convertsVideo(item.url, on: screenKey) }

    /// Convert This Video turned on or off. The video playing (by its file: the same one may be
    /// listed in another playlist) is loaded again where it was, when that changes what is sent.
    func setConverts(_ on: Bool, for item: MediaItem) {
        library.setConverts(on, item.url)
        // The Playback menu's checkmark reads the library through the player.
        objectWillChange.send()
        guard let playing = nowPlaying, playing.url == item.url, let plan else { return }
        if Self.conversionChanges(plan, on: on) { reload() }
    }

    /// Whether turning Convert This Video on or off changes what is sent: not for sound alone,
    /// not turned on for a picture converted anyway, and not turned off for one converted for
    /// a reason of its own (2026-12-03).
    nonisolated static func conversionChanges(_ plan: StreamPlan, on: Bool) -> Bool {
        guard plan.video != nil, !plan.isAudioOnly else { return false }
        return on ? !plan.isTranscodingVideo : plan.convertedOnlyOnRequest
    }

    private func teardownSession() {
        if let s = session {
            MediaServer.shared.unregister(s)
            s.stop()
        }
        session = nil
        streamURL = nil
        mirror.stop()
        setStreaming(false)
    }

    // MARK: Status from the device

    private func handle(_ s: TargetStatus, from source: PlaybackOutput) {
        guard source == output else { return }
        if let v = s.volume, v != volume, Date().timeIntervalSince(lastVolumeChange) > 1.5 { volume = v }
        if let m = s.muted, m != deviceMuted, Date().timeIntervalSince(lastVolumeChange) > 1.5 { deviceMuted = m }
        if s.reconnecting {
            if nowPlaying != nil, !castReconnecting {
                castReconnecting = true
                // A video that had already failed with the link up (stopped from another
                // device, refused by the TV) is not what the link coming back should start:
                // it loaded over whatever the TV was showing by then.
                if case .failed = phase { resumeOnReconnect = false } else { resumeOnReconnect = true }
            }
            return
        }
        if s.reconnected || s.error != nil, castReconnecting { castReconnecting = false }
        if s.reconnected {
            let resume = resumeOnReconnect
            resumeOnReconnect = true
            if case .preparing = phase { return }
            // Loaded again where it was, and left paused if it was paused.
            if resume, let item = nowPlaying { restart(item, at: position) }
            return
        }
        guard let session, nowPlaying != nil else { return }
        if case .preparing = phase { return }
        if let e = s.error {
            ErrorLog.record("Playback", "\(nowPlaying?.url.lastPathComponent ?? "?") on \(outputName): \(e)")
            // Soon after the device took a video sent untouched, refusing the video itself (not a
            // stop from elsewhere or a lost connection): tried again converted, once.
            let again = reloadState
            if s.cantPlay, let item = nowPlaying, let at = loadedAt,
               ProcessInfo.processInfo.systemUptime - at < Self.untouchedFailureWindow,
               retryConverted(item, after: e, paused: again.paused, windowClosed: again.windowClosed) { return }
            convertingOnTrial = nil   // a converted try that failed as well is not kept
            phase = .failed(e)
            // The stream goes with it (2026-12-04): its ffmpeg went on converting until it was five
            // minutes ahead, then held that much disk until the next video, as it did after a
            // Chromecast was stopped from elsewhere. That also lets the Mac sleep again.
            teardownSession()
            return
        }
        if s.finished {
            itemFinished()
            return
        }
        // A failure stays on show until the video is started again. This Mac's player goes on
        // reporting "paused" twice a second with a failed video, which put "Paused" over the
        // message.
        if case .failed = phase { return }
        // The converted try plays: the video is converted on that screen from now on.
        if s.state == .playing, let trial = convertingOnTrial, let item = nowPlaying,
           let screen = loadScreen, trial == Library.conversionKey(item.url, screen: screen) {
            convertingOnTrial = nil
            library.rememberConversionAfterFailure(item.url, on: screen)
            ErrorLog.record("Playback", "\(item.url.lastPathComponent) plays converted on \(outputName); converted there from now on")
        }
        // Not during a run of skips either: the device is still saying where it was.
        if let t = s.time, !isScrubbing, skipTarget == nil {
            position = min(max(0, session.fileTime(forDeviceTime: t)), max(duration, 0))
        }
        // The device reports twice a second; only tell the views when something changed.
        let reported: Phase?
        switch s.state {
        case .playing: reported = .playing
        case .paused: reported = .paused
        case .buffering: reported = .buffering
        case .idle: reported = nil
        }
        if let reported, reported != phase { phase = reported }
        saveProgress(force: false)
    }

    /// With AirPlay the TV downloads the video from this Mac itself. If it has connected but
    /// nothing has asked for the stream, something between them is blocking it (a firewall, a
    /// VPN, or different networks), and the TV just sits on its AirPlay screen.
    private func checkAirPlayReachability() {
        guard output == .local, isAirPlaying, isPlaying, let since = airPlayExpectedSince else {
            if airPlayProblem != nil { airPlayProblem = nil }
            return
        }
        if let last = MediaServer.shared.lastDeviceRequest, last >= since {
            if airPlayProblem != nil { airPlayProblem = nil }
        } else if airPlayProblem == nil, Date().timeIntervalSince(since) > 15 {
            ErrorLog.record("AirPlay", "\(nowPlaying?.url.lastPathComponent ?? "?"): the TV connected but asked this Mac for nothing in 15 seconds")
            airPlayProblem = "The TV connected but can't load the video from this Mac. Check that both are on the same Wi-Fi network, turn off any VPN on this Mac, and allow Driftcast under System Settings > Network > Firewall > Options."
        }
    }

    private func tick() {
        checkAirPlayReachability()
        updateMirror()
        guard let session else { return }
        seekableRange = session.producedRange ?? 0...0
        if isPlaying { updateNowPlayingInfo() }
    }

    /// Keeps the window's silent copy where the TV is, while the window is open to show it.
    private func updateMirror() {
        var casting = remoteDeviceName != nil
        #if DEBUG
        // `-PreviewCastingWatermark Name` shows the casting window with no TV to hand.
        if UserDefaults.standard.string(forKey: "PreviewCastingWatermark") != nil, nowPlaying != nil { casting = true }
        #endif
        // A speaker is sent sound alone: a copy of that has no picture, and the poster stays.
        guard casting, let url = streamURL, info?.video != nil, plan?.isAudioOnly != true, Self.videoWindowIsOpen else {
            mirror.stop()
            return
        }
        let time: Double
        switch output {
        case .local: time = localTarget.player.currentTime().seconds   // AirPlay reports the TV's clock
        case .cast: time = session?.deviceTime(forFileTime: position) ?? position
        }
        guard time.isFinite else { return }
        mirror.follow(url: url, time: time, playing: phase == .playing)
    }

    /// The queue is the playlist as it was when the video was started. Videos added, removed
    /// or moved since are taken up as they happen, so Next, Previous and playing on by itself
    /// follow the list on the screen. A playing video that is in no playlist any more keeps
    /// the queue it had.
    private func syncQueue(with playlists: [Playlist]) {
        // The details panel's video goes the same way: a row taken out of the list isn't
        // kept on show (the panel goes back to the playing video), and one pointed at its
        // file's new place (Locate…) is shown from there.
        if let shown = infoItem {
            if let live = playlists.lazy.flatMap(\.items).first(where: { $0.id == shown.id }) {
                if live != shown { infoItem = live }
            } else if shown.id != nowPlaying?.id {
                infoItem = nowPlaying
            }
        }
        guard let current = nowPlaying,
              let live = playlists.first(where: { $0.items.contains { $0.id == current.id } })?.items,
              let index = live.firstIndex(where: { $0.id == current.id }) else { return }
        if queue != live { queue = live }
        if queueIndex != index { queueIndex = index }
    }

    private func itemFinished() {
        guard let item = nowPlaying else { return }
        position = duration
        library.markWatched(item.url)
        progressSetByHand = nil
        lastProgressSave = Date()
        // Always on since 1.1.3: the switch in Settings was taken out at the user's word
        // (2026-11-20), and a setting left off by an older version no longer stops it.
        if queueIndex + 1 < queue.count {
            queueIndex += 1
            let next = queue[queueIndex]
            start(next, at: resumePoint(for: next), fresh: true)
        } else if Prefs.bool(Prefs.repeatPlaylist), let first = queue.first {
            // Repeat Playlist: round again from the top (2026-12-04).
            queueIndex = 0
            start(first, at: resumePoint(for: first), fresh: true)
            library.revealItem(first.id)
        } else {
            finishStop()
        }
    }

    private func saveProgress(force: Bool) {
        guard let item = nowPlaying, duration > 0, progressSetByHand != item.url else { return }
        guard force || Date().timeIntervalSince(lastProgressSave) > 5 else { return }
        switch phase {
        case .playing, .paused, .buffering: break
        default: if !force { return }
        }
        lastProgressSave = Date()
        library.updateProgress(for: item.url, position: position, duration: duration, creditsStart: info?.creditsStart)
    }

    // MARK: Transport

    func togglePause() {
        switch phase {
        case .playing, .buffering:
            target.pause()
            phase = .paused
        case .paused:
            target.play()
            phase = .playing
            if output == .local && !isAirPlaying && !Self.videoWindowIsOpen { videoWindowRequest += 1 }
        case .idle, .failed:
            if let item = nowPlaying {
                start(item, at: position, fresh: false)
            } else if let playlist = library.selectedPlaylist {
                // The selected video, which is the one the details panel shows; with none in
                // this playlist, its first.
                let chosen = infoItem.flatMap { shown in playlist.items.first { $0.id == shown.id } } ?? playlist.items.first
                if let chosen { play(chosen, queue: playlist.items) }
            }
        case .preparing:
            break
        }
        updateNowPlayingInfo()
    }

    func stop() {
        saveProgress(force: true)
        finishStop()
    }

    /// Brings the video window back (for its AirPlay button, say) without changing playback.
    func showVideoWindow() { videoWindowRequest += 1 }

    static var videoWindowIsOpen: Bool {
        // A window in the Dock is still open: it isn't brought back, and playback isn't paused for it.
        NSApp.windows.contains { $0.identifier?.rawValue.hasPrefix("video") == true && ($0.isVisible || $0.isMiniaturized) }
    }

    /// The video window was closed. Casting carries on (the window only shows "connected to"),
    /// but a video playing on this Mac pauses rather than going on as sound alone; one still
    /// loading comes up paused when it is ready (it played, and its window came back, until
    /// the user's report on 2026-11-29: "when you close the video player it should ... pause").
    func videoWindowClosed() {
        videoWindowShut = true
        if case .preparing = phase {
            // Not opened again when the load is done, casting included (2026-12-04).
            windowStaysClosed = true
            if output == .local, !isAirPlaying {
                pauseWhenLoaded = true
                return
            }
        }
        pauseIfUnseen(windowClosing: true)
    }

    private func pauseIfUnseen(windowClosing: Bool = false) {
        guard output == .local, !isAirPlaying, phase == .playing || phase == .buffering else { return }
        guard windowClosing || !Self.videoWindowIsOpen else { return }
        togglePause()
    }

    private func finishStop() {
        loadToken += 1
        loadTask?.cancel()
        castReconnecting = false
        tracksOwed = nil
        firstStartOwed = nil
        progressSetByHand = nil
        // A drag on the timeline that the stop cut off never ends (the bar is disabled under
        // it): left set, every later video's position stood still and was saved wrong.
        isScrubbing = false
        forgetSkips()
        screenChangeWork?.cancel()
        target.stop()
        teardownSession()
        nowPlaying = nil
        info = nil
        plan = nil
        artwork = nil
        phase = .idle
        position = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    func seek(to time: Double) {
        // Not before the length is known (a video still opening): every place would be 0.
        guard let item = nowPlaying, duration > 0 else { return }
        // A place chosen some other way (the timeline, the TV's remote) ends a run of skips.
        if !seekingForSkip { forgetSkips() }
        let t = min(max(0, time), max(0, duration - 1))
        position = t
        var preparing = false
        if case .preparing = phase { preparing = true }
        // Nothing loaded, or still loading: the load starts again from there. (A seek sent to
        // a player still loading was undone when the load finished at its own place.)
        guard let session, !preparing else {
            restart(item, at: t)
            return
        }
        // The poster card sits in the stream where playback began. Played on from before it,
        // the card would come round again mid-film, so that seek gets a stream without one.
        if let card = session.cardFileTime, t < card {
            restart(item, at: t)
            return
        }
        // The device has the whole playlist; the server starts converting wherever it reads.
        target.seek(to: session.deviceTime(forFileTime: t))
        updateNowPlayingInfo()
    }

    /// Where a run of skips is heading, while it lasts (`skip`).
    private var skipTarget: Double?
    private var skipWork: DispatchWorkItem?
    /// How long after a skip another one counts as part of the same run.
    static let skipSettle = 0.35

    /// One skip is sent at once. More within a moment of each other (the key held down, the
    /// button pressed six times to go a minute on) are added up from where the last one was
    /// heading and sent as one seek when they stop. Until 1.1.7 build 24 each was a seek of
    /// its own, counted from wherever the device last said it was, which was often a place
    /// from before the seek just sent: six presses could move 20 or 30 seconds, and a video
    /// being converted started a conversion for each.
    func skip(_ delta: Double) {
        guard nowPlaying != nil, duration > 0 else { return }
        let inRun = skipTarget != nil
        let t = Self.skipLanding(from: skipTarget ?? position, by: delta, duration: duration)
        skipTarget = t
        skipWork?.cancel()
        if inRun { position = t } else { seekForSkip(to: t) }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let landed = self.skipTarget else { return }
            self.skipTarget = nil
            if inRun, self.nowPlaying != nil { self.seekForSkip(to: landed) }
        }
        skipWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.skipSettle, execute: work)
    }

    /// Where a skip of `delta` seconds from `place` lands, kept inside the video as `seek` keeps it.
    nonisolated static func skipLanding(from place: Double, by delta: Double, duration: Double) -> Double {
        min(max(0, place + delta), max(0, duration - 1))
    }

    private var seekingForSkip = false
    private func seekForSkip(to time: Double) {
        seekingForSkip = true
        defer { seekingForSkip = false }
        seek(to: time)
    }

    /// A run of skips given up: the video stopped or another one started.
    private func forgetSkips() {
        skipWork?.cancel()
        skipWork = nil
        skipTarget = nil
    }

    // MARK: AirPlay turned on or off under a video

    /// Opens the system's list of AirPlay devices (the app sets it at launch: the list
    /// belongs to the windows, `AirPlayPicker`).
    static var showAirPlayList: (@MainActor () -> Void)?

    private var screenChangeWork: DispatchWorkItem?

    /// AirPlay turned on or off while a video is loaded. The screen is another one then, with
    /// its own saved audio adjustments (delay, downmix, booster) and its own Convert This
    /// Video, and until 1.1.7 build 24 the video played on with the other screen's until the
    /// next load. When either differs from what the stream was made with, the video is loaded
    /// again where it is. Looked at two seconds on: AirPlay can report a stop for a moment
    /// while it connects. Not tried on a TV.
    private func replanAfterScreenChange() {
        screenChangeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.output == .local, self.localTarget.isExternal == self.isAirPlaying,
                  let item = self.nowPlaying, self.session != nil,
                  let loaded = self.loadScreen, loaded != self.screenKey else { return }
            switch self.phase {
            case .playing, .paused, .buffering: break
            case .idle, .preparing, .failed: return   // a load under way takes the screen as it finds it
            }
            guard Self.screenWantsReload(loaded: loaded, now: self.screenKey, options: self.options,
                                         saved: Self.savedOptions(),
                                         converts: { self.library.convertsVideo(item.url, on: $0) }) else { return }
            self.restart(item, at: self.position)
        }
        screenChangeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// Whether a stream made for the screen `loaded`, with the audio adjustments `options`,
    /// has to be made again for the screen `now`.
    nonisolated static func screenWantsReload(loaded: String, now: String, options: PlaybackOptions,
                                              saved: [String: PlaybackOptions], converts: (String) -> Bool) -> Bool {
        guard loaded != now else { return false }
        return (saved[now] ?? PlaybackOptions()) != options || converts(now) != converts(loaded)
    }

    // Next and Previous select the video they start in the list and bring it into view
    // (the user's request, 2026-11-20), when the playlist on show has it.
    func next() {
        guard hasNext else { return }
        // With Repeat Playlist, Next on the last video goes to the first (2026-12-04).
        queueIndex = queueIndex + 1 < queue.count ? queueIndex + 1 : 0
        let item = queue[queueIndex]
        start(item, at: resumePoint(for: item), fresh: true)
        library.revealItem(item.id)
    }

    func previous() {
        // Nothing playing (after Stop): the keyboard's Previous key started the video before
        // the stopped one; the buttons and the menu are off then.
        guard nowPlaying != nil else { return }
        if position > 8 || queueIndex == 0 {
            seek(to: 0)
            if let item = nowPlaying { library.revealItem(item.id) }
            return
        }
        queueIndex -= 1
        start(queue[queueIndex], at: 0, fresh: true)
        library.revealItem(queue[queueIndex].id)
    }

    var hasNext: Bool {
        queueIndex + 1 < queue.count || (Prefs.bool(Prefs.repeatPlaylist) && nowPlaying != nil && !queue.isEmpty)
    }
    var hasPrevious: Bool { nowPlaying != nil }

    func setVolume(_ level: Double) {
        volume = min(1, max(0, level))
        lastVolumeChange = Date()
        target.setVolume(volume)
    }

    func nudgeVolume(_ delta: Double) { setVolume(volume + delta) }

    /// Mutes the device itself: a Chromecast's own mute, or this Mac's player.
    func setMuted(_ on: Bool) {
        deviceMuted = on
        lastVolumeChange = Date()
        target.setMuted(on)
    }

    /// Mark as Watched and Mark as Unwatched in the list. For the video playing the mark is
    /// the last word: its place isn't saved over it as it plays on, nor when it stops.
    func setWatched(_ watched: Bool, for items: [MediaItem]) {
        for item in items {
            if watched { library.markWatched(item.url) } else { library.clearProgress(item.url) }
            if nowPlaying?.url == item.url { progressSetByHand = item.url }
        }
    }

    // MARK: Tracks and audio options (each restarts the stream at the current position)

    func selectAudio(_ index: Int) {
        guard index != audioIndex else { return }
        audioIndex = index
        reload()
    }

    /// A subtitle picked for the video playing, from a menu, the details panel or by adding a
    /// file. It is remembered for that video, which starts with it next time (Off included);
    /// `remember` is false when the change isn't a choice, as when the file on is taken off.
    func selectSubtitle(_ choice: SubtitleChoice?, remember: Bool = true) {
        if remember, let item = nowPlaying {
            library.rememberSubtitlePick(choice?.id ?? Library.subtitleOff, for: item.url)
        }
        guard choice != subtitle else { return }
        subtitle = choice
        reload()
    }

    /// Picks the text encoding of one of a video's subtitles, nil to go by Settings again. It is
    /// remembered for that subtitle, and the one on the screen is read again at once.
    func setSubtitleEncoding(_ encoding: String?, of choice: SubtitleChoice, for item: MediaItem) {
        guard library.subtitleEncoding(of: choice, for: item.url) != encoding else { return }
        library.setSubtitleEncoding(encoding, of: choice, for: item.url)
        objectWillChange.send()   // the menus that watch only the player show the new checkmark
        if nowPlaying?.url == item.url, subtitle == choice { reload() }
    }

    func subtitleEncoding(of choice: SubtitleChoice, for item: MediaItem) -> String? {
        library.subtitleEncoding(of: choice, for: item.url)
    }

    /// Whether the subtitle that is on is a picture one that OCR turns into text: what "Read
    /// Subtitles Again" has to work on. Asked every time a menu is drawn, so it goes by what
    /// is already known and never looks at a disk.
    var canReadSubtitlesAgain: Bool {
        guard let item = nowPlaying, let sub = subtitle, sub.isPicture else { return false }
        return PictureSubtitleOCR.supports(sub, media: item.url)
    }

    /// Throws away the text OCR kept for the subtitle that is on and reads its pictures again:
    /// for a reading that came out wrong, or one made by an older Driftcast.
    func readSubtitlesAgain() {
        guard let item = nowPlaying, let sub = subtitle, sub.isPicture else { return }
        Task {
            await PictureSubtitleOCR.shared.forgetReading(of: sub, media: item.url)
            guard nowPlaying?.id == item.id, subtitle == sub else { return }
            reload()
        }
    }

    /// Attaches a subtitle file to a video (the playing one unless another is given) and, when
    /// that video is the one playing, turns it on. One installed by itself ("Automatically
    /// install subtitles") comes on too, as one added by hand does: it is in the Settings
    /// language, which is the one to choose (the user's report from a MacBook, 2026-12-01:
    /// installed, it said "Off").
    func addSubtitleFile(_ url: URL, to item: MediaItem? = nil) {
        guard let item = item ?? nowPlaying else { return }
        library.attachSubtitle(url, toFile: item.url)
        if infoItem?.url == item.url, infoItem?.extraSubtitles.contains(url) == false { infoItem?.extraSubtitles.append(url) }
        guard nowPlaying?.url == item.url else {
            // It comes on when the video next starts (`startingSubtitle`), over a pick made
            // before it was added, such as Off (2026-12-03).
            library.forgetSubtitlePick(for: item.url)
            return
        }
        if nowPlaying?.extraSubtitles.contains(url) == false { nowPlaying?.extraSubtitles.append(url) }
        // One choice, or one for each language of a VobSub index that holds several: of those the
        // one in the Settings language comes on, else the first.
        let added = SubtitleChoice.choices(forFile: url)
        for choice in added where !subtitleChoices.contains(choice) { subtitleChoices.append(choice) }
        let language = Prefs.string(Prefs.subtitleLanguage)
        selectSubtitle(added.first { Lang.matches($0.language, language) } ?? added.first)
    }

    /// The subtitle OpenSubtitles was found to have for a video (the playing one unless another
    /// is given), when it is one worth offering: what the subtitle menus' "Add … Subtitles
    /// Found Online" adds. Nil with "I don't care about subtitles" on, and for the playing
    /// video once it has subtitles in the language.
    func foundSubtitle(for item: MediaItem? = nil) -> OpenSubtitlesClient.Result? {
        guard let item = item ?? nowPlaying, !Prefs.bool(Prefs.hideSubtitleNotices) else { return nil }
        let language = Prefs.string(Prefs.subtitleLanguage)
        if nowPlaying?.url == item.url, SubtitleChoice.hasAny(subtitleChoices, in: language) { return nil }
        return OnlineSubtitleLookup.shared.offer(for: item.url, language: language)
    }

    /// Downloads the found subtitle and adds it to the video, turning it on when that video
    /// is playing: the bubble's Add Them, from a menu.
    func addFoundSubtitle(for item: MediaItem? = nil) {
        guard let item = item ?? nowPlaying else { return }
        let language = Prefs.string(Prefs.subtitleLanguage)
        Task {
            let (file, failure) = await OnlineSubtitleLookup.shared.download(for: item, language: language)
            if let file {
                addSubtitleFile(file, to: item)
            } else if let failure {
                // A menu has nowhere to say it, unlike the bubble.
                let alert = NSAlert()
                alert.messageText = "The subtitles couldn't be added"
                alert.informativeText = failure.localizedDescription
                alert.runModal()
            }
        }
    }

    /// The subtitle files that can be taken off a video again (the playing one unless another
    /// is given): the ones attached by hand or from OpenSubtitles.
    func removableSubtitles(for item: MediaItem? = nil) -> [URL] {
        guard let item = item ?? nowPlaying else { return [] }
        return library.attachedSubtitles(ofFile: item.url)
    }

    /// Takes an attached subtitle file off a video (the playing one unless another is given),
    /// for one that turned out not to be in sync: off alone left it in the video's menus for
    /// good (the user's request, 2026-11-21). If it was on, subtitles go off. The file stays on
    /// the Mac; one from OpenSubtitles isn't offered or fetched for this video again.
    func removeSubtitleFile(_ url: URL, from item: MediaItem? = nil) {
        guard let item = item ?? nowPlaying else { return }
        library.detachSubtitle(url, fromFile: item.url)
        OnlineSubtitleLookup.shared.subtitleRemoved(url, from: item.url)
        if infoItem?.url == item.url { infoItem?.extraSubtitles.removeAll { $0 == url } }
        guard nowPlaying?.url == item.url else { return }
        nowPlaying?.extraSubtitles.removeAll { $0 == url }
        // Listed afresh, not just struck out: a file that also sits beside the video under its
        // name is found there and stays.
        if let info, let playing = nowPlaying {
            subtitleChoices = SubtitleChoice.available(for: playing, info: info)
        } else {
            subtitleChoices.removeAll { $0.externalFile == url }
        }
        // By its file: what is on may be any one language of a VobSub index.
        if let on = subtitle, on.externalFile == url, !subtitleChoices.contains(on) { selectSubtitle(nil, remember: false) }
    }

    /// Adds the videos or folders and plays the first of them: what Open… chose, and files
    /// opened from the Finder. A video already listed plays from its existing row. False when
    /// none of them is a video.
    @discardableResult
    func open(_ urls: [URL], into playlistID: Playlist.ID? = nil) -> Bool {
        guard let first = library.addToPlay(urls, to: playlistID) else { return false }
        play(first.item, queue: first.queue)
        return true
    }

    /// File > Open… and the toolbar's folder button: choose a video from the Mac and play it.
    func chooseAndOpen(into playlistID: Playlist.ID? = nil) {
        let urls = library.chooseVideos(prompt: "Open", message: "Choose a video to play. Several videos, or a folder, are added to the playlist and the first one plays.")
        guard !urls.isEmpty, !open(urls, into: playlistID) else { return }
        let alert = NSAlert()
        alert.messageText = "No videos were found"
        alert.informativeText = "Choose a video, or a folder with videos in it. MKV, MP4, AVI, MOV and most other formats work."
        alert.runModal()
    }

    /// Asks for a subtitle file for a video (the playing one unless another is given).
    /// The video the Subtitles menu's Add Subtitle File… and Find Subtitles Online… are for:
    /// the one playing, else the one selected in the list (shown in the details panel).
    var subtitleTarget: MediaItem? { nowPlaying ?? infoItem }

    func chooseSubtitleFile(for item: MediaItem? = nil) {
        guard let item = item ?? nowPlaying else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a subtitle file (SRT, ASS, VTT, SUP or IDX)."
        panel.directoryURL = item.url.deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { addSubtitleFile(url, to: item) }
    }

    func setVolumeBoost(_ on: Bool) {
        guard options.volumeBoost != on else { return }
        options.volumeBoost = on
        keepOptions()
        reload()
    }

    func setDownmix(_ on: Bool) {
        guard options.downmix != on else { return }
        options.downmix = on
        keepOptions()
        reload()
    }

    /// Debounced so stepping the control several times restarts the stream only once.
    func setAVSync(_ seconds: Double) {
        let v = (seconds * 100).rounded() / 100
        guard v != options.avSyncOffset else { return }
        options.avSyncOffset = v
        keepOptions()
        syncWork?.cancel()
        syncWork = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            self?.reload()
        }
    }

    private func reload() {
        guard let item = nowPlaying else { return }
        restart(item, at: position)
    }

    /// Re-plans the current item (for example after changing conversion settings).
    func restartCurrent() { reload() }

    /// Moves the audio delay by `delta` seconds (menu items), within the same ±2 s range as the slider.
    func nudgeAVSync(_ delta: Double) {
        setAVSync(min(2, max(-2, options.avSyncOffset + delta)))
    }

    /// Saves the audio adjustments for the screen they were made on (2026-12-04).
    private func keepOptions() {
        // The screen in use now. `optionsKey` is the screen of the last load, and AirPlay
        // turned on or off since then changes the screen without a load: a delay set for the
        // TV was saved for this Mac, and dropped when the stream came up again.
        let key = screenKey
        optionsKey = key
        var all = Self.savedOptions()
        all[key] = options == PlaybackOptions() ? nil : options
        if let data = try? JSONEncoder().encode(all) { Prefs.defaults.set(data, forKey: Prefs.audioAdjustments) }
    }

    /// The audio adjustments kept for each screen (`screenKey`).
    static func savedOptions() -> [String: PlaybackOptions] {
        guard let data = Prefs.defaults.data(forKey: Prefs.audioAdjustments),
              let all = try? JSONDecoder().decode([String: PlaybackOptions].self, from: data) else { return [:] }
        return all
    }

    /// Takes up the adjustments kept for the screen a video is loading on, when they aren't
    /// the ones in use: none kept means none.
    private func takeUpOptions(for key: String) {
        guard optionsKey != key else { return }
        options = Self.savedOptions()[key] ?? PlaybackOptions()
        optionsKey = key
    }

    /// Opens the playing video's folder in the Finder with the file selected.
    func revealInFinder() {
        guard let item = nowPlaying else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func shutdown() {
        saveProgress(force: true)
        loadTask?.cancel()
        target.stop()
        teardownSession()
        castTarget?.disconnect()
    }

    // MARK: Track defaults

    static func preferredAudio(_ info: MediaInfo) -> MediaInfo.Audio? {
        let pref = Prefs.string(Prefs.audioLanguage)
        if !pref.isEmpty {
            let matching = info.audio.filter { Lang.matches($0.language, pref) }
            if let a = matching.first(where: \.isDefault) ?? matching.first { return a }
        }
        return info.audio.first(where: \.isDefault) ?? info.audio.first
    }

    /// Whether Settings want subtitles on for this audio track: always, or only when the audio
    /// isn't in the preferred subtitle language. Audio whose language the file doesn't say (no
    /// tag, or "und") counts as not another language: many MP4s and AVIs leave it out, and with
    /// this rule the default (2026-12-02) English films would otherwise start with subtitles.
    nonisolated static func subtitlesWanted(audio: MediaInfo.Audio?) -> Bool {
        let pref = Prefs.string(Prefs.subtitleLanguage)
        guard !pref.isEmpty else { return false }
        switch SubtitleAuto.current {
        case .never: return false
        case .foreign:
            guard let spoken = Lang.normalize(audio?.language) else { return false }
            return !Lang.matches(spoken, pref)
        case .always: return true
        }
    }

    /// The subtitle picked by hand for a video last time, when it can still be had: `.some(nil)`
    /// for Off, `.some(choice)` for a track or file still among `choices`, nil when there is no
    /// pick or it is gone (a file taken off), so the rules decide. Nothing comes on by itself
    /// with "I don't care about subtitles", a pick included.
    nonisolated static func rememberedSubtitle(_ id: String?, in choices: [SubtitleChoice]) -> SubtitleChoice?? {
        guard let id, !Prefs.bool(Prefs.hideSubtitleNotices) else { return nil }
        if id == Library.subtitleOff { return .some(nil) }
        // A pick made until 1.1.7 build 24 names a VobSub index by its file alone. An index that holds several
        // languages is now a choice for each of them, and its first stands for such a pick.
        guard let choice = choices.first(where: { $0.id == id })
            ?? choices.first(where: { $0.externalFile.map { SubtitleChoice.external($0).id } == id }) else { return nil }
        return .some(choice)
    }

    /// How a video's first subtitle is chosen: as the details panel asked when it asked for this
    /// video, else by the rules (2026-12-04).
    nonisolated static func subtitleStart(_ request: (item: MediaItem.ID, start: SubtitleStart)?, for item: MediaItem.ID) -> SubtitleStart {
        guard let request, request.item == item else { return .automatic }
        return request.start
    }

    /// The subtitle a video starts with: the one picked by hand for it last time when it can
    /// still be had, else the rules (`startingSubtitle`). The player and the details panel both
    /// use it, so the panel says what Play will do (2026-12-03).
    nonisolated static func openingSubtitle(_ choices: [SubtitleChoice], audio: MediaInfo.Audio?, added: [URL],
                                            pick: String?) -> SubtitleChoice? {
        if let picked = rememberedSubtitle(pick, in: choices) { return picked }
        return startingSubtitle(choices, audio: audio, added: added)
    }

    /// What comes on as a video starts by itself: a subtitle file the person added to it ("Add
    /// now!", Add Them, Add Subtitle File…), since adding it says they want it; of several, the
    /// last one added in the Settings language ("if there is the correct subtitle language
    /// according to settings, that's the one"), else the last one added. Without one, what
    /// Settings' rules pick (`preferredSubtitle`). An episode in English with the rule "when the
    /// audio is in another language" started with its just-added English subtitles off, and the
    /// details panel said "Off" (the user's report, 2026-11-29). Not with "I don't care about
    /// subtitles", under which nothing comes on by itself. Files installed by themselves
    /// ("Automatically install subtitles") count the same: installed, they are on.
    nonisolated static func startingSubtitle(_ choices: [SubtitleChoice], audio: MediaInfo.Audio?, added: [URL]) -> SubtitleChoice? {
        if !Prefs.bool(Prefs.hideSubtitleNotices) {
            // Each added file's choices: one, or one for each language of a VobSub index, of which
            // the first stands for the file when none is in the Settings language.
            let attached = added.map { file in choices.filter { $0.externalFile == file } }.filter { !$0.isEmpty }
            let pref = Prefs.string(Prefs.subtitleLanguage)
            let wanted = attached.compactMap { $0.first { Lang.matches($0.language, pref) } }
            if let choice = wanted.last ?? attached.last?.first { return choice }
        }
        return preferredSubtitle(choices, audio: audio)
    }

    nonisolated static func preferredSubtitle(_ choices: [SubtitleChoice], audio: MediaInfo.Audio?) -> SubtitleChoice? {
        // Nothing comes on by itself unless Settings ask for captions (the user's wish: "Turn On", not "Turn Off").
        guard subtitlesWanted(audio: audio) else { return nil }
        let pref = Prefs.string(Prefs.subtitleLanguage)
        let full = choices.filter { Lang.matches($0.language, pref) && !$0.isForced }
        if let c = full.first(where: { !$0.isPicture }) ?? full.first { return c }
        // Failing a full track, a forced one (signs and foreign lines) in the language is better than nothing.
        return choices.first { $0.isForced && ($0.language == nil || Lang.matches($0.language, pref)) }
    }

    // MARK: Media keys and Now Playing

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.phase == .paused { self?.togglePause() } }
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == true { self?.togglePause() } }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePause() }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        c.skipForwardCommand.preferredIntervals = [10]
        c.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(10) }
            return .success
        }
        c.skipBackwardCommand.preferredIntervals = [10]
        c.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(-10) }
            return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let t = e.positionTime
            Task { @MainActor in self?.seek(to: t) }
            return .success
        }
    }

    /// A video was given another name in the list. When it is the one playing, the bar, the
    /// video window's title and the TV's panel take the new name now. A Chromecast keeps the
    /// name it was sent until the video is next started.
    func nameChanged(for url: URL) {
        guard let item = nowPlaying, item.url == url else { return }
        objectWillChange.send()
        tvLines = item.tvLines(lookedUp: tvLookedUp)
        updateNowPlayingInfo()
    }

    private func updateNowPlayingInfo() {
        guard let item = nowPlaying else { return }
        let lines = tvLines ?? item.tvLines(lookedUp: false)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: lines.title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: phase == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        // The second line under the title on the TV's panel (and in Control Center).
        if let subtitle = lines.subtitle { info[MPMediaItemPropertyArtist] = subtitle }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = phase == .paused ? .paused : (isPlaying ? .playing : .stopped)
    }
}
