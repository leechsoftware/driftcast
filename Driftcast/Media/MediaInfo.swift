import Foundation

/// What ffprobe reports about a file, reduced to what playback decisions need.
struct MediaInfo: Hashable, Sendable {
    struct Video: Hashable, Sendable {
        var index: Int
        var codec: String
        var codecTag: String
        var profile: String?
        /// H.264 / HEVC level as ffprobe reports it (41 = 4.1, 120 = HEVC 4.0); 0 when unknown.
        var level: Int = 0
        var pixFmt: String
        var width: Int
        var height: Int
        var fps: Double
        var colorTransfer: String?
        var isDolbyVision: Bool
        /// "progressive", or "tt" / "bb" / "tb" / "bt" for interlaced video; nil when unknown.
        var fieldOrder: String? = nil
        /// Clockwise rotation stored in the file (90, 180, 270). `width` and `height` are already
        /// the picture as it is shown, so a phone's portrait video reads as portrait.
        var rotation: Int = 0
        /// Dolby Vision profile (5, 7, 8...) and base-layer compatibility id, when there is one.
        var dolbyVisionProfile: Int? = nil
        var dolbyVisionCompatibility: Int? = nil

        var isInterlaced: Bool { ["tt", "bb", "tb", "bt"].contains(fieldOrder ?? "") }

        /// Profile 5 has no HDR10 or SDR base layer: shown without Dolby Vision it comes out
        /// green and purple, so it has to be labeled for what it is.
        var needsDolbyVisionTag: Bool { codec == "hevc" && dolbyVisionProfile != nil && dolbyVisionCompatibility == 0 }

        var bitDepth: Int {
            if pixFmt.contains("12") { return 12 }
            if pixFmt.contains("10") || pixFmt == "p010le" { return 10 }
            return 8
        }

        var isHDR: Bool { colorTransfer == "smpte2084" || colorTransfer == "arib-std-b67" || isDolbyVision }

        /// Named by the short side, so a phone's 1080x1920 portrait video is 1080p, not 1440p;
        /// a wide film counts its width as if it were 16:9.
        var resolutionName: String {
            let long = max(width, height), short = min(width, height) > 0 ? min(width, height) : long
            switch max(short, long * 9 / 16) {
            case 2000...: return "4K"
            case 1300...: return "1440p"
            case 1000...: return "1080p"
            case 700...: return "720p"
            case 560...: return "576p"
            case 1..<560: return "\(short)p"
            default: return "\(width)x\(height)"
            }
        }

        var hdrName: String? {
            if isDolbyVision { return "Dolby Vision" }
            if colorTransfer == "smpte2084" { return "HDR10" }
            if colorTransfer == "arib-std-b67" { return "HLG" }
            return nil
        }

        /// "8K", "4K", "HD" or "SD", the way a streaming service marks a title; measured like
        /// `resolutionName` (a wide film by its width, a portrait video by its short side).
        var definitionName: String? {
            let long = max(width, height), short = min(width, height) > 0 ? min(width, height) : long
            switch max(short, long * 9 / 16) {
            case 4000...: return "8K"
            case 2000...: return "4K"
            case 700...: return "HD"
            case 1...: return "SD"
            default: return nil
            }
        }

        /// The picture's quality in a few words, for the video window's title: "1080p",
        /// "4K HDR10", "4K Dolby Vision". The file's own, before any conversion for a screen.
        var qualityName: String { [resolutionName, hdrName].compactMap { $0 }.joined(separator: " ") }

        var summary: String {
            var parts = [Codecs.videoName(codec), resolutionName]
            if let hdr = hdrName { parts.append(hdr) } else if bitDepth > 8 { parts.append("\(bitDepth)-bit") }
            return parts.joined(separator: " ")
        }
    }

    struct Audio: Hashable, Identifiable, Sendable {
        var index: Int
        var codec: String
        var profile: String?
        var channels: Int
        var language: String?
        var title: String?
        var isDefault: Bool
        var sampleRate: Int = 0
        /// A track that describes the picture for people who can't see it: flagged so in the
        /// file, or named so ("Audio Description", "Descriptive Audio", "Described Video").
        var isDescription = false
        var id: Int { index }

