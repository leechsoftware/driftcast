import Foundation
import Network

// Harness checks for what 1.1.7 build 24 added: the build number in the update check, skips
// added up, the screen change under a video, the server's local-network rule, names (four-digit
// episodes, a bare number in a season's folder, an abbreviation's dots), machine-translated
// subtitles and paging, cover art, the keyframe lists' pruning, and a canceled tool that
// won't stop. Uses check(_:_:), spin and await_ from Helpers.swift.
@MainActor func build24Tests() {
    updateBuildTests()
    skipAndScreenTests()
    localNetworkTests()
    nameTests()
    subtitleResultTests()
    coverArtTests()
    keyframePruneTests()
    stubbornToolTests()
}

// MARK: The update check and the build number

private func updateBuildTests() {
    typealias V = AppVersion
    check(V.isNewer("1.1.7", build: 24, than: "1.1.7", build: 23),
          "update: the same version in a later build is newer")
    check(!V.isNewer("1.1.7", build: 23, than: "1.1.7", build: 23) && !V.isNewer("1.1.7", build: 22, than: "1.1.7", build: 23),
          "update: the same build, or an earlier one, is not")
    check(!V.isNewer("1.1.7", build: nil, than: "1.1.7", build: 23) && !V.isNewer("1.1.7", build: 24, than: "1.1.7", build: nil),
          "update: a build that isn't known on either side decides nothing")
    check(V.isNewer("1.1.8", build: 1, than: "1.1.7", build: 23) && V.isNewer("1.1.8", build: nil, than: "1.1.7", build: nil)
          && V.isNewer("1.2", build: 3, than: "1.1.7", build: 23),
          "update: a later version is newer whatever the builds")
    check(!V.isNewer("1.1.6", build: 99, than: "1.1.7", build: 23) && !V.isNewer("nightly", build: 99, than: "1.1.7", build: 23),
          "update: an earlier version, or a tag that is no version, is never newer for its build")
    check(V.isNewer("1.1.7.0", build: 24, than: "1.1.7", build: 23) && V.isNewer("v1.1.7", build: 24, than: "1.1.7", build: 23),
          "update: the same version written another way still goes by its build")

    check(V.name("1.1.7", build: 24, besides: "1.1.7") == "1.1.7 (build 24)" && V.name("1.1.8", build: 30, besides: "1.1.7") == "1.1.8"
          && V.name("1.1.7", build: nil, besides: "1.1.7") == "1.1.7",
          "update: a version is named with its build only when the build is what tells it apart")

    check(GitHubReleases.build(notes: "What's new\n\n- A fix.\n\n<!-- build 24 -->", name: nil) == 24
          && GitHubReleases.build(notes: "<!--build 7-->", name: "Driftcast 1.1.7 (build 9)") == 7
          && GitHubReleases.build(notes: "Nothing here", name: "Driftcast 1.1.7 (build 25)") == 25
          && GitHubReleases.build(notes: "Nothing here", name: "Driftcast 1.1.7") == nil
          && GitHubReleases.build(notes: nil, name: nil) == nil
          && GitHubReleases.build(notes: "built with care, build 24 of many", name: nil) == nil,
          "update: a release says its build in a comment in its notes, else in its name")

    let json = """
    {"tag_name":"v1.1.7","name":"Driftcast 1.1.7","html_url":"https://github.com/o/r/releases/tag/v1.1.7","draft":false,"prerelease":false,
     "body":"**Download:** the disk image.\\n\\n### Fixes\\n\\n- One.\\n- Two.\\n\\n<!-- build 24 -->\\n",
     "assets":[{"name":"Driftcast-1.1.7.zip","browser_download_url":"https://github.com/o/r/releases/download/v1.1.7/Driftcast-1.1.7.zip"}]}
    """
    if case .release(let release) = GitHubReleases.parse(data: Data(json.utf8), status: 200) {
        let shown = ReleaseNotes.lines(release.notes ?? "").map { "\($0)" }.joined(separator: "\n")
        check(release.version == "1.1.7" && release.build == 24, "update: the build is read from the release GitHub describes (\(String(describing: release.build)))")
        check(!shown.contains("build 24") && !shown.contains("<!--"), "update: and the comment that says it isn't shown in What's New")
    } else {
        check(false, "update: a release with a build comment is read")
    }

    // The record of an update handed to the script, with and without a build.
    let page = URL(string: "https://github.com/o/r/releases/tag/v1.1.7")!
    let app = URL(fileURLWithPath: "/Applications/Driftcast.app")
    var pending = UpdateInstaller.PendingSwap(version: "1.1.7", app: app.path, page: page, download: nil)
    pending.build = 24
    check(UpdateInstaller.afterSwap(pending, running: "1.1.7", build: 23, at: app) == .notInstalled,
          "updater: the earlier build of the same version still running is a swap that failed")
    check(UpdateInstaller.afterSwap(pending, running: "1.1.7", build: 24, at: app) == .installed
          && UpdateInstaller.afterSwap(pending, running: "1.1.7", build: 25, at: app) == .installed
          && UpdateInstaller.afterSwap(pending, running: "1.1.8", build: 1, at: app) == .installed,
          "updater: that build or a later one running there is a swap that worked")
    check(UpdateInstaller.afterSwap(pending, running: "1.1.7", at: app) == .installed,
          "updater: with no build to go by, the version alone decides, as before")
    let old = #"{"version":"1.1.6","app":"/Applications/Driftcast.app","page":"https://github.com/o/r/releases/tag/v1.1.6"}"#
    let decoded = try? JSONDecoder().decode(UpdateInstaller.PendingSwap.self, from: Data(old.utf8))
    check(decoded?.version == "1.1.6" && decoded?.build == nil && decoded?.release.build == nil,
          "updater: a record kept by an earlier build, with no build in it, is still read")
    let round = (try? JSONEncoder().encode(pending)).flatMap { try? JSONDecoder().decode(UpdateInstaller.PendingSwap.self, from: $0) }
    check(round == pending && round?.release.build == 24, "updater: the build goes into the record and comes back")
}

