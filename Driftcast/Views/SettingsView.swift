import SwiftUI

struct SettingsView: View {
    @AppStorage(Prefs.settingsTab) private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag("general")
            VideoSettings().tabItem { Label("Video", systemImage: "film") }.tag("video")
            AudioSettings().tabItem { Label("Audio", systemImage: "speaker.wave.3") }.tag("audio")
            SubtitleSettings().tabItem { Label("Subtitles", systemImage: "captions.bubble") }.tag("subtitles")
        }
        .frame(width: 520)
        // The License tab is gone; a remembered selection of it would show an empty pane.
        .onAppear { if tab == "licence" { tab = "general" } }
    }
}

private struct GeneralSettings: View {
    @AppStorage(Prefs.autoUpdateCheck) private var autoUpdate = true
    @AppStorage(Prefs.onlineDetails) private var onlineDetails = true
    @AppStorage(Prefs.titleCard) private var titleCard = true
    @AppStorage(Prefs.watchedList) private var watchedList = true
    @ObservedObject private var updater = Updater.shared
    /// What the cache of details and pictures holds, in bytes; nil until measured.
    @State private var cacheSize: Int64?
    @State private var clearingCache = false
    @State private var confirmingClearWatched = false

    var body: some View {
        Form {
            // "Resume videos where you left off" stood first, in a section of its own, until
            // 2026-12-02; it was taken out at the user's word and resuming is always on.
            Section {
                Toggle("Look up posters and details online", isOn: $onlineDetails)
                // The optional key field for a ratings service and its link were taken out at
                // the user's word, 2026-12-02; the paragraph that stood under this, 2026-11-20.
                Toggle("Show poster when a movie starts", isOn: $titleCard)
                // The details, posters and frames kept on this Mac, and a way to start them
                // again (2026-12-04): looked up afresh as each video is shown. What is cleared
                // is `MetadataLookup.clearableFolders`.
                LabeledContent {
                    Button("Clear Cached Details and Pictures") { clearCache() }
                        .disabled(clearingCache || cacheSize == 0)
                } label: {
                    Text(cacheWords)
                }
            } header: {
                Text("Film and show details")
            }
            // A little room before the watched list (the user's word, 2026-12-02): an empty
            // section adds 10 points to the 10 between boxes and draws nothing. A footer spacer
            // adds at least 30 (the user found that a line too many), and padding on the next
            // section goes inside its box. macOS has no listSectionSpacing.
            Section {}
            // Above Updates since 1.1.3 (the user's call, 2026-11-20).
            Section {
                Toggle("Keep a list of the videos you watch", isOn: $watchedList)
                // Clear… beside Export… (2026-12-04), after asking, as Delete File does.
                HStack {
                    Button("Export…") { WatchedList.exportCSV() }
                    Button("Clear…") { confirmingClearWatched = true }
                }
                // The paragraph under these (where the list is kept, what Export saves) was
                // taken out at the user's word, 2026-12-02.
            }
            if Updater.isAvailable {
                Section("Updates") {
                    Toggle("Check for updates automatically", isOn: $autoUpdate)
                    LabeledContent {
                        Button("Check Now") { Updater.shared.checkNow() }
                            .disabled(updater.status == .checking)
                    } label: {
                        Text(Updater.lastCheckText(updater.lastCheck))
                        Text(updateWords)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { await measureCache() }
        .alert("Do you really want to clear the list of videos you watched?", isPresented: $confirmingClearWatched) {
            Button("Clear List", role: .destructive) { WatchedList.clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every video is taken off the list. This can't be undone.")
        }
        // The ffmpeg section (which copy is in use, Choose Folder…) and the paragraph under the
        // poster checkbox were taken out at the user's word, 2026-11-20. A folder chosen
        // before is still honored by `FFmpeg.tool`; only the way to pick one here is gone.
        // Measured off screen: 426 points of content with Updates (2026-12-04, with the cache
        // row and Clear… under the watched list; 385 before them, 375 before the room above the
        // watched list, 441 before the resume switch was taken out; 493 before the watched
        // list's paragraph; 571 before the key field and its link), so the same room below it
        // as the other panes (56 points). The Updates section is 110 of it.
        .frame(height: Updater.isAvailable ? 482 : 372)
    }

    private var cacheWords: String {
        guard let cacheSize else { return "Measuring\u{2026}" }
        if cacheSize == 0 { return "Nothing cached" }
        return ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file) + " cached"
    }

    private func measureCache() async {
        cacheSize = await Task.detached(priority: .utility) { MetadataLookup.cacheSize() }.value
    }

    private func clearCache() {
        clearingCache = true
        Task {
            await MetadataLookup.shared.clearCache()
            await measureCache()
            clearingCache = false
        }
    }

    private var updateWords: String {
        switch updater.status {
        case .unknown: "Driftcast \(AppVersion.installed)"
        case .checking: "Checking for updates…"
        case .upToDate: "Driftcast \(AppVersion.installed) is the newest version"
        case .available(let release): "Version \(release.name) is available"
        case .failed: "The last check couldn't reach GitHub"
        }
    }

}

private struct VideoSettings: View {
    @AppStorage(Prefs.hardwareEncoding) private var hardware = true
    @AppStorage(Prefs.videoBitrate) private var bitrate = 12
    @AppStorage(Prefs.maxResolution) private var maxResolution = 2160
    @AppStorage(Prefs.castHEVC) private var castHEVC = EncoderSettings.CastHEVC.auto.rawValue

    var body: some View {
        Form {
            Section {
                Toggle("Convert on the GPU", isOn: $hardware)
                Picker("Conversion quality", selection: $bitrate) {
                    Text("Low (6 Mbps)").tag(6)
                    Text("Medium (12 Mbps)").tag(12)
                    Text("High (20 Mbps)").tag(20)
                    Text("Very high (30 Mbps)").tag(30)
                }
                Picker("Maximum resolution", selection: $maxResolution) {
                    Text("4K").tag(2160)
                    Text("1080p").tag(1080)
                    Text("720p").tag(720)
                }
                // "Always convert video" stood here until 2026-12-02: one video at a time now,
                // with Convert This Video, and by itself for one that fails untouched.
            } footer: {
                // "4K uses twice the bit rate shown above." ended this until 2026-12-02 (the user's word).
                Text("Video your TV can already play is sent unchanged. Anything else is converted, on the GPU when possible.")
            }
            Section {
                Picker("HEVC on Chromecast", selection: $castHEVC) {
                    Text("Automatic").tag(EncoderSettings.CastHEVC.auto.rawValue)
                    Text("Always").tag(EncoderSettings.CastHEVC.on.rawValue)
                    Text("Never").tag(EncoderSettings.CastHEVC.off.rawValue)
                }
            } footer: {
                Text("Automatic sends HEVC and HDR video unchanged to newer Chromecasts (Ultra, Google TV and TVs with Chromecast built in) and converts it for older ones.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 353)   // 297 points of content, measured off screen (2026-12-02, without "Always convert video"); the window sizes to this
    }
}

private struct AudioSettings: View {
    @AppStorage(Prefs.appleSurround) private var appleSurround = EncoderSettings.AppleSurround.eac3.rawValue
    @AppStorage(Prefs.castAudioCodec) private var castAudio = EncoderSettings.CastAudio.aac.rawValue
    @AppStorage(Prefs.castPassthrough) private var passthrough = false
    @AppStorage(Prefs.audioLanguage) private var language = "en"

    var body: some View {
        Form {
            Section {
                LanguagePicker(title: "Preferred audio language", selection: $language)
            }
            Section {
                Picker("Surround sound conversion", selection: $appleSurround) {
                    Text("Dolby Digital Plus 5.1").tag(EncoderSettings.AppleSurround.eac3.rawValue)
                    Text("Lossless FLAC (tvOS 14 or later)").tag(EncoderSettings.AppleSurround.flac.rawValue)
                    Text("Stereo AAC").tag(EncoderSettings.AppleSurround.stereo.rawValue)
                }
            } header: {
                Text("Apple TV and AirPlay")
            } footer: {
                Text("Dolby Digital, Dolby Digital Plus (with Atmos) and FLAC are sent unchanged. Apple TV can't play DTS or Dolby TrueHD, so those are converted to the format chosen above.")
            }
            Section {
                Picker("Stereo codec", selection: $castAudio) {
                    Text("AAC").tag(EncoderSettings.CastAudio.aac.rawValue)
                    Text("Opus").tag(EncoderSettings.CastAudio.opus.rawValue)
                }
                Toggle("Pass through Dolby surround", isOn: $passthrough)
            } header: {
                Text("Chromecast")
            } footer: {
                Text("Turn on pass-through only if your Chromecast is connected to a receiver or TV that decodes Dolby Digital.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 440)
    }
}

private struct SubtitleSettings: View {
    @AppStorage(Prefs.subtitleLanguage) private var language = "en"
    @AppStorage(Prefs.subtitleAuto) private var auto = SubtitleAuto.foreign.rawValue
    @AppStorage(Prefs.autoInstallSubtitles) private var autoInstall = true
    @AppStorage(Prefs.hideSubtitleNotices) private var hideNotices = false
    @AppStorage(Prefs.subtitleScale) private var scale = 1.0
    @AppStorage(Prefs.castSubtitleStyle) private var castStyle = CastSubtitleStyle.outline.rawValue
    @AppStorage(Prefs.subtitleEncoding) private var encoding = ""

    var body: some View {
        Form {
            // First, because it decides whether the rest of the page matters: with it on, the
            // sections below are grayed out.
            Section {
                // The paragraph that stood under this (what the switch turns off) was taken
                // out at the user's word, 2026-11-20.
                Toggle("I don't care about subtitles", isOn: $hideNotices)
            } footer: {
                // Two blank lines' room before the caption settings (the user's word, 2026-12-02).
                Color.clear.frame(height: 2)
            }
            Section {
                LanguagePicker(title: "Closed caption language", selection: $language)
                    .dimmedWhenDisabled()
                // One menu for the one setting (the user's call, 2026-12-02). Until then it was two
                // switches, "Always turn on closed captions" and "Turn them on when the audio is in
                // another language", the second grayed out while the first was on.
                Picker("Turn on closed captions", selection: $auto) {
                    Text("Always").tag(SubtitleAuto.always.rawValue)
                    Text("When the audio is in another language").tag(SubtitleAuto.foreign.rawValue)
                    Text("Never").tag(SubtitleAuto.never.rawValue)
                }
                .dimmedWhenDisabled()
                // "Search OpenSubtitles when the video has none in this language" and the
                // paragraph under this section were taken out at the user's word, 2026-12-01.
            }
            .disabled(hideNotices)
            // On by default (the user's request, 2026-12-01). A section of its own: it decides
            // what is added to a video, not what comes on, which the rules above decide.
            Section {
                Toggle("Automatically install subtitles", isOn: $autoInstall)
                    .dimmedWhenDisabled()
                    .disabled(!OpenSubtitlesClient.hasKey)
            } footer: {
                Text("When there is an exact match found on OpenSubtitles.")
            }
            .disabled(hideNotices)
            Section {
                // "Convert picture subtitles to text" stood above this until 2026-12-02; it was
                // taken out at the user's word, as OCR falls back to drawing them in by itself.
                LabeledContent("Subtitle size") {
                    HStack {
                        Slider(value: $scale, in: SubtitleSize.range, step: SubtitleSize.step)
                        Text(SubtitleSize.label(scale)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                .dimmedWhenDisabled()
                // The paragraph that stood under this and the OCR switch (what the conversion
                // costs, where the size applies) was taken out at the user's word, 2026-11-20.
                // Named for Chromecast: an AirPlay TV draws subtitles in its own caption style
                // (2026-12-04).
                Picker("Subtitle style on Chromecast", selection: $castStyle) {
                    Text("Outline").tag(CastSubtitleStyle.outline.rawValue)
                    Text("Dark Box").tag(CastSubtitleStyle.darkBox.rawValue)
                }
                .dimmedWhenDisabled()
            }
            .disabled(hideNotices)
            Section {
                // UTF-8 isn't in the list: such files are always recognized, whatever is picked.
                Picker("Text encoding", selection: $encoding) {
                    Text("Automatic").tag("")
                    Divider()
                    ForEach(SubtitleEncoding.legacy) { Text($0.title).tag($0.id) }
                }
                .dimmedWhenDisabled()
            } footer: {
                Text("For older subtitle files. UTF-8 files are always recognized.")
            }
            .disabled(hideNotices)
        }
        .formStyle(.grouped)
        .frame(height: 495)   // 440 points of content, measured off screen (2027-01-01, with "Text encoding"; 369 before it); the window sizes to this
    }
}

/// In a grouped form macOS dims a disabled setting's control and leaves its title at full
/// strength, so a page that has been switched off doesn't look it. This grays the title too,
/// in the system's color for a control that can't be used.
private struct DimmedWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.foregroundStyle(isEnabled ? AnyShapeStyle(.foreground) : AnyShapeStyle(Color(nsColor: .disabledControlTextColor)))
    }
}

private extension View {
    /// Goes before the row's own `.disabled`, so that it sits inside what is disabled.
    func dimmedWhenDisabled() -> some View { modifier(DimmedWhenDisabled()) }
}

private struct LanguagePicker: View {
    let title: String
    @Binding var selection: String

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(Lang.common, id: \.self) { code in
                Text(Lang.name(code) ?? code).tag(code)
            }
            if !Lang.common.contains(selection), !selection.isEmpty {
                Text(Lang.name(selection) ?? selection).tag(selection)
            }
        }
    }
}