        var codecName: String { Codecs.audioName(codec, profile: profile) }

        /// Whether a track's flags or name say it is an audio description.
        static func isDescription(title: String?, visualImpaired: Bool) -> Bool {
            if visualImpaired { return true }
            guard let t = title?.lowercased() else { return false }
            return ["audio description", "audio-description", "descriptive", "described video"].contains { t.contains($0) }
        }

        var label: String {
            var parts: [String] = []
            if let l = Lang.name(language) { parts.append(l) }
            parts.append("\(codecName) \(Codecs.channelName(channels))")
            if let t = title, !t.isEmpty, t != parts.first { parts.append(t) }
            return parts.joined(separator: " · ")
        }
    }

    struct Subtitle: Hashable, Identifiable, Sendable {
        var index: Int
        var codec: String
        var language: String?
        var title: String?
        var isDefault: Bool
        var isForced: Bool
        var id: Int { index }

        static let pictureCodecs: Set<String> = ["hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle", "xsub"]
        static let textCodecs: Set<String> = ["subrip", "ass", "ssa", "webvtt", "mov_text", "text", "srt", "microdvd", "subviewer", "jacosub", "sami", "realtext", "stl", "mpl2", "pjs", "vplayer"]

        var isPicture: Bool { Self.pictureCodecs.contains(codec) }
        var isSupported: Bool { isPicture || Self.textCodecs.contains(codec) }
    }

    var duration: Double
    var formatName: String
    var bitRate: Int?
    var video: Video?
    var audio: [Audio]
    var subtitles: [Subtitle]
    /// Where the file's own clock starts. Transport streams often start hours in; everything
    /// else in Driftcast counts from the start of the film, so this is subtracted where it matters.
    var startTime: Double = 0
    /// Thirty days. A longer length read from a file is taken as a damaged header's (`parse`).
    static let longestBelievable: Double = 30 * 24 * 3600
    /// The title written into the file itself, often its release name
    /// ("The.Sopranos.S04E07.1080p.BluRay.x265-RARBG"). A TV reading the file shows it.
    var embeddedTitle: String? = nil
    /// Where the end credits start, from the file's own chapter list ("End Credits",
    /// "Abspann"), counted from the start of the film. Most files don't mark them.
    var creditsStart: Double? = nil
    /// The file holds a still picture that isn't its video: an album's cover in a sound file.
    var hasCoverArt = false
    /// There is something to take a poster frame from: a video, or a cover. A sound file with
    /// neither has none, and ffmpeg was started for it every time its row was drawn, to fail
    /// (until 1.1.7 build 24).
    var hasPicture: Bool { video != nil || hasCoverArt }

