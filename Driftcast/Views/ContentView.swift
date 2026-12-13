import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var player: PlaybackController
    @EnvironmentObject private var library: Library
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undoManager
    @AppStorage(Prefs.showDetails) private var showDetails = true
    /// Whether the bundled ffmpeg is missing or can't run: looked for once, away from the main
    /// thread, and again each time Driftcast comes forward. Asked on every redraw of the window,
    /// it read the disk each time (2026-12-04).
    @State private var ffmpegMissing = false
    /// The details panel shows a frame from a plain video and is wider (`DetailsShowsFrame`).
    @State private var detailsWide = false
    /// What the window was given for the wider panel: how many points, how far it was moved
    /// left to stay on the screen, and the frame it was left with. Given back when the panel
    /// narrows again (the user's request, 2026-12-07: "it should" shrink back).
    @State private var grownForFrame: (by: CGFloat, shifted: CGFloat, frame: NSRect)?

    /// The narrowest the window goes with the details panel shown: the sidebar (220), the panel
    /// (330) and about 400 for the playlist, which leaves a video's name about 180 points. At
    /// 820, the narrowest without the panel, the name had about 50 (2026-12-04). Raised while
    /// the panel is shown rather than folding it away by itself, so the panel stays where the
    /// person put it.
    static let narrowestWithDetails: CGFloat = 960

    /// The details panel: 330 points for a film's or show's poster, 420 for a frame from a
    /// plain video, which is wide rather than tall (the user's request, 2026-12-05).
    static let detailsWidth: CGFloat = 330
    static let detailsWidthForFrame: CGFloat = 420

    /// The narrowest the window goes as things are: the wider panel takes its extra room from
    /// the window, not from the playlist's names.
    private var narrowest: CGFloat {
        guard showDetails else { return 820 }
        return Self.narrowestWithDetails + (detailsWide ? Self.detailsWidthForFrame - Self.detailsWidth : 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            NavigationSplitView {
                SidebarView()
            } detail: {
                // A fixed-width panel inside the window rather than an inspector, which widens
                // the window each time it opens; the playlist gives up the room instead and the
                // panel scrolls.
                HStack(spacing: 0) {
                    PlaylistView()
                    if showDetails {
                        Divider()
                        DetailsView()
                            .frame(width: detailsWide ? Self.detailsWidthForFrame : Self.detailsWidth)
                            .transition(.move(edge: .trailing))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: showDetails)
                .animation(.easeInOut(duration: 0.2), value: detailsWide)
                .onPreferenceChange(DetailsShowsFrame.self) { asked in
                    // Not on a screen the wider window wouldn't fit (a small MacBook at its
                    // largest text size is 1024 points across).
                    let wide = asked && screenFitsWidePanel
                    guard wide != detailsWide else { return }
                    // The window as it is before the wider panel asks for more room, so that
                    // what it gains can be given back, whoever makes the room.
                    let before = wide ? resizableWindow?.frame : nil
                    detailsWide = wide
                    if wide {
                        DispatchQueue.main.async { widenForDetails(from: before) }
                    } else {
                        // A moment first: arrowing down a list of films and plain videos would
                        // otherwise resize the window at every row.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { narrowAfterFrame() }
                    }
                }
            }
            Divider()
            NowPlayingBar()
                .zIndex(1)
        }
        .frame(minWidth: narrowest, minHeight: 460)
        .onChange(of: showDetails) { shown in if shown { DispatchQueue.main.async { widenForDetails() } } }
        .capturingSettingsOpener()
        .onChange(of: player.videoWindowRequest) { _ in
            openWindow(id: "video")
        }
        .onChange(of: player.isAirPlaying) { SubtitleSizeMenuItem.shared.isHidden = $0 }
        // Edit > Undo takes back changes to the playlists: the library registers them with
        // this window's undo manager.
        .onAppear {
            library.undoManager = undoManager
            // The panel is open at every launch; the window kept from last time may be narrower.
            if showDetails { DispatchQueue.main.async { widenForDetails() } }
            DispatchQueue.main.async { growForPlayOnce() }
        }
        .onChange(of: undoManager) { library.undoManager = $0 }
        // Undo and Redo of a video's name: the playback bar, the Video window's title, Now
        // Playing and the TV take it as they do after Rename (2026-12-04).
        .onReceive(NotificationCenter.default.publisher(for: Library.nameRestored)) { note in
            if let url = note.object as? URL { player.nameChanged(for: url) }
        }
        // Said once: the saved playlists couldn't be read at launch, and where the file is now.
        .alert("Saved Playlists", isPresented: Binding(get: { library.loadProblem != nil },
                                                        set: { if !$0 { library.loadProblem = nil } })) {
            Button("OK") {}
        } message: {
            Text(library.loadProblem ?? "")
        }
        .overlay(alignment: .top) {
            if ffmpegMissing {
                FFmpegMissingBanner()
            } else if let problem = player.airPlayProblem {
                AirPlayProblemBanner(text: problem)
            }
        }
        .task { await lookForFFmpeg() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await lookForFFmpeg() }
        }
    }

    private func lookForFFmpeg() async {
        let missing = await Task.detached(priority: .utility) { !FFmpeg.isAvailable }.value
        if missing != ffmpegMissing { ffmpegMissing = missing }
    }

    private var mainWindow: NSWindow? {
        NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true })
    }

    /// The main window, when it can be resized from here (not full screen, not in the Dock).
    private var resizableWindow: NSWindow? {
        guard let window = mainWindow, !window.styleMask.contains(.fullScreen), !window.isMiniaturized else { return nil }
        return window
    }

    /// Whether the window's screen has room for the window at its least width with the wider panel.
    private var screenFitsWidePanel: Bool {
        guard let screen = mainWindow?.screen?.visibleFrame else { return true }
        return screen.width >= Self.narrowestWithDetails + Self.detailsWidthForFrame - Self.detailsWidth
    }

    /// Makes the window wide enough for the details panel when it is shown in a narrower one,
    /// or grows wider for a video's frame, keeping its left edge, or as much of the window on
    /// the screen as there is room for. The room made for showing the panel stays (the playlist
    /// keeps it); the room made for a video's frame is noted, and `narrowAfterFrame` gives it
    /// back. `before` is the window as it was when the panel asked to be wider.
    private func widenForDetails(from before: NSRect? = nil) {
        let wanted = narrowest
        guard let window = resizableWindow else { return }
        var frame = window.frame
        if window.contentLayoutRect.width < wanted - 0.5 { frame.size.width += wanted - window.contentLayoutRect.width }
        // Back onto the screen when it grew past the right edge: here, or by itself before
        // this ran (it grows to the right). A window the person put partly off the screen and
        // that didn't grow stays where it is.
        let grew = frame.width - (before?.width ?? window.frame.width) > 0.5
        if grew, let screen = window.screen?.visibleFrame, frame.maxX > screen.maxX {
            frame.origin.x = max(screen.minX, screen.maxX - frame.width)
        }
        if !Self.same(frame, window.frame) { window.setFrame(frame, display: true, animate: true) }
        // What the wider panel cost the window, measured rather than taken from the lines
        // above: a window also grows by itself to its contents' least width, and then there is
        // nothing left to add here. Never more than the panel's own extra width.
        guard detailsWide, let before else { return }
        let gained = window.frame.width - before.width
        guard gained > 0.5 else { return }
        // Still as an earlier turn left it (wide, narrow and wide again in quick succession,
        // with nothing given back in between): the two add up.
        let earlier = grownForFrame.flatMap { Self.same($0.frame, before) ? $0 : nil }
        grownForFrame = (min(Self.detailsWidthForFrame - Self.detailsWidth, (earlier?.by ?? 0) + gained),
                         (earlier?.shifted ?? 0) + max(0, before.minX - window.frame.minX), window.frame)
    }

    /// The least height of the main window that shows a film's Play button under its poster
    /// in the details panel, clear of the panel's scroll arrow (the user's request,
    /// 2026-12-12). A new window opens taller (746, `DriftcastApp`).
    static let tallEnoughForPlay: CGFloat = 680
    private static let grownForPlayKey = "mainWindowGrownForPlay"

    /// Once: a main window kept from an earlier version that is too short for a film's Play
    /// button grows to `tallEnoughForPlay`, keeping its top edge, as far as the screen allows
    /// (`VideoWindowGeometry.grown`). The user's own was 649 high. Made shorter again by hand,
    /// it is left so.
    private func growForPlayOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.grownForPlayKey), let window = resizableWindow,
              let screen = window.screen?.visibleFrame else { return }
        defaults.set(true, forKey: Self.grownForPlayKey)
        let frame = VideoWindowGeometry.grown(window.frame, toHeight: Self.tallEnoughForPlay, on: screen)
        if !Self.same(frame, window.frame) { window.setFrame(frame, display: true, animate: true) }
    }

    private static func same(_ a: NSRect, _ b: NSRect) -> Bool {
        abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5 && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5
    }

    /// The panel is back to a poster's width: the window gives back what it took for the
    /// video's frame, and goes back where it was if it had been moved to fit on the screen.
    /// A window resized by hand since then is the person's own size and is left alone; one only
    /// moved gets narrower where it is.
    private func narrowAfterFrame() {
        // Wide again already (two videos picked quickly): the room is still in use.
        guard !detailsWide, let grown = grownForFrame else { return }
        grownForFrame = nil
        guard let window = resizableWindow, abs(window.frame.width - grown.frame.width) < 0.5 else { return }
        let give = min(grown.by, window.contentLayoutRect.width - narrowest)
        guard give > 0.5 else { return }
        var frame = window.frame
        frame.size.width -= give
        if abs(frame.origin.x - grown.frame.origin.x) < 0.5 { frame.origin.x += min(grown.shifted, give) }
        window.setFrame(frame, display: true, animate: true)
    }
}