// MARK: Skips and the screen under a video

@MainActor private func skipAndScreenTests() {
    typealias P = PlaybackController
    var place = 100.0
    for _ in 0..<6 { place = P.skipLanding(from: place, by: 10, duration: 3600) }
    check(place == 160, "skip: six skips of ten seconds add up to a minute from where the first began (\(place))")
    check(P.skipLanding(from: 5, by: -10, duration: 3600) == 0 && P.skipLanding(from: 3595, by: 60, duration: 3600) == 3599
          && P.skipLanding(from: 0, by: 10, duration: 0) == 0,
          "skip: a skip never lands before the start or at the very end")
    check(P.skipSettle > 0.2 && P.skipSettle < 1, "skip: presses count as one run within a fraction of a second (\(P.skipSettle) s)")

    let plain = PlaybackOptions()
    var delayed = PlaybackOptions()
    delayed.avSyncOffset = 0.2
    let never: (String) -> Bool = { _ in false }
    check(!P.screenWantsReload(loaded: "mac", now: "airplay", options: plain, saved: [:], converts: never),
          "screen change: nothing kept for either screen leaves the video playing as it is")
    check(P.screenWantsReload(loaded: "mac", now: "airplay", options: plain, saved: ["airplay": delayed], converts: never),
          "screen change: an audio delay kept for the TV loads the video again with it")
    check(P.screenWantsReload(loaded: "mac", now: "airplay", options: delayed, saved: ["mac": delayed], converts: never),
          "screen change: one kept for this Mac alone is taken off for the TV")
    check(!P.screenWantsReload(loaded: "mac", now: "airplay", options: delayed, saved: ["mac": delayed, "airplay": delayed], converts: never),
          "screen change: the same adjustments on both screens need no reload")
    check(P.screenWantsReload(loaded: "airplay", now: "mac", options: plain, saved: [:], converts: { $0 == "airplay" })
          && P.screenWantsReload(loaded: "mac", now: "airplay", options: plain, saved: [:], converts: { $0 == "airplay" }),
          "screen change: Convert This Video on for one screen and not the other loads it again")
    check(!P.screenWantsReload(loaded: "airplay", now: "airplay", options: plain, saved: ["airplay": delayed], converts: never),
          "screen change: the same screen as the stream was made for is no change")
}

// MARK: The media server answers this Mac and its networks

