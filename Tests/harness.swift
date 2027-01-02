import AVFoundation
import Combine
import Foundation
import Network
import Security

setvbuf(stdout, nil, _IOLBF, 0)   // a crash shouldn't lose the lines before it
let mediaDir = URL(fileURLWithPath: CommandLine.arguments[1])
let mkv = mediaDir.appendingPathComponent("Test.Movie.2024.1080p.mkv")
let mp4 = mediaDir.appendingPathComponent("simple.mp4")

// spin, await_, fetch, check and failures are in Tests/HarnessSupport/Helpers.swift, shared
// with the area test files beside it.

Prefs.register()
if let dir = ProcessInfo.processInfo.environment["DRIFTCAST_FFMPEG_DIR"] { Prefs.defaults.set(dir, forKey: Prefs.ffmpegDirectory) }
MediaServer.shared.start()

// Protobuf round trip
let enc = CastProto.encode(source: "sender-0", destination: "receiver-0", namespace: "urn:x-cast:com.google.cast.tp.heartbeat", payload: "{\"type\":\"PING\"}")
let dec = CastProto.decode(enc)
check(dec?.payload == "{\"type\":\"PING\"}" && dec?.destination == "receiver-0" && dec?.namespace.hasSuffix("heartbeat") == true, "Cast protobuf round trip")

// WebVTT parse
let cues = WebVTT.parse("WEBVTT\n\n00:01.000 --> 00:04.000\nA\n\n01:00:02.500 --> 01:00:03.000 align:start\nB\n")
check(cues.count == 2 && cues[0].start == 1 && cues[1].start == 3602.5, "WebVTT parse")
// A time that can't be real (infinite, not a number, past ~115 days) drops its cue where it is
// read, and any time is written out without trapping: `--> inf:00.000` in a .vtt beside a video
// crashed the app when it was served (2026-12-04).
let impossible = WebVTT.parse("WEBVTT\n\n00:00:01.000 --> inf:00.000\nA\n\n00:00:02.000 --> nan:00.000\nB\n\n1e300:00.000 --> 00:00:04.000\nC\n\n00:00:05.000 --> 00:00:06.000\nD\n")
check(impossible.map(\.text) == ["D"], "WebVTT: cues with impossible times are dropped (\(impossible.map(\.text)))")
check(WebVTT.stamp(.infinity) == "00:00:00.000" && WebVTT.stamp(.nan) == "00:00:00.000" && WebVTT.stamp(1e300) == WebVTT.stamp(WebVTT.latest)
      && WebVTT.stamp(61.5) == "00:01:01.500", "WebVTT: any time is written without a crash (\(WebVTT.stamp(61.5)))")
check(TimeInterval.infinity.srtTimestamp == "00:00:00,000" && TimeInterval.nan.srtTimestamp == "00:00:00,000"
      && (1e300 as TimeInterval).srtTimestamp == (1e7 as TimeInterval).srtTimestamp && (3661.25 as TimeInterval).srtTimestamp == "01:01:01,250",
      "OCR SRT: any time is written without a crash (\((3661.25 as TimeInterval).srtTimestamp))")
let damagedIndex = try? VobSubIDX("id: en, index: 0\ntimestamp: 00:00:01:000, filepos: 000000000\ntimestamp: inf:00:00:000, filepos: 000000800\n"
    + "timestamp: 00:00:1e300:000, filepos: 000001000\ntimestamp: 00:00:03:500, filepos: 000001800\n")
check(damagedIndex?.timestamps == [1, 3.5] && damagedIndex?.offsets == [0, 0x1800],
      "VobSub index: a line with an impossible time is skipped (\(damagedIndex?.timestamps ?? []))")

// Probe
let info = try! await_ { try await MediaProbe.shared.probe(mkv) }.get()
print("  mkv:", info.summary)
check(info.video?.codec == "hevc" && info.audio.count == 2 && info.subtitles.count == 1, "probe mkv")
let item = MediaItem(url: mkv)
let choices = SubtitleChoice.available(for: item, info: info)
print("  subtitle choices:", choices.map(\.label))
check(choices.count == 2, "embedded + external subtitle discovered")
let summaryChoices: [SubtitleChoice] = [
    .embedded(MediaInfo.Subtitle(index: 2, codec: "subrip", language: "eng", title: nil, isDefault: true, isForced: false)),
    .embedded(MediaInfo.Subtitle(index: 3, codec: "hdmv_pgs_subtitle", language: "spa", title: nil, isDefault: false, isForced: false)),
    .embedded(MediaInfo.Subtitle(index: 4, codec: "subrip", language: "eng", title: nil, isDefault: false, isForced: true)),
    .external(mediaDir.appendingPathComponent("Movie.en.srt")),
]
check(SubtitleChoice.languageSummary(summaryChoices) == "English, Spanish, English (forced)",
      "closed-caption summary lists each language once, forced marked: \(SubtitleChoice.languageSummary(summaryChoices))")
check(SubtitleChoice.languageSummary([]) == "None", "closed-caption summary of nothing is None")
check(SubtitleChoice.hasFull(summaryChoices, in: "es") && SubtitleChoice.hasFull(summaryChoices, in: "en")
      && !SubtitleChoice.hasFull(summaryChoices, in: "de") && !SubtitleChoice.hasFull(summaryChoices, in: ""),
      "hasFull: Spanish and English (the external file) yes, German no, no language no")
check(!SubtitleChoice.hasFull([summaryChoices[2]], in: "en"), "hasFull: a forced track alone does not count")
check(SubtitleChoice.hasAny([summaryChoices[2]], in: "en") && !SubtitleChoice.hasAny([summaryChoices[2]], in: "es"),
      "hasAny: a forced English track counts as English (no crossed-out mark), not as Spanish")

// Turn-on rules (Settings > Subtitles): never / when the audio is foreign / always
Prefs.defaults.set("es", forKey: Prefs.subtitleLanguage)
Prefs.defaults.set(SubtitleAuto.always.rawValue, forKey: Prefs.subtitleAuto)
let alwaysPick = PlaybackController.preferredSubtitle(summaryChoices, audio: nil)
check(alwaysPick?.language == "spa" && alwaysPick?.isPicture == true, "always: the Spanish track comes on even though it is a picture track")
check(PlaybackController.subtitlesWanted(audio: nil), "always: subtitles are wanted")
Prefs.defaults.set("fr", forKey: Prefs.subtitleLanguage)
check(PlaybackController.preferredSubtitle(summaryChoices, audio: nil) == nil, "always, French wanted: nothing in French, so nothing comes on")
Prefs.defaults.set(SubtitleAuto.never.rawValue, forKey: Prefs.subtitleAuto)
check(!PlaybackController.subtitlesWanted(audio: nil) && PlaybackController.preferredSubtitle(summaryChoices, audio: nil) == nil, "never: nothing comes on by itself")
// "I don't care about subtitles" overrides the rule that is set, and gives it back
Prefs.defaults.set("fr", forKey: Prefs.subtitleLanguage)
Prefs.defaults.set(SubtitleAuto.always.rawValue, forKey: Prefs.subtitleAuto)
Prefs.defaults.set(true, forKey: Prefs.hideSubtitleNotices)
check(SubtitleAuto.current == .never && !PlaybackController.subtitlesWanted(audio: nil),
      "don't care about subtitles: nothing is wanted, though Always is ticked")
Prefs.defaults.set("es", forKey: Prefs.subtitleLanguage)
check(PlaybackController.preferredSubtitle(summaryChoices, audio: nil) == nil, "don't care about subtitles: a track in the language stays off")
Prefs.defaults.set(false, forKey: Prefs.hideSubtitleNotices)
check(SubtitleAuto.current == .always && PlaybackController.preferredSubtitle(summaryChoices, audio: nil)?.language == "spa",
      "caring again: the rule that was set is back")
// A subtitle file the person added comes on, whatever the rule; of several, the one in the
// Settings language. With English sound and "when the audio is in another language", added
// English subtitles started off (2026-11-29).
do {
    let added = [URL(fileURLWithPath: "/tmp/subs/The.Sopranos.S04E07.es.111.srt"),
                 URL(fileURLWithPath: "/tmp/subs/The.Sopranos.S04E07.en.1724487.srt")]
    let attached = added.map { SubtitleChoice.external($0) }
    let english = MediaInfo.Audio(index: 1, codec: "aac", profile: nil, channels: 2, language: "eng", title: nil, isDefault: true)
    Prefs.defaults.set("en", forKey: Prefs.subtitleLanguage)
    Prefs.defaults.set(SubtitleAuto.foreign.rawValue, forKey: Prefs.subtitleAuto)
    check(attached.map(\.language) == ["es", "en"], "a downloaded file's language is read from its name (\(attached.map { $0.language ?? "nil" }))")
    check(PlaybackController.preferredSubtitle(summaryChoices + attached, audio: english) == nil
          && PlaybackController.startingSubtitle(summaryChoices + attached, audio: english, added: added) == attached[1],
          "added subtitles: the added English file comes on with English sound, which the rule alone leaves off")
    check(PlaybackController.startingSubtitle(summaryChoices + attached, audio: english, added: added.reversed()) == attached[1],
          "added subtitles: the one in the Settings language, not merely the last added")
    Prefs.defaults.set("fr", forKey: Prefs.subtitleLanguage)
    check(PlaybackController.startingSubtitle(summaryChoices + attached, audio: english, added: added) == attached[1],
          "added subtitles: none in the Settings language, the last added")
    check(PlaybackController.startingSubtitle(summaryChoices, audio: english, added: added) == PlaybackController.preferredSubtitle(summaryChoices, audio: english),
          "added subtitles: a file no longer among the video's choices counts for nothing")
    Prefs.defaults.set(true, forKey: Prefs.hideSubtitleNotices)
    check(PlaybackController.startingSubtitle(summaryChoices + attached, audio: english, added: added) == nil,
          "added subtitles: nothing comes on by itself with \"I don't care about subtitles\"")
}
for key in [Prefs.subtitleLanguage, Prefs.subtitleAuto, Prefs.autoSearchSubtitles, Prefs.hideSubtitleNotices] { Prefs.defaults.removeObject(forKey: key) }
// Defaults (the user's word, 2026-12-02): "Turn on closed captions" is "When the audio is in another language",
// and the caption and audio languages are the one macOS runs in. Locale.current would say "en"
// on a French Mac, because the app is in English only.
let macLanguage = Locale.preferredLanguages.first.flatMap { Locale.Language(identifier: $0).languageCode?.identifier } ?? "en"
check(SubtitleAuto.current == .foreign, "\"when the audio is in another language\" is on by default")
check(Prefs.string(Prefs.subtitleLanguage) == macLanguage && Prefs.string(Prefs.audioLanguage) == macLanguage,
      "caption and audio languages default to the Mac's language (\(macLanguage))")
// Under that rule, audio the file names no language for (no tag, "und") counts as the viewer's own.
Prefs.defaults.set("en", forKey: Prefs.subtitleLanguage)
func ruleAudio(_ language: String?) -> MediaInfo.Audio {
    MediaInfo.Audio(index: 1, codec: "aac", profile: nil, channels: 2, language: language, title: nil, isDefault: true)
}
check(!PlaybackController.subtitlesWanted(audio: ruleAudio(nil)) && !PlaybackController.subtitlesWanted(audio: ruleAudio("und"))
      && !PlaybackController.subtitlesWanted(audio: nil), "another language: untagged audio leaves subtitles off")
check(PlaybackController.subtitlesWanted(audio: ruleAudio("fre")) && !PlaybackController.subtitlesWanted(audio: ruleAudio("eng")),
      "another language: French audio turns English subtitles on, English audio doesn't")
Prefs.defaults.removeObject(forKey: Prefs.subtitleLanguage)
// A subtitle picked by hand for a video comes back with it, Off included (the user's report,
// 2026-12-02: English picked, and the video played again started Off by the rule).
check(PlaybackController.rememberedSubtitle(nil, in: summaryChoices) == nil, "no subtitle picked by hand: the rules decide")
check(PlaybackController.rememberedSubtitle(Library.subtitleOff, in: summaryChoices) == .some(nil), "Off picked by hand: the video starts Off")
check(PlaybackController.rememberedSubtitle(summaryChoices[1].id, in: summaryChoices) == .some(summaryChoices[1]),
      "a track picked by hand: the video starts with it")
check(PlaybackController.rememberedSubtitle("external-/tmp/gone.srt", in: summaryChoices) == nil, "a picked file that was taken off: the rules decide")
Prefs.defaults.set(true, forKey: Prefs.hideSubtitleNotices)
check(PlaybackController.rememberedSubtitle(summaryChoices[1].id, in: summaryChoices) == nil,
      "don't care about subtitles: a pick doesn't turn one on")
Prefs.defaults.removeObject(forKey: Prefs.hideSubtitleNotices)
// The subtitle a video starts with, worked out the same way by the player and the details
// panel, so the panel says what Play will do (2026-12-03).
check(PlaybackController.openingSubtitle(summaryChoices, audio: nil, added: [], pick: Library.subtitleOff) == nil,
      "a video whose subtitles were turned Off starts Off, and the details panel says so")
check(PlaybackController.openingSubtitle(summaryChoices, audio: nil, added: [], pick: summaryChoices[1].id) == summaryChoices[1],
      "a video starts with the subtitle picked for it")
check(PlaybackController.openingSubtitle(summaryChoices, audio: nil, added: [], pick: nil)
      == PlaybackController.startingSubtitle(summaryChoices, audio: nil, added: []), "with no pick, the rules decide")
// The subtitle picked in the details panel before Play is for that video only (2026-12-04): Off
// picked for a video whose file turned out to be missing went on to the next video played.
do {
    let pickedFor = UUID(), playedNext = UUID()
    var kept = false, passedOn = true
    if case .off = PlaybackController.subtitleStart((item: pickedFor, start: .off), for: pickedFor) { kept = true }
    if case .automatic = PlaybackController.subtitleStart((item: pickedFor, start: .off), for: playedNext) { passedOn = false }
    var none = false
    if case .automatic = PlaybackController.subtitleStart(nil, for: playedNext) { none = true }
    check(kept && !passedOn && none, "a subtitle picked in the details panel before Play starts that video, and no other")
}
// "Automatically install subtitles" is on until it is turned off (the user's request, 2026-12-01).
check(Prefs.bool(Prefs.autoInstallSubtitles), "Settings: subtitles found online that match are installed by themselves unless turned off")

// Planning
let settings = EncoderSettings.current()
let applePlan = StreamPlanner.plan(info: info, file: mkv, profile: .apple(), settings: settings, audioIndex: 2, subtitle: choices[0], options: PlaybackOptions())
applePlan.notes.forEach { print("  apple:", $0) }
if case .copy = applePlan.videoAction {} else { check(false, "apple copies HEVC") }
if case .encode(.eac3, 6, _) = applePlan.audioAction { check(true, "apple DTS -> EAC3 5.1") } else { check(false, "apple DTS -> EAC3 5.1") }
let castPlan = StreamPlanner.plan(info: info, file: mkv, profile: .chromecast(model: "Chromecast", settings: settings), settings: settings, audioIndex: 1, subtitle: choices[1], options: PlaybackOptions(volumeBoost: true))
castPlan.notes.forEach { print("  cast:", $0) }
check(castPlan.isTranscodingVideo, "basic Chromecast transcodes HEVC")
let mp4Info = try! await_ { try await MediaProbe.shared.probe(mp4) }.get()
let mp4Plan = StreamPlanner.plan(info: mp4Info, file: mp4, profile: .chromecast(model: "Chromecast", settings: settings), settings: settings, audioIndex: nil, subtitle: nil, options: PlaybackOptions())
check(mp4Plan.mode == .direct, "mp4 h264/aac is direct play")
// A video the device wouldn't play untouched is tried again converted (2026-12-02): one sent as
// it is, not one already set to be converted or whose picture was being converted anyway.
check(PlaybackController.shouldRetryConverted(mp4Plan, alreadyConverted: false), "a video sent untouched that fails is tried again converted")
check(!PlaybackController.shouldRetryConverted(mp4Plan, alreadyConverted: true), "not tried again when it is already set to be converted")
check(!PlaybackController.shouldRetryConverted(castPlan, alreadyConverted: false), "not tried again when its picture was converted already")
var forcedMp4 = settings; forcedMp4.forceTranscode = true
let forcedPlan = StreamPlanner.plan(info: mp4Info, file: mp4, profile: .chromecast(model: "Chromecast", settings: settings), settings: forcedMp4, audioIndex: nil, subtitle: nil, options: PlaybackOptions())
check(forcedPlan.isTranscodingVideo && forcedPlan.notes.joined(separator: " ").contains("set to be converted"),
      "a video set to be converted is converted though the device plays it: \(forcedPlan.notes.first ?? "")")
Prefs.defaults.set(true, forKey: Prefs.forceTranscode)
check(!EncoderSettings.current().forceTranscode, "the old \"Always convert video\" setting no longer converts everything")
Prefs.defaults.removeObject(forKey: Prefs.forceTranscode)
// Convert This Video reloads the playing video only when that changes what is sent (2026-12-03).
check(forcedPlan.convertedOnlyOnRequest && !castPlan.convertedOnlyOnRequest && !mp4Plan.convertedOnlyOnRequest,
      "a plan says when its picture is converted only because the video is set to be")
check(PlaybackController.conversionChanges(mp4Plan, on: true), "turning Convert This Video on for a video sent untouched reloads it")
check(!PlaybackController.conversionChanges(castPlan, on: true), "not for one whose picture is converted anyway")
check(PlaybackController.conversionChanges(forcedPlan, on: false), "turning it off for a video converted only on request reloads it")
check(!PlaybackController.conversionChanges(castPlan, on: false), "not for one converted for a reason of its own")
// Only a device refusing the video itself is tried again converted (2026-12-03): not a stop
// from elsewhere, a lost connection or a stream it couldn't fetch.
check(CastTarget.isMediaFailure(code: 102) && CastTarget.isMediaFailure(code: 104) && CastTarget.isMediaFailure(code: 905)
      && CastTarget.isMediaFailure(code: nil), "a Chromecast decode or format error counts as not playing the video")
check(!CastTarget.isMediaFailure(code: 103) && !CastTarget.isMediaFailure(code: 301) && !CastTarget.isMediaFailure(code: 904)
      && !CastTarget.isMediaFailure(code: 600), "a Chromecast network, interrupted-load or subtitle error doesn't")
let decodeError = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.decoderNotFound.rawValue)
check(AVPlayerTarget.isMediaFailure(decodeError)
      && AVPlayerTarget.isMediaFailure(NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue,
                                               userInfo: [NSUnderlyingErrorKey: decodeError])),
      "AVFoundation's decoder errors count, wrapped or not")
check(!AVPlayerTarget.isMediaFailure(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost))
      && !AVPlayerTarget.isMediaFailure(nil), "a stream AVPlayer couldn't fetch doesn't")

// Direct play over HTTP with ranges
let direct = StreamSession(plan: mp4Plan, source: mp4, duration: mp4Info.duration, grid: nil, cues: nil)
MediaServer.shared.register(direct)
let host = NetworkUtil.primaryIPv4() ?? "127.0.0.1"
print("  LAN host:", host)
let durl = try! await_ { try await MediaServer.shared.url(path: direct.directPath, host: host) }.get()
let (st, body, hdrs) = fetch(durl, range: "bytes=100-199")
check(st == 206 && body.count == 100 && (hdrs["Access-Control-Allow-Origin"] as? String) == "*", "range request 206 + CORS")
let size = (try! FileManager.default.attributesOfItem(atPath: mp4.path)[.size] as! NSNumber).intValue
let (st2, body2, _) = fetch(durl)
check(st2 == 200 && body2.count == size, "full GET returns whole file")

// How the server treats connections (2026-12-04): a second server is refused the first one's
// port and takes another; a connection that sends no request, or stops between requests, is
// closed; past the limit the one waiting longest makes way, or the newcomer when all are busy;
// a device hanging up cancels the work for its request; and an answer that takes a while is
// not cut off by any of it. Short limits here; the app's are 15 s, 60 s and 64 connections.
do {
    final class RawClient: @unchecked Sendable {
        let connection: NWConnection
        var received = Data()
        var ended = false
        init(_ port: UInt16) {
            connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled: self?.ended = true
                default: break
                }
            }
            connection.start(queue: .main)
            read()
        }
        private func read() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, complete, error in
                guard let self else { return }
                if let data { self.received.append(data) }
                if complete || error != nil { self.ended = true } else { self.read() }
            }
        }
        func send(_ text: String) { connection.send(content: Data(text.utf8), completion: .idempotent) }
        func get(_ path: String) { send("GET \(path) HTTP/1.1\r\nHost: test\r\n\r\n") }
        var text: String { String(decoding: received, as: UTF8.self) }
    }
    final class WorkSeen: @unchecked Sendable { var started = false; var canceled = false }
    let seen = WorkSeen()
    let handler: HTTPServer.Handler = { req in
        switch req.path {
        case "/slow":
            seen.started = true
            do { try await Task.sleep(nanoseconds: 20_000_000_000) } catch { seen.canceled = true }
            return .text("late", type: "text/plain")
        case "/wait":
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            return .text("waited", type: "text/plain")
        case "/hold":
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            return .text("held", type: "text/plain")
        default:
            return .text("hello", type: "text/plain")
        }
    }
    check(try! await_ { await HTTPServer().waitForPort(upTo: 0.2) }.get() == 0, "server: no port is reported before it listens")
    let quick = HTTPServer(limits: .init(connections: 64, headerSeconds: 0.6, idleSeconds: 1.2, stallSeconds: 5))
    quick.handler = handler
    quick.start()
    let quickPort = try! await_ { await quick.waitForPort() }.get()
    check(quickPort != 0 && Int(quickPort) != durl.port, "server: a second one is refused the first one's port and takes another (\(quickPort), first \(durl.port ?? 0))")

    let silent = RawClient(quickPort)
    spin(0.3)
    let openAtFirst = !silent.ended
    spin(2) { silent.ended }
    check(openAtFirst && silent.ended, "server: a connection that sends no request is closed after the time for headers")

    let dribbler = RawClient(quickPort)
    dribbler.send("GET /hel")
    spin(0.4)
    dribbler.send("lo HT")   // more bytes don't buy more time
    spin(2) { dribbler.ended }
    check(dribbler.ended && dribbler.received.isEmpty, "server: headers sent a little at a time are cut off at the time for headers")

    let kept = RawClient(quickPort)
    kept.get("/hello")
    spin(2) { kept.text.hasSuffix("hello") }
    spin(0.8)   // past the time for headers, within the idle time
    let openBetween = !kept.ended
    kept.get("/hello")
    spin(2) { kept.text.components(separatedBy: "hello").count == 3 }
    let secondAnswered = kept.text.components(separatedBy: "hello").count == 3
    spin(3) { kept.ended }
    check(openBetween && secondAnswered && kept.ended, "server: a kept-alive connection takes the next request within the idle time and is closed after it")

    let patient = RawClient(quickPort)
    patient.get("/wait")
    spin(4) { patient.text.hasSuffix("waited") }
    check(patient.text.hasSuffix("waited") && patient.text.hasPrefix("HTTP/1.1 200"), "server: an answer that takes longer than the idle time isn't cut off")

    let quitter = RawClient(quickPort)
    quitter.get("/slow")
    spin(2) { seen.started }
    quitter.connection.cancel()
    spin(2) { seen.canceled }
    check(seen.started && seen.canceled, "server: a device hanging up cancels the work for its request")
    spin(3) { quick.openConnections == 0 }
    check(quick.openConnections == 0, "server: closed connections are forgotten (\(quick.openConnections) left)")

    let capped = HTTPServer(limits: .init(connections: 3, headerSeconds: 10, idleSeconds: 10, stallSeconds: 10))
    capped.handler = handler
    capped.start()
    let cappedPort = try! await_ { await capped.waitForPort() }.get()
    var crowd: [RawClient] = []
    for _ in 0..<3 { crowd.append(RawClient(cappedPort)); spin(0.15) }
    let fourth = RawClient(cappedPort)
    spin(1) { crowd[0].ended }
    check(crowd[0].ended && !crowd[1].ended && !crowd[2].ended && !fourth.ended && capped.openConnections == 3,
          "server: past the limit the connection waiting longest makes way")
    for c in [crowd[1], crowd[2], fourth] { c.get("/hold") }
    spin(0.5)
    let turnedAway = RawClient(cappedPort)
    spin(1.5) { turnedAway.ended }
    check(turnedAway.ended && !crowd[1].ended && !crowd[2].ended && !fourth.ended,
          "server: with every connection busy a new one is turned away, and none of the busy ones is cut off")
    spin(3) { fourth.text.hasSuffix("held") }
    check(fourth.text.hasSuffix("held"), "server: the busy connections are answered")
}