    /// The file's container by name: one, not ffprobe's list of every format its reader
    /// covers ("mov,mp4,m4a,3gp,3g2,mj2", the user's report, 2026-11-20). Where one reader
    /// covers several, the file's extension says which this is; a file whose extension
    /// doesn't belong to the reader that opened it is named by the reader.
    static func containerName(formatName: String, file: URL) -> String {
        let ext = file.pathExtension.lowercased()
        let names: [String: String] = [
            "mp4": "MP4", "m4v": "MP4 (M4V)", "m4a": "MP4 audio (M4A)", "mov": "QuickTime (MOV)",
            "3gp": "3GP", "3g2": "3G2", "mj2": "Motion JPEG 2000",
            "mkv": "Matroska (MKV)", "mk3d": "Matroska 3D", "mka": "Matroska audio", "webm": "WebM",
            "avi": "AVI", "divx": "DivX (AVI)", "ts": "MPEG transport stream", "m2ts": "Blu-ray (M2TS)",
            "mts": "AVCHD (MTS)", "mpg": "MPEG", "mpeg": "MPEG", "vob": "DVD (VOB)", "wmv": "Windows Media",
            "asf": "Windows Media (ASF)", "flv": "Flash Video", "ogv": "Ogg", "ogg": "Ogg", "ogm": "Ogg",
            "mxf": "MXF", "dv": "DV", "rm": "RealMedia", "rmvb": "RealMedia", "mp3": "MP3", "flac": "FLAC",
            "wav": "WAV", "aac": "AAC", "opus": "Opus",
        ]
        let readerOf: [String: String] = [
            "mp4": "mov", "m4v": "mov", "m4a": "mov", "mov": "mov", "3gp": "mov", "3g2": "mov", "mj2": "mov",
            "mkv": "matroska", "mk3d": "matroska", "mka": "matroska", "webm": "matroska",
            "ts": "mpegts", "m2ts": "mpegts", "mts": "mpegts", "wmv": "asf", "asf": "asf",
            "ogv": "ogg", "ogg": "ogg", "ogm": "ogg", "mpg": "mpeg", "mpeg": "mpeg", "vob": "mpeg",
            "rm": "rm", "rmvb": "rm", "avi": "avi", "divx": "avi", "wav": "wav",
        ]
        let family = formatName.split(separator: ",").map(String.init)
        guard let first = family.first else { return names[ext] ?? "Unknown" }
        if family.contains(readerOf[ext] ?? ext) { return names[ext] ?? ext.uppercased() }
        let readers: [String: String] = ["matroska": "Matroska (MKV)", "mov": "QuickTime (MOV)", "mpegts": "MPEG transport stream",
                                         "avi": "AVI", "asf": "Windows Media (ASF)", "ogg": "Ogg", "flv": "Flash Video", "mpeg": "MPEG"]
        return readers[first] ?? first.uppercased()
    }

    var summary: String {
        var parts: [String] = []
        if let v = video { parts.append(v.summary) }
        if let a = audio.first(where: \.isDefault) ?? audio.first { parts.append("\(a.codecName) \(Codecs.channelName(a.channels))") }
        if audio.count > 1 { parts.append("\(audio.count) audio tracks") }
        if !subtitles.isEmpty { parts.append(subtitles.count == 1 ? "1 subtitle" : "\(subtitles.count) subtitles") }
        return parts.joined(separator: " · ")
    }
}

/// A mark under a video's title in the details panel for what its file holds, drawn like the
/// marks on Netflix's details screen (the user's request and pattern, 2026-12-12): "HD" in an
/// outlined box, the sound as a bold word over a small one beside an icon ("Spatial Audio"
/// there, "Dolby Atmos" here), "AD" with sound waves, a captions bubble. Read from the file,
/// so they say what it has, not what a TV is sent: a 4K HDR10 film converted for an older TV
/// is still marked 4K and HDR10.
struct FeatureBadge: Hashable, Sendable {
    enum Look: Hashable, Sendable {
        /// Words in an outlined box: "HD", "4K", "5.1", "HDR10".
        case boxed
        /// Words in a filled gray box: an age rating, "TV-MA".
        case filled
        /// A bold word over a small one, after an icon when there is one: "Dolby" over "Atmos".
        case stacked(top: String, bottom: String, icon: Icon?)
        /// A bold slanted "AD" with sound waves after it.
        case audioDescription
        /// An SF Symbol alone.
        case symbol(String)
    }

    enum Icon: Hashable, Sendable {
        /// A head among sound waves: sound placed around the listener (Dolby Atmos, DTS:X).
        case spatial
    }

    /// What the mark says, for a boxed mark the words in the box.
    var text: String
    /// Said in the tooltip and to VoiceOver: "4K Ultra HD, 3840 × 2160".
    var help: String
    var look: Look = .boxed
    /// A green checkmark at the mark's lower right: on the captions mark, subtitles from
    /// OpenSubtitles that were installed by themselves (the user's request, 2026-12-12).
    var checked = false
}