private func localNetworkTests() {
    typealias N = NetworkUtil
    let home = [N.Subnet(address: [192, 168, 1, 20], mask: [255, 255, 255, 0])]
    check(["192.168.1.77", "192.168.50.3", "10.0.0.5", "172.16.0.1", "172.31.255.254", "169.254.3.4", "127.0.0.1", "127.8.8.8",
           "100.64.0.9", "100.127.255.1"]
            .allSatisfy { N.isLocal($0, subnets: home) },
          "local network: this Mac, home and office ranges and link-local addresses are local")
    check(["::1", "fe80::1c2:3ff:fe04:5", "fd12:3456:789a::1", "fc00::1"].allSatisfy { N.isLocal($0, subnets: home) },
          "local network: so are IPv6's loopback, link-local and private ranges")
    check(["8.8.8.8", "172.32.0.1", "172.15.0.1", "192.169.1.1", "11.0.0.1", "100.63.0.1", "100.128.0.1", "2001:4860:4860::8888", "",
           "not an address", "192.168.1"]
            .allSatisfy { !N.isLocal($0, subnets: home) },
          "local network: an address out on the internet, or nothing readable as one, is not")
    let office = [N.Subnet(address: [17, 5, 6, 7], mask: [255, 255, 0, 0])]
    check(N.isLocal("17.5.200.1", subnets: office) && !N.isLocal("17.6.0.1", subnets: office) && !N.isLocal("17.5.200.1", subnets: home),
          "local network: a network this Mac is on is local whatever its range, and only that network")
    let wideOpen = [N.Subnet(address: [17, 5, 6, 7], mask: [0, 0, 0, 0]), N.Subnet(address: [17, 5, 6, 7], mask: [128, 0, 0, 0])]
    check(!N.isLocal("8.8.8.8", subnets: wideOpen) && !N.isLocal("17.200.1.1", subnets: wideOpen),
          "local network: a mask that covers next to everything lets nobody in by itself")
    let six = N.bytes(ofAddress: "2001:db8:1:2::10")!, sixMask = [UInt8](repeating: 255, count: 8) + [UInt8](repeating: 0, count: 8)
    let onLink = [N.Subnet(address: six, mask: sixMask)]
    check(N.isLocal("2001:db8:1:2::99", subnets: onLink) && !N.isLocal("2001:db8:1:3::99", subnets: onLink),
          "local network: an IPv6 network this Mac is on is local, its neighbor is not")
    let own = N.subnets()
    check(!own.isEmpty && N.isLocal("127.0.0.1", subnets: own) && (N.primaryIPv4().map { N.isLocal($0, subnets: own) } ?? true),
          "local network: this Mac's own interfaces are read, and its own address is local (\(own.count) networks)")
    check(HTTPServer.address(of: .hostPort(host: "::ffff:192.168.1.9", port: 80)) == "192.168.1.9"
          && HTTPServer.address(of: .hostPort(host: "192.168.1.9", port: 80)) == "192.168.1.9",
          "local network: a caller's address is read without its IPv4-in-IPv6 prefix")

    // A server that asks who may connect turns the others away before reading a request.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var _open = false
        private var _asked: [String] = []
        var open: Bool {
            get { lock.lock(); defer { lock.unlock() }; return _open }
            set { lock.lock(); _open = newValue; lock.unlock() }
        }
        var asked: [String] { lock.lock(); defer { lock.unlock() }; return _asked }
        func ask(_ address: String) -> Bool { lock.lock(); defer { lock.unlock() }; _asked.append(address); return _open }
    }
    let gate = Gate()
    let gated = HTTPServer()
    gated.handler = { _ in .text("in", type: "text/plain") }
    gated.admits = { gate.ask($0) }
    gated.start()
    let port = try! await_ { await gated.waitForPort() }.get()
    func answer() -> (status: Int, text: String)? {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/hello")!)
        request.timeoutInterval = 4
        let session = URLSession(configuration: .ephemeral)
        let result = await_ { try await session.data(for: request) }
        guard let (data, response) = try? result.get(), let http = response as? HTTPURLResponse else { return nil }
        return (http.statusCode, String(decoding: data, as: UTF8.self))
    }
    let shut = answer()
    gate.open = true
    let let_in = answer()
    check(port != 0 && shut == nil && let_in?.status == 200 && let_in?.text == "in" && gate.asked.contains("127.0.0.1"),
          "server: a caller it doesn't admit is hung up on, and one it admits is answered (asked about \(Set(gate.asked)))")
}