private struct AirPlayProblemBanner: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Button("Network Settings…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: 640)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .padding(.top, 8)
    }
}

private struct FFmpegMissingBanner: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text("Driftcast's built-in media engine (ffmpeg) is missing or can't run on this Mac. Reinstall Driftcast.")
                .font(.callout)
            // To the download for reinstalling. It was "Settings…", which has had nothing about
            // ffmpeg since 1.1.3 (2026-12-04). (An ffmpeg from Homebrew or MacPorts is used
            // when the bundled one can't be, and then this doesn't show.)
            Button("Download Driftcast") { NSWorkspace.shared.open(Self.download) }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .padding(.top, 8)
    }

    /// The latest release on GitHub, else the website.
    private static var download: URL {
        AboutWindow.sourceURL.flatMap { URL(string: $0.absoluteString + "/releases/latest") } ?? AboutWindow.website
    }
}


/// The "nothing here yet" message: an icon, a title, a line of explanation and optional buttons.
struct EmptyStateView<Actions: View>: View {
    let title: String
    let systemImage: String
    var message: String? = nil
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 38))
                .foregroundStyle(.secondary)
            Text(title).font(.title2.weight(.semibold))
            if let message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
            actions().padding(.top, 4)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyStateView where Actions == EmptyView {
    init(title: String, systemImage: String, message: String? = nil) {
        self.init(title: title, systemImage: systemImage, message: message) { EmptyView() }
    }
}

/// Opens the Settings window on any macOS: `openSettings` is the only way from macOS 14 on
/// and doesn't exist before it, where the classic menu action does the job.
@MainActor
enum SettingsOpener {
    static var action: (() -> Void)?

    static func open() {
        if let action {
            action()
        } else {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

@available(macOS 14.0, *)
private struct SettingsOpenerCapture: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Color.clear.frame(width: 0, height: 0).onAppear { SettingsOpener.action = { openSettings() } }
    }
}

extension View {
    /// Put once on the main window so `SettingsOpener` can reach SwiftUI's action.
    func capturingSettingsOpener() -> some View {
        background {
            if #available(macOS 14.0, *) { SettingsOpenerCapture() }
        }
    }
}