extension MediaInfo {
    /// The marks for this file, in the order Netflix shows them: the picture's size, its HDR,
    /// the best sound, surround channels, an audio description, then subtitles. `subtitles`
    /// counts the ones to choose from, in the file and beside it; `subtitlesInstalledByThemselves`
    /// puts a green checkmark on their mark.
    func featureBadges(subtitles: Int, subtitlesInstalledByThemselves: Bool = false) -> [FeatureBadge] {
        var badges: [FeatureBadge] = []
        if let v = video, let grade = v.definitionName {
            let size = "\(v.width) × \(v.height)"
            switch grade {
            case "8K": badges.append(FeatureBadge(text: grade, help: "8K, \(size)"))
            case "4K": badges.append(FeatureBadge(text: grade, help: "4K Ultra HD, \(size)"))
            case "HD": badges.append(FeatureBadge(text: grade, help: "HD \(v.resolutionName), \(size)"))
            default: badges.append(FeatureBadge(text: grade, help: "Standard definition, \(size)"))
            }
            if let hdr = v.hdrName {
                let profile = v.dolbyVisionProfile.map { ", profile \($0)" } ?? ""
                let help = "\(hdr) high dynamic range\(profile)"
                if v.isDolbyVision {
                    badges.append(FeatureBadge(text: hdr, help: help, look: .stacked(top: "Dolby", bottom: "Vision", icon: nil)))
                } else {
                    badges.append(FeatureBadge(text: hdr, help: help))
                }
            }
        }
        if let best = audio.compactMap({ track in Self.sound(track).map { (sound: $0, track: track) } })
            .max(by: { $0.sound.rank < $1.sound.rank }) {
            let s = best.sound
            let language = Lang.name(best.track.language).map { ", \($0)" } ?? ""
            badges.append(FeatureBadge(text: s.name, help: "\(s.name) sound\(language)",
                                       look: .stacked(top: s.top, bottom: s.bottom, icon: s.spatial ? .spatial : nil)))
        }
        if let most = audio.map(\.channels).max(), most >= 6 {
            let layout = Codecs.channelName(most)
            badges.append(FeatureBadge(text: layout, help: "\(layout) surround sound"))
        }
        if audio.contains(where: \.isDescription) {
            badges.append(FeatureBadge(text: "AD", help: "Audio description", look: .audioDescription))
        }
        if subtitles > 0 {
            var help = subtitles == 1 ? "1 subtitle" : "\(subtitles) subtitles"
            if subtitlesInstalledByThemselves { help += ", installed automatically from OpenSubtitles" }
            badges.append(FeatureBadge(text: "Subtitles", help: help, look: .symbol("captions.bubble"),
                                       checked: subtitlesInstalledByThemselves))
        }
        return badges
    }

    /// A track's sound as it is marked, ranked so the best of a file's tracks is the one shown:
    /// its name, the name as a bold word over a small one, and whether it is placed around the
    /// listener. Nil for sound that isn't marked (AAC, MP3, FLAC, PCM...).
    static func sound(_ a: Audio) -> (rank: Int, name: String, top: String, bottom: String, spatial: Bool)? {
        let profile = a.profile ?? ""
        if a.codec == "truehd" || a.codec == "eac3", profile.contains("Atmos") { return (7, "Dolby Atmos", "Dolby", "Atmos", true) }
        if a.codec == "dts", profile.contains("DTS:X") { return (6, "DTS:X", "DTS:X", "Audio", true) }
        switch a.codec {
        case "truehd": return (5, "Dolby TrueHD", "Dolby", "TrueHD", false)
        case "dts" where profile.contains("MA"): return (4, "DTS-HD Master Audio", "DTS-HD", "Master Audio", false)
        case "eac3": return (3, "Dolby Digital Plus", "Dolby", "Digital Plus", false)
        case "dts" where profile.contains("HRA") || profile.contains("HD"): return (3, "DTS-HD", "DTS-HD", "Audio", false)
        case "ac3": return (2, "Dolby Digital", "Dolby", "Digital", false)
        case "dts": return (1, "DTS", "DTS", "Audio", false)
        default: return nil
        }
    }
}