// MARK: Names

private func nameTests() {
    func read(_ path: String) -> MediaTitle { MediaTitle.parse(url: URL(fileURLWithPath: path)) }
    func isEpisode(_ path: String, _ show: String, _ season: Int?, _ episode: Int) -> Bool {
        let t = read(path)
        return t.title == show && t.season == season && t.episode == episode
    }
    check(isEpisode("/Volumes/TV/One Piece/One Piece - 1071.mkv", "One Piece", nil, 1071)
          && isEpisode("/Volumes/TV/One Piece/[Grp] One Piece - 1071 [1080p].mkv", "One Piece", nil, 1071)
          && isEpisode("/Volumes/TV/One Piece/One.Piece.E1071.1080p.mkv", "One Piece", nil, 1071)
          && isEpisode("/Volumes/TV/One Piece/[Grp] One Piece [1071][1080p].mkv", "One Piece", nil, 1071),
          "names: an episode number of four digits is read (\"One Piece - 1071\", \"E1071\", \"[1071]\")")
    let concert = read("/Volumes/TV/Concert - 2019.mkv"), rec = read("/Volumes/TV/[REC] [2007].mkv"), sized = read("/Volumes/TV/Show - 1080p.mkv")
    check(!concert.isEpisode && concert.year == 2019 && !rec.isEpisode && rec.year == 2007 && !sized.isEpisode
          && !read("/Volumes/TV/Blade Runner - 2049.mkv").isEpisode,
          "names: four digits that are a year, or a picture size, are still not an episode")
    check(isEpisode("/Volumes/TV/Show/Show - 03.mkv", "Show", nil, 3) && isEpisode("/Volumes/TV/Show/Show - 112.mkv", "Show", nil, 112),
          "names: two and three digits are read as before")

    check(isEpisode("/Volumes/TV/Breaking Bad/Season 1/01 - Pilot.mkv", "Breaking Bad", 1, 1)
          && isEpisode("/Volumes/TV/Breaking Bad/Season 2/5.mkv", "Breaking Bad", 2, 5)
          && isEpisode("/Volumes/TV/Breaking Bad/Season 2/05.Seven.Thirty-Seven.mkv", "Breaking Bad", 2, 5)
          && isEpisode("/Volumes/TV/Breaking.Bad.S03.1080p.BluRay/07 One Minute.mkv", "Breaking Bad", 3, 7),
          "names: a name that starts with a bare number, in a season's folder, is that episode of the folder's show")
    check(MediaTitle.fullName(of: URL(fileURLWithPath: "/Volumes/TV/Breaking Bad/Season 1/01 - Pilot.mkv")) == "Breaking Bad S01E01 - Pilot",
          "names: and is filed under the show's name and season (its playlist's)")
    check(!read("/Volumes/TV/Breaking Bad/01 - Pilot.mkv").isEpisode && !read("/Volumes/TV/Breaking Bad/Specials/01 - Extra.mkv").isEpisode
          && !read("/Volumes/TV/Breaking Bad/Season 1/01-02-2024 clip.mkv").isEpisode
          && !read("/Volumes/TV/Breaking Bad/Season 1/2001 A Space Odyssey.mkv").isEpisode
          && !read("/Users/someone/Downloads/01 - Pilot.mkv").isEpisode,
          "names: not without a season's folder, and not a date or a number of four digits")
    check(isEpisode("/Volumes/TV/Breaking Bad/Season 1/S01E01 - Pilot.mkv", "Breaking Bad", 1, 1),
          "names: a name that starts with S01E01 is read as before")

    check(isEpisode("/Volumes/TV/Marvels.Agents.of.S.H.I.E.L.D.S01E01.1080p.WEB.x264.mkv", "Marvels Agents of S.H.I.E.L.D", 1, 1)
          && isEpisode("/Volumes/TV/Marvel's Agents of S.H.I.E.L.D. S01E02.mkv", "Marvel's Agents of S.H.I.E.L.D", 1, 2)
          && isEpisode("/Volumes/TV/M.A.S.H.S01E01.mkv", "M.A.S.H", 1, 1)
          && isEpisode("/Volumes/TV/The.A.B.C.Murders.S01E01.mkv", "The A.B.C Murders", 1, 1),
          "names: an abbreviation of three or more letters keeps its dots (\"S.H.I.E.L.D\", \"M.A.S.H\")")
    let swat = read("/Volumes/TV/S.W.A.T.2017.S01E01.720p.mkv")
    check(swat.title == "S.W.A.T" && swat.season == 1 && swat.episode == 1, "names: also before a year (\(swat.title))")
    check(read("/Volumes/TV/L.A.Confidential.1997.1080p.mkv").title == "L A Confidential"
          && read("/Volumes/TV/D.B.Cooper.2020.mkv").title == "D B Cooper"
          && read("/Volumes/TV/Mr.Robot.S01E01.mkv").title == "Mr Robot"
          && read("/Volumes/TV/Movie.2019.1080p.H.264.DD5.1.mkv").title == "Movie",
          "names: two letters, a word, and a codec's dots are read as before")
    let grouped = SeriesName.group(["Marvels.Agents.of.S.H.I.E.L.D.S01E01.1080p", "Marvels.Agents.of.S.H.I.E.L.D.S01E02.1080p",
                                    "One Piece - 1071", "One Piece - 1072"])
    check(grouped.series.map(\.title) == ["Marvels Agents of S.H.I.E.L.D S1", "One Piece"] && grouped.rest.isEmpty,
          "names: such episodes go into one playlist each (\(grouped.series.map(\.title)))")
}