// HLS for Apple with subtitles (copy video): complete VOD playlist, keyframe grid
let subCues = try! await_ { try await SubtitleLoader.shared.cues(for: choices[0], media: mkv) }.get()
check(subCues.count == 2, "embedded SRT extracted (\(subCues.count) cues)")
let kf = try! await_ { try await KeyframeIndex.shared.keyframes(for: mkv, streamIndex: 0) }.get()
print("  keyframes:", kf)
// A load given up while the keyframes are read (a seek during "Indexing keyframes…") leaves the
// scan going for the load that replaces it, which waits for that scan rather than starting over
// (2026-12-04).
do {
    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("harness-keyframes-\(UUID().uuidString).mkv")
    try! FileManager.default.copyItem(at: mkv, to: copy)
    let givenUp = Task { () -> Result<[Double], Error> in
        withUnsafeCurrentTask { $0?.cancel() }
        do { return .success(try await KeyframeIndex.shared.keyframes(for: copy, streamIndex: 0)) } catch { return .failure(error) }
    }
    let replacing = await_ { try await KeyframeIndex.shared.keyframes(for: copy, streamIndex: 0) }
    let givenUpResult = try? await_ { await givenUp.value }.get()
    check((try? replacing.get()) == kf && (try? givenUpResult?.get()) == kf,
          "a keyframe scan goes on for the next load when the load that started it is given up (\(String(describing: givenUpResult)))")
    try? FileManager.default.removeItem(at: KeyframeIndex.cacheFile(for: copy, streamIndex: 0))
    try? FileManager.default.removeItem(at: copy)
}
let copyGrid = SegmentGrid.keyframes(kf, duration: info.duration)
check(copyGrid.count == 4 && copyGrid.index(at: 25) == 2 && copyGrid.nearestIndex(to: 20.80) == 2, "keyframe grid: \(copyGrid.starts)")
let s1 = StreamSession(plan: applePlan, source: mkv, duration: info.duration, grid: copyGrid, cues: subCues)
MediaServer.shared.register(s1)
// A title card in front of the film: poster frame + title, encoded as its own short clip.
let cardPoster = try! await_ { await Thumbnailer.shared.frame(mkv, at: 5, width: 320) }.get()
var cardDetails = MovieDetails(title: "Test Movie", source: "Test")
cardDetails.year = 2024; cardDetails.runtimeMinutes = 118; cardDetails.certificate = "PG-13"; cardDetails.genres = ["Drama", "Test"]
cardDetails.directors = ["Jane Doe"]; cardDetails.cast = ["Someone", "Someone Else"]; cardDetails.ratings = [.init(source: "IMDb", value: "7.9/10")]
let card = TitleCard.render(poster: cardPoster, title: "Test Movie", details: cardDetails, size: CGSize(width: 1920, height: 1080))
check((card?.count ?? 0) > 20_000 && card?.prefix(2) == Data([0xFF, 0xD8]), "title card rendered as a JPEG (\(card?.count ?? 0) bytes)")
try? card?.write(to: mediaDir.appendingPathComponent("title-card.jpg"))
s1.intro = StreamSession.Intro(card: card!, size: CGSize(width: 1920, height: 1080), atSegment: 0, hardware: true, format: TitleCard.Format(plan: applePlan))
let st1 = await_ { try await s1.start(at: 0) }
check((try? st1.get()) != nil, "apple session started \((try? st1.get()) == nil ? "\(st1)" : "")")
let master = try! await_ { try await MediaServer.shared.url(path: s1.masterPath, host: host) }.get()
let (masterStatus, mdata, _) = fetch(master)
let masterText = String(decoding: mdata, as: UTF8.self)
print(masterText.split(separator: "\n").map { "  | " + $0 }.joined(separator: "\n"))
let (_, pl, _) = fetch(master.deletingLastPathComponent().appendingPathComponent("stream.m3u8"))
let plText = String(decoding: pl, as: UTF8.self)
print(plText.split(separator: "\n").prefix(12).map { "  | " + $0 }.joined(separator: "\n"))
check(plText.contains("#EXT-X-PLAYLIST-TYPE:VOD") && plText.contains("#EXT-X-ENDLIST") && plText.contains("seg00003.m4s"), "VOD playlist complete up front")
check(s1.intro != nil && plText.hasPrefix("#EXTM3U") && plText.contains("#EXT-X-MAP:URI=\"intro-init.mp4\"\n#EXTINF:") && plText.contains("intro-0.m4s\n#EXT-X-DISCONTINUITY\n#EXT-X-MAP:URI=\"init.mp4\"\n#EXTINF:"),
      "title card clip leads the playlist behind a discontinuity (card \(String(format: "%.2f", s1.intro?.duration ?? 0)) s)")
let (introStatus, introInit, _) = fetch(master.deletingLastPathComponent().appendingPathComponent("intro-init.mp4"))
let (introSegStatus, introSeg, _) = fetch(master.deletingLastPathComponent().appendingPathComponent("intro-0.m4s"))
check(introStatus == 200 && introInit.count > 200 && introSegStatus == 200 && introSeg.count > 5_000 && !MP4Boxes.codecs(inInit: introInit).isEmpty,
      "card clip served: init \(introInit.count) bytes (\(MP4Boxes.codecs(inInit: introInit))), segment \(introSeg.count) bytes")
// The card is encoded like the film: an Apple TV stops at a discontinuity where the codecs change.
let (_, filmInit, _) = fetch(master.deletingLastPathComponent().appendingPathComponent("init.mp4"))
let codecKinds = { (d: Data) in MP4Boxes.codecs(inInit: d).map { String($0.prefix(4)) } }
check(!codecKinds(filmInit).isEmpty && codecKinds(introInit) == codecKinds(filmInit),
      "card clip uses the film's codecs: \(codecKinds(introInit)) and \(codecKinds(filmInit))")
let hevcInfo = MediaInfo(duration: 60, formatName: "mov,mp4,m4a,3gp,3g2,mj2", bitRate: nil,
                         video: MediaInfo.Video(index: 0, codec: "hevc", codecTag: "hev1", profile: "Main 10", level: 120, pixFmt: "yuv420p10le", width: 1920, height: 1080, fps: 23.976, colorTransfer: nil, isDolbyVision: false),
                         audio: [MediaInfo.Audio(index: 1, codec: "aac", profile: "LC", channels: 6, language: "eng", title: nil, isDefault: true, sampleRate: 48_000)], subtitles: [])
let hevcPlan = StreamPlanner.plan(info: hevcInfo, file: URL(fileURLWithPath: "/tmp/x.mp4"), profile: .apple(), settings: settings, audioIndex: 1, subtitle: nil, options: PlaybackOptions())
let hevcFormat = TitleCard.Format(plan: hevcPlan)
check(hevcPlan.mode == .hls && hevcPlan.isCopyingVideo && hevcFormat.videoCodec == "hevc" && hevcFormat.tenBit && hevcFormat.audioCodec == "aac"
      && hevcFormat.channels == 6 && hevcFormat.channelLayout == "5.1" && hevcFormat.frameRate == "24000/1001",
      "card format for 10-bit HEVC (hev1) with 5.1 AAC: \(hevcFormat)")
for hardware in [true, false] {
    let dir = mediaDir.appendingPathComponent("card-hevc-\(hardware ? "gpu" : "cpu")")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let jpg = dir.appendingPathComponent("card.jpg")
    try? card!.write(to: jpg)
    let args = TitleCard.ffmpegArguments(card: jpg, size: CGSize(width: 1920, height: 1080), hardware: hardware, format: hevcFormat, outputDirectory: dir)
    let ran = await_ { try await FFmpeg.run(FFmpeg.ffmpeg!, args) }
    let codecs = MP4Boxes.codecs(inInit: (try? Data(contentsOf: dir.appendingPathComponent("intro-init.mp4"))) ?? Data())
    check((try? ran.get()) != nil && codecs.first?.hasPrefix("hvc1.2.") == true && codecs.contains { $0.hasPrefix("mp4a.40.2") },
          "10-bit HEVC card with 5.1 sound, \(hardware ? "on the GPU" : "in software"): \(codecs)")
}
let cardLength = s1.intro?.duration ?? 0
check(s1.deviceTime(forFileTime: 0) == cardLength && s1.fileTime(forDeviceTime: 1) == 0 && abs(s1.fileTime(forDeviceTime: 10) - (10 - cardLength)) < 0.001
      && abs(s1.deviceDuration - (info.duration + cardLength)) < 0.001, "timeline mapping around the card")
let subPlaylist = s1.subtitlePlaylist()
check(subPlaylist.contains("subs-card.vtt\n#EXT-X-DISCONTINUITY\n#EXTINF:") && subPlaylist.hasPrefix("#EXTM3U") && !subPlaylist.contains("#EXT-X-DISCONTINUITY\n#EXTINF:3.500,\nsubs-card")
      && s1.subtitleSegment(Int(subCues[0].start / 10)).contains(WebVTT.stamp(subCues[0].start)),
      "subtitle rendition shares the card's discontinuities and keeps file-time cues")
