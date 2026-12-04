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

    /// The narrowest the window goes with the details panel shown: the sidebar (220), the panel
    /// (330) and about 400 for the playlist, which leaves a video's name about 180 points. At
    /// 820, the narrowest without the panel, the name had about 50 (2026-12-04). Raised while
    /// the panel is shown rather than folding it away by itself, so the panel stays where the
    /// person put it.
    static let narrowestWithDetails: CGFloat = 960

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
                            .frame(width: 330)
                            .transition(.move(edge: .trailing))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: showDetails)
            }
            Divider()
            NowPlayingBar()
                .zIndex(1)
        }
        .frame(minWidth: showDetails ? Self.narrowestWithDetails : 820, minHeight: 460)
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

    /// Makes the window wide enough for the details panel when it is shown in a narrower one,
    /// keeping its left edge, or as much of the window on the screen as there is room for.
    private func widenForDetails() {
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }),
              !window.styleMask.contains(.fullScreen), !window.isMiniaturized,
              window.contentLayoutRect.width < Self.narrowestWithDetails - 0.5 else { return }
        var frame = window.frame
        frame.size.width += Self.narrowestWithDetails - window.contentLayoutRect.width
        if let screen = window.screen?.visibleFrame, frame.maxX > screen.maxX {
            frame.origin.x = max(screen.minX, screen.maxX - frame.width)
        }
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