// MARK: OpenSubtitles results

private func subtitleResultTests() {
    typealias O = OpenSubtitlesClient
    func entry(_ id: Int, _ release: String, downloads: Int, ai: Bool = false, machine: Bool = false) -> [String: Any] {
        ["attributes": ["release": release, "language": "en", "download_count": downloads, "ai_translated": ai,
                        "machine_translated": machine, "feature_details": ["title": "Film", "year": 2019],
                        "files": [["file_id": id, "file_name": release + ".srt"]]] as [String: Any]]
    }
    let video = "Film.2019.1080p.BluRay.x264-GRP"
    let page: [String: Any] = ["total_pages": 7, "data": [
        entry(1, video, downloads: 900, ai: true),
        entry(2, video, downloads: 5),
        entry(3, "Film.2019.HDTV.XviD-OTHER", downloads: 5000),
        entry(4, "Film.2019.HDTV.XviD-OTHER", downloads: 9000, machine: true),
        entry(2, video, downloads: 5),
    ]]
    let read = O.results(in: page, videoName: video)
    check(read.count == 5 && read[0].isMachineTranslated && !read[1].isMachineTranslated && read[3].isMachineTranslated,
          "OpenSubtitles: a result says when a machine translated it (either of the service's two marks)")
    let found = O.sorted(read)
    check(found.map(\.fileID) == [2, 1, 3, 4],
          "OpenSubtitles: a person's comes before a machine's of the same kind, whatever their downloads, and a result on two pages is listed once (\(found.map(\.fileID)))")
    check(O.rank(read[0]) == O.rank(read[1]) && O.rank(read[0]) > O.rank(read[2]),
          "OpenSubtitles: a machine's made for this release still comes before a person's made for another")
    check(O.pagesToRead(page) == O.maxPages && O.pagesToRead(["total_pages": 2]) == 2 && O.pagesToRead(["total_pages": 1]) == 1
          && O.pagesToRead([:]) == 1 && O.pagesToRead(["total_pages": 0]) == 1 && O.maxPages >= 2,
          "OpenSubtitles: more than one page of results is read, up to \(O.maxPages)")
    let old = #"{"fileID":5,"release":"r","fileName":"f","language":"en","downloads":1,"hearingImpaired":false,"hashMatch":false,"title":"t","releaseMatch":true,"closeness":0,"sharedTags":2,"foreignPartsOnly":false}"#
    let kept = try? JSONDecoder().decode(O.Result.self, from: Data(old.utf8))
    check(kept?.fileID == 5 && kept?.releaseMatch == true && kept?.isMachineTranslated == false,
          "OpenSubtitles: a result kept by an earlier build, with no such mark, is still read")
}

// MARK: Cover art

