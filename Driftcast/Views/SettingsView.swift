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
    @AppStorage(Prefs.resumePlayback) private var resume = true
    @AppStorage(Prefs.autoUpdateCheck) private var autoUpdate = true
    @AppStorage(Prefs.onlineDetails) private var onlineDetails = true
    @AppStorage(Prefs.titleCard) private var titleCard = true
    @AppStorage(Prefs.watchedList) private var watchedList = true
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Form {
            Section {
                Toggle("Resume videos where you left off", isOn: $resume)
            }
            Section {
                Toggle("Look up posters and details online", isOn: $onlineDetails)
                // The optional key field for a ratings service and its link were taken out at
                // the user's word, 2026-12-02; the paragraph that stood under this, 2026-11-20.
                Toggle("Show poster when a movie starts", isOn: $titleCard)
            } header: {
                Text("Film and show details")
            }
            // Above Updates since 1.1.3 (the user's call, 2026-11-20).
            Section {
                Toggle("Keep a list of the videos you watch", isOn: $watchedList)
                Button("Export…") { WatchedList.exportCSV() }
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
        // The ffmpeg section (which copy is in use, Choose Folder…) and the paragraph under the
        // poster checkbox were taken out at the user's word, 2026-11-20. A folder chosen
        // before is still honored by `FFmpeg.tool`; only the way to pick one here is gone.
        // Measured off screen: 441 points of content with Updates (493 before the watched list's
        // paragraph was taken out, 2026-12-02; 571 before the key field and its link were), so
        // the same room below it as the other panes (56 points).
        .frame(height: Updater.isAvailable ? 497 : 387)
    }

    private var updateWords: String {
        switch updater.status {
        case .unknown: "Driftcast \(AppVersion.installed)"
        case .checking: "Checking for updates…"
        case .upToDate: "Driftcast \(AppVersion.installed) is the newest version"
        case .available(let release): "Version \(release.version) is available"
        case .failed: "The last check couldn't reach GitHub"
        }
    }

}

private struct VideoSettings: View {
    @AppStorage(Prefs.hardwareEncoding) private var hardware = true
    @AppStorage(Prefs.videoBitrate) private var bitrate = 12
    @AppStorage(Prefs.maxResolution) private var maxResolution = 2160
    @AppStorage(Prefs.forceTranscode) private var force = false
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
                Toggle("Always convert video", isOn: $force)
            } footer: {
                Text("Video your TV can already play is sent unchanged. Anything else is converted, on the GPU when possible. 4K uses twice the bit rate shown above.")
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
        .frame(height: 390)   // 334 points of content, measured off screen (2026-12-02, with the shorter footers); the window sizes to this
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
    @AppStorage(Prefs.ocrSubtitles) private var ocr = true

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
                Toggle("Always turn on closed captions", isOn: Binding(
                    get: { auto == SubtitleAuto.always.rawValue },
                    set: { auto = $0 ? SubtitleAuto.always.rawValue : SubtitleAuto.never.rawValue }))
                    .dimmedWhenDisabled()
                Toggle("Turn them on when the audio is in another language", isOn: Binding(
                    get: { auto == SubtitleAuto.foreign.rawValue },
                    set: { auto = $0 ? SubtitleAuto.foreign.rawValue : SubtitleAuto.never.rawValue }))
                    .dimmedWhenDisabled()
                    .disabled(auto == SubtitleAuto.always.rawValue)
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
                Toggle("Convert picture subtitles (PGS, VobSub) to text", isOn: $ocr)
                    .dimmedWhenDisabled()
                LabeledContent("Subtitle size") {
                    HStack {
                        Slider(value: $scale, in: SubtitleSize.range, step: SubtitleSize.step)
                        Text(SubtitleSize.label(scale)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                .dimmedWhenDisabled()
                // The paragraph that stood under these two (what the conversion costs, where
                // the size applies) was taken out at the user's word, 2026-11-20.
            }
            .disabled(hideNotices)
        }
        .formStyle(.grouped)
        .frame(height: 459)   // 403 points of content, measured off screen (2026-12-02, with two blank lines under "I don't care about subtitles" and the one-line install footer); the window sizes to this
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