enum Codecs {
    static func videoName(_ codec: String) -> String {
        switch codec {
        case "h264": return "H.264"
        case "hevc": return "HEVC"
        case "av1": return "AV1"
        case "vp9": return "VP9"
        case "vp8": return "VP8"
        case "mpeg4": return "MPEG-4"
        case "mpeg2video": return "MPEG-2"
        case "mpeg1video": return "MPEG-1"
        case "msmpeg4v3": return "DivX 3"
        case "wmv3", "wmv2", "wmv1": return "WMV"
        case "vc1": return "VC-1"
        case "prores": return "ProRes"
        default: return codec.uppercased()
        }
    }

    static func audioName(_ codec: String, profile: String? = nil) -> String {
        switch codec {
        case "aac": return profile?.contains("HE") == true ? "HE-AAC" : "AAC"
        case "ac3": return "Dolby Digital"
        case "eac3": return profile?.contains("Atmos") == true ? "Dolby Digital+ Atmos" : "Dolby Digital+"
        case "truehd": return profile?.contains("Atmos") == true ? "TrueHD Atmos" : "Dolby TrueHD"
        case "dts":
            if let p = profile, p.contains("MA") { return "DTS-HD MA" }
            if let p = profile, p.contains("HRA") || p.contains("HD") { return "DTS-HD" }
            return "DTS"
        case "flac": return "FLAC"
        case "opus": return "Opus"
        case "vorbis": return "Vorbis"
        case "mp3": return "MP3"
        case "mp2": return "MP2"
        case "alac": return "ALAC"
        case let c where c.hasPrefix("pcm_"): return "PCM"
        case "wmav2", "wmapro": return "WMA"
        default: return codec.uppercased()
        }
    }

    static func channelName(_ channels: Int) -> String {
        switch channels {
        case 1: return "Mono"
        case 2: return "Stereo"
        case 3: return "2.1"
        case 6: return "5.1"
        case 7: return "6.1"
        case 8: return "7.1"
        default: return "\(channels)ch"
        }
    }

    static func subtitleName(_ codec: String) -> String {
        switch codec {
        case "subrip", "srt": return "SRT"
        case "ass", "ssa": return "ASS"
        case "webvtt": return "WebVTT"
        case "mov_text": return "Text"
        case "hdmv_pgs_subtitle": return "PGS"
        case "dvd_subtitle": return "VobSub"
        case "dvb_subtitle": return "DVB"
        default: return codec.uppercased()
        }
    }
}