private func coverArtTests() {
    func info(_ streams: String) -> MediaInfo? {
        try? MediaProbe.parse(Data(#"{"format":{"duration":"200.0","format_name":"mp3"},"streams":[\#(streams)]}"#.utf8))
    }
    let sound = #"{"index":0,"codec_type":"audio","codec_name":"mp3","channels":2,"sample_rate":"44100"}"#
    let plain = info(sound)
    let covered = info(sound + #",{"index":1,"codec_type":"video","codec_name":"mjpeg","width":600,"height":600,"disposition":{"attached_pic":1}}"#)
    let unflagged = info(sound + #",{"index":1,"codec_type":"video","codec_name":"png","width":600,"height":600,"avg_frame_rate":"0/0","disposition":{"attached_pic":0}}"#)
    let film = info(#"{"index":0,"codec_type":"video","codec_name":"h264","width":1920,"height":1080,"avg_frame_rate":"24/1","disposition":{"attached_pic":0}},"# + sound)
    check(plain != nil && plain?.video == nil && plain?.hasCoverArt == false && plain?.hasPicture == false,
          "cover art: a sound file with no picture has no frame to take")
    check(covered?.video == nil && covered?.hasCoverArt == true && covered?.hasPicture == true
          && unflagged?.video == nil && unflagged?.hasCoverArt == true,
          "cover art: one with a cover, marked as one or not, has it to show")
    check(film?.video != nil && film?.hasCoverArt == false && film?.hasPicture == true, "cover art: a video is a video")
}

// MARK: Keyframe lists

private func keyframePruneTests() {
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent("driftcast-keyframe-prune-\(UUID().uuidString)", isDirectory: true)
    try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: folder) }
    let now = Date()
    func put(_ name: String, daysAgo: Double) {
        let file = folder.appendingPathComponent(name)
        try? Data("[0,2,4]".utf8).write(to: file)
        try? fm.setAttributes([.modificationDate: now.addingTimeInterval(-daysAgo * 86400)], ofItemAtPath: file.path)
    }
    func names() -> [String] { ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
    put("today.json", daysAgo: 0); put("lately.json", daysAgo: 10); put("a-while.json", daysAgo: 100)
    put("long-ago.json", daysAgo: 200); put("notes.txt", daysAgo: 900)
    let aged = KeyframeIndex.prune(folder, now: now)
    check(aged == 1 && names() == ["a-while.json", "lately.json", "notes.txt", "today.json"],
          "keyframe lists: one not read for \(Int(KeyframeIndex.keptUnread / 86400)) days goes, the rest and other files stay (\(names()))")
    let capped = KeyframeIndex.prune(folder, now: now, most: 2)
    check(capped == 1 && names() == ["lately.json", "notes.txt", "today.json"],
          "keyframe lists: beyond the most kept, the ones read longest ago go (\(names()))")
    check(KeyframeIndex.prune(folder, now: now) == 0 && KeyframeIndex.prune(folder.appendingPathComponent("no such folder"), now: now) == 0,
          "keyframe lists: nothing to take out is nothing done")
}

// MARK: A canceled tool that doesn't stop

private func stubbornToolTests() {
    // A shell that ignores the polite signal, as ffmpeg does while it waits on a disk that
    // stopped answering. With no time limit its caller waited for good.
    let mark = "driftcast-stubborn-\(UUID().uuidString)"
    let script = "trap '' TERM; : \(mark); i=0; while [ $i -lt 300 ]; do /bin/sleep 0.1; i=$((i+1)); done"
    let stubborn = Task { try await FFmpeg.run(URL(fileURLWithPath: "/bin/sh"), ["-c", script]) }
    spin(0.6)
    func alive() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-f", mark]
        p.standardOutput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
    let wasRunning = alive()
    let began = Date()
    stubborn.cancel()
    let ended = await_ { try await stubborn.value }
    let took = Date().timeIntervalSince(began)
    var canceled = false
    if case .failure(let error) = ended { canceled = error is CancellationError }
    spin(1.5) { !alive() }
    check(wasRunning && canceled && took < FFmpeg.cancelGrace + 3 && !alive(),
          "tools: a canceled tool that ignores the signal is answered as canceled within seconds and killed (\(String(format: "%.1f", took)) s)")
}