let s1c = StreamSession(plan: applePlan, source: mkv, duration: info.duration, grid: copyGrid, cues: subCues)
s1c.intro = StreamSession.Intro(card: card!, size: CGSize(width: 1920, height: 1080), atSegment: 2, hardware: true, format: TitleCard.Format(plan: applePlan))
let midSubs = s1c.subtitlePlaylist()
check(midSubs.contains("subs-2.vtt\n#EXT-X-DISCONTINUITY\n#EXTINF:\(String(format: "%.3f", TitleCard.seconds)),\nsubs-card.vtt\n#EXT-X-DISCONTINUITY\n#EXTINF:") && midSubs.contains("subs-3.vtt") && s1c.subtitleSegment(3).contains("WEBVTT"),
      "a mid-file card splits the subtitle segments at the same point: \(midSubs.split(separator: "\n").filter { $0.hasPrefix("subs") || $0.hasPrefix("#EXT-X-D") }.joined(separator: " "))")
// A card that leads a film whose first keyframe is a moment in (0.2 s): the subtitles have the
// card first too, with the one discontinuity the video has, not a short piece and a second
// discontinuity before it (1.1.7).
do {
    let early = SegmentGrid.keyframes([0.2, 4.2, 8.2], duration: info.duration)
    let s = StreamSession(plan: applePlan, source: mkv, duration: info.duration, grid: early, cues: subCues)
    s.intro = StreamSession.Intro(card: card!, size: CGSize(width: 1920, height: 1080), atSegment: 0, hardware: true, format: TitleCard.Format(plan: applePlan))
    func breaks(_ text: String?) -> Int { (text ?? "").components(separatedBy: "#EXT-X-DISCONTINUITY\n").count - 1 }
    let lines = s.subtitlePlaylist().split(separator: "\n").filter { $0.hasPrefix("subs") || $0.hasPrefix("#EXT-X-D") }
    check(early.start(of: 0) == 0.2 && breaks(s.mediaPlaylist()) == 1 && breaks(s.subtitlePlaylist()) == 1 && lines.first == "subs-card.vtt",
          "a leading card with the first keyframe a moment in: subtitles and video break in the same place (\(lines.prefix(4).joined(separator: " ")))")
    // A subtitle file named with a double quote doesn't end its name early in the playlist.
    let quoted = FileManager.default.temporaryDirectory.appendingPathComponent("Say \"Hi\" zz.srt")
    let quotedPlan = StreamPlanner.plan(info: info, file: mkv, profile: .apple(), settings: settings, audioIndex: 2, subtitle: .external(quoted), options: PlaybackOptions())
    let media = StreamSession(plan: quotedPlan, source: mkv, duration: info.duration, grid: early, cues: subCues).masterPlaylist()
        .split(separator: "\n").first { $0.hasPrefix("#EXT-X-MEDIA") }.map(String.init) ?? ""
    check(quotedPlan.textSubtitle != nil && media.contains("NAME=\"Say 'Hi' zz") && media.components(separatedBy: "\"").count == 9,
          "a double quote in a subtitle's name doesn't break the playlist: \(media)")
}
let (_, seg1, _) = fetch(master.deletingLastPathComponent().appendingPathComponent("subs-1.vtt"))
print(String(decoding: seg1, as: UTF8.self).split(separator: "\n").map { "  | " + $0 }.joined(separator: "\n"))
// The Chromecast master playlist names the codecs it carries (HEVC Main 10 copied, DTS -> E-AC-3).
let (castStatus, castData, _) = fetch(master.deletingLastPathComponent().appendingPathComponent("cast.m3u8"))
let castText = String(decoding: castData, as: UTF8.self)
print(castText.split(separator: "\n").map { "  | " + $0 }.joined(separator: "\n"))
let castVariant = castText.split(separator: "\n").first { $0.hasPrefix("#EXT-X-STREAM-INF:BANDWIDTH=") }
let castBandwidth = castVariant?.split(separator: ",", maxSplits: 1).first
check(masterStatus == 200 && castBandwidth.map { masterText.contains("\($0),") } == true
      && masterText.contains("SUBTITLES=\"subs\""), "Apple subtitle playlist uses the same stream bandwidth estimate as Cast")
check(castStatus == 200 && castText.contains("CODECS=\"hvc1.2.4.L") && castText.contains(",ec-3\"") && castText.contains("RESOLUTION=1920x1080") && castText.contains("FRAME-RATE=24.000"),
      "cast playlist carries HEVC Main 10 + E-AC-3 codec strings and the picture size")
let initCodecs = MP4Boxes.codecs(inInit: s1.initSegment() ?? Data())
check(initCodecs.count == 2 && initCodecs[0].hasPrefix("hvc1.2.4.L") && initCodecs[1] == "ec-3", "codec strings read from the init segment: \(initCodecs)")
let (partialStatus, partialData, partialHeaders) = fetch(master.deletingLastPathComponent().appendingPathComponent("init.mp4"), range: "bytes=0-99")
check(partialStatus == 206 && partialData.count == 100 && (partialHeaders["Content-Range"] as? String)?.hasPrefix("bytes 0-99/") == true, "range request on an in-memory body")

let s1b = StreamSession(plan: applePlan, source: mkv, duration: info.duration, grid: copyGrid, cues: nil)
s1b.intro = StreamSession.Intro(card: card!, size: CGSize(width: 1920, height: 1080), atSegment: 2, hardware: true, format: TitleCard.Format(plan: applePlan))
let midPlaylist = s1b.mediaPlaylist() ?? ""
check(midPlaylist.hasPrefix("#EXTM3U\n#EXT-X-VERSION:7") && midPlaylist.contains("#EXT-X-MAP:URI=\"init.mp4\"\n#EXTINF:") && midPlaylist.contains("seg00001.m4s\n#EXT-X-DISCONTINUITY\n#EXT-X-MAP:URI=\"intro-init.mp4\"")
      && s1b.deviceTime(forFileTime: 5) == 5 && abs(s1b.deviceTime(forFileTime: 25) - (25 + TitleCard.seconds)) < 0.001,
      "a card before the resume segment sits between two discontinuities; earlier times are unchanged")
// The device is started a little into the card, since it starts at the keyframe at or before the
// place it is given: the card's own, not the film's before it (2026-12-04).
let cardStart = s1b.deviceStartTime(forFileTime: 22)
check(cardStart > copyGrid.start(of: 2) && cardStart <= copyGrid.start(of: 2) + 1 && s1b.fileTime(forDeviceTime: cardStart) == copyGrid.start(of: 2)
      && s1.deviceStartTime(forFileTime: 0) == 0,
      "a resume with a card starts inside the card (\(cardStart), card at \(copyGrid.start(of: 2))), and a card at the start from 0")

// AVPlayer plays it from the start and reports a real duration
let player = AVPlayer()
player.isMuted = true
let avItem = AVPlayerItem(url: master)
player.replaceCurrentItem(with: avItem)
spin(20) { avItem.status != .unknown }
check(avItem.status == .readyToPlay, "AVPlayer ready (\(avItem.error?.localizedDescription ?? "ok"))")
player.play()
spin(6)
let t = player.currentTime().seconds
check(t > cardLength + 0.5, "AVPlayer advanced through the card into the film, at \(String(format: "%.1f", t)) s")
let dur = avItem.duration.seconds
check(abs(dur - (info.duration + cardLength)) < 1.5, "AVPlayer sees the real duration plus the card \(String(format: "%.1f", dur)) (file \(String(format: "%.1f", info.duration)) + card \(String(format: "%.1f", cardLength)))")
let legible = try? await_ { try await avItem.asset.loadMediaSelectionGroup(for: .legible) }.get()
check((legible?.options.count ?? 0) >= 1, "subtitle rendition visible to AVPlayer: \(legible?.options.map(\.displayName) ?? [])")
// Seek far ahead: the server must start a second ffmpeg job there and stitch its segments in.
await_ { await player.seek(to: CMTime(seconds: 31.5, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity) }
spin(5)
let t2 = player.currentTime().seconds
check(t2 > 32 && t2 < 40 && player.timeControlStatus == .playing, "copy-mode seek past converted range plays on at \(String(format: "%.1f", t2)) s (status \(player.timeControlStatus.rawValue))")
player.pause(); player.replaceCurrentItem(with: nil)
s1.stop()

// Transcode for Chromecast on the fixed 4 s grid, starting mid-file, then seeking back to 0
let castGrid = SegmentGrid.fixed(duration: info.duration)
check(castGrid.count == 10 && castGrid.index(at: 21.9) == 5, "fixed grid \(castGrid.count) segments")
let s2 = StreamSession(plan: castPlan, source: mkv, duration: info.duration, grid: castGrid, cues: nil)
MediaServer.shared.register(s2)
let started2 = await_ { try await s2.start(at: 20) }
check((try? started2.get()) != nil, "cast session started at 20 s")
let curl = try! await_ { try await MediaServer.shared.url(path: s2.streamPath, host: host) }.get()
let probe = Process(); probe.executableURL = FFmpeg.ffprobe; let pipe = Pipe(); probe.standardOutput = pipe
probe.arguments = ["-v", "error", "-show_entries", "stream=codec_name,channels,width,height,pix_fmt", "-of", "compact", curl.absoluteString]
try! probe.run(); probe.waitUntilExit()
let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
print(out.split(separator: "\n").map { "  | " + $0 }.joined(separator: "\n"))
check(out.contains("codec_name=h264") && out.contains("pix_fmt=yuv420p") && out.contains("codec_name=aac") && out.contains("channels=2"), "cast stream is H.264 8-bit + AAC stereo")
let cast2 = s2.castPlaylist() ?? ""
check(cast2.contains("CODECS=\"avc1.64") && cast2.contains(",mp4a.40.2\"") && cast2.contains("VIDEO-RANGE=SDR"), "converted stream advertises H.264 High + AAC-LC: \(cast2.split(separator: "\n").last ?? "")")
let p2 = AVPlayer(); p2.isMuted = true
let item2 = AVPlayerItem(url: curl)
p2.replaceCurrentItem(with: item2)
spin(20) { item2.status != .unknown }
check(item2.status == .readyToPlay, "AVPlayer ready on cast stream (\(item2.error?.localizedDescription ?? "ok"))")
await_ { await p2.seek(to: CMTime(seconds: 20, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity) }
p2.play(); spin(5)
let t3 = p2.currentTime().seconds
check(t3 > 22 && t3 < 30, "plays from the mid-file job at \(String(format: "%.1f", t3)) s")
await_ { await p2.seek(to: CMTime(seconds: 1, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity) }
spin(5)
let t4 = p2.currentTime().seconds
check(t4 > 2 && t4 < 10 && p2.timeControlStatus == .playing, "seek back to the start restarts a job there: \(String(format: "%.1f", t4)) s")
p2.pause(); p2.replaceCurrentItem(with: nil)
s2.stop()

// Thumbnail
let thumb = try! await_ { await Thumbnailer.shared.frame(mkv, at: 10, width: 240) }.get()
check((thumb?.count ?? 0) > 1000, "thumbnail frame from MKV (\(thumb?.count ?? 0) bytes)")
check(thumb.map { !Thumbnailer.isBlank($0) } == true, "a frame with a picture in it isn't taken for a black one")
// Never a black poster (2026-12-05). The user's screen recordings start on a black frame and
// have a keyframe only every 8 seconds, so the quick grab 10% in landed on the black one, in
// the list and the details panel. Here: black for the first 2 seconds of 10, one keyframe.
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("harness-black-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let late = dir.appendingPathComponent("black-start.mp4"), dark = dir.appendingPathComponent("all-black.mp4")
    let make = { (out: URL, filter: String) in
        _ = await_ { try await FFmpeg.run(FFmpeg.ffmpeg!, ["-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", filter,
                                                          "-c:v", "mpeg4", "-g", "1000", "-sc_threshold", "1000000000",
                                                          "-q:v", "4", "-y", out.path]) }
    }
    // No keyframe where the picture fades in (the encoder would put one there by itself).
    make(late, "testsrc2=size=320x180:rate=10:duration=10,fade=t=in:st=2:d=0.1")
    make(dark, "color=c=black:size=320x180:rate=10:duration=10")
    let tenth = await_ { await Thumbnailer.shared.frame(late, at: 1, width: 160, exact: true) }
    if case .success(let d?) = tenth {
        check(Thumbnailer.isBlank(d), "the frame 10% into the black-start clip is black, so its poster must come from further in")
    } else {
        check(false, "exact grab from the black-start clip")
    }
    let poster = await_ { await Thumbnailer.shared.poster(for: late, duration: 10) }
    if case .success(let d?) = poster {
        check(!Thumbnailer.isBlank(d), "a video that starts black gets a poster with a picture in it (\(d.count) bytes)")
    } else {
        check(false, "a video that starts black gets a poster")
    }
    // Three seconds, black for the first 1.2: the three places tried (0.3, 0.9 and 1.5 s) fell
    // in one two-second stretch of the frames remembered, so the second and third were answered
    // with the first's black frame and the clip was put down as having no picture (1.1.7).
    let brief = dir.appendingPathComponent("brief.mp4")
    make(brief, "testsrc2=size=320x180:rate=10:duration=3,fade=t=in:st=1.2:d=0.1")
    let briefPoster = await_ { await Thumbnailer.shared.poster(for: brief, duration: 3) }
    if case .success(let d?) = briefPoster {
        check(!Thumbnailer.isBlank(d), "a clip of a few seconds that starts black gets a poster with a picture in it (\(d.count) bytes)")
    } else {
        check(false, "a clip of a few seconds that starts black gets a poster")
    }
    let none = await_ { await Thumbnailer.shared.poster(for: dark, duration: 10) }
    var noPoster = false
    if case .success(nil) = none { noPoster = true }
    check(noPoster, "a video that is black throughout gets no poster rather than a black one")
    let again = await_ { await Thumbnailer.shared.poster(for: dark, duration: 10) }
    if case .success(nil) = again { noPoster = true } else { noPoster = false }
    check(noPoster, "and that is remembered: asked again, still none")
    try? FileManager.default.removeItem(at: dir)
}
// A grab from a file that never answers (here a named pipe nothing writes to; in life a network
// disk that stopped answering) gives up at its time limit, once, not twice (2026-12-04): such
// grabs held the places every later grab waited for, the poster of each video start included.
do {
    let fifo = FileManager.default.temporaryDirectory.appendingPathComponent("harness-silent-\(UUID().uuidString).mkv")
    if mkfifo(fifo.path, 0o600) == 0 {
        let began = Date()
        let silent = await_ { await Thumbnailer.shared.frame(fifo, at: 10, width: 160) }
        let waited = Date().timeIntervalSince(began)
        var gaveUp = false
        if case .success(nil) = silent { gaveUp = true }
        check(gaveUp && waited > Thumbnailer.grabTimeout - 1 && waited < Thumbnailer.grabTimeout + 4,
              "a frame grab from a file that never answers gives up after \(Int(Thumbnailer.grabTimeout)) seconds (\(String(format: "%.1f", waited)) s)")
        try? FileManager.default.removeItem(at: fifo)
    } else {
        check(false, "named pipe for the silent-file grab")
    }
}
// A run with a time limit that was canceled, whose process ignores the signal (one stuck on a
// disk that stopped answering), is answered at that limit and its process killed (2026-12-04):
// its caller waited for good, holding one of the few places for grabs or probes.
do {
    let stubborn = Task { try await FFmpeg.run(URL(fileURLWithPath: "/bin/sh"), ["-c", "trap '' TERM; exec /bin/sleep 7.34"], timeout: 1) }
    spin(0.3)
    stubborn.cancel()
    let began = Date()
    let ended = await_ { try await stubborn.value }
    let waited = Date().timeIntervalSince(began)
    var canceled = false
    if case .failure(let e) = ended { canceled = e is CancellationError }
    spin(3.5)
    let pgrep = Process(), found = Pipe()
    pgrep.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    pgrep.arguments = ["-f", "sleep 7.34"]
    pgrep.standardOutput = found
    try? pgrep.run(); pgrep.waitUntilExit()
    let left = String(decoding: found.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    check(canceled && waited < 2.5 && left.isEmpty,
          "a canceled run whose process ignores the signal ends at its time limit, and the process is killed (\(String(format: "%.1f", waited)) s, \(ended), left: \(left))")
}
print("  movieHash:", OpenSubtitlesClient.movieHash(for: mkv) ?? "nil")
s1.stop(); s2.stop()

// HDR source to a non-HDR Chromecast: hardware tone mapping
let hdr = mediaDir.appendingPathComponent("hdr.mkv")
let hdrInfo = try! await_ { try await MediaProbe.shared.probe(hdr) }.get()
check(hdrInfo.video?.isHDR == true, "HDR detected: \(hdrInfo.video?.hdrName ?? "none")")
let hdrPlan = StreamPlanner.plan(info: hdrInfo, file: hdr, profile: .chromecast(model: "Chromecast", settings: settings), settings: settings, audioIndex: nil, subtitle: nil, options: PlaybackOptions())
hdrPlan.notes.forEach { print("  hdr:", $0) }
let s3 = StreamSession(plan: hdrPlan, source: hdr, duration: hdrInfo.duration, grid: .fixed(duration: hdrInfo.duration), cues: nil)
MediaServer.shared.register(s3)
let ok3 = await_ { try await s3.start(at: 0) }
check((try? ok3.get()) != nil, "HDR transcode started")
_ = try? await_ { try await s3.segment(0) }.get()
let hurl = try! await_ { try await MediaServer.shared.url(path: s3.streamPath, host: host) }.get()
let p3 = Process(); p3.executableURL = FFmpeg.ffprobe; let pipe3 = Pipe(); p3.standardOutput = pipe3
p3.arguments = ["-v", "error", "-select_streams", "v", "-show_entries", "stream=codec_name,pix_fmt,color_transfer,color_primaries,width,height", "-of", "compact", hurl.absoluteString]
try! p3.run(); p3.waitUntilExit()
let out3 = String(decoding: pipe3.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
print("  |", out3.trimmingCharacters(in: .whitespacesAndNewlines))
check(out3.contains("codec_name=h264") && out3.contains("color_transfer=bt709") && out3.contains("width=1280"), "HDR tone-mapped to BT.709 H.264 in hardware")
s3.stop()

MainActor.assumeIsolated {
// OCR of picture subtitles (vendored macSubtitleOCR + Vision)
let pgs = mediaDir.appendingPathComponent("pgs.mkv")
let pgsInfo = try! await_ { try await MediaProbe.shared.probe(pgs) }.get()
let pgsChoice = SubtitleChoice.available(for: MediaItem(url: pgs), info: pgsInfo).first { $0.isPicture }!
check(PictureSubtitleOCR.supports(pgsChoice, media: pgs), "PGS in MKV is OCR-able")
let ocrStart = Date()
let ocr = await_ { try await PictureSubtitleOCR.shared.cues(for: pgsChoice, media: pgs, info: pgsInfo, preferredLanguage: "en") }
switch ocr {
case .success(let c):
    c.forEach { print(String(format: "  ocr %.1f-%.1f: %@", $0.start, $0.end, $0.text)) }
    check(c.count == 3 && c[0].text.lowercased().contains("picture subtitle") && c[1].text.lowercased().contains("quick brown fox"), "OCR read the PGS cues in \(String(format: "%.1f", Date().timeIntervalSince(ocrStart))) s")
case .failure(let e): check(false, "OCR failed: \(e)")
}
let supChoice = SubtitleChoice.external(mediaDir.appendingPathComponent("test.sup"))
let ocr2 = try? await_ { try await PictureSubtitleOCR.shared.cues(for: supChoice, media: pgs, info: pgsInfo, preferredLanguage: "en") }.get()
check(ocr2?.count == 3, "external .sup OCR (\(ocr2?.count ?? 0) cues)")

// Playlist reorder without SwiftUI
let lib = Library()
let pid = lib.newPlaylist(named: "harness")
lib.add([mp4, mkv, hdr], to: pid)
lib.move(in: pid, from: IndexSet(integer: 0), to: 3)
var names = lib.playlists.first { $0.id == pid }!.items.map(\.baseName)
check(names == ["Test.Movie.2024.1080p", "hdr", "simple"], "move first to end: \(names)")
lib.move(in: pid, from: IndexSet(integer: 2), to: 0)
names = lib.playlists.first { $0.id == pid }!.items.map(\.baseName)
check(names == ["simple", "Test.Movie.2024.1080p", "hdr"], "move last to start: \(names)")
lib.deletePlaylist(pid)

do {
    let from = lib.newPlaylist(named: "harness-from"), to = lib.newPlaylist(named: "harness-to")
    lib.add([mp4, mkv, hdr], to: from)
    let ids = Set(lib.playlists.first { $0.id == from }!.items.prefix(2).map(\.id))
    lib.moveItems(ids, from: from, to: to)
    check(lib.playlists.first { $0.id == from }!.items.count == 1 && lib.playlists.first { $0.id == to }!.items.map(\.id).allSatisfy(ids.contains) && lib.playlists.first { $0.id == to }!.items.count == 2, "move videos to another playlist")
    lib.deletePlaylist(from); lib.deletePlaylist(to)
}

// Subtitle size: one preference behind the menu slider, Larger/Smaller and Settings, snapped to
// tenths and kept between 60% and 200%.
do {
    let before = Prefs.double(Prefs.subtitleScale)
    SubtitleSize.current = 1.0
    SubtitleSize.increase(); SubtitleSize.increase()
    check(abs(SubtitleSize.current - 1.2) < 0.0001 && SubtitleSize.label(SubtitleSize.current) == "120%", "two steps larger from normal is 120% (\(SubtitleSize.current))")
    SubtitleSize.current = 5
    check(SubtitleSize.current == 2.0 && !SubtitleSize.canIncrease, "the size stops at 200%")
    SubtitleSize.current = 0.1
    check(SubtitleSize.current == 0.6 && !SubtitleSize.canDecrease, "the size stops at 60%")
    check(SubtitleSize.normalized(1.1000000000000001) == 1.1 && SubtitleSize.normalized(0) == 1.0 && SubtitleSize.normalized(.nan) == 1.0, "odd values are snapped or fall back to normal")
    Prefs.defaults.set(before, forKey: Prefs.subtitleScale)
}

// Chromecast subtitle style (Settings > Subtitles, 2026-12-04): the outline as before unless
// the dark box is chosen. Both send every key, so a switch replaces all of the other's look.
do {
    Prefs.defaults.removeObject(forKey: Prefs.castSubtitleStyle)
    check(CastSubtitleStyle.current == .outline, "Chromecast subtitles have the outline unless another style is chosen")
    let outline = CastTarget.textTrackStyle(scale: 1.2, style: .outline)
    let box = CastTarget.textTrackStyle(scale: 1.2, style: .darkBox)
    check(outline["edgeType"] as? String == "OUTLINE" && outline["backgroundColor"] as? String == "#00000000"
          && box["edgeType"] as? String == "NONE" && box["backgroundColor"] as? String == "#000000BF"
          && Set(outline.keys) == Set(box.keys) && box["fontScale"] as? Double == 1.2 && box["foregroundColor"] as? String == "#FFFFFFFF",
          "Chromecast subtitle styles: white outlined text, or white text on a translucent box, each with every key")
    Prefs.defaults.set(CastSubtitleStyle.darkBox.rawValue, forKey: Prefs.castSubtitleStyle)
    check(CastTarget.textTrackStyle(scale: 1)["edgeType"] as? String == "NONE", "the style chosen in Settings is the one sent")
    Prefs.defaults.removeObject(forKey: Prefs.castSubtitleStyle)
}

// Delete File: the file goes (to the Trash in the app; removed outright here), it leaves every
// playlist, its progress is forgotten, and a file that can't be trashed stays listed.
do {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("harness-delete-\(UUID().uuidString).mp4")
    let copied = (try? FileManager.default.copyItem(at: mp4, to: tmp)) != nil
    check(copied, "a throwaway copy of the test video exists for the delete check")
    let a = lib.newPlaylist(named: "harness-del-a"), b = lib.newPlaylist(named: "harness-del-b")
    lib.add([tmp, mkv], to: a); lib.add([tmp], to: b)
    lib.markWatched(tmp)
    struct Refused: Error {}
    let stuck = lib.deleteFiles([tmp], trash: { _ in throw Refused() })
    let stillListed = lib.playlists.first { $0.id == a }!.items.contains { $0.url.path == tmp.path }
    check(stuck.count == 1 && stillListed && lib.watched.contains(tmp.path), "a file that can't be trashed stays listed")
    let failed = lib.deleteFiles([tmp], trash: { try FileManager.default.removeItem(at: $0) })
    let inA = lib.playlists.first { $0.id == a }!.items.map(\.url.path)
    let inB = lib.playlists.first { $0.id == b }!.items
    check(failed.isEmpty && !FileManager.default.fileExists(atPath: tmp.path) && inA == [mkv.path] && inB.isEmpty
          && !lib.watched.contains(tmp.path), "a deleted file leaves every playlist and its watched mark goes (a: \(inA.count), b: \(inB.count))")
    lib.deletePlaylist(a); lib.deletePlaylist(b)
}

// Deleting a file that is listed twice, or one already deleted in the Finder, is not a failure
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("harness-delete-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let twice = dir.appendingPathComponent("twice.mp4"), missing = dir.appendingPathComponent("missing.mp4")
    try! Data("x".utf8).write(to: twice); try! Data("x".utf8).write(to: missing)
    let pl = lib.newPlaylist(named: "harness-delete-again")
    lib.add([twice, missing], to: pl)
    var calls = 0
    let both = lib.deleteFiles([twice, twice], trash: { calls += 1; try FileManager.default.removeItem(at: $0) })
    check(both.isEmpty && calls == 1, "a file chosen twice is trashed once (\(calls) tries, \(both.count) failures)")
    try! FileManager.default.removeItem(at: missing)
    let real = lib.deleteFiles([missing])   // the real Trash, on a file that isn't there
    let left = lib.playlists.first { $0.id == pl }!.items.count
    check(real.isEmpty && left == 0, "a file already deleted in the Finder just leaves the playlist (\(real.count) failures, \(left) rows left)")
    let unplugged = URL(fileURLWithPath: "/Volumes/harness-no-such-disk/Movies/film.mp4")
    let away = lib.deleteFiles([unplugged])   // adding skips files that aren't there, so only the answer is checked
    check(away.count == 1, "a file on a disk that isn't connected is reported, not taken as deleted (\(away.count) failures)")
    lib.deletePlaylist(pl)
    try? FileManager.default.removeItem(at: dir)
}

// Delete File forgets the deleted file's typed name and corrected title; Remove keeps them (2026-12-04)
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("harness-forget-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let gone = dir.appendingPathComponent("gone.mp4"), stays = dir.appendingPathComponent("stays.mp4")
    try! Data("x".utf8).write(to: gone); try! Data("x".utf8).write(to: stays)
    let library = Library(storeURL: dir.appendingPathComponent("library.json"))
    let pl = library.playlists[0].id
    let rows = library.add([gone, stays], to: pl)
    library.setName("Mine", for: gone)
    TitleOverrides.set(MediaTitle(title: "Heat", year: 1995), for: gone)
    library.setName("Kept", for: stays)
    library.remove(Set(rows.filter { $0.url == stays }.map(\.id)), from: pl)
    _ = library.deleteFiles([gone], trash: { try FileManager.default.removeItem(at: $0) })
    check(TitleOverrides.name(for: gone) == nil && TitleOverrides.title(for: gone) == nil && TitleOverrides.name(for: stays) == "Kept",
          "Delete File: the typed name and corrected title go with the file; a row only removed keeps its name")
    TitleOverrides.setName(nil, for: stays)
    library.saveNow()   // before its folder goes, rather than half a second after
    try? FileManager.default.removeItem(at: dir)
}

// Undo doesn't bring back a subtitle file removed after the change it takes back (2026-12-04)
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("harness-undo-subtitle-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let files = ["A.mkv", "B.mkv"].map { dir.appendingPathComponent($0) }
    files.forEach { FileManager.default.createFile(atPath: $0.path, contents: Data()) }
    let library = Library(storeURL: dir.appendingPathComponent("library.json"))
    let undo = UndoManager()
    undo.groupsByEvent = false
    library.undoManager = undo
    @MainActor func step(_ change: () -> Void) { undo.beginUndoGrouping(); change(); undo.endUndoGrouping() }
    let pl = library.playlists[0].id
    step { _ = library.add(files, to: pl) }
    let old = dir.appendingPathComponent("B.en.srt"), new = dir.appendingPathComponent("B.fr.srt")
    library.attachSubtitle(old, toFile: files[1])
    let a = library.playlists[0].items.first { $0.url == files[0] }!
    step { library.remove([a.id], from: pl) }
    library.detachSubtitle(old, fromFile: files[1])
    library.attachSubtitle(new, toFile: files[1])
    undo.undo()
    check(library.playlists[0].items.count == 2 && library.attachedSubtitles(ofFile: files[1]) == [new],
          "undo puts the removed row back, and the other video keeps its subtitles as they are now (\(library.attachedSubtitles(ofFile: files[1]).map(\.lastPathComponent)))")
    library.saveNow()
    try? FileManager.default.removeItem(at: dir)
}

// The saved library is read entry by entry, carries its format, and forgets state for files in no playlist (2026-12-04)
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("harness-lenient-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let store = dir.appendingPathComponent("library.json")
    let heat = "/tmp/harness-lenient/Heat.1995.mkv", alien = "/tmp/harness-lenient/Alien.1979.mkv", gone = "/tmp/harness-lenient/Gone.mkv"
    let damaged = """
    {"playlists":[{"id":"\(UUID())","name":"Films","items":[{"id":"\(UUID())","url":"file://\(heat)"},{"id":"\(UUID())"},
      {"id":"\(UUID())","url":"file://\(alien)","extraSubtitles":["file:///tmp/harness-lenient/Alien.en.srt",5]}]},7],
     "progress":{"\(heat)":{"position":600,"duration":6000,"updated":0},"\(alien)":{"position":"soon"}},
     "watched":["\(alien)"]}
    """
    try! Data(damaged.utf8).write(to: store)
    let read = Library(storeURL: store)
    let items = read.playlists.flatMap(\.items)
    let copy = try? String(contentsOf: dir.appendingPathComponent("library.unreadable.json"), encoding: .utf8)
    check(read.playlists.map(\.name) == ["Films"] && items.map(\.url.path) == [heat, alien] && items[1].extraSubtitles.count == 1
          && read.resumePosition(for: URL(fileURLWithPath: heat)) == 600 && read.watched == [alien]
          && read.loadProblem?.contains("2 of your saved playlists or videos") == true && copy == damaged,
          "a library with bad entries keeps the rest, says so, and keeps the file as it was (\(read.loadProblem ?? "no message"))")
    read.saveNow()
    let saved = (try? JSONSerialization.jsonObject(with: Data(contentsOf: store))) as? [String: Any]
    check(saved?["format"] as? Int == Library.format && Library.format == 2, "the saved library says its format (\(saved?["format"] ?? "none"))")

    let clean = dir.appendingPathComponent("clean.json")
    try! Data("""
    {"playlists":[{"id":"\(UUID())","name":"Films","items":[{"id":"\(UUID())","url":"file://\(heat)"}]}],
     "progress":{"\(heat)":{"position":600,"duration":6000,"updated":0},"\(gone)":{"position":60,"duration":6000,"updated":0}},
     "watched":["\(gone)"],"subtitlePicks":{"\(heat)":"off","\(gone)":"off"},"convertedByHand":["\(gone)"],
     "convertedAfterFailure":["\(gone)\\nLiving Room TV","\(heat)\\nLiving Room TV"]}
    """.utf8).write(to: clean)
    let pruned = Library(storeURL: clean)
    let heatURL = URL(fileURLWithPath: heat), goneURL = URL(fileURLWithPath: gone)
    check(Set(pruned.progress.keys) == [heat, gone] && pruned.watched == [gone] && pruned.subtitlePick(for: goneURL) == nil
          && pruned.subtitlePick(for: heatURL) == "off" && !pruned.convertsVideo(goneURL, on: "Living Room TV")
          && pruned.convertsVideo(heatURL, on: "Living Room TV") && pruned.loadProblem == nil,
          "at launch, the settings kept for a file in no playlist are forgotten, but not its place or watched mark")

    let newer = dir.appendingPathComponent("newer.json")
    try! Data(#"{"format":99,"playlists":[],"progress":{}}"#.utf8).write(to: newer)
    let later = Library(storeURL: newer)
    check(FileManager.default.fileExists(atPath: dir.appendingPathComponent("newer.newer.json").path),
          "a library written by a later version is copied before this one saves over it")
    pruned.saveNow(); later.saveNow()
    try? FileManager.default.removeItem(at: dir)
}

// Settings > General > Clear…: the watched list is emptied, copies beside it included (2026-12-04)
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("harness-clear-watched-\(UUID().uuidString)", isDirectory: true)
    try! WatchedList.add(.init(title: "Heat (1995)", filename: "Heat.1995.mkv", played: Date()), in: dir)
    try! Data("[".utf8).write(to: WatchedList.unreadableURL(in: dir))
    try! Data("old".utf8).write(to: dir.appendingPathComponent("watched-videos (from Movies).txt"))
    let before = WatchedList.entries(in: dir).count
    WatchedList.clear(in: dir)
    let left = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
    check(before == 1 && WatchedList.entries(in: dir).isEmpty && left.isEmpty, "clearing the watched list leaves nothing of it (\(left))")
    try? FileManager.default.removeItem(at: dir)
}

// Open: what is chosen is added, and the answer is the video to play with its playlist
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("harness-open-\(UUID().uuidString)")
    let folder = dir.appendingPathComponent("Folder")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let one = dir.appendingPathComponent("one.mp4"), notes = dir.appendingPathComponent("notes.txt")
    for f in [one, notes, folder.appendingPathComponent("b.mkv"), folder.appendingPathComponent("a.mkv")] { try! Data("x".utf8).write(to: f) }
    let shown = lib.selection
    let pl = lib.newPlaylist(named: "harness-open"), other = lib.newPlaylist(named: "harness-open-other")
    @MainActor func rows() -> Int { lib.playlists.first { $0.id == pl }!.items.count }
    lib.selection = pl
    let first = lib.addToPlay([one], to: pl)
    check(first?.item.url == one && first?.queue.map(\.url) == [one], "an opened video is added and is the one to play")
    let again = lib.addToPlay([one], to: pl)
    check(again != nil && again?.item.id == first?.item.id && rows() == 1, "a video opened again plays from its row and isn't listed twice (\(rows()) rows)")
    let dropped = lib.addToPlay([folder], to: pl)
    check(dropped?.item.url.lastPathComponent == "a.mkv" && dropped?.queue.count == 3, "an opened folder is added and its first video plays, the playlist after it (\(dropped?.item.url.lastPathComponent ?? "nil"), \(dropped?.queue.count ?? 0))")
    let droppedAgain = lib.addToPlay([folder], to: pl)
    check(droppedAgain?.item.id == dropped?.item.id && rows() == 3, "a folder opened again plays its first video from the list (\(rows()) rows)")
    check(lib.addToPlay([notes], to: pl) == nil && lib.addToPlay([], to: pl) == nil && rows() == 3, "a file that isn't a video opens nothing")
    lib.selection = other
    let elsewhere = lib.addToPlay([one], to: pl)
    check(elsewhere?.item.id == first?.item.id && elsewhere?.queue.count == 3, "a listed video opened into a playlist that isn't on show plays from that playlist")
    lib.deletePlaylist(pl); lib.deletePlaylist(other)
    lib.selection = shown
    try? FileManager.default.removeItem(at: dir)
}

// The error log: one line an error, with the reason and the numbers behind it
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("harness-logs-\(UUID().uuidString)")
    let file = dir.appendingPathComponent("Logs/Errors.log")
    let under = NSError(domain: NSOSStatusErrorDomain, code: -5000)
    let refused = NSError(domain: NSCocoaErrorDomain, code: 513,
                          userInfo: [NSLocalizedDescriptionKey: "“a.mp4” couldn’t be moved to the trash.", NSUnderlyingErrorKey: under])
    ErrorLog.record("Delete File", "/Volumes/Films/a.mp4", error: refused, to: file)
    ErrorLog.record("Playback", "first line\nsecond line", to: file)
    ErrorLog.flush()
    let lines = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    check(lines.count == 2 && lines[0].hasSuffix("Delete File: /Volumes/Films/a.mp4: “a.mp4” couldn’t be moved to the trash. [NSCocoaErrorDomain 513, NSOSStatusErrorDomain -5000]"),
          "error log: the reason and its error numbers on one line (\(lines.first ?? "nothing written"))")
    check(lines.count == 2 && lines[1].hasSuffix("Playback: first line | second line") && lines[1].hasPrefix("20"),
          "error log: a message with line breaks stays one dated line (\(lines.last ?? ""))")
    let filler = String(repeating: "x", count: 1000)
    for _ in 0..<700 { ErrorLog.record("Fill", filler, to: file) }
    ErrorLog.record("Last", "kept", to: file)
    ErrorLog.flush()
    let grown = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    check(grown.utf8.count <= ErrorLog.sizeLimit && grown.utf8.count > 100_000 && grown.hasSuffix("Last: kept\n") && grown.hasPrefix("20"),
          "error log: past its limit the older half goes, from a whole line (\(grown.utf8.count) bytes)")
    try? FileManager.default.removeItem(at: dir)
}

// The list of videos played: one JSON file in the app's own data folder, and a spreadsheet to export
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("harness-watched-\(UUID().uuidString)")
    let t0 = Date(timeIntervalSince1970: 1_795_000_000)
    let a = WatchedList.Entry(title: "The Sopranos S4 E7", filename: "The.Sopranos.S04E07.1080p.mkv", played: t0)
    let b = WatchedList.Entry(title: "Amélie, \"the film\" (2001)", filename: "Amelie, 2001.mkv", played: t0 + 7200)
    let first = try! WatchedList.add(a, in: dir)
    let restarted = try! WatchedList.add(.init(title: a.title, filename: a.filename, played: t0 + 600), in: dir)
    let nextDay = try! WatchedList.add(.init(title: a.title, filename: a.filename, played: t0 + 3600), in: dir)
    try! WatchedList.add(b, in: dir)
    let read = WatchedList.entries(in: dir)
    check(first && !restarted && nextDay && read.count == 3 && read.first == a && read.last == b,
          "watched list: each viewing once, read back as written (\(read.count) entries)")
    let json = (try? String(contentsOf: WatchedList.jsonURL(in: dir), encoding: .utf8)) ?? ""
    let order = ["\"filename\"", "\"title\"", "\"played\""].compactMap { json.range(of: $0)?.lowerBound }
    check(order.count == 3 && order == order.sorted() && json.contains("\"title\": \"Amélie, \\\"the film\\\" (2001)\"") && json.contains("\"played\": \"20"),
          "watched list: JSON has filename, title, played, in that order")
    let written = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
    check(written == ["watched-videos.json"], "watched list: one file is written, and nothing to read beside it (\(written))")
    check(WatchedList.folder.path.hasSuffix("/Library/Application Support/Driftcast") && !WatchedList.jsonURL().path.contains("/Movies/"),
          "watched list: it is kept in the app's own data folder, not in Movies")
    let csv = WatchedList.csv(read)
    check(Array(csv.utf8.prefix(3)) == [0xEF, 0xBB, 0xBF]
          && csv.contains("File,Title,Played\r\n\"Amelie, 2001.mkv\",\"Amélie, \"\"the film\"\" (2001)\",20")
          && csv.contains("\r\nThe.Sopranos.S04E07.1080p.mkv,The Sopranos S4 E7,20") && csv.hasSuffix("\r\n"),
          "watched list: the spreadsheet quotes commas and quotes, newest first")
    // A row edited by hand into a date the app doesn't write: kept in a copy, not just dropped
    let edited = WatchedList.encode(read).replacingOccurrences(of: WatchedList.encode([b]).split(separator: "\n")[4], with: "    \"played\": \"last Tuesday\"")
    try! Data(edited.utf8).write(to: WatchedList.jsonURL(in: dir))
    try! WatchedList.add(.init(title: "Heat (1995)", filename: "Heat.1995.mkv", played: t0 + 90_000), in: dir)
    let copy = (try? String(contentsOf: WatchedList.unreadableURL(in: dir), encoding: .utf8)) ?? ""
    let after = WatchedList.entries(in: dir)
    check(copy.contains("last Tuesday") && copy.contains("Amélie") && after.count == 3 && after.last?.title == "Heat (1995)",
          "watched list: a row that can't be read is kept in a copy beside the list (\(after.count) entries after)")
    let risky = WatchedList.csv([.init(title: "=HYPERLINK(\"http://x\")", filename: "@file.mkv", played: t0), .init(title: "+1 (2013)", filename: "-30-.mkv", played: t0)])
    check(risky.contains("\r\n'-30-.mkv,'+1 (2013),") && risky.contains("\r\n'@file.mkv,\"'=HYPERLINK(\"\"http://x\"\")\","),
          "watched list: a name that starts like a formula is plain text in the spreadsheet")
    try! Data("not a list".utf8).write(to: WatchedList.jsonURL(in: dir))
    try! WatchedList.add(a, in: dir)
    let aside = (try? String(contentsOf: WatchedList.unreadableURL(in: dir), encoding: .utf8)) == "not a list"
    check(aside && WatchedList.entries(in: dir) == [a], "watched list: a JSON file that can't be read is set aside, not written over")
    try? FileManager.default.removeItem(at: dir)
}

// The list version 1.1.1 kept in the Movies folder is taken in, and nothing is left there
do {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("harness-watched-old-\(UUID().uuidString)")
    let movies = root.appendingPathComponent("Movies"), store = root.appendingPathComponent("Store")
    try! fm.createDirectory(at: movies, withIntermediateDirectories: true)
    let t0 = Date(timeIntervalSince1970: 1_795_000_000)
    let a = WatchedList.Entry(title: "Heat (1995)", filename: "Heat.1995.mkv", played: t0)
    let b = WatchedList.Entry(title: "Alien (1979)", filename: "Alien.1979.mkv", played: t0 + 7200)
    let c = WatchedList.Entry(title: "Ronin (1998)", filename: "Ronin.1998.mkv", played: t0 + 90_000)
    let oldJSON = movies.appendingPathComponent(WatchedList.name + ".json"), oldText = movies.appendingPathComponent(WatchedList.name + ".txt")
    func left() -> [String] { ((try? fm.contentsOfDirectory(atPath: movies.path)) ?? []).sorted() }
    try! Data(WatchedList.encode([a, b]).utf8).write(to: oldJSON)
    try! Data("the readable list".utf8).write(to: oldText)
    try! Data("keep me".utf8).write(to: movies.appendingPathComponent("Holiday.mov"))
    try! WatchedList.add(c, in: store)        // played with the new version before the old list was taken in
    try! WatchedList.add(b, in: store)
    try! WatchedList.takeIn(from: movies, to: store)
    var now = WatchedList.entries(in: store)
    check(now == [a, b, c] && left() == ["Holiday.mov"],
          "old watched list: its entries join the new one in the order played, each once, and only its own files leave Movies (\(now.count) entries, left: \(left()))")
    try! WatchedList.takeIn(from: movies, to: store)
    check(WatchedList.entries(in: store) == [a, b, c], "old watched list: with nothing left in Movies, nothing changes")

    // One that was edited by hand and can't all be read: moved in whole, not deleted
    let store2 = root.appendingPathComponent("Store2")
    let edited = WatchedList.encode([a, b]).replacingOccurrences(of: WatchedList.encode([b]).split(separator: "\n")[4], with: "    \"played\": \"last Tuesday\"")
    try! Data(edited.utf8).write(to: oldJSON)
    try! Data("the readable list".utf8).write(to: oldText)
    try! Data("an earlier copy".utf8).write(to: movies.appendingPathComponent(WatchedList.name + " (unreadable).json"))
    try! WatchedList.takeIn(from: movies, to: store2)
    now = WatchedList.entries(in: store2)
    let whole = (try? String(contentsOf: store2.appendingPathComponent("watched-videos (from Movies).json"), encoding: .utf8)) ?? ""
    let kept = ((try? fm.contentsOfDirectory(atPath: store2.path)) ?? []).sorted()
    check(now == [a] && whole.contains("last Tuesday") && whole.contains("Alien") && left() == ["Holiday.mov"] && kept.count == 4,
          "old watched list: one that can't all be read is moved in whole with its text and earlier copy, out of view and not lost (\(kept))")

    // Not a list at all, and a text file with no JSON: moved in, nothing written over
    let store3 = root.appendingPathComponent("Store3")
    try! WatchedList.add(c, in: store3)
    try! Data("not a list".utf8).write(to: oldJSON)
    try! WatchedList.takeIn(from: movies, to: store3)
    try! Data("only the text".utf8).write(to: oldText)
    try! WatchedList.takeIn(from: movies, to: store3)
    let text = (try? String(contentsOf: store3.appendingPathComponent("watched-videos (from Movies).txt"), encoding: .utf8)) ?? ""
    check(WatchedList.entries(in: store3) == [c] && text == "only the text" && left() == ["Holiday.mov"],
          "old watched list: a file that isn't a list, or a text file alone, is moved in and the list here is untouched")
    try? fm.removeItem(at: root)
}

// A title corrected by hand is the name shown everywhere, and the one looked up
do {
    let file = URL(fileURLWithPath: "/tmp/harness-titles/tt0113277.mkv")
    let before = MediaItem(url: file).displayName
    TitleOverrides.set(MediaTitle(title: "Heat", year: 1995), for: file)
    let shown = MediaItem(url: file).displayName
    let lookedUp = try! await_ { await MetadataLookup.shared.title(for: file) }.get()
    try! await_ { await MetadataLookup.shared.setTitle(nil, for: file) }.get()
    let back = MediaItem(url: file).displayName
    check(before == "Tt0113277" && shown == "Heat (1995)" && lookedUp == MediaTitle(title: "Heat", year: 1995) && back == before,
          "corrected title: shown in the list and used for the lookup, and undone with the file name (\(before) -> \(shown) -> \(back))")
}

// A name typed in the list (Rename) is what the video is called, and nothing more
do {
    let file = URL(fileURLWithPath: "/tmp/harness-titles/The.Sopranos.S04E01.1080p.BluRay.x265-RARBG.mkv")
    let item = MediaItem(url: file)
    let before = item.displayName
    var redraws = 0
    let watching = lib.objectWillChange.sink { redraws += 1 }
    lib.setName("  The Sopranos (last)\n", for: file)
    let named = item.displayName
    let tv = item.tvLines(lookedUp: true)
    let lookedUp = try! await_ { await MetadataLookup.shared.title(for: file) }.get()
    let saved = (try? Data(contentsOf: TitleOverrides.namesFile)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
    check(before == "The Sopranos S4 E1" && named == "The Sopranos (last)" && item.givenName == named && redraws == 1,
          "a typed name: shown as typed, without the spaces around it, and the list redraws (\(before) -> \(named))")
    check(tv.title == named && tv.subtitle == nil, "a typed name: the one line on the TV's panel (\(tv.title), \(tv.subtitle ?? "no second line"))")
    check(lookedUp == MediaTitle(title: "The Sopranos", season: 4, episode: 1) && item.parsedTitle == lookedUp,
          "a typed name: details are still looked up by what the file says (\(lookedUp.displayName))")
    check(saved?[file.path] == named, "a typed name: saved beside the corrected titles")
    lib.setName("The Sopranos (last)", for: file)
    check(redraws == 1, "a typed name: the same name again changes nothing (\(redraws) redraws)")

    // Under the typed name sits the title corrected by hand, which shows again when the name goes
    TitleOverrides.set(MediaTitle(title: "Sopranos", season: 4, episode: 1), for: file)
    let over = item.displayName
    lib.setName("   ", for: file)
    let cleared = item.displayName
    let left = (try? Data(contentsOf: TitleOverrides.namesFile)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
    check(over == named && cleared == "Sopranos S4 E1" && item.givenName == nil && left?[file.path] == nil,
          "a typed name: nothing typed gives the video back its own name (\(over) -> \(cleared))")
    // Return in a text box that still holds the video's own name pins nothing to the file
    lib.setName("Sopranos S4 E1", for: file)
    let pinned = item.givenName
    TitleOverrides.set(nil, for: file)
    check(pinned == nil && item.displayName == before, "a typed name: the name the video has anyway isn't kept (\(item.displayName))")
    check(TitleOverrides.cleaned("Heat\n(the long one)", insteadOf: "Heat (1995)") == "Heat (the long one)"
          && TitleOverrides.cleaned("", insteadOf: "Heat (1995)") == nil,
          "a typed name: kept on one line; empty is no name")
    watching.cancel()
}

// Opening a video that is already listed must not list it twice
do {
    let pl = lib.newPlaylist(named: "harness-dupes")
    let first = lib.add([mp4, mkv], to: pl)
    let again = lib.add([mp4], to: pl)
    let count = lib.playlists.first { $0.id == pl }!.items.count
    check(first.count == 2 && again.isEmpty && count == 2, "a video added twice is listed once (\(count) rows, second add returned \(again.count))")
    lib.deletePlaylist(pl)
}

// A lookup with a deadline answers in time and lets the work finish for the cache
do {
    let quick = try! await_ { await Deadline.first(within: 2) { () async -> Int? in 7 } }.get()
    let slow = try! await_ { await Deadline.first(within: 0.2) { () async -> Int? in try? await Task.sleep(nanoseconds: 1_000_000_000); return 9 } }.get()
    check(quick == 7 && slow == nil, "deadline: quick work answers (\(quick ?? -1)), slow work gives nil (\(slow.map(String.init) ?? "nil"))")
}

// Series detection: a batch of episodes becomes a playlist named after the show
func seriesTitle(_ s: String) -> String { SeriesName.title(fromFileName: s) ?? "nil" }
check(seriesTitle("Sopranos.S1.E11.dolbuy") == "Sopranos", "series: Sopranos.S1.E11 -> \(seriesTitle("Sopranos.S1.E11.dolbuy"))")
check(seriesTitle("The.Wire.S02E05.1080p.BluRay") == "The Wire", "series: S02E05 -> \(seriesTitle("The.Wire.S02E05.1080p.BluRay"))")
check(seriesTitle("the_office_3x07_hdtv") == "The Office", "series: 3x07 -> \(seriesTitle("the_office_3x07_hdtv"))")
check(seriesTitle("[Group] Some Show - 03 [1080p]") == "Some Show", "series: fan release -> \(seriesTitle("[Group] Some Show - 03 [1080p]"))")
check(seriesTitle("Planet Earth Episode 4") == "Planet Earth", "series: Episode 4 -> \(seriesTitle("Planet Earth Episode 4"))")
check(SeriesName.title(fromFileName: "Test.Movie.2024.1080p") == nil && SeriesName.title(fromFileName: "Blade Runner 2049") == nil, "series: plain movies have no show name")
check(SeriesName.commonTitle(["Lecture 01", "Lecture 02", "Lecture 10"]) == "Lecture", "series: common start -> \(SeriesName.commonTitle(["Lecture 01", "Lecture 02", "Lecture 10"]) ?? "nil")")
check(SeriesName.commonTitle(["The Matrix", "The Godfather"]) == nil && SeriesName.commonTitle(["simple", "hdr", "Test.Movie.2024.1080p"]) == nil, "series: unrelated movies are not grouped")
let grouped = SeriesName.group(["Sopranos.S1.E11.x", "Heat.1995", "Sopranos.S1.E12.x", "Lost.S01E01"])
check(grouped.series == [SeriesName.Group(show: "Sopranos", season: 1, members: [0, 2])] && grouped.series.first?.title == "Sopranos S1" && grouped.rest == [1, 3],
      "series: grouping keeps single files out, and names the season: \(grouped)")
let home = ["The.Wire.S02E05.720p", "Office 3x07", "Show Season 4 Episode 1", "Dune Part 2", "Planet Earth Episode 4", "Heat.1995"].map { SeriesName.seasonPlaylist(forFileName: $0) ?? "nil" }
check(home == ["The Wire S2", "Office S3", "Show S4", "nil", "nil", "nil"], "series: an episode's season playlist is named only when its name gives a season: \(home)")
let seasons = SeriesName.group(["Show.S02E05.x", "Show.S01E02.x", "Show.S02E01.x", "Show.S10E01.x", "Other 3x07", "Other 3x08", "Other Season 4 Episode 1", "Heat.1995"])
check(seasons.series.map(\.title) == ["Show S1", "Show S2", "Show S10", "Other S3", "Other S4"] && seasons.series.map(\.members) == [[1], [0, 2], [3], [4, 5], [6]] && seasons.rest == [7],
      "series: a group for each season, in season order, a lone episode of another season included: \(seasons.series.map(\.title)) \(seasons.series.map(\.members))")
let unnumbered = SeriesName.group(["Planet Earth Episode 1", "Planet Earth Episode 2", "Lecture 01", "Lecture 02"])
check(unnumbered.series.map(\.title) == ["Planet Earth", "Lecture"] && unnumbered.series.allSatisfy { $0.season == nil },
      "series: episodes with no season number stay under the show's name: \(unnumbered.series.map(\.title))")
do {
    let dir = mediaDir.appendingPathComponent("series", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let files = ["Sopranos.S1.E12.dolbuy.mp4", "Sopranos.S1.E2.dolbuy.mp4", "Sopranos.S1.E11.dolbuy.mp4", "Heat.1995.mp4"].map { dir.appendingPathComponent($0) }
    files.forEach { FileManager.default.createFile(atPath: $0.path, contents: Data()) }
    let other = lib.newPlaylist(named: "harness2")
    let before = lib.playlists.count
    let added = lib.add(files, to: other)
    let show = lib.playlists.first { $0.name == "Sopranos S1" }
    check(lib.playlists.count == before + 1 && show?.items.map(\.baseName) == ["Sopranos.S1.E2.dolbuy", "Sopranos.S1.E11.dolbuy", "Sopranos.S1.E12.dolbuy"],
          "dropping episodes makes a Sopranos S1 playlist in episode order: \(show?.items.map(\.baseName) ?? [])")
    check(lib.playlists.first { $0.id == other }?.items.map(\.baseName) == ["Heat.1995"] && added.count == 4 && lib.selection == show?.id, "the odd film stays in the playlist it was dropped on; the show is selected")
    lib.add(files, to: other)
    check(lib.playlists.filter { $0.name == "Sopranos S1" }.count == 1 && lib.playlists.first { $0.name == "Sopranos S1" }?.items.count == 3, "dropping the same episodes again reuses the playlist without duplicates")
    if let show { lib.deletePlaylist(show.id) }
    lib.deletePlaylist(other)
    let empty = lib.newPlaylist()
    lib.add(Array(files.prefix(3)), to: empty)
    check(lib.playlists.first { $0.id == empty }?.name == "Sopranos S1", "an empty default playlist is renamed to the show and season")
    lib.deletePlaylist(empty)

    // Two seasons dropped together: a playlist for each
    let two = ["Wire.S02E02.mkv", "Wire.S01E03.mkv", "Wire.S02E01.mkv", "Wire.S01E01.mkv"].map { dir.appendingPathComponent($0) }
    two.forEach { FileManager.default.createFile(atPath: $0.path, contents: Data()) }
    let fresh = lib.newPlaylist()
    let count = lib.playlists.count
    let both = lib.add(two, to: fresh)
    let s1 = lib.playlists.first { $0.name == "Wire S1" }, s2 = lib.playlists.first { $0.name == "Wire S2" }
    check(s1?.items.map(\.baseName) == ["Wire.S01E01", "Wire.S01E03"] && s2?.items.map(\.baseName) == ["Wire.S02E01", "Wire.S02E02"] && both.count == 4,
          "two seasons dropped together make a playlist each, in episode order: \(s1?.items.map(\.baseName) ?? []) \(s2?.items.map(\.baseName) ?? [])")
    check(s1?.id == fresh && lib.playlists.count == count + 1 && lib.selection == fresh && both.first?.baseName == "Wire.S01E01",
          "the empty playlist dropped on becomes season 1, season 2 is added beside it, and season 1 is shown")
    let open = lib.addToPlay(two, to: fresh)
    check(open?.item.baseName == "Wire.S01E01" && open?.queue.count == 2, "opening both seasons again plays season 1's first episode, with season 1 after it")
    if let s1 { lib.deletePlaylist(s1.id) }
    if let s2 { lib.deletePlaylist(s2.id) }

    // One episode alone stays where it is dropped, unless its season already has a playlist
    let film = lib.newPlaylist(named: "harness-films")
    lib.selection = film
    let alone = lib.playlists.count
    let single = lib.add([two[1]], to: film)        // Wire.S01E03, and there is no Wire S1 playlist
    check(single.count == 1 && lib.playlists.count == alone && lib.playlists.first { $0.id == film }?.items.map(\.baseName) == ["Wire.S01E03"] && lib.selection == film,
          "one episode dropped alone stays in the playlist it was dropped on, and no playlist is made for it")
    lib.remove(Set(single.map(\.id)), from: film)
    lib.add(two, to: film)                          // both seasons together: the season playlists are made
    let later = dir.appendingPathComponent("Wire.S01E05.mkv")
    FileManager.default.createFile(atPath: later.path, contents: Data())
    lib.selection = film
    let joined = lib.add([later], to: film)
    let season1 = lib.playlists.first { $0.name == "Wire S1" }
    check(joined.count == 1 && season1?.items.map(\.baseName) == ["Wire.S01E01", "Wire.S01E03", "Wire.S01E05"]
          && lib.playlists.first { $0.id == film }?.items.isEmpty == true && lib.selection == season1?.id,
          "with its season's playlist there, an episode dropped alone joins it and that playlist is shown: \(season1?.items.map(\.baseName) ?? [])")
    let twice = lib.add([later], to: film)
    let opened = lib.addToPlay([later], to: film)
    check(twice.isEmpty && lib.playlists.first { $0.name == "Wire S1" }?.items.count == 3 && opened?.item.baseName == "Wire.S01E05" && opened?.queue.count == 3,
          "the same episode again is not listed twice, and opening it plays it from its season's playlist")
    lib.deletePlaylist(film)

    // A show's playlist from before, named after the show alone
    guard let old = season1?.id else { fatalError("no Wire S1 playlist") }
    lib.playlists.filter { $0.name == "Wire S2" }.forEach { lib.deletePlaylist($0.id) }
    lib.rename(old, to: "Wire")
    lib.add([two[0], two[2]], to: old)              // season 2
    let renamed = lib.playlists.first { $0.id == old }
    let beside = lib.playlists.first { $0.name == "Wire S2" }
    check(renamed?.name == "Wire S1" && renamed?.items.count == 3 && beside?.items.count == 2,
          "an older playlist named after the show that holds one season takes the season's name when more of the show is added: \(renamed?.name ?? "nil") \(renamed?.items.count ?? 0)")
    // One that mixes seasons
    if let beside { lib.moveItems(Set(beside.items.map(\.id)), from: beside.id, to: old); lib.deletePlaylist(beside.id) }
    lib.rename(old, to: "Wire")
    let third = ["Wire.S03E01.mkv", "Wire.S03E02.mkv"].map { dir.appendingPathComponent($0) }
    third.forEach { FileManager.default.createFile(atPath: $0.path, contents: Data()) }
    lib.add(third, to: old)
    check(lib.playlists.first { $0.id == old }?.name == "Wire" && lib.playlists.first { $0.id == old }?.items.count == 5
          && lib.playlists.first { $0.name == "Wire S3" }?.items.count == 2,
          "an older playlist that mixes seasons is left as it is, and a new season gets its own")
    for name in ["Wire", "Wire S1", "Wire S2", "Wire S3"] { lib.playlists.filter { $0.name == name }.forEach { lib.deletePlaylist($0.id) } }
}

// Sort in the right-click menu, and which video the list shows after videos are added
do {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("harness-sort-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let files = ["Zulu", "alpha", "Part 10", "Part 2", "Beta (1999)"].map { dir.appendingPathComponent($0 + ".mkv") }
    files.forEach { FileManager.default.createFile(atPath: $0.path, contents: Data()) }
    let pl = lib.newPlaylist(named: "harness-sort")
    let was = lib.reveal
    let added = lib.add(files, to: pl)
    @MainActor func order() -> [String] { lib.playlists.first { $0.id == pl }?.items.map(\.displayName) ?? [] }
    check(added.count == 5 && lib.reveal?.item == added.first?.id && lib.reveal != was,
          "after an add, the first video added is the one to select and scroll to")
    let shown = lib.reveal
    lib.add([files[3]], to: pl)
    check(lib.reveal?.item == added[3].id && lib.reveal != shown && order().count == 5,
          "adding a video that is listed already points at its row, and doesn't list it twice")

    lib.sort(pl, by: .name)
    check(order() == ["Alpha", "Beta (1999)", "Part 2", "Part 10", "Zulu"], "sort by name: capitals don't matter and 2 comes before 10 \(order())")
    lib.setName("Aardvark", for: files[0])
    lib.sort(pl, by: .name)
    check(order().first == "Aardvark", "sort by name: goes by the name a video was given \(order())")
    lib.setName("", for: files[0])

    // Newest first; the two with the same date keep their order, and a file with no date goes last.
    let day = 86_400.0, t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let dates: [String: Date] = ["Zulu.mkv": t0, "alpha.mkv": t0.addingTimeInterval(2 * day), "Part 2.mkv": t0.addingTimeInterval(day),
                                 "Part 10.mkv": t0.addingTimeInterval(day)]
    lib.sort(pl, by: .name)
    lib.sort(pl, by: .dateAdded) { dates[$0.lastPathComponent] }
    check(order() == ["Alpha", "Part 2", "Part 10", "Zulu", "Beta (1999)"], "sort by date added: newest first, undated last \(order())")
    check(Library.dateAdded(files[0]) != nil && Library.dateAdded(dir.appendingPathComponent("gone.mkv")) == nil,
          "date added: read from the disk; none for a file that isn't there")

    lib.markWatched(files[1]); lib.markWatched(files[3])          // alpha and Part 2
    lib.sort(pl, by: .unwatchedFirst)
    check(order() == ["Part 10", "Zulu", "Beta (1999)", "Alpha", "Part 2"], "sort unwatched first: finished videos go after the rest, each group as it was \(order())")
    lib.saveNow()
    let kept = Library().playlists.first { $0.name == "harness-sort" }?.items.map(\.displayName) ?? []
    check(kept == order(), "a sorted playlist is saved in its new order")
    files.forEach { lib.clearProgress($0) }
    lib.deletePlaylist(pl)
    lib.saveNow()
    try? FileManager.default.removeItem(at: dir)
}

// One copy of the app, two copies at once, and saves that fail.
do {
    // Reading the playlists writes nothing back. It used to schedule a save of the list just
    // read, which half a second later could land on top of a newer one.
    do {
        lib.saveNow()
        let store = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Driftcast/library.json")
        func written() -> Date? { (try? FileManager.default.attributesOfItem(atPath: store.path))?[.modificationDate] as? Date }
        let was = written()
        let count = Library().playlists.count
        Thread.sleep(forTimeInterval: 0.9)
        check(was != nil && written() == was && count == lib.playlists.count, "reading the playlists leaves the file as it was")
    }

    // Helpers sit inside the block, as the others in this file do.
    @MainActor func listed(_ library: Library, _ playlist: String) -> [String] {
        library.playlists.first { $0.name == playlist }?.items.map(\.baseName) ?? []
    }
    func logged(_ phrase: String) -> Int {
        ErrorLog.flush()
        return ((try? String(contentsOf: ErrorLog.url, encoding: .utf8)) ?? "").components(separatedBy: phrase).count - 1
    }

    // As reported: videos dropped in, another opened by double-clicking, then paused. In one copy
    // of the app nothing leaves the list, on screen or in what is saved.
    do {
        let pl = lib.newPlaylist(named: "harness-pause")
        lib.add([mp4, mkv], to: pl)                                  // dropped
        let opened = lib.addToPlay([hdr], to: pl)                    // another, double-clicked
        lib.updateProgress(for: hdr, position: 60, duration: 600)    // what pausing saves
        lib.save()
        lib.saveNow()
        let reread = Library()
        check(opened != nil && listed(lib, "harness-pause").count == 3 && listed(reread, "harness-pause") == listed(lib, "harness-pause"),
              "dropping, opening another and pausing keeps every video, in the list and on disk: \(listed(reread, "harness-pause"))")
        lib.deletePlaylist(pl)
        lib.saveNow()
    }

    // The subtitle picked by hand for a video is saved with the library and read back.
    do {
        let file = URL(fileURLWithPath: "/tmp/harness-subtitle-pick.mkv")
        // Listed: a library read at launch forgets the settings of files in no playlist (2026-12-04).
        FileManager.default.createFile(atPath: file.path, contents: Data())
        let listedIn = lib.newPlaylist(named: "Harness subtitle pick")
        check(lib.add([file], to: listedIn).count == 1, "the video whose subtitle pick is saved is listed")
        lib.rememberSubtitlePick("embedded-3", for: file)
        lib.saveNow()
        check(Library().subtitlePick(for: file) == "embedded-3", "a subtitle picked by hand is saved for its video and read back")
        lib.rememberSubtitlePick(Library.subtitleOff, for: file)
        lib.saveNow()
        check(Library().subtitlePick(for: file) == Library.subtitleOff, "Off picked by hand is saved for its video too")
        lib.forgetSubtitlePick(for: file)
        lib.saveNow()
        check(Library().subtitlePick(for: file) == nil, "a forgotten pick leaves the rules to decide (a file added while it isn't playing)")
        lib.deletePlaylist(listedIn)
        lib.saveNow()
        try? FileManager.default.removeItem(at: file)
    }

    // Convert This Video, and conversion learned from a failure untouched, per screen (2026-12-02).
    do {
        let file = URL(fileURLWithPath: "/tmp/harness-convert.mkv")
        // Listed: a library read at launch forgets the settings of files in no playlist (2026-12-04).
        FileManager.default.createFile(atPath: file.path, contents: Data())
        let listedIn = lib.newPlaylist(named: "Harness convert")
        check(lib.add([file], to: listedIn).count == 1, "the video whose conversion is saved is listed")
        lib.setConverts(false, file)
        check(!lib.convertsVideo(file, on: "mac"), "a video isn't converted unless set to be")
        lib.rememberConversionAfterFailure(file, on: "cast:abc")
        check(lib.convertsVideo(file, on: "cast:abc") && !lib.convertsVideo(file, on: "mac"),
              "a video that failed untouched on one screen is converted there only")
        lib.saveNow()
        check(Library().convertsVideo(file, on: "cast:abc"), "a conversion learned from a failure is saved")
        lib.setConverts(true, file)
        check(lib.convertsVideo(file, on: "mac") && lib.convertsVideo(file, on: "airplay"), "Convert This Video converts it on every screen")
        lib.setConverts(false, file)
        check(!lib.convertsVideo(file, on: "mac") && !lib.convertsVideo(file, on: "cast:abc"),
              "turning Convert This Video off sends it untouched again everywhere")
        lib.deletePlaylist(listedIn)
        lib.saveNow()
        try? FileManager.default.removeItem(at: file)
    }

    // Locate… takes a video's subtitle pick and Convert This Video to its new path; trashing the
    // file forgets them, so a file later put at that path doesn't take them on (2026-12-03).
    do {
        let old = URL(fileURLWithPath: "/tmp/harness-locate-old.mkv")
        let new = URL(fileURLWithPath: "/tmp/harness-locate-new.mkv")
        lib.rememberSubtitlePick(Library.subtitleOff, for: old)
        lib.setConverts(true, old)
        lib.rememberConversionAfterFailure(old, on: "cast:abc")
        lib.relocate(MediaItem(url: old), to: new)
        check(lib.subtitlePick(for: new) == Library.subtitleOff && lib.subtitlePick(for: old) == nil,
              "Locate… moves the subtitle pick to the new path")
        check(lib.convertedByHand.contains(new.path) && !lib.convertedByHand.contains(old.path)
              && lib.convertedAfterFailure.contains(Library.conversionKey(new, screen: "cast:abc"))
              && !lib.convertedAfterFailure.contains(Library.conversionKey(old, screen: "cast:abc")),
              "Locate… moves Convert This Video and the screens the video failed on")
        _ = lib.deleteFiles([new], trash: { _ in })
        check(lib.subtitlePick(for: new) == nil && !lib.convertsVideo(new, on: "cast:abc") && !lib.convertsVideo(new, on: "mac"),
              "a trashed file's subtitle pick and conversion are forgotten")
        lib.saveNow()
    }

    // Two copies open at once. Each writes its whole list, so the one that saves last wins and
    // what was dropped into the other is gone from the file. This is why only one copy runs
    // (SingleCopy). A copy that finds the file changed under it says so in the error log, once.
    do {
        let pl = lib.newPlaylist(named: "harness-copies")
        lib.saveNow()
        let other = Library()                           // a second copy, open since before the drop
        let before = logged("most likely a second copy")
        lib.add([mp4, mkv], to: pl)                     // dropped into the first
        lib.saveNow()
        other.add([hdr], to: other.playlists.first { $0.name == "harness-copies" }?.id)
        other.saveNow()                                 // the second saves: its list has no dropped videos
        check(listed(Library(), "harness-copies") == ["hdr"], "a second copy's save replaces the list, losing what was dropped into the first: \(listed(Library(), "harness-copies"))")
        check(logged("most likely a second copy") == before + 1, "the copy that wrote over another's list says so in the error log")
        other.saveNow()
        check(logged("most likely a second copy") == before + 1, "and says it once, not at every save")
        lib.saveNow()
        check(listed(Library(), "harness-copies") == ["simple", "Test.Movie.2024.1080p"] && logged("most likely a second copy") == before + 2,
              "the first copy's next save puts its own list back, and it notes the change too: \(listed(Library(), "harness-copies"))")
        lib.deletePlaylist(pl)
        lib.saveNow()
        let quiet = logged("most likely a second copy")
        lib.save(); lib.saveNow(); lib.saveNow()
        check(logged("most likely a second copy") == quiet, "a copy on its own never reports another")

        let t0 = Date()
        check(SingleCopy.replaced([(1, t0.addingTimeInterval(-60)), (2, nil), (3, t0.addingTimeInterval(5))], by: t0) == [1, 2],
              "the copy being opened replaces the ones open before it, not one opened after it")
        check(SingleCopy.replaced([(4, t0)], by: t0).isEmpty, "two copies starting in the same moment don't each close the other")
        check(SingleCopy.takeOver(), "with no other copy running, the one opened just starts")
    }

    // A save that fails is written to the error log, once while it lasts.
    do {
        let before = logged("Playlists: saving them")
        let nowhere = LibraryFile(url: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/library.json"))
        nowhere.queue.sync { nowhere.write { Data("{}".utf8) }; nowhere.write { Data("{}".utf8) } }
        struct Refused: Error {}
        nowhere.queue.sync { nowhere.write { throw Refused() } }
        check(logged("Playlists: saving them") == before + 1, "a save that fails is logged once (\(logged("Playlists: saving them") - before))")
    }
}

}
// Language codes
check(Lang.isLanguageCode("en") && Lang.isLanguageCode("ger") && !Lang.isLanguageCode("up") && !Lang.isLanguageCode("1080p"), "language code check (up/1080p rejected)")
check(SubtitleChoice.external(mediaDir.appendingPathComponent("Up.srt")).language == nil, "Up.srt has no language")
check(!DeviceProfile.chromecast(model: "Chromecast", settings: settings).audioCodecs.contains("vorbis"), "vorbis not copied to Chromecast")
check(DeviceProfile.chromecast(model: "Google Home Mini", settings: settings).audioOnly && !DeviceProfile.chromecast(model: "Google Nest Hub", settings: settings).audioOnly, "audio-only detection")
// Device limits from Google's supported-media table, and the TXT record's capability flags
let classic = DeviceProfile.chromecast(model: "Chromecast", settings: settings)
let hub = DeviceProfile.chromecast(model: "Google Nest Hub", settings: settings)
let ultra = DeviceProfile.chromecast(model: "Chromecast Ultra", settings: settings)
check(classic.maxHeight == 1080 && classic.maxH264Level == 41 && classic.maxHeightAbove30fps == 720 && !classic.videoCodecs.contains("hevc"),
      "classic Chromecast: 1080p30, H.264 4.1, no HEVC")
check(hub.maxHeight == 720 && ultra.maxHeight == 2160 && ultra.videoCodecs.contains("hevc") && ultra.supportsHDR, "Nest Hub 720p; Ultra 4K HEVC HDR")
check(CastDeviceInfo.isAudioOnly(model: "Some Soundbar", capabilities: 4) && !CastDeviceInfo.isAudioOnly(model: "Unknown Thing", capabilities: 5)
      && DeviceProfile.chromecast(model: "Unknown Thing", capabilities: 36, settings: settings).audioOnly, "capability flags decide audio-only devices")
let fast = MediaInfo(duration: 60, formatName: "matroska", bitRate: nil,
                     video: MediaInfo.Video(index: 0, codec: "h264", codecTag: "avc1", profile: "High", level: 42, pixFmt: "yuv420p", width: 1920, height: 1080, fps: 59.94, colorTransfer: nil, isDolbyVision: false),
                     audio: [MediaInfo.Audio(index: 1, codec: "aac", profile: "LC", channels: 2, language: "eng", title: nil, isDefault: true)], subtitles: [])
let fastPlan = StreamPlanner.plan(info: fast, file: URL(fileURLWithPath: "/tmp/x.mkv"), profile: classic, settings: settings, audioIndex: 1, subtitle: nil, options: PlaybackOptions())
if case .transcode(let h, _, _) = fastPlan.videoAction, h == 720 { check(true, "1080p60 H.264 4.2 is converted to 720p for a classic Chromecast") }
else { check(false, "1080p60 H.264 4.2 is converted to 720p for a classic Chromecast: \(fastPlan.notes)") }
let fastUltra = StreamPlanner.plan(info: fast, file: URL(fileURLWithPath: "/tmp/x.mp4"), profile: ultra, settings: settings, audioIndex: 1, subtitle: nil, options: PlaybackOptions())
check(fastUltra.isCopyingVideo || fastUltra.mode == .direct, "the same file is passed through to a Chromecast Ultra")
// File names -> titles
let heat = MediaTitle.parse(fileName: "Heat.1995.1080p.BluRay.x264-GRP")
check(heat.title == "Heat" && heat.year == 1995 && !heat.isEpisode && heat.searchQuery == "Heat 1995", "title: Heat.1995.1080p -> \(heat)")
let sop = MediaTitle.parse(fileName: "Sopranos.S1.E11.dolby")
check(sop.title == "Sopranos" && sop.season == 1 && sop.episode == 11 && sop.episodeLabel == "Season 1, Episode 11", "title: Sopranos.S1.E11 -> \(sop)")
let wire = MediaTitle.parse(fileName: "The.Wire.S02E05.720p.HDTV.x264")
check(wire.title == "The Wire" && wire.season == 2 && wire.episode == 5, "title: The.Wire.S02E05 -> \(wire)")
let office = MediaTitle.parse(fileName: "the office 3x07 webrip")
check(office.title == "The Office" && office.season == 3 && office.episode == 7, "title: 3x07 -> \(office)")
let odyssey = MediaTitle.parse(fileName: "2001.A.Space.Odyssey.1968.2160p.UHD")
check(odyssey.title == "2001 A Space Odyssey" && odyssey.year == 1968, "title: a year at the start stays: \(odyssey)")
let plain = MediaTitle.parse(fileName: "Dune Part Two 2160p HDR")
check(plain.title == "Dune Part Two" && plain.year == nil, "title: no year, cut at release tag: \(plain)")
// Release names -> the names shown in the list, the windows and on the TV
let rarbg = MediaTitle.parse(fileName: "The.Sopranos.S04E07.1080p.BluRay.x265-RARBG")
check(rarbg.displayName == "The Sopranos S4 E7" && rarbg.title == "The Sopranos" && rarbg.titleTag == "S4 E7", "display name: release name -> \(rarbg.displayName)")
check(heat.displayName == "Heat (1995)" && office.displayName == "The Office S3 E7" && plain.displayName == "Dune Part Two" && sop.displayName == "Sopranos S1 E11",
      "display names: \(heat.displayName), \(office.displayName), \(plain.displayName), \(sop.displayName)")
check(MediaTitle.parse(fileName: "Inception (2010)").displayName == "Inception (2010)", "display name: a tidy name stays as it is")
check(MediaTitle.parse(fileName: "Some.Film.x264-GRP").displayName == "Some Film", "display name: a tag joined to its group by a hyphen is cut")
check(MediaTitle.parse(fileName: "Spider-Man.No.Way.Home.2021.2160p.WEB-DL").displayName == "Spider-Man No Way Home (2021)", "display name: a hyphen inside the title stays")
check(MediaTitle.parse(fileName: "Show.Episode.12.720p").displayName == "Show E12", "display name: an episode with no season")
// Everyday files: the name made readable, keeping dates and times
let everyday: [(String, String)] = [
    ("Screen Recording 2024-01-02 at 10.30.15 AM", "Screen Recording 2024-01-02 at 10.30.15 AM"),
    ("My_Birthday_Party_2023-05-12", "My Birthday Party 2023-05-12"),
    ("Birthday 2023 at Grandmas", "Birthday 2023 at Grandmas"),
    ("IMG_1234", "IMG 1234"),
    ("vacation.video.final", "Vacation Video Final"),
    ("Drone_flight_4K_60fps", "Drone flight"),
    ("Never Gonna Give You Up [dQw4w9WgXcQ]", "Never Gonna Give You Up"),
    ("my-summer-vacation-2023", "My Summer Vacation (2023)"),
    ("Party 12.05.2023", "Party 12.05.2023"),
    ("The.Daily.Show.2024.01.02.Guest.720p", "The Daily Show 2024.01.02 Guest"),
    ("Blade Runner 2049", "Blade Runner 2049"),
    ("Blade.Runner.2049.2017.1080p.BluRay", "Blade Runner 2049 (2017)"),
    ("Inception (2010) [1080p] [YTS.MX]", "Inception (2010)"),
    ("Heat 1995-GRP", "Heat (1995)"),
    ("Heat [1995]", "Heat (1995)"),
    ("Dune [1984] [1080p]", "Dune (1984)"),
    ("Show [S01E02]", "Show S1 E2"),
    // A release tag that is an everyday word ends the title only when tags alone follow it
    ("Our Extended Family Christmas 2023", "Our Extended Family Christmas (2023)"),
    ("A Proper Wedding", "A Proper Wedding"),
    ("The Limited Edition Story", "The Limited Edition Story"),
    ("The.Extended.Family.S01E02.720p", "The Extended Family S1 E2"),
    ("Heat.1995.EXTENDED.1080p.BluRay.x264-GRP", "Heat (1995)"),
    ("Some.Film.Extended.Cut.1080p.BluRay", "Some Film"),
    ("Some.Film.Criterion.Collection.1080p", "Some Film"),
    ("Some.Film.PROPER.720p.HDTV", "Some Film"),
    ("Some Film Unrated", "Some Film"),
    // Two numbers before a year are a date only when they can be, and no release tags follow
    ("Fahrenheit.9.11.2004.DVDRip.XviD", "Fahrenheit 9 11 (2004)"),
    ("Die.Hard.4.0.2007.1080p.BluRay", "Die Hard 4 0 (2007)"),
    // Two years in a row: the second is when the film came out
    ("Wonder.Woman.1984.2020.1080p.WEB-DL", "Wonder Woman 1984 (2020)"),
    ("Death.Race.2000.1975.720p.BluRay", "Death Race 2000 (1975)"),
    // "Episode 4" with more of the name and then a year is a film; with tags after it, an episode
    ("Star.Wars.Episode.4.A.New.Hope.1977.1080p.BluRay", "Star Wars Episode 4 A New Hope (1977)"),
    ("Planet.Earth.Episode.03.2006.1080p.BluRay", "Planet Earth E3"),
    // A year followed only by the name of a cut is the film's year
    ("Movie 2010 Directors Cut", "Movie (2010)"),
    ("Movie 2010 Director's Cut", "Movie (2010)"),
    ("Blade Runner 1982 The Final Cut", "Blade Runner (1982)"),
    ("Project 2023 Final", "Project 2023 Final"),
    // A hyphenated title with its number keeps its hyphen; a slug still becomes words
    ("Spider-Man-2", "Spider-Man 2"),
    ("X-Men-2", "X-Men 2"),
    ("my-video-2", "My Video 2"),
]
check(heat.tvLines(lookedUp: true) == ("Heat", nil) && heat.tvLines(lookedUp: false) == ("Heat (1995)", nil),
      "TV panel: a film found online drops its year, an unknown one keeps it")
check(rarbg.tvLines(lookedUp: true) == ("Season 4, Episode 7", nil) && rarbg.tvLines(lookedUp: false) == ("Season 4, Episode 7", nil)
      && MediaTitle.parse(fileName: "Marvels.Agents.of.S.H.I.E.L.D.S02E05.720p").tvLines(lookedUp: true) == ("Season 2, Episode 5", nil),
      "TV panel: an episode is its season and episode alone, without the show's name")
// Two episodes in one file (2026-12-04): the first is the one looked up, both are shown
do {
    let forms = ["Friends.S02E12E13.720p", "Friends.S02E12-E13.720p", "Friends S02E12-13"].map { MediaTitle.parse(fileName: $0) }
    check(forms.allSatisfy { $0.title == "Friends" && $0.season == 2 && $0.episode == 12 && $0.lastEpisode == 13 }
          && forms.allSatisfy { $0.displayName == "Friends S2 E12\u{2013}13" && $0.episodeLabel == "Season 2, Episodes 12\u{2013}13" },
          "two episodes in one file: season 2, episode 12, shown as E12–13 (\(forms.map(\.displayName)))")
    let one = MediaTitle.parse(fileName: "Show.S01E01-1080p.WEB")
    check(one.episode == 1 && one.lastEpisode == nil && one.displayName == "Show S1 E1", "a picture size after an episode isn't a second episode (\(one.displayName))")
    let friends = SeriesName.title(fromFileName: "Friends.S02E12E13.720p")
    check(friends == "Friends" && SeriesName.seasonPlaylist(forFileName: "Friends.S02E12-E13.720p") == "Friends S2",
          "two episodes in one file go into their season's playlist (\(friends ?? "nil"))")
}

// A bracketed number after the title is the episode's, as fan releases write it (2026-12-04)
do {
    let vcb = MediaTitle.parse(fileName: "[VCB-Studio] Show [01][Ma10p_1080p][x265_flac]")
    let version = MediaTitle.parse(fileName: "[Group] Some Show [12v2] [1080p]")
    check(vcb.title == "Show" && vcb.episode == 1 && vcb.season == nil && vcb.displayName == "Show E1"
          && version.title == "Some Show" && version.episode == 12,
          "a bracketed episode number: \(vcb.displayName), \(version.displayName)")
    check(SeriesName.title(fromFileName: "[VCB-Studio] Show [01][Ma10p_1080p][x265_flac]") == "Show"
          && MediaTitle.parse(fileName: "Heat [1995]").displayName == "Heat (1995)"
          && MediaTitle.parse(fileName: "Inception (2010) [1080p] [YTS.MX]").displayName == "Inception (2010)"
          && MediaTitle.parse(fileName: "Show.S01E02 [03]").episode == 2,
          "a bracketed episode number groups as a show; a year in brackets is still a year; another marker comes first")
}

// A name that starts with the episode's number takes its show from the folder (2026-12-04)
do {
    let shows = URL(fileURLWithPath: "/tmp/harness-shows", isDirectory: true)
    let pilot = shows.appendingPathComponent("Breaking Bad/Season 1/S01E01 - Pilot.mkv")
    let fifth = shows.appendingPathComponent("Breaking Bad/Season 2/E05.mkv")
    let pack = shows.appendingPathComponent("Breaking.Bad.S01.1080p.BluRay.x264-GRP/S01E03.mkv")
    let who = shows.appendingPathComponent("Doctor Who (2005)/Series 1/1x02 - The End of the World.mkv")
    let loose = URL(fileURLWithPath: "/Users/someone/Downloads/S01E01 - Pilot.mkv")
    let film = shows.appendingPathComponent("Star Wars/Episode 4 A New Hope 1977.mkv")
    let read = [pilot, fifth, pack].map(MediaTitle.parse(url:))
    check(read.map(\.displayName) == ["Breaking Bad S1 E1", "Breaking Bad S2 E5", "Breaking Bad S1 E3"] && read.allSatisfy { $0.title == "Breaking Bad" },
          "an episode named by its number alone: the show from its folder, the season from a season's folder (\(read.map(\.displayName)))")
    let doctor = MediaTitle.parse(url: who)
    check(doctor.title == "Doctor Who" && doctor.year == 2005 && doctor.season == 1 && doctor.episode == 2,
          "a show's folder with its year: looked up as that year's show (\(doctor.displayName))")
    check(!MediaTitle.parse(url: loose).isEpisode && MediaTitle.parse(url: loose).displayName == "S01E01 - Pilot"
          && !MetadataLookup.looksUpByItself(loose) && MetadataLookup.looksUpByItself(pilot),
          "in Downloads there is no show to take: the name stays, and it isn't looked up online")
    check(MediaTitle.parse(url: film).displayName == "Episode 4 A New Hope (1977)" && MetadataLookup.looksUpByItself(film),
          "a film whose name starts with \"Episode\" is still a film (\(MediaTitle.parse(url: film).displayName))")
    check(!MediaTitle.parse(fileName: "S01E01 - Pilot").isEpisode && MediaItem(url: pilot).displayName == "Breaking Bad S1 E1",
          "parse(fileName:) reads the name alone as before; a row reads it with its folder")
    let season = MainActor.assumeIsolated { Library.playlistName(for: [pilot, pilot.deletingLastPathComponent().appendingPathComponent("S01E02 - Cat's in the Bag.mkv")]) }
    check(SeriesName.seasonPlaylist(for: pilot) == "Breaking Bad S1" && season == "Breaking Bad S1",
          "an episode named by its number alone goes into its season's playlist")
}

// Subtitle release names against the video's file name
let video = "The.Sopranos.S04E07.1080p.BluRay.x265-RARBG"
let releaseCases: [(String, Bool, String)] = [
    ("The.Sopranos.S04E07.1080p.BluRay.x265-RARBG", true, "the same name"),
    ("The.Sopranos.S04E07.1080p.BluRay.x265-RARBG.en.srt", true, "the same name with a language and extension"),
    ("The Sopranos S04E07 720p BluRay x264-RARBG", true, "same group and source, another size"),
    ("The.Sopranos.S04E07.1080p.WEB-DL.x264-RARBG", false, "same group, a streaming source"),
    ("The.Sopranos.S04E07.1080p.BluRay.x264-DEMAND", false, "another group"),
    ("The.Sopranos.S04E08.1080p.BluRay.x265-RARBG", false, "another episode"),
    ("The Sopranos Season 4", false, "no release at all"),
]
for (sub, expected, why) in releaseCases {
    check(ReleaseMatch.isSameRelease(sub, as: video) == expected, "subtitle match: \(why) (\(sub))")
}
check(ReleaseMatch.isSameRelease("Heat.2013.1080p.BluRay.x264-GRP", as: "Heat.1995.1080p.BluRay.x264-GRP") == false
      && ReleaseMatch.isSameRelease("Heat.1995.720p.BluRay.x264-GRP", as: "Heat.1995.1080p.BluRay.x264-GRP"),
      "subtitle match: another year's film from the same group isn't a match")
check(ReleaseMatch.isSameRelease("Aliens.720p.BluRay.x264-GRP", as: "Alien.1080p.BluRay.x264-GRP") == false
      && ReleaseMatch.isSameRelease("Heat.1995.EXTENDED.720p.BluRay.x264-GRP", as: "Heat.1995.1080p.BluRay.x264-GRP") == false
      && ReleaseMatch.isSameRelease("Heat.1995.Directors.Cut.720p.BluRay.x264-GRP", as: "Heat.1995.Director's.Cut.1080p.BluRay.x264-GRP"),
      "subtitle match: another film or another cut from the same group isn't a match")
check(ReleaseMatch.isSameRelease("The.Sopranos.S04.720p.BluRay.x264-RARBG", as: "The.Sopranos.S04E07.1080p.BluRay.x265-RARBG") == false
      && ReleaseMatch.isSameRelease("Alien.3.720p.BluRay.x264-GRP", as: "Alien.1080p.BluRay.x264-GRP") == false,
      "subtitle match: a season's pack or a sequel from the same group isn't a match")
check(ReleaseMatch.group("Movie.2010.1080p.WEB.H-264") == nil && ReleaseMatch.group("Movie.2010.1080p.BluRay.DTS-ES") == nil
      && ReleaseMatch.group("Spider-Man") == nil && ReleaseMatch.group("Movie.2010.720p.x264-GRP.pt-BR") == "grp",
      "release group: a codec, an audio format or a title's own hyphen isn't a group; a region after the language is skipped")
check(ReleaseMatch.group("Movie.2010.1080p.WEB-DL") == nil && ReleaseMatch.group("Spider-Man.2002.1080p") == nil
      && ReleaseMatch.group("x264-GRP.en") == "grp", "release group: a hyphenated tag or title isn't a group")
// A plain name says nothing about which copy a subtitle was timed to (2026-12-04): "Heat (1995)"
// for "Heat (1995).mkv" counted as the same release and was installed by itself, maybe out of
// sync. It is a close match now, offered and never installed by itself; a release name still matches.
check(!ReleaseMatch.isSameRelease("Heat (1995)", as: "Heat (1995)") && !ReleaseMatch.isSameRelease("Heat.1995.srt", as: "Heat (1995)")
      && ReleaseMatch.closeness("Heat (1995)", to: "Heat (1995)") == 1 && ReleaseMatch.closeness("Heat.1995.srt", to: "Heat (1995)") == 1,
      "subtitle match: a plain name equal to the video's is a close match, not the same release")
// 1.1.7: a title's own words aren't its release ("web" in "Charlotte's Web"), and a second "web" still is.
check(!ReleaseMatch.isSameRelease("Charlotte's Web (2006)", as: "Charlotte's Web (2006)")
      && ReleaseMatch.closeness("Charlotte's Web (2006)", to: "Charlotte's Web (2006)") == 1
      && ReleaseMatch.isSameRelease("Charlottes.Web.2006.1080p.WEB.x264-GRP", as: "Charlottes.Web.2006.720p.WEB.x264-GRP")
      && ReleaseMatch.closeness("Charlottes.Web.2006.1080p.BluRay.x264-AAA", to: "Charlottes.Web.2006.720p.BluRay.x264-BBB") == 1
      && ReleaseMatch.closeness("Charlottes.Web.2006.1080p.BluRay.x264-AAA", to: "Charlottes.Web.2006.720p.x264-BBB") == 0,
      "subtitle match: a word of the title isn't taken for the source")
check(!ReleaseMatch.isSameRelease("Blade.Runner.1982.The.Final.Cut.1080p.BluRay.x264-GRP", as: "Blade.Runner.1982.1080p.BluRay.x264-GRP")
      && ReleaseMatch.closeness("Blade.Runner.1982.The.Final.Cut.1080p.BluRay.x264-GRP", to: "Blade.Runner.1982.1080p.BluRay.x264-GRP") == -1
      && !ReleaseMatch.isSameRelease("Aliens.1986.Special.Edition.720p.BluRay.x264-GRP", as: "Aliens.1986.1080p.BluRay.x264-GRP")
      && !ReleaseMatch.isSameRelease("Kingdom.of.Heaven.2005.DC.1080p.BluRay.x264-GRP", as: "Kingdom.of.Heaven.2005.1080p.BluRay.x264-GRP")
      && ReleaseMatch.isSameRelease("Kingdom.of.Heaven.2005.DC.720p.BluRay.x264-GRP", as: "Kingdom.of.Heaven.2005.Directors.Cut.1080p.BluRay.x264-GRP")
      && ReleaseMatch.isSameRelease("Final.Destination.2000.720p.BluRay.x264-GRP", as: "Final.Destination.2000.1080p.BluRay.x264-GRP"),
      "subtitle match: Final Cut, Special Edition and DC are other cuts, and \"final\" in a title is not one")
check(!ReleaseMatch.isSameRelease("The.Matrix.1999.DVDRip.XviD.AC3.CD1-WAF", as: "The.Matrix.1999.DVDRip.XviD.AC3.CD2-WAF")
      && ReleaseMatch.isSameRelease("The.Matrix.1999.DVDRip.XviD.AC3.CD2-WAF", as: "The.Matrix.1999.DVDRip.XviD.AC3.CD2-WAF")
      && ReleaseMatch.closeness("The.Matrix.1999.DVDRip.XviD.AC3.CD1-WAF", to: "The.Matrix.1999.DVDRip.XviD.AC3.CD2-WAF") == -1
      && ReleaseMatch.disc(["discovery", "2"]) == nil && ReleaseMatch.disc(["disc", "2"]) == 2
      && !ReleaseMatch.isSameRelease("The.Office.UK.S01E01.720p.BluRay.x264-DEMAND", as: "The.Office.US.S01E01.720p.BluRay.x264-DEMAND")
      && ReleaseMatch.closeness("The.Office.UK.S01E01.720p.BluRay.x264-DEMAND", to: "The.Office.US.S01E01.720p.BluRay.x264-DEMAND") == -1
      && ReleaseMatch.isSameRelease("The.Office.US.S01E01.720p.BluRay.x264-DEMAND", as: "The.Office.US.S01E01.1080p.BluRay.x264-DEMAND"),
      "subtitle match: the film's other disc, or another country's show, is not the same release")
check(ReleaseMatch.closeness("Alien.3.720p.BluRay.x264-GRP", to: "Alien.1080p.BluRay.x264-GRP") == 0
      && ReleaseMatch.closeness("Alien.720p.BluRay.x264-AAA", to: "Alien.1080p.BluRay.x264-BBB") == 1,
      "subtitle closeness: another film's name isn't close, whatever it was taken from")
check(ReleaseMatch.isSameRelease("Heat.1995.1080p.BluRay.x264", as: "Heat.1995.1080p.BluRay.x264")
      && ReleaseMatch.isSameRelease("Heat 1995 1080p WEB-DL", as: "Heat.1995.1080p.WEB-DL")
      && ReleaseMatch.isSameRelease("Heat.1995.1080p.BluRay.x264-GRP.srt", as: "Heat.1995.1080p.BluRay.x264-GRP")
      && !ReleaseMatch.isSameRelease("Heat.1995.1080p.x264", as: "Heat.1995.1080p.x264"),
      "subtitle match: a full release name equal to the video's is the same release; a resolution and codec alone don't name one")
let hazMattEpisode = "The.Sopranos.S04E08.1080p.Bluray.10bit.x265.AAC.51-HazMatt"
check(ReleaseMatch.isSameRelease(hazMattEpisode, as: hazMattEpisode + ".mp4")
      && !ReleaseMatch.isSameRelease("The.Sopranos.S04E07.1080p.Bluray.10bit.x265.AAC.51-HazMatt", as: hazMattEpisode + ".mp4"),
      "subtitle match: the HazMatt Sopranos name still matches its own episode and not the one before")
// "Forced" in a film's own name doesn't make its subtitles forced (2026-12-04): only the parts after
// the title are read, as for the language.
func isForcedFile(_ path: String) -> Bool { SubtitleChoice.external(URL(fileURLWithPath: path)).isForced }
check(!isForcedFile("/m/Forced Vengeance (1982).en.srt") && !isForcedFile("/m/Forced.Vengeance.1982.en.srt")
      && !isForcedFile("/m/Subs/Forced Vengeance (1982).en.srt") && !isForcedFile("/m/Movie.Reinforced.srt"),
      "forced subtitles: the word in a title isn't the flag")
check(isForcedFile("/m/Movie.en.forced.srt") && isForcedFile("/m/Movie.forced.pt-BR.srt") && isForcedFile("/m/Movie.English (Forced).srt")
      && isForcedFile("/m/Subs/3_English_Forced.srt") && isForcedFile("/m/Forced Vengeance (1982).en.forced.srt")
      && isForcedFile("/m/Movie.2019.en.forced.4242.srt"),
      "forced subtitles: the flag after the title is read")
// A long video name is cut, between characters, so a download's file name fits APFS's 255 bytes
// (2026-12-04): the save failed after OpenSubtitles had counted the download.
let longTitle = String(repeating: "Größe ", count: 60) + "日本語"
let longResult = OpenSubtitlesClient.Result(fileID: 12_345_678, release: "", fileName: "", language: "zh-CN", downloads: 0,
                                            hearingImpaired: false, hashMatch: false, title: "")
let longName = OpenSubtitlesClient.fileName(for: longResult, video: URL(fileURLWithPath: "/v/" + longTitle + ".mkv"))
check((241...255).contains(longName.decomposedStringWithCanonicalMapping.utf8.count) && longName.hasSuffix(".zh-CN.12345678.srt")
      && longTitle.hasPrefix(String(longName.dropLast(".zh-CN.12345678.srt".count)))
      && OpenSubtitlesClient.fileID(ofDownloaded: OpenSubtitlesClient.downloadsFolder.appendingPathComponent(longName)) == 12_345_678,
      "OpenSubtitles: a long video name is cut to fit a file name (\(longName.utf8.count) bytes)")
check(OpenSubtitlesClient.fileName(for: longResult, video: URL(fileURLWithPath: "/v/Heat (1995).mkv")) == "Heat (1995).zh-CN.12345678.srt",
      "OpenSubtitles: a short video name is kept whole")
// After a 429 or a 5xx, nothing is sent to OpenSubtitles for as long as it asks, or a minute
// (2026-12-04): a failed search was asked again each time the video was shown.
let retryNow = Date(timeIntervalSince1970: 1_800_000_000)
check(OpenSubtitlesClient.pauseLength(retryAfter: "120", now: retryNow) == 120 && OpenSubtitlesClient.pauseLength(retryAfter: nil, now: retryNow) == 60
      && OpenSubtitlesClient.pauseLength(retryAfter: "0", now: retryNow) == 5 && OpenSubtitlesClient.pauseLength(retryAfter: "999999", now: retryNow) == 3600
      && OpenSubtitlesClient.pauseLength(retryAfter: "Fri, 15 Jan 2027 08:05:00 GMT", now: retryNow) == 300
      && OpenSubtitlesClient.pauseLength(retryAfter: "soon", now: retryNow) == 60,
      "OpenSubtitles: a pause follows Retry-After, in seconds or as a date, else a minute (\(OpenSubtitlesClient.pauseLength(retryAfter: "Fri, 15 Jan 2027 08:05:00 GMT", now: retryNow)))")
check(OpenSubtitlesClient.Failure.busy(Date().addingTimeInterval(30)).localizedDescription == "OpenSubtitles is busy. Try again in a minute."
      && !OpenSubtitlesClient.Failure.busy(Date()).isKeyRefused, "OpenSubtitles: a pause is said plainly and isn't a refused key")
// A lookup kept on disk is for the file as it was (2026-12-04): one replaced in place kept its old
// exact match for 30 days and installed it on the new file.
let stampAtLookup = OnlineSubtitleLookup.FileStamp(size: 1000, modified: Date(timeIntervalSince1970: 1_700_000_000))
let exactOne = OpenSubtitlesClient.Result(fileID: 1, release: "", fileName: "", language: "en", downloads: 0,
                                          hearingImpaired: false, hashMatch: true, title: "")
var nameOne = exactOne; nameOne.hashMatch = false; nameOne.closeness = 1
let stampedEntry = OnlineSubtitleLookup.Saved(best: exactOne, count: 1, checked: Date(), file: stampAtLookup)
var resized = stampAtLookup; resized.size = 2000
var redated = stampAtLookup; redated.modified = stampAtLookup.modified.addingTimeInterval(5)
check(OnlineSubtitleLookup.fits(stampedEntry, file: stampAtLookup) && !OnlineSubtitleLookup.fits(stampedEntry, file: resized)
      && !OnlineSubtitleLookup.fits(stampedEntry, file: redated) && OnlineSubtitleLookup.fits(stampedEntry, file: nil),
      "OpenSubtitles lookup: a file of another size or date isn't the file looked up")
check(!OnlineSubtitleLookup.fits(OnlineSubtitleLookup.Saved(best: exactOne, count: 1, checked: Date()), file: stampAtLookup)
      && OnlineSubtitleLookup.fits(OnlineSubtitleLookup.Saved(best: nameOne, count: 1, checked: Date()), file: stampAtLookup)
      && OnlineSubtitleLookup.fits(OnlineSubtitleLookup.Saved(best: nil, count: 0, checked: Date()), file: stampAtLookup),
      "OpenSubtitles lookup: an exact match kept before files were stamped is looked up again; one by name is kept")
// 1.1.7: a kept result from before a field was added still reads (the fields missing here came
// later), and a lookup that can't be read is dropped alone, not with what was taken off a video.
let olderStore = Data(#"{"lookups":{"a":{"best":{"fileID":7,"release":"R","fileName":"f.srt","language":"en","downloads":3,"hearingImpaired":false,"hashMatch":true,"title":"T"},"count":1,"checked":0},"b":{"best":"nonsense","count":"x"}},"rejected":{"/v.mkv":[7]},"automatic":["/v.en.srt"]}"#.utf8)
let olderRead = try? JSONDecoder().decode(OnlineSubtitleLookup.Store.self, from: olderStore)
check(olderRead?.lookups.count == 1 && olderRead?.lookups["a"]?.best?.fileID == 7 && olderRead?.lookups["a"]?.best?.hashMatch == true
      && olderRead?.lookups["a"]?.best?.closeness == 0 && olderRead?.rejected["/v.mkv"] == [7] && olderRead?.automatic == ["/v.en.srt"],
      "OpenSubtitles lookup: an older kept result reads, and an unreadable lookup doesn't lose the removed and installed lists")
check((try? JSONDecoder().decode(OnlineSubtitleLookup.Store.self, from: Data(#"{"k":{"best":null,"count":0,"checked":0}}"#.utf8))) == nil,
      "OpenSubtitles lookup: 1.1.4's file, lookups alone, is still told apart")
// A link asked for is kept until its file is saved, so a failed fetch doesn't ask (and count) again.
OpenSubtitlesClient.keepLink(URL(string: "https://example.invalid/a.srt"), for: 4242)
let keptLink = OpenSubtitlesClient.askedLink(for: 4242)
OpenSubtitlesClient.keepLink(nil, for: 4242)
check(keptLink?.lastPathComponent == "a.srt" && OpenSubtitlesClient.askedLink(for: 4242) == nil && OpenSubtitlesClient.askedLink(for: 1) == nil,
      "OpenSubtitles: a download link is kept by file until its file is saved")
// Text read from a file's picture subtitles counts from the file's first moment.
let lateCues = [Subtitle(index: 1, startTimestamp: 605, endTimestamp: 608), Subtitle(index: 2, startTimestamp: 599.5, endTimestamp: nil)]
PictureSubtitleOCR.rebase(lateCues, fileStart: 600)
let onTime = [Subtitle(index: 1, startTimestamp: 5, endTimestamp: 8)]
PictureSubtitleOCR.rebase(onTime, fileStart: 0)
check(lateCues[0].startTimestamp == 5 && lateCues[0].endTimestamp == 8 && lateCues[1].startTimestamp == 0 && lateCues[1].endTimestamp == nil
      && onTime[0].startTimestamp == 5, "picture subtitles: cues from a file that starts at 600 s are moved to the film's clock")
let unstamped = try? JSONDecoder().decode([String: OnlineSubtitleLookup.Saved].self, from: Data(#"{"k":{"best":null,"count":0,"checked":0}}"#.utf8))
let stampedBack = (try? JSONEncoder().encode(stampedEntry)).flatMap { try? JSONDecoder().decode(OnlineSubtitleLookup.Saved.self, from: $0) }
check(unstamped?["k"] != nil && unstamped?["k"]?.file == nil && stampedBack?.file.map { $0.same(as: stampAtLookup) } == true,
      "OpenSubtitles lookup: a kept lookup without a stamp still reads, and a stamp reads back as written")
// Only the video playing gets its match installed by itself, and not with no downloads left
// (2026-12-04): arrowing down a folder spent the day's downloads on every video passed.
let playingVideo = URL(fileURLWithPath: "/v/A.mkv"), selectedVideo = URL(fileURLWithPath: "/v/B.mkv")
check(OnlineSubtitleLookup.mayInstallByItself(playingVideo, playing: playingVideo, downloadsLeft: nil)
      && OnlineSubtitleLookup.mayInstallByItself(playingVideo, playing: playingVideo, downloadsLeft: 3)
      && !OnlineSubtitleLookup.mayInstallByItself(selectedVideo, playing: playingVideo, downloadsLeft: 3)
      && !OnlineSubtitleLookup.mayInstallByItself(selectedVideo, playing: nil, downloadsLeft: nil)
      && !OnlineSubtitleLookup.mayInstallByItself(playingVideo, playing: playingVideo, downloadsLeft: 0),
      "OpenSubtitles lookup: a match installs by itself only for the video playing, while downloads are left")
for (file, shown) in everyday {
    let got = MediaTitle.parse(fileName: file).displayName
    check(got == shown, "display name: \(file) -> \(got)")
}
// The title written into a file (a TV reading the file itself would show it)
let taggedJSON = #"{"format":{"duration":"10","format_name":"mov","tags":{"title":"The.Sopranos.S04E07.1080p.BluRay.x265-RARBG"}},"streams":[]}"#
let untaggedJSON = #"{"format":{"duration":"10","format_name":"mov"},"streams":[]}"#
// A length no film has (a damaged header) counts as not known.
do {
    func length(_ said: String) -> Double? {
        (try? MediaProbe.parse(Data(#"{"format":{"duration":"\#(said)","format_name":"matroska,webm"},"streams":[]}"#.utf8)))?.duration
    }
    check(length("5400.5") == 5400.5 && length("99999999999.0") == 0 && length("-3") == 0 && length("inf") == 0 && length("nan") == 0,
          "probe: a length of billions of seconds, a negative one or one that isn't a number is taken as unknown (\(length("99999999999.0") ?? -1))")
}
check((try? MediaProbe.parse(Data(taggedJSON.utf8)))?.embeddedTitle == "The.Sopranos.S04E07.1080p.BluRay.x265-RARBG"
      && (try? MediaProbe.parse(Data(untaggedJSON.utf8)))?.embeddedTitle == nil, "probe: the file's own title tag is read")
// Where the end credits start, from the file's chapters
func chaptersJSON(_ chapters: [(Double, String)], start: Double = 0) -> Data {
    let list = chapters.map { #"{"start_time":"\#($0.0)","tags":{"title":"\#($0.1)"}}"# }.joined(separator: ",")
    return Data(#"{"format":{"duration":"7200","format_name":"matroska","start_time":"\#(start)"},"streams":[],"chapters":[\#(list)]}"#.utf8)
}
let filmChapters: [(Double, String)] = [(0, "Opening Credits"), (3000, "Chapter 12"), (6800.5, "End Credits")]
check((try? MediaProbe.parse(chaptersJSON(filmChapters)))?.creditsStart == 6800.5
      && (try? MediaProbe.parse(chaptersJSON(filmChapters, start: 10)))?.creditsStart == 6790.5,
      "probe: the end credits chapter is found, counted from the film's start")
check((try? MediaProbe.parse(chaptersJSON(filmChapters + [(7100, "Post-Credits Scene")])))?.creditsStart == 6800.5,
      "probe: a post-credits scene after the credits doesn't move their start")
check((try? MediaProbe.parse(chaptersJSON([(10, "Chapter 1"), (6700, "Générique de fin")])))?.creditsStart == 6700
      && (try? MediaProbe.parse(chaptersJSON([(6900, "ABSPANN")])))?.creditsStart == 6900,
      "probe: credits chapters in other languages, any case or accents")
check((try? MediaProbe.parse(chaptersJSON([(0, "Opening Credits"), (3000, "Chapter 12")])))?.creditsStart == nil
      && (try? MediaProbe.parse(chaptersJSON([])))?.creditsStart == nil
      && (try? MediaProbe.parse(Data(untaggedJSON.utf8)))?.creditsStart == nil,
      "probe: opening credits, unnamed chapters or none at all mark no end credits")
// Where a video counts as finished
check(WatchProgress.finishPoint(duration: 7200) == 6912 && WatchProgress.finishPoint(duration: 120) == 108
      && abs(WatchProgress.finishPoint(duration: 3232.1) - (3232.1 - 129.284)) < 0.001,
      "finished: the last 4% is taken as the credits, 30 s at least, a tenth at most")
check((try? MediaProbe.parse(chaptersJSON([(10, "Chapter 1"), (5000, "The Credit Crunch"), (6000, "Accreditation")])))?.creditsStart == nil
      && (try? MediaProbe.parse(chaptersJSON([(10, "Chapter 1"), (5000, "The Credit Crunch"), (6900, "End Credit")])))?.creditsStart == 6900,
      "credits chapter: \"credit\" inside another name isn't the credits")
check(WatchProgress.finishPoint(duration: 7200, creditsStart: 6800) == 6790
      && WatchProgress.finishPoint(duration: 7200, creditsStart: 100) == 6912
      && WatchProgress.finishPoint(duration: 7200, creditsStart: 7300) == 6912,
      "finished: a credits chapter is used when it's in the second half")
// The casting window's corner: where the video is, and how long until its credits
do {
    check(WatchProgress.creditsPoint(duration: 7200) == 6912 && WatchProgress.creditsPoint(duration: 7200, creditsStart: 6800) == 6800
          && WatchProgress.creditsPoint(duration: 7200, creditsStart: 100) == 6912,
          "credits: where the chapter says, else the last 4%")
    let chapter = TimeLeft(position: 848.7, duration: 2300, creditsStart: 2182)
    check(chapter.stamp == "14:08" && chapter.left == "22m, 14s left",
          "time left: counted to the credits chapter (\(chapter.stamp) (\(chapter.left ?? "nil")))")
    let film = TimeLeft(position: 3600, duration: 7200), start = TimeLeft(position: 0, duration: 7200)
    check(film.stamp == "1:00:00" && film.left == "55m, 12s left" && start.stamp == "0:00" && start.left == "1h, 55m, 12s left",
          "time left: without a chapter, to where the credits are taken to start (\(film.left ?? "nil"); \(start.left ?? "nil"))")
    let nearly = TimeLeft(position: 6900.9, duration: 7200), credits = TimeLeft(position: 7000, duration: 7200)
    let over = TimeLeft(position: 7300, duration: 7200)
    check(nearly.left == "12s left" && credits.left == "3m, 20s to the end" && over.left == "0s to the end",
          "time left: in the credits, what is left of the file (\(nearly.left ?? "nil"); \(credits.left ?? "nil"); \(over.left ?? "nil"))")
    // The two numbers add up to the same moment at every second on the way there
    let sums = Set(stride(from: 0.0, to: 2182, by: 0.37).map { p -> Int in
        let t = TimeLeft(position: p, duration: 2300, creditsStart: 2182)
        let parts = (t.left ?? "").replacingOccurrences(of: " left", with: "").replacingOccurrences(of: ",", with: "").split(separator: " ")
        let left = parts.reduce(0) { $0 + (Int($1.dropLast()) ?? 0) * ($1.hasSuffix("h") ? 3600 : $1.hasSuffix("m") ? 60 : 1) }
        return Int(p) + left
    })
    check(sums == [2182], "time left: the time and what is left tick together (\(sums.sorted()))")
    let unknown = TimeLeft(position: 75, duration: 0)
    check(unknown.stamp == "1:15" && unknown.left == nil && TimeLeft(position: .nan, duration: .infinity).stamp == "0:00",
          "time left: only the time until the length is known")
}
check(TitleMatch.score(candidate: "Heat", year: 1995, wanted: heat) == 5 && TitleMatch.score(candidate: "Heat", year: 1986, wanted: heat) == 0
      && TitleMatch.score(candidate: "The Office", year: 2005, wanted: office) > 0 && TitleMatch.score(candidate: "Heat Wave", year: 1995, wanted: heat) == 3
      && TitleMatch.score(candidate: "Cheat", year: 1995, wanted: heat) == 0, "title matching: exact, year, prefix, no substring inside words")
// Wikipedia search -> article summary -> Wikidata facts (canned copies of real answers)
let wikiSearch = """
{"query":{"search":[{"title":"Heat 2","pageid":1},{"title":"Heat (1995 film)","pageid":43566},{"title":"Heat (disambiguation)","pageid":2},{"title":"In the Heat of the Night (film)","pageid":3},{"title":"Heat (soundtrack)","pageid":4}]}}
"""
check(Wikipedia.pickPage(Data(wikiSearch.utf8), wanted: heat) == "Heat (1995 film)", "Wikipedia: the 1995 film article is picked over the sequel, the disambiguation page and the soundtrack")
check(Wikipedia.pickPage(Data(wikiSearch.utf8), wanted: MediaTitle(title: "Heat", year: 1972)) == nil, "Wikipedia: a different year matches nothing")
let faceOffSearch = #"{"query":{"search":[{"title":"Face/Off"},{"title":"Face (1997 film)"},{"title":"Face Off"},{"title":"Face Off (American TV series)"}]}}"#
let faceOffPages = Wikipedia.pickPages(Data(faceOffSearch.utf8), wanted: MediaTitle(title: "Face Off", year: 1997))
check(!faceOffPages.contains("Face (1997 film)") && faceOffPages.contains("Face/Off") && faceOffPages.firstIndex(of: "Face/Off")! < 3,
      "Wikipedia: \"Face\" (1997) is not \"Face Off\" (1997), and Face/Off is among the articles tried (\(faceOffPages))")
check(Wikipedia.pageTitle(of: URL(string: "https://en.wikipedia.org/wiki/Face/Off")!) == "Face/Off"
      && Wikipedia.pageTitle(of: URL(string: "https://en.wikipedia.org/wiki/Pilot_(Breaking_Bad)")!) == "Pilot (Breaking Bad)",
      "Wikipedia: an article's name from its address, a slash included")
check(Wikipedia.episodeNumbers("7th episode of the 4th season of The Sopranos").map { [$0.season, $0.episode] } == [4, 7]
      && Wikipedia.episodeNumbers("Episode of The Sopranos") == nil,
      "Wikipedia: an episode's numbers from its article's description, or none")
let wikiSummary = """
{"type":"standard","title":"Heat (1995 film)","description":"1995 crime drama film by Michael Mann","wikibase_item":"Q42198",
 "thumbnail":{"source":"https://upload.wikimedia.org/thumb.jpg","width":220,"height":332},"originalimage":{"source":"https://upload.wikimedia.org/Heatposter.jpg","width":220,"height":332},
 "content_urls":{"desktop":{"page":"https://en.wikipedia.org/wiki/Heat_(1995_film)"}},
 "extract":"Heat is a 1995 American epic crime drama film written and directed by Michael Mann and starring Al Pacino and Robert De Niro."}
"""
let summary = Wikipedia.parseSummary(Data(wikiSummary.utf8), wanted: heat)
check(summary?.details.title == "Heat" && summary?.details.year == 1995 && summary?.qid == "Q42198" && summary?.details.directors == ["Michael Mann"]
      && summary?.details.posterURL?.absoluteString == "https://upload.wikimedia.org/Heatposter.jpg" && summary?.details.synopsis?.hasPrefix("Heat is a 1995") == true
      && summary?.details.showTitle == nil, "Wikipedia summary parsed: \(summary?.details.title ?? "nil") \(summary?.details.year ?? 0) by \(summary?.details.directors ?? [])")
check(Wikipedia.parseSummary(Data("{\"type\":\"disambiguation\",\"title\":\"Heat\",\"extract\":\"Heat may refer to:\"}".utf8), wanted: heat) == nil
      && Wikipedia.parseSummary(Data("{\"type\":\"standard\",\"title\":\"Heat\",\"description\":\"form of energy\",\"extract\":\"In thermodynamics, heat is energy.\"}".utf8), wanted: heat) == nil,
      "Wikipedia: disambiguation pages and non-film articles are rejected")
let wikidata = """
{"entities":{"Q42198":{"claims":{
 "P31":[{"mainsnak":{"datavalue":{"value":{"id":"Q11424"}}}}],
 "P57":[{"mainsnak":{"datavalue":{"value":{"id":"Q270097"}}}}],
 "P58":[{"mainsnak":{"datavalue":{"value":{"id":"Q270097"}}}}],
 "P161":[{"mainsnak":{"datavalue":{"value":{"id":"Q41163"}}},"qualifiers":{"P1545":[{"datavalue":{"value":"2"}}]}},{"mainsnak":{"datavalue":{"value":{"id":"Q36949"}}},"qualifiers":{"P1545":[{"datavalue":{"value":"1"}}]}}],
 "P136":[{"mainsnak":{"datavalue":{"value":{"id":"Q652256"}}}}],
 "P1657":[{"mainsnak":{"datavalue":{"value":{"id":"Q18665344"}}}}],
 "P2047":[{"mainsnak":{"datavalue":{"value":{"amount":"+170","unit":"http://www.wikidata.org/entity/Q7727"}}}}],
 "P577":[{"mainsnak":{"datavalue":{"value":{"time":"+1996-02-29T00:00:00Z"}}}},{"mainsnak":{"datavalue":{"value":{"time":"+1995-12-15T00:00:00Z"}}}}],
 "P345":[{"mainsnak":{"datavalue":{"value":"tt0113277"}}}],
 "P444":[{"mainsnak":{"datavalue":{"value":"8.3/10"}},"qualifiers":{"P447":[{"datavalue":{"value":{"id":"Q105584"}}}]},"rank":"normal"},
         {"mainsnak":{"datavalue":{"value":"87%"}},"qualifiers":{"P447":[{"datavalue":{"value":{"id":"Q105584"}}}]},"rank":"normal"},
         {"mainsnak":{"datavalue":{"value":"76/100"}},"qualifiers":{"P447":[{"datavalue":{"value":{"id":"Q150248"}}}]},"rank":"normal"},
         {"mainsnak":{"datavalue":{"value":"8.0/10"}},"qualifiers":{"P447":[{"datavalue":{"value":{"id":"Q37312"}}}]},"rank":"deprecated"},
         {"mainsnak":{"datavalue":{"value":"8.3/10"}},"qualifiers":{"P447":[{"datavalue":{"value":{"id":"Q37312"}}}]},"rank":"normal"}]}}}}
"""
let claims = Wikidata.parseEntity(Data(wikidata.utf8), qid: "Q42198")
check(claims.directors == ["Q270097"] && claims.cast == ["Q36949", "Q41163"] && claims.durationMinutes == 170 && claims.year == 1995 && claims.imdbID == "tt0113277" && !claims.isSeries
      && claims.labelIDs == ["Q270097", "Q36949", "Q41163", "Q652256", "Q18665344"], "Wikidata claims parsed, cast in billing order: \(claims.labelIDs)")
check(claims.ratings.map { "\($0.source) \($0.value)" } == ["IMDb 8.3/10", "Rotten Tomatoes 87%", "Metacritic 76/100"],
      "Wikidata review scores: IMDb first, the Tomatometer over the average, deprecated values skipped: \(claims.ratings.map { "\($0.source) \($0.value)" })")
// Wikidata keeps names that are the same in every language under "mul" rather than "en".
let labels = Wikidata.parseLabels(Data("""
{"entities":{"Q270097":{"labels":{"mul":{"value":"Michael Mann"}}},"Q36949":{"labels":{"en":{"value":"Al Pacino"}}},"Q41163":{"labels":{"mul":{"value":"Robert De Niro"}}},"Q652256":{"labels":{"en":{"value":"crime film"}}},"Q18665344":{"labels":{"en":{"value":"R"}}}}}
""".utf8))
check(Wikidata.labelsURL(["Q1"])?.absoluteString.contains("languages=en%7Cmul") == true, "Wikidata: labels are asked for in English and the shared 'mul' language")
let heatDetails = Wikidata.apply(claims, labels: labels, to: summary!.details)
check(heatDetails.directors == ["Michael Mann"] && heatDetails.cast == ["Al Pacino", "Robert De Niro"] && heatDetails.genres == ["Crime"] && heatDetails.certificate == "R"
      && heatDetails.runtimeMinutes == 170 && heatDetails.runtimeText == "2h 50m" && heatDetails.link?.absoluteString == "https://www.imdb.com/title/tt0113277/",
      "Wikidata facts applied with labels: \(heatDetails.directors) \(heatDetails.cast) \(heatDetails.genres)")
check(Wikipedia.summaryURL(pageTitle: "Heat (1995 film)")?.absoluteString == "https://en.wikipedia.org/api/rest_v1/page/summary/Heat_(1995_film)", "Wikipedia summary address")
let tvmazeShow = """
{"id":527,"name":"The Sopranos","premiered":"1999-01-10","genres":["Drama","Crime"],"rating":{"average":8.9},"network":{"name":"HBO"},"averageRuntime":60,
 "summary":"<p>The story of <b>Tony Soprano</b>.</p><p>Family &amp; business.</p>","image":{"medium":"https://m/med.jpg","original":"https://m/orig.jpg"},"url":"https://www.tvmaze.com/shows/527/the-sopranos"}
"""
let show = TVmaze.parseShow(Data(tvmazeShow.utf8), wanted: sop)
check(show?.1 == 527 && show?.0.title == "The Sopranos" && show?.0.ratings.first?.value == "8.9/10" && show?.0.network == "HBO"
      && show?.0.synopsis == "The story of Tony Soprano.\n\nFamily & business." && show?.0.posterURL?.absoluteString == "https://m/orig.jpg",
      "TVmaze show parsed, HTML stripped: \(show?.0.synopsis ?? "nil")")
let tvmazeEpisode = """
{"id":1,"name":"Pine Barrens","season":3,"number":11,"airdate":"2001-05-06","runtime":55,"summary":"<p>Paulie and Christopher get lost.</p>","image":{"medium":"https://m/ep.jpg"}}
"""
let episode = TVmaze.parseEpisode(Data(tvmazeEpisode.utf8), into: show!.0)
check(episode.season == 3 && episode.episode == 11 && episode.episodeTitle == "Pine Barrens" && episode.airDate == "2001-05-06" && episode.isEpisode
      && episode.episodeLabel == "Season 3, Episode 11" && episode.episodeImageURL?.absoluteString == "https://m/ep.jpg", "TVmaze episode merged into the show")

// A file with no episode's number is matched on TVmaze by its very name, as on Wikipedia (2026-12-04)
do {
    func shows(_ list: [(Int, String, String)]) -> Data {
        Data(("[" + list.map { #"{"score":0.9,"show":{"id":\#($0.0),"name":"\#($0.1)","premiered":"\#($0.2)"}}"# }.joined(separator: ",") + "]").utf8)
    }
    let christmas = MediaTitle.parse(fileName: "Christmas 2019")
    let likeNames = shows([(1, "Christmas Lights", "2019-12-01"), (2, "A Christmas Carol", "2019-12-22")])
    let withExact = shows([(1, "Christmas Lights", "2019-12-01"), (3, "Christmas", "2019-11-30")])
    var episode = christmas
    episode.season = 1
    episode.episode = 1
    let picked = [TVmaze.pickShow(likeNames, wanted: christmas)?.1, TVmaze.pickShow(withExact, wanted: christmas)?.1,
                  TVmaze.pickShow(likeNames, wanted: episode)?.1, TVmaze.pickShow(shows([(4, "Christmas Lights", "2019-12-01")]), wanted: MediaTitle(title: "Christmas"))?.1]
    check(christmas.year == 2019 && picked == [nil, 3, 1, nil],
          "TVmaze: a film's name must be the show's, year or not; an episode's show is matched as before (\(picked))")
}

// Found details age out (2026-12-04): a month, or three days for an episode the service hadn't listed
do {
    let now = Date()
    func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
    var showOnly = MovieDetails(title: "Show", source: "TVmaze")
    showOnly.season = 1
    showOnly.episode = 9
    var listed = showOnly
    listed.episodeTitle = "Pilot"
    let film = MovieDetails(title: "Heat", source: "Wikipedia")
    func stale(_ d: MovieDetails?, _ days: Double, partial: Bool = false) -> Bool {
        MetadataLookup.isStale(details: d, fetched: ago(days), partial: partial, schema: MetadataLookup.schema, now: now)
    }
    let found = [stale(film, 10), stale(film, 31), stale(showOnly, 2), stale(showOnly, 4), stale(listed, 4), stale(nil, 2), stale(nil, 4), stale(film, 0.05, partial: true)]
    check(found == [false, true, false, true, false, false, true, true],
          "details asked for again: a film after a month, an unlisted episode after three days, nothing found after three days (\(found))")
}

// A 200 that isn't the answer asked for is a failure to ask again, not "nothing found" (2026-12-04)
do {
    let busy = Data(#"{"error":{"code":"search-too-busy","info":"Too many searches"},"servedby":"mw"}"#.utf8)
    let none = Data(#"{"batchcomplete":"","query":{"searchinfo":{"totalhits":0},"search":[]}}"#.utf8)
    check(!Wikipedia.isSearchAnswer(busy) && Wikipedia.isSearchAnswer(none) && Wikipedia.isSearchAnswer(Data(wikiSearch.utf8))
          && !Wikipedia.isSearchAnswer(Data("<html>".utf8)) && !Wikipedia.isSearchAnswer(Data(#"{"batchcomplete":""}"#.utf8))
          && MediaWiki.isError(busy) && !MediaWiki.isError(none) && MediaWiki.isError(Data("not json".utf8)),
          "Wikipedia: an error inside a 200, or an answer of another shape, isn't an empty search")
    check(TVmaze.isSearchAnswer(Data("[]".utf8)) && !TVmaze.isSearchAnswer(Data(#"{"name":"Not Found","status":404}"#.utf8))
          && !TVmaze.isSearchAnswer(Data("<html>".utf8)) && TVmaze.isEpisodeAnswer(Data(tvmazeEpisode.utf8))
          && !TVmaze.isEpisodeAnswer(Data(#"{"name":"Too Many Requests","status":429}"#.utf8)),
          "TVmaze: only a list is a search's answer, only an episode with its number an episode's")
}

// The services are told who is asking, and never by an email address (2026-12-04)
check(MetadataLookup.userAgent == "Driftcast/\(AppVersion.installed) (https://github.com/leechsoftware/driftcast)" && !MetadataLookup.userAgent.contains("@"),
      "online details: a descriptive User-Agent (\(MetadataLookup.userAgent))")

// A person's own recordings aren't looked up online by their names (2026-12-04)
do {
    let dir = URL(fileURLWithPath: "/tmp/harness-privacy", isDirectory: true)
    let own = ["RPReplay_Final1700000000.mp4", "WhatsApp Video 2024-01-02 at 10.30.15.mp4", "20240102_103015.mp4",
               "GMT20240102-103015_Recording.mp4", "video_2024-01-02_10-30-15.mp4", "Screen Recording 2024-01-02 at 10.30.15.mov",
               "2024-01-02 10-30-15.mov", "12345.mov"]
    let films = ["1917.mkv", "1917.2019.1080p.mkv", "24.S01E01.mkv", "Heat.1995.mkv", "Video Days 2019.mkv", "Movie 43.mkv"]
    let kept = own.filter { MetadataLookup.looksUpByItself(dir.appendingPathComponent($0)) }
    let missed = films.filter { !MetadataLookup.looksUpByItself(dir.appendingPathComponent($0)) }
    check(kept.isEmpty && missed.isEmpty,
          "recordings of phones, apps and the screen, and names without letters, stay on this Mac; films and shows are looked up (sent: \(kept), not sent: \(missed))")
    check(own.prefix(5).allSatisfy { MediaTitle.isDeviceRecording(fileName: String($0.dropLast(4))) },
          "the names phones and apps give recordings are known as such")
}

// Settings > General > Clear Cached Details and Pictures: the files go, the folders stay (2026-12-04)
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("harness-cache-\(UUID().uuidString)", isDirectory: true)
    let inner = dir.appendingPathComponent("Metadata", isDirectory: true)
    try! FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
    try! Data(repeating: 7, count: 5000).write(to: inner.appendingPathComponent("a.json"))
    try! Data(repeating: 7, count: 3000).write(to: dir.appendingPathComponent("b.img"))
    let before = MetadataLookup.cacheSize(of: [dir])
    _ = await_ { await MetadataLookup.shared.clearCache([dir]) }
    let after = MetadataLookup.cacheSize(of: [dir])
    check(before >= 8000 && after == 0 && FileManager.default.fileExists(atPath: dir.path)
          && MetadataLookup.clearableFolders.map(\.lastPathComponent) == ["Metadata", "Artwork", "Posters"],
          "clearing the cache empties its folders and keeps them (\(before) bytes, then \(after))")
    try? FileManager.default.removeItem(at: dir)
}

// The year on a playlist row: a film's own; for an episode the year it was first shown, not
// the year the show began. No review score there.
do {
    var film = MovieDetails(title: "Heat", source: "Wikipedia")
    film.year = 1995
    check(film.listYear == 1995, "a film's row shows its year (\(film.listYear.map(String.init) ?? "nil"))")
}
check(episode.year != 2001 && episode.listYear == 2001, "an episode's row shows the year it aired, not the show's (\(episode.year.map(String.init) ?? "nil") -> \(episode.listYear.map(String.init) ?? "nil"))")
do {
    var undated = episode
    undated.airDate = nil
    check(undated.listYear == nil, "an episode with no air date shows no year rather than the show's")
    check(MovieDetails.year(in: "03 Nov 2002") == 2002 && MovieDetails.year(in: "2002-11-03") == 2002
          && MovieDetails.year(in: "N/A") == nil && MovieDetails.year(in: "") == nil && MovieDetails.year(in: "0000-00-00") == nil,
          "the year is read from a date however the source writes it")
}

// Update check
check(AppVersion.isNewer("v1.10", than: "1.9") && AppVersion.isNewer("1.0.1", than: "1.0") && !AppVersion.isNewer("1.2", than: "1.2.0")
      && !AppVersion.isNewer("v1.0", than: "1.0") && !AppVersion.isNewer("0.9", than: "1.0") && !AppVersion.isNewer("nightly", than: "1.0")
      && AppVersion.isNewer("2.0-beta", than: "1.5"), "update: version comparison")
check(UpdateConfig.validated("some-one/Drift.cast") != nil && UpdateConfig.validated("") == nil && UpdateConfig.validated("a/b/c") == nil
      && UpdateConfig.validated("a b/c") == nil && UpdateConfig.validated("owner/") == nil, "update: repository name check")
do {
    let json = """
    {"tag_name":"v1.2","html_url":"https://github.com/o/r/releases/tag/v1.2","draft":false,"prerelease":false,
     "assets":[{"name":"notes.txt","browser_download_url":"https://github.com/o/r/releases/download/v1.2/notes.txt"},
               {"name":"Driftcast.zip","browser_download_url":"https://github.com/o/r/releases/download/v1.2/Driftcast.zip"}]}
    """
    let found = GitHubReleases.parse(data: Data(json.utf8), status: 200)
    check(found == .release(AppRelease(version: "1.2", page: URL(string: "https://github.com/o/r/releases/tag/v1.2")!,
                                       download: URL(string: "https://github.com/o/r/releases/download/v1.2/Driftcast.zip")!)),
          "update: release read from GitHub's answer: \(found)")
    check(GitHubReleases.parse(data: Data("{\"message\":\"Not Found\"}".utf8), status: 404) == .none, "update: no release published yet")
    check(GitHubReleases.parse(data: Data("{}".utf8), status: 200) == .failed && GitHubReleases.parse(data: Data(json.utf8), status: 403) == .failed, "update: unreadable or refused answers fail quietly")
    let elsewhere = json.replacingOccurrences(of: "https://github.com/o/r/releases/download/v1.2/Driftcast.zip", with: "http://example.com/Driftcast.zip")
    if case .release(let r) = GitHubReleases.parse(data: Data(elsewhere.utf8), status: 200) {
        check(r.download == nil, "update: a download link outside GitHub is not offered")
    } else { check(false, "update: a download link outside GitHub is not offered") }
    check(GitHubReleases.latestURL(repository: "o/r")?.absoluteString == "https://api.github.com/repos/o/r/releases/latest", "update: API address")
    // A zip and a disk image both attached (2026-12-04): the zip installs, and the browser,
    // for someone whose copy can't replace itself, gets the disk image.
    let both = json.replacingOccurrences(of: "{\"name\":\"notes.txt\"",
                                         with: "{\"name\":\"Driftcast.dmg\",\"browser_download_url\":\"https://github.com/o/r/releases/download/v1.2/Driftcast.dmg\"},{\"name\":\"notes.txt\"")
    if case .release(let r) = GitHubReleases.parse(data: Data(both.utf8), status: 200) {
        check(r.download?.lastPathComponent == "Driftcast.zip" && r.diskImage?.lastPathComponent == "Driftcast.dmg" && r.browserDownload == r.diskImage,
              "update: with a zip and a disk image, the zip installs and the browser gets the disk image")
    } else { check(false, "update: with a zip and a disk image, the zip installs and the browser gets the disk image") }
    check(AppRelease(version: "1", page: URL(string: "https://github.com/o/r")!).browserDownload.absoluteString == "https://github.com/o/r",
          "update: with no file attached the browser gets the release page")
}
// MARK: Encoding and backward compatibility
do {
    func probe(_ name: String) -> (URL, MediaInfo) {
        let url = mediaDir.appendingPathComponent(name)
        return (url, try! await_ { try await MediaProbe.shared.probe(url) }.get())
    }
    func run(_ exe: URL, _ args: [String]) -> String {
        let p = Process(); p.executableURL = exe; p.arguments = args
        let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
        try! p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
    let apple = DeviceProfile.apple()
    let hardwareOn = EncoderSettings(hardware: true, videoBitrateMbps: 8, maxResolution: 2160, forceTranscode: false, castHEVC: .auto, castAudio: .aac, castPassthrough: false, appleSurround: .eac3)
    var forced = hardwareOn; forced.forceTranscode = true
    let noOptions = PlaybackOptions()
    func args(_ plan: StreamPlan, route: StreamPlan.Route = .gpu, start: Double = 0) -> [String] {
        plan.ffmpegArguments(input: mp4, startTime: start, limitSeconds: nil, outputDirectory: mediaDir, filePrefix: "x", route: route)
    }

    check(FFmpeg.hasFilter("scale_vt") && FFmpeg.hasFilter("zscale") && !FFmpeg.hasFilter("no_such_filter"), "the ffmpeg in use has the GPU scaler and software tone-mapper")
    let version = String(decoding: try! await_ { try await FFmpeg.run(FFmpeg.ffmpeg!, ["-hide_banner", "-version"]) }.get(), as: UTF8.self)
    print("  ffmpeg:", version.split(separator: "\n").first ?? "")
    #if arch(x86_64)
    print("  running as x86_64")
    #endif

    // GPU routes, most on the GPU first.
    let (sdr, sdrInfo) = probe("sdr444.mkv")
    let sdrPlan = StreamPlanner.plan(info: sdrInfo, file: sdr, profile: apple, settings: forced, audioIndex: nil, subtitle: nil, options: noOptions)
    let gpu = args(sdrPlan)
    check(gpu.contains("videotoolbox_vld") && gpu.joined(separator: " ").contains("hwupload,scale_vt=w=1280:h=720") && gpu.contains("h264_videotoolbox"), "SDR conversion runs decode, scale and encode on the GPU")
    check(gpu.contains("-g") && !gpu.contains("-maxrate"), "VideoToolbox gets a GOP length and no -maxrate")
    let middle = args(sdrPlan, route: .hardwareEncoder)
    check(!middle.contains("-hwaccel") && middle.contains("h264_videotoolbox") && middle.joined(separator: " ").contains("scale=-2"), "second route: software decode and scale, hardware encode")
    let cpu = args(sdrPlan, route: .software)
    check(cpu.contains("libx264") && !cpu.joined(separator: " ").contains("videotoolbox"), "last route: software only")

    // Keyframes: one per 4-second segment rather than one every 12 frames.
    let gop = StreamSession(plan: sdrPlan, source: sdr, duration: sdrInfo.duration, grid: .fixed(duration: sdrInfo.duration), cues: nil)
    let gopStarted = await_ { try await gop.start(at: 0) }
    check((try? gopStarted.get()) != nil, "GPU conversion of a 4:4:4 source started \((try? gopStarted.get()) == nil ? "\(gopStarted)" : "")")
    if let body = try? await_({ try await gop.segment(0) }).get(), let head = gop.initSegment() {
        let file = mediaDir.appendingPathComponent("gop-check.mp4")
        try! (head + body).write(to: file)
        let flags = run(FFmpeg.ffprobe!, ["-v", "error", "-select_streams", "v", "-show_entries", "packet=flags", "-of", "csv=p=0", file.path])
        let keyframes = flags.split(separator: "\n").filter { $0.contains("K") }.count
        check(keyframes == 1, "a 4-second converted segment has one keyframe (\(keyframes))")
    } else { check(false, "first converted segment") }
    gop.stop()

    // A transport stream whose clock starts 50 minutes in.
    let (ts, tsInfo) = probe("offset.ts")
    check(tsInfo.startTime > 2999, "start of the file's clock read: \(tsInfo.startTime)")
    let tsCopy = StreamPlanner.plan(info: tsInfo, file: ts, profile: apple, settings: hardwareOn, audioIndex: nil, subtitle: nil, options: noOptions)
    check(args(tsCopy).contains("-start_at_zero"), "the clock is moved to zero")
    let tsKeys = try! await_ { try await KeyframeIndex.shared.keyframes(for: ts, streamIndex: tsInfo.video!.index) }.get()
    let tsGrid = SegmentGrid.keyframes(tsKeys.map { $0 - tsInfo.startTime }, duration: tsInfo.duration)
    check(tsGrid.count >= 7 && tsGrid.starts.last! < tsInfo.duration, "keyframe grid counts from the start of the film: \(tsGrid.starts.prefix(4))")
    let tsSession = StreamSession(plan: tsCopy, source: ts, duration: tsInfo.duration, grid: tsGrid, cues: nil)
    let tsStart = await_ { try await tsSession.start(at: 12.5) }
    let wanted = tsGrid.index(at: 12.5)
    check((try? tsStart.get()) != nil && abs((tsSession.producedRange?.lowerBound ?? -1) - tsGrid.start(of: wanted)) < 0.2,
          "remuxing part-way through lands on the right segment (\(tsSession.producedRange.map { "\($0)" } ?? "nil"), wanted \(tsGrid.start(of: wanted)))")
    let tsLater = await_ { try await tsSession.segment(tsGrid.count - 1) }
    check((try? tsLater.get())?.isEmpty == false, "the transport stream's AAC survives past the first segment \((try? tsLater.get()) == nil ? "\(tsLater)" : "")")
    tsSession.stop()
    let tsConvert = StreamPlanner.plan(info: tsInfo, file: ts, profile: apple, settings: forced, audioIndex: nil, subtitle: nil, options: noOptions)
    let tsFixed = SegmentGrid.fixed(duration: tsInfo.duration)
    let tsSession2 = StreamSession(plan: tsConvert, source: ts, duration: tsInfo.duration, grid: tsFixed, cues: nil)
    let tsStart2 = await_ { try await tsSession2.start(at: 12) }
    check((try? tsStart2.get()) != nil && abs((tsSession2.producedRange?.lowerBound ?? -1) - 12) < 0.2,
          "converting part-way through lands on the right segment (\(tsSession2.producedRange.map { "\($0)" } ?? "nil"))")
    tsSession2.stop()

    // Interlaced: never copied, deinterlaced before the (software) scaler.
    let (interlaced, intInfo) = probe("interlaced.ts")
    check(intInfo.video?.isInterlaced == true, "interlaced video detected (\(intInfo.video?.fieldOrder ?? "?"))")
    let intPlan = StreamPlanner.plan(info: intInfo, file: interlaced, profile: apple, settings: hardwareOn, audioIndex: nil, subtitle: nil, options: noOptions)
    let intArgs = args(intPlan)
    check(intPlan.isTranscodingVideo && intArgs.joined(separator: " ").contains("bwdif=") && !intArgs.contains("videotoolbox_vld"), "interlaced H.264 is converted and deinterlaced")
    let intSession = StreamSession(plan: intPlan, source: interlaced, duration: intInfo.duration, grid: .fixed(duration: intInfo.duration), cues: nil)
    check((try? await_ { try await intSession.start(at: 0) }.get()) != nil, "deinterlaced conversion ran")
    if let body = try? await_({ try await intSession.segment(0) }).get(), let head = intSession.initSegment() {
        let file = mediaDir.appendingPathComponent("int-check.mp4")
        try! (head + body).write(to: file)
        let order = run(FFmpeg.ffprobe!, ["-v", "error", "-select_streams", "v", "-show_entries", "stream=field_order", "-of", "csv=p=0", file.path])
        check(order.contains("progressive"), "output is progressive (\(order.trimmingCharacters(in: .whitespacesAndNewlines)))")
    }
    intSession.stop()

    // A phone's portrait video.
    let (rotated, rotInfo) = probe("rotated.mp4")
    check(rotInfo.video?.rotation == 90 && rotInfo.video?.width == 1080 && rotInfo.video?.height == 1920, "rotation read; size is the picture as shown (\(rotInfo.video?.width ?? 0)x\(rotInfo.video?.height ?? 0))")
    let rotCast = StreamPlanner.plan(info: rotInfo, file: rotated, profile: .chromecast(model: "Chromecast Ultra", settings: hardwareOn), settings: hardwareOn, audioIndex: nil, subtitle: nil, options: noOptions)
    check(rotCast.isTranscodingVideo && !args(rotCast).contains("videotoolbox_vld"), "rotated video is turned for a Chromecast, off the GPU route")
    let rotApple = StreamPlanner.plan(info: rotInfo, file: rotated, profile: apple, settings: hardwareOn, audioIndex: nil, subtitle: nil, options: noOptions)
    check(!rotApple.isTranscodingVideo, "rotated video is left to AVPlayer")

    // Sample rates, durations and the odd cases in the probe.
    let (hires, hiresInfo) = probe("hires.mkv")
    check(hiresInfo.audio.first?.sampleRate == 96_000, "sample rate read")
    let hiresPlan = StreamPlanner.plan(info: hiresInfo, file: hires, profile: apple, settings: hardwareOn, audioIndex: nil, subtitle: nil, options: noOptions)
    let hiresArgs = args(hiresPlan)
    if let i = hiresArgs.firstIndex(of: "-ar") { check(hiresArgs[i + 1] == "48000", "96 kHz audio converted to 48 kHz") } else { check(false, "96 kHz audio converted to 48 kHz") }
    let (_, rawInfo) = probe("raw.h264")
    check(abs(rawInfo.duration - 8) < 0.5, "a raw stream's length is measured (\(rawInfo.duration))")
    let (_, cameraInfo) = probe("camera.avi")
    check(cameraInfo.video?.codec == "mjpeg", "Motion JPEG from a camera counts as video")
    func fixture(_ stream: String) -> MediaInfo { try! MediaProbe.parse(Data("{\"format\":{},\"streams\":[\(stream)]}".utf8)) }
    check(fixture("{\"index\":0,\"codec_name\":\"h264\",\"codec_type\":\"video\",\"avg_frame_rate\":\"0/0\",\"r_frame_rate\":\"25/1\"}").video?.fps == 25, "unknown average frame rate falls back to the nominal one")
    check(fixture("{\"index\":0,\"codec_name\":\"mjpeg\",\"codec_type\":\"video\",\"avg_frame_rate\":\"0/0\",\"r_frame_rate\":\"0/0\"}").video == nil, "cover art without its flag isn't taken for video")
    let dv5 = fixture("{\"index\":0,\"codec_name\":\"hevc\",\"codec_type\":\"video\",\"pix_fmt\":\"yuv420p10le\",\"width\":3840,\"height\":2160,\"avg_frame_rate\":\"24/1\",\"side_data_list\":[{\"side_data_type\":\"DOVI configuration record\",\"dv_profile\":5,\"dv_bl_signal_compatibility_id\":0}]}")
    let dv8 = fixture("{\"index\":0,\"codec_name\":\"hevc\",\"codec_type\":\"video\",\"pix_fmt\":\"yuv420p10le\",\"width\":3840,\"height\":2160,\"avg_frame_rate\":\"24/1\",\"color_transfer\":\"smpte2084\",\"side_data_list\":[{\"side_data_type\":\"DOVI configuration record\",\"dv_profile\":8,\"dv_bl_signal_compatibility_id\":1}]}")
    let dv5Args = args(StreamPlanner.plan(info: dv5, file: mp4, profile: apple, settings: hardwareOn, audioIndex: nil, subtitle: nil, options: noOptions))
    let dv8Args = args(StreamPlanner.plan(info: dv8, file: mp4, profile: apple, settings: hardwareOn, audioIndex: nil, subtitle: nil, options: noOptions))
    check(dv5Args.contains("dvh1") && dv5Args.contains("unofficial"), "Dolby Vision profile 5 is labeled dvh1, with its dvcC box")
    check(dv8Args.contains("hvc1") && !dv8Args.contains("dvh1"), "Dolby Vision profile 8 stays hvc1 for its HDR10 base layer")
    // A hand-built init segment with a dvh1 sample entry and a dvcC box (profile 5, level 6).
    func box(_ type: String, _ body: Data) -> Data {
        var d = Data(withUnsafeBytes(of: UInt32(body.count + 8).bigEndian) { Data($0) })
        d.append(Data(type.utf8)); d.append(body); return d
    }
    let dvcc = box("dvcC", Data([1, 0, 5 << 1 | 6 >> 5, (6 & 0x1F) << 3 | 0b101, 0, 0, 0, 0]))
    let entry = box("dvh1", Data(count: 78) + dvcc)
    let stsd = box("stsd", Data(count: 8) + entry)
    let tree = box("moov", box("trak", box("mdia", box("minf", box("stbl", stsd)))))
    check(MP4Boxes.codecs(inInit: tree) == ["dvh1.05.06"], "Dolby Vision codec string for the Cast playlist: \(MP4Boxes.codecs(inInit: tree))")

    // Software tone-mapping.
    var softwareOnly = hardwareOn; softwareOnly.hardware = false
    let (hdrFile, hdrProbe) = probe("hdr.mkv")
    let hdrSoft = StreamPlanner.plan(info: hdrProbe, file: hdrFile, profile: .chromecast(model: "Chromecast", settings: softwareOnly), settings: softwareOnly, audioIndex: nil, subtitle: nil, options: noOptions)
    check(args(hdrSoft).joined(separator: " ").contains("tonemap=tonemap=hable"), "HDR is tone-mapped when hardware encoding is off")
    let hdrSoftSession = StreamSession(plan: hdrSoft, source: hdrFile, duration: hdrProbe.duration, grid: .fixed(duration: hdrProbe.duration), cues: nil)
    check((try? await_ { try await hdrSoftSession.start(at: 0) }.get()) != nil, "software tone-mapping ran")
    hdrSoftSession.stop()

    // A thumbnail from the very end of a file, where there's no keyframe left to land on.
    let (_, _) = probe("sdr444.mkv")
    let ending = try! await_ { await Thumbnailer.shared.frame(sdr, at: 11.9, width: 160) }.get()
    check((ending?.count ?? 0) > 500, "thumbnail near the end of a file")

    // Text subtitles in the encodings they are really found in.
    func encoded(_ text: String, _ page: CFStringEncodings) -> Data {
        text.data(using: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(page.rawValue))))!
    }
    let samples: [(String, String, CFStringEncodings)] = [
        ("Привет, как дела? Это проверка кодировки субтитров.", "ru", .windowsCyrillic),
        ("Zażółć gęślą jaźń, to jest test napisów.", "pl", .windowsLatin2),
        ("Καλημέρα, πώς είσαι; Δοκιμή υποτίτλων.", "el", .windowsGreek),
        ("Merhaba, nasılsın? Altyazı denemesi, güzel günler.", "tr", .windowsLatin5),
        ("שלום, מה שלומך? בדיקת כתוביות.", "he", .windowsHebrew),
        ("こんにちは、お元気ですか。字幕のテストです。", "ja", .dosJapanese),
        ("你好，这是字幕编码测试。今天天气很好。", "zh", .GB_18030_2000),
        ("안녕하세요, 자막 인코딩 시험입니다.", "ko", .EUC_KR),
    ]
    for (text, language, page) in samples {
        check(SubtitleText.decode(encoded(text, page), language: language) == text, "subtitle text decoded: \(language)")
    }
    let latin = "¿Qué tal? Añade el café, señor.".data(using: .windowsCP1252)!
    check(SubtitleText.decode(latin, language: "es") == "¿Qué tal? Añade el café, señor.", "subtitle text decoded: es (Windows-1252)")
    let bom16 = Data([0xFF, 0xFE]) + "Hello there".data(using: .utf16LittleEndian)!
    check(SubtitleText.decode(bom16, language: nil) == "Hello there", "subtitle text decoded: UTF-16 with a mark")
    check(SubtitleText.decode("Hello there, friend".data(using: .utf16LittleEndian)!, language: nil) == "Hello there, friend", "subtitle text decoded: UTF-16 without a mark")
    check(SubtitleText.decode(Data([0xEF, 0xBB, 0xBF]) + Data("Plain".utf8), language: nil) == "Plain", "subtitle text decoded: UTF-8 mark dropped")
    // One bad byte after a mark no longer rejects the file: it is read as a file without one
    // (2026-12-04). And a file that is nearly all UTF-8 is read as UTF-8, the stray byte replaced,
    // where it all went to Windows-1252 and every accented letter came out as "Ã©".
    let accented = "Ça va? Très bien, merci. Où est le café? À bientôt, Hélène! Voilà, c'est déjà l'été."
    let strayByte = Data(accented.utf8) + Data([0x92]) + Data(" Fin.".utf8)
    check(SubtitleText.decode(strayByte, language: "fr") == accented + "\u{FFFD} Fin.",
          "subtitle text decoded: nearly all UTF-8 stays UTF-8 (\(SubtitleText.decode(strayByte, language: "fr")?.prefix(12) ?? "nil"))")
    check(SubtitleText.decode(Data([0xEF, 0xBB, 0xBF]) + strayByte, language: "fr") == accented + "\u{FFFD} Fin.",
          "subtitle text decoded: a UTF-8 mark and one bad byte")
    check(SubtitleText.decode(Data([0xEF, 0xBB, 0xBF]) + latin, language: "es") == "¿Qué tal? Añade el café, señor.",
          "subtitle text decoded: a UTF-8 mark on a Windows-1252 file")
    let cutShort = Data([0xFF, 0xFE]) + "Hello there".data(using: .utf16LittleEndian)! + Data([0x21])
    check(SubtitleText.decode(cutShort, language: nil)?.hasPrefix("Hello there") == true,
          "subtitle text decoded: UTF-16 with a mark and its last byte cut off")
    check(!SubtitleText.isNearlyUTF8(latin) && !SubtitleText.isNearlyUTF8(encoded("你好，这是字幕编码测试。今天天气很好。", .GB_18030_2000))
          && SubtitleText.isNearlyUTF8(strayByte), "subtitle text: nearly-UTF-8 is told from a code page")
    let russian = mediaDir.appendingPathComponent("Movie.ru.srt")
    try! encoded("1\n00:00:01,000 --> 00:00:03,000\nПривет, мир\n\n", .windowsCyrillic).write(to: russian)
    let russianCues = try! await_ { try await SubtitleLoader.shared.cues(for: .external(russian), media: mp4) }.get()
    check(russianCues.first?.text == "Привет, мир", "Windows-1251 subtitle file reaches the player intact: \(russianCues.first?.text ?? "nil")")

    check(OpenSubtitlesClient.Failure.http(403, "").isKeyRefused && OpenSubtitlesClient.Failure.http(401, "").isKeyRefused && OpenSubtitlesClient.Failure.noKey.isKeyRefused
          && !OpenSubtitlesClient.Failure.http(503, "").isKeyRefused && !OpenSubtitlesClient.Failure.badResponse.isKeyRefused, "only a refused key counts as OpenSubtitles turning the app down")

    check(TitleCard.seconds == 3, "the poster card lasts three seconds")

    // The self-updater: what stands between a download and replacing the app.
    let updateRoot = mediaDir.appendingPathComponent("update-test", isDirectory: true)
    try? FileManager.default.removeItem(at: updateRoot)
    try! FileManager.default.createDirectory(at: updateRoot, withIntermediateDirectories: true)
    func makeBundle(_ path: String, _ marker: String) -> URL {
        let url = updateRoot.appendingPathComponent(path, isDirectory: true)
        try! FileManager.default.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try! marker.write(to: url.appendingPathComponent("Contents/marker.txt"), atomically: true, encoding: .utf8)
        return url
    }
    func marker(_ url: URL) -> String? { try? String(contentsOf: url.appendingPathComponent("Contents/marker.txt"), encoding: .utf8) }
    let openerLog = updateRoot.appendingPathComponent("opened.txt")
    let opener = updateRoot.appendingPathComponent("opener.sh")
    try! "#!/bin/sh\necho \"$1\" >> \"\(openerLog.path)\"\n".write(to: opener, atomically: true, encoding: .utf8)
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: opener.path)
    func swap(_ prepared: UpdateInstaller.Prepared) {
        try? FileManager.default.removeItem(at: openerLog)
        let holder = Process()
        holder.executableURL = URL(fileURLWithPath: "/bin/sleep")
        holder.arguments = ["0.6"]
        try! holder.run()
        try! UpdateInstaller.swapAfterExit(prepared, of: holder.processIdentifier, opener: opener.path)
        spin(0.2)
        check(FileManager.default.fileExists(atPath: prepared.installed.path) && marker(prepared.installed) != nil && !FileManager.default.fileExists(atPath: openerLog.path), "update: nothing is touched until the app has quit")
        spin(8) { FileManager.default.fileExists(atPath: openerLog.path) }
    }
    let installedCopy = makeBundle("Apps/Driftcast.app", "old")
    let stagingOne = updateRoot.appendingPathComponent("Apps/.staging-one", isDirectory: true)
    let newCopy = makeBundle("Apps/.staging-one/unpacked/Driftcast.app", "new")
    swap(.init(installed: installedCopy, replacement: newCopy, staging: stagingOne))
    check(marker(installedCopy) == "new", "update: the new copy takes the old one's place")
    check(!FileManager.default.fileExists(atPath: stagingOne.path), "update: nothing is left behind")
    check(((try? String(contentsOf: openerLog, encoding: .utf8)) ?? "").contains("Apps/Driftcast.app"), "update: the new copy is opened afterwards")
    let stagingTwo = makeBundle("Apps/.staging-two", "folder")
    swap(.init(installed: installedCopy, replacement: stagingTwo.appendingPathComponent("does-not-exist.app"), staging: stagingTwo))
    check(marker(installedCopy) == "new" && ((try? String(contentsOf: openerLog, encoding: .utf8)) ?? "").contains("Apps/Driftcast.app"), "update: if the new copy can't go in, the old one stays and reopens")
    check((try? UpdateInstaller.checkReplaceable(installedCopy)) != nil, "update: a copy in a writable folder can be replaced")
    check((try? UpdateInstaller.checkReplaceable(URL(fileURLWithPath: "/System/Applications/Calculator.app"))) == nil, "update: a copy in a protected folder can't")
    check((try? UpdateInstaller.checkReplaceable(URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/ABC/d/Driftcast.app"))) == nil, "update: a translocated copy can't")
    check((try? UpdateInstaller.verify(installedCopy, newerThan: "0")) == nil, "update: an unsigned bundle is refused")
    let zipRelease = AppRelease(version: "2", page: URL(string: "https://github.com/o/r")!, download: URL(string: "https://github.com/o/r/releases/download/v2/Driftcast.zip"))
    let dmgRelease = AppRelease(version: "2", page: URL(string: "https://github.com/o/r")!, download: URL(string: "https://github.com/o/r/releases/download/v2/Driftcast.dmg"))
    check(UpdateInstaller.canInstall(zipRelease) && !UpdateInstaller.canInstall(dmgRelease), "update: only a zip installs itself")
    // Update Now only where this copy can be replaced (2026-12-04); elsewhere Download Update.
    check(UpdateInstaller.canInstall(zipRelease, replacing: installedCopy)
          && !UpdateInstaller.canInstall(zipRelease, replacing: URL(fileURLWithPath: "/System/Applications/Calculator.app"))
          && !UpdateInstaller.canInstall(dmgRelease, replacing: installedCopy), "update: Update Now needs a zip and a copy this user can replace")
    // Notarized as well as signed (2026-12-04), in a requirement the system can read.
    var notarizedRequirement: SecRequirement?
    check(UpdateInstaller.requirement.hasSuffix("and notarized")
          && SecRequirementCreateWithString(UpdateInstaller.requirement as CFString, [], &notarizedRequirement) == errSecSuccess,
          "update: the signature requirement asks for notarization and compiles")
    // A real download over HTTP, with progress, to the staging name it would use.
    let directPlan = StreamPlanner.plan(info: try! await_ { try await MediaProbe.shared.probe(mp4) }.get(), file: mp4, profile: apple, settings: hardwareOn, audioIndex: nil, subtitle: nil, options: noOptions)
    let directSession = StreamSession(plan: directPlan, source: mp4, duration: 30, grid: nil, cues: nil)
    MediaServer.shared.register(directSession)
    let directURL = try! await_ { try await MediaServer.shared.url(path: directSession.directPath, host: host) }.get()
    final class Seen: @unchecked Sendable { var last = 0.0 }
    let seen = Seen()
    let got = updateRoot.appendingPathComponent("download.bin")
    let fetched = await_ { try await UpdateInstaller.download(directURL, to: got) { seen.last = $0 } }
    check((try? fetched.get()) != nil && (try? Data(contentsOf: got))?.count == (try? Data(contentsOf: mp4))?.count && seen.last > 0.9, "update: download with progress (\(seen.last))")
    let missing = URL(string: "http://\(host):\(directURL.port ?? 0)/s/nothing/media.mp4")!
    let refused = await_ { try await UpdateInstaller.download(missing, to: updateRoot.appendingPathComponent("nothing.bin")) { _ in } }
    check((try? refused.get()) == nil, "update: a failed download is reported")
    MediaServer.shared.unregister(directSession)
    if let path = ProcessInfo.processInfo.environment["DRIFTCAST_RELEASE_ZIP"] {
        // The actual released app.
        let unpackFolder = updateRoot.appendingPathComponent("real", isDirectory: true)
        let real = try! await_ { try await UpdateInstaller.unpack(URL(fileURLWithPath: path), into: unpackFolder) }.get()
        check((try? UpdateInstaller.verify(real, newerThan: "0.5")) != nil, "update: a genuine release passes every check")
        var notNewer = false
        do { try UpdateInstaller.verify(real, newerThan: "99") } catch UpdateInstaller.Failure.notNewer { notNewer = true } catch {}
        check(notNewer, "update: an older release is refused")
        let licence = real.appendingPathComponent("Contents/Resources/Licenses/LICENSE.txt")
        let handle = try! FileHandle(forWritingTo: licence)
        _ = try! handle.seekToEnd(); try! handle.write(contentsOf: Data("tampered".utf8)); try! handle.close()
        var tampered = false
        do { try UpdateInstaller.verify(real, newerThan: "0.5") } catch UpdateInstaller.Failure.notSigned { tampered = true } catch {}
        check(tampered, "update: a release altered by one byte is refused")
    } else {
        print("  (no signed release on this Mac to test the signature check against)")
    }

    // Hardware that won't start: a stand-in ffmpeg that refuses VideoToolbox.
    let shim = mediaDir.appendingPathComponent("shim", isDirectory: true)
    try? FileManager.default.createDirectory(at: shim, withIntermediateDirectories: true)
    let real = FFmpeg.ffmpeg!, realProbe = FFmpeg.ffprobe!
    let attempts = mediaDir.appendingPathComponent("shim-attempts.txt")
    try? FileManager.default.removeItem(at: attempts)
    let script = "#!/bin/bash\ncase \"$*\" in *-f\\ hls*h264_videotoolbox*|*h264_videotoolbox*-f\\ hls*) echo \"$*\" >> \"\(attempts.path)\"; echo 'simulated: VT session failed' >&2; exit 1;; esac\nexec \"\(real.path)\" \"$@\"\n"
    try! script.write(to: shim.appendingPathComponent("ffmpeg"), atomically: true, encoding: .utf8)
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shim.appendingPathComponent("ffmpeg").path)
    try? FileManager.default.removeItem(at: shim.appendingPathComponent("ffprobe"))
    try! FileManager.default.createSymbolicLink(at: shim.appendingPathComponent("ffprobe"), withDestinationURL: realProbe)
    let savedDir = Prefs.string(Prefs.ffmpegDirectory)
    Prefs.defaults.set(shim.path, forKey: Prefs.ffmpegDirectory)
    let fallback = StreamSession(plan: sdrPlan, source: sdr, duration: sdrInfo.duration, grid: .fixed(duration: sdrInfo.duration), cues: nil)
    let fallbackStart = await_ { try await fallback.start(at: 0) }
    let tried = ((try? String(contentsOf: attempts, encoding: .utf8)) ?? "").split(separator: "\n").count
    check((try? fallbackStart.get()) != nil && tried >= 2, "a refused hardware encoder falls back to software (\(tried) attempts) \((try? fallbackStart.get()) == nil ? "\(fallbackStart)" : "")")
    fallback.stop()
    Prefs.defaults.set(savedDir, forKey: Prefs.ffmpegDirectory)

    // Pacing: ffmpeg stays within reach of the player and the disk isn't filled.
    let (long, longInfo) = probe("long.mkv")
    let longPlan = StreamPlanner.plan(info: longInfo, file: long, profile: apple, settings: forced, audioIndex: nil, subtitle: nil, options: noOptions)
    let longGrid = SegmentGrid.fixed(duration: longInfo.duration)
    let pacing = StreamSession(plan: longPlan, source: long, duration: longInfo.duration, grid: longGrid, cues: nil)
    check((try? await_ { try await pacing.start(at: 0) }.get()) != nil, "long file started (\(longGrid.count) segments)")
    let pacingDir = StreamSession.temporaryRoot.appendingPathComponent(pacing.id, isDirectory: true)
    func segmentFiles() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: pacingDir.path)) ?? []).filter { $0.hasSuffix(".m4s") } }
    spin(4)
    let early = segmentFiles().count
    check(early >= 20 && early < longGrid.count * 2 / 3, "ffmpeg stops about five minutes ahead (\(early) of \(longGrid.count) segments written)")
    spin(2)
    check(segmentFiles().count <= early + 2, "and stays stopped while nothing is asked for (\(segmentFiles().count))")
    let far = 90
    let farData = await_ { try await pacing.segment(far) }
    check((try? farData.get()) != nil, "it carries on when the player gets near \((try? farData.get()) == nil ? "\(farData)" : "")")
    spin(1)
    let oldFile = segmentFiles().sorted().first ?? ""
    check(!segmentFiles().contains(where: { $0.hasSuffix("-00000.m4s") }), "what has been played is deleted (first left: \(oldFile))")
    let back = await_ { try await pacing.segment(2) }
    check((try? back.get())?.isEmpty == false, "going back past that converts it again \((try? back.get()) == nil ? "\(back)" : "")")
    // A request given up before it is answered (the device hung up, having moved on) starts no
    // converter (2026-12-04): in a rapid scrub, waits given up started jobs that put out the one
    // the device was reading from.
    func jobsWritten() -> Set<String> {
        Set(((try? FileManager.default.contentsOfDirectory(atPath: pacingDir.path)) ?? []).compactMap { $0.split(separator: "-").first.map(String.init) })
    }
    let jobsBefore = jobsWritten()
    let givenUp = Task { () -> Result<Data, Error> in
        withUnsafeCurrentTask { $0?.cancel() }
        do { return .success(try await pacing.segment(longGrid.count - 1)) } catch { return .failure(error) }
    }
    let givenUpResult = try? await_ { await givenUp.value }.get()
    spin(1.5)
    let newJobs = jobsWritten().subtracting(jobsBefore)
    var givenUpCanceled = false
    if case .failure(let e)? = givenUpResult { givenUpCanceled = e is CancellationError }
    check(givenUpCanceled && newJobs.isEmpty, "a segment request given up before it is answered starts no converter (\(newJobs.sorted()))")
    pacing.stop()
    spin(1.5)
    let leftovers = run(URL(fileURLWithPath: "/usr/bin/pgrep"), ["-f", pacing.id]).trimmingCharacters(in: .whitespacesAndNewlines)
    check(leftovers.isEmpty, "no frozen ffmpeg left behind after stopping (\(leftovers))")
}

// The checks kept in files of their own, one per area (Tests/HarnessSupport).
print("-- subtitles"); subtitleTests()
print("-- subtitle encodings"); encodingTests()
print("-- streaming"); streamingTests()
print("-- library and names"); MainActor.assumeIsolated { libraryTests() }
print("-- Chromecast"); castTests()
print("-- playback and windows"); MainActor.assumeIsolated { playbackTests() }
print("-- updater"); updaterTests()
print("-- 1.1.7 build 24"); MainActor.assumeIsolated { build24Tests() }

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