/// Runs ffprobe and caches results per file.
actor MediaProbe {
    static let shared = MediaProbe()

    /// What identifies one version of a file: a recording still growing, or a file replaced
    /// under the same name while Driftcast is open, is probed again.
    struct Stamp: Hashable, Sendable {
        var modified: Date?
        var size: Int64?

        init(_ url: URL) {
            // Read afresh each time: a URL keeps the resource values it read once.
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            modified = attributes?[.modificationDate] as? Date
            size = (attributes?[.size] as? NSNumber)?.int64Value
        }
    }

    /// Longest a probe may take. Reading a file's header takes a second or two even on a
    /// network disk; one that has stopped answering would otherwise hold a slot for good, and
    /// four of them stopped every probe after, the one playback waits on included.
    static let probeTimeout = 45.0
    /// Counting every packet of a file reads all of it, so this one may take longer.
    static let countTimeout = 300.0

    private var cache: [URL: (stamp: Stamp, info: MediaInfo)] = [:]
    private var inFlight: [URL: Task<MediaInfo, Error>] = [:]
    private let limiter = AsyncLimiter(4)

    func cached(_ url: URL) -> MediaInfo? { cache[url]?.info }

    /// Not isolated: reading the file's date and size can block on a slow disk, and that must
    /// not hold up probes of other files.
    nonisolated func probe(_ url: URL) async throws -> MediaInfo {
        try await probe(url, stamp: Stamp(url))
    }

    private func probe(_ url: URL, stamp: Stamp) async throws -> MediaInfo {
        if let entry = cache[url], entry.stamp == stamp { return entry.info }
        if let task = inFlight[url] { return try await task.value }
        let limiter = self.limiter
        let task = Task<MediaInfo, Error> {
            guard let exe = FFmpeg.ffprobe else { throw FFmpegError.notFound }
            await limiter.acquire()
            do {
                let data = try await FFmpeg.run(exe, ["-v", "error", "-print_format", "json", "-show_format", "-show_streams", "-show_chapters", url.path],
                                                timeout: Self.probeTimeout)
                var info = try Self.parse(data)
                if info.duration <= 0, let v = info.video { info.duration = await Self.measureDuration(exe, url, video: v) }
                await limiter.release()
                return info
            } catch is FFmpeg.TimedOut {
                await limiter.release()
                throw FFmpegError.failed("\(url.lastPathComponent) didn't answer within \(Int(Self.probeTimeout)) seconds. If it is on a network or external disk, check that the disk is connected and awake.")
            } catch {
                await limiter.release()
                throw error
            }
        }
        inFlight[url] = task
        defer { inFlight[url] = nil }
        let info = try await task.value
        cache[url] = (stamp, info)
        return info
    }

    /// Files that don't say how long they are (raw .h264 / .hevc streams, some recordings):
    /// counts the video's packets. Zero when that doesn't work either.
    private static func measureDuration(_ exe: URL, _ url: URL, video: MediaInfo.Video) async -> Double {
        guard video.fps > 0, let data = try? await FFmpeg.run(exe, ["-v", "error", "-select_streams", "\(video.index)", "-count_packets",
                                                                    "-show_entries", "stream=nb_read_packets", "-of", "csv=p=0", url.path],
                                                              timeout: countTimeout) else { return 0 }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: ",\n "))
        return Double(text).map { $0 / video.fps } ?? 0
    }

    static func parse(_ data: Data) throws -> MediaInfo {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FFmpegError.failed("ffprobe returned unreadable output.")
        }
        let format = root["format"] as? [String: Any] ?? [:]
        let streams = root["streams"] as? [[String: Any]] ?? []
        var duration = Double(format["duration"] as? String ?? "") ?? 0
        var video: MediaInfo.Video?
        var audio: [MediaInfo.Audio] = []
        var subs: [MediaInfo.Subtitle] = []
        var cover = false

        for s in streams {
            let index = s["index"] as? Int ?? 0
            let codec = s["codec_name"] as? String ?? "unknown"
            let tags = s["tags"] as? [String: Any] ?? [:]
            let language = (tags["language"] ?? tags["LANGUAGE"]) as? String
            let title = (tags["title"] ?? tags["TITLE"]) as? String
            let disposition = s["disposition"] as? [String: Any] ?? [:]
            let isDefault = (disposition["default"] as? Int) == 1
            let isForced = (disposition["forced"] as? Int) == 1

            switch s["codec_type"] as? String {
            case "video":
                if (disposition["attached_pic"] as? Int) == 1 { cover = true; continue }
                if video != nil { continue }
                let fps = parseRate(s["avg_frame_rate"] as? String) ?? parseRate(s["r_frame_rate"] as? String) ?? 0
                // Cover art without the attached-picture flag: a still image has no frame rate.
                // Motion JPEG from older cameras is real video and does have one.
                if ["mjpeg", "png", "bmp"].contains(codec), fps <= 0 || Int(s["nb_frames"] as? String ?? "") == 1 { cover = true; continue }
                let sideData = s["side_data_list"] as? [[String: Any]] ?? []
                let dovi = sideData.first { ($0["side_data_type"] as? String)?.contains("DOVI") == true }
                let matrix = sideData.first { $0["rotation"] != nil }
                let turn = (((matrix?["rotation"] as? Int) ?? 0) % 360 + 360) % 360
                var width = s["width"] as? Int ?? 0, height = s["height"] as? Int ?? 0
                if turn == 90 || turn == 270 { swap(&width, &height) }
                video = MediaInfo.Video(
                    index: index, codec: codec,
                    codecTag: s["codec_tag_string"] as? String ?? "",
                    profile: s["profile"] as? String,
                    level: max(0, s["level"] as? Int ?? 0),
                    pixFmt: s["pix_fmt"] as? String ?? "yuv420p",
                    width: width, height: height,
                    fps: fps,
                    colorTransfer: s["color_transfer"] as? String,
                    isDolbyVision: dovi != nil,
                    fieldOrder: s["field_order"] as? String,
                    rotation: turn,
                    dolbyVisionProfile: dovi?["dv_profile"] as? Int,
                    dolbyVisionCompatibility: dovi?["dv_bl_signal_compatibility_id"] as? Int)
                if duration == 0 { duration = Double(s["duration"] as? String ?? "") ?? 0 }
            case "audio":
                audio.append(MediaInfo.Audio(index: index, codec: codec, profile: s["profile"] as? String,
                                             channels: s["channels"] as? Int ?? 2, language: language,
                                             title: title, isDefault: isDefault,
                                             sampleRate: Int(s["sample_rate"] as? String ?? "") ?? 0,
                                             isDescription: MediaInfo.Audio.isDescription(
                                                title: title, visualImpaired: (disposition["visual_impaired"] as? Int) == 1)))
            case "subtitle":
                let sub = MediaInfo.Subtitle(index: index, codec: codec, language: language, title: title,
                                             isDefault: isDefault, isForced: isForced)
                if sub.isSupported { subs.append(sub) }
            default:
                continue
            }
        }
        // A length no film has (a damaged header can say billions of seconds) counts as not
        // known: the stream's lists have an entry for every few seconds of it.
        if !duration.isFinite || duration < 0 || duration > MediaInfo.longestBelievable { duration = 0 }
        let bitRate = Int(format["bit_rate"] as? String ?? "")
        let formatTags = format["tags"] as? [String: Any] ?? [:]
        let formatTitle = ((formatTags["title"] ?? formatTags["TITLE"]) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let startTime = Double(format["start_time"] as? String ?? "") ?? 0
        return MediaInfo(duration: duration, formatName: format["format_name"] as? String ?? "",
                         bitRate: bitRate, video: video, audio: audio, subtitles: subs,
                         startTime: startTime, embeddedTitle: formatTitle,
                         creditsStart: creditsStart(root["chapters"] as? [[String: Any]] ?? [],
                                                    startTime: startTime, duration: duration),
                         hasCoverArt: cover)
    }

    /// The start of the first chapter named for the credits in the second half: an "Opening
    /// Credits" chapter near the start isn't the end, and a "Post-Credits Scene" chapter comes
    /// after the credits have begun.
    static func creditsStart(_ chapters: [[String: Any]], startTime: Double, duration: Double) -> Double? {
        for chapter in chapters {
            let tags = chapter["tags"] as? [String: Any] ?? [:]
            let title = ((tags["title"] ?? tags["TITLE"]) as? String ?? "")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            guard isCreditsTitle(title),
                  let start = Double(chapter["start_time"] as? String ?? "") else { continue }
            let at = start - startTime
            if at > duration / 2 && at < duration { return at }
        }
        return nil
    }

    /// Chapter names for end credits, compared after folding case and accents.
    private static let creditsWords = ["end title", "closing title", "abspann", "generique", "titoli di coda",
                                       "aftiteling", "eftertext", "rulletekst", "lopputekst", "титры"]

    /// "Credits" as a word of its own, or "End Credit": not "Credit Crunch" or "Accreditation".
    static func isCreditsTitle(_ folded: String) -> Bool {
        let words = folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if words.contains("credits") { return true }
        if words.contains("credit"), words.contains(where: ["end", "closing", "final", "roll"].contains) { return true }
        return creditsWords.contains { folded.contains($0) }
    }

    private static func parseRate(_ s: String?) -> Double? {
        guard let s else { return nil }
        let parts = s.split(separator: "/").compactMap { Double($0) }
        // "0/0" is ffprobe's "don't know"; returning nil lets the caller try the other rate.
        if parts.count == 2 { return parts[1] > 0 && parts[0] > 0 ? parts[0] / parts[1] : nil }
        return parts.first
    }
}
