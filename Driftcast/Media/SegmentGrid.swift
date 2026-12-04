import CryptoKit
import Foundation

/// Where every HLS segment starts, decided before conversion begins so the whole playlist can
/// be handed to the device up front.
///
/// Converted video: a fixed 4-second grid (ffmpeg forces a keyframe at each multiple of 4).
/// Copied video: one segment per source keyframe, which is exactly where ffmpeg's HLS muxer
/// splits when `hls_time` is 0. Audio-only streams use the fixed grid.
struct SegmentGrid: Sendable {
    static let fixedLength = 4.0

    var starts: [Double]
    var duration: Double

    var count: Int { starts.count }

    func start(of i: Int) -> Double { starts[i] }

    func duration(of i: Int) -> Double {
        let end = i + 1 < count ? starts[i + 1] : duration
        return max(0.001, end - starts[i])
    }

    /// Segment that contains `time`.
    func index(at time: Double) -> Int {
        var lo = 0, hi = count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= time { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// Segment whose start is nearest `time` (used to see where a restarted job landed).
    func nearestIndex(to time: Double) -> Int {
        let i = index(at: time)
        if i + 1 < count, abs(starts[i + 1] - time) < abs(starts[i] - time) { return i + 1 }
        return i
    }

    var targetDuration: Int {
        max(1, Int(((0..<count).map { duration(of: $0) }.max() ?? Self.fixedLength).rounded(.up)))
    }

    static func fixed(duration: Double) -> SegmentGrid {
        let n = max(1, Int((duration / fixedLength).rounded(.up)))
        return SegmentGrid(starts: (0..<n).map { Double($0) * fixedLength }, duration: duration)
    }

    static func keyframes(_ times: [Double], duration: Double) -> SegmentGrid {
        var starts = times.sorted()
        // A length of 0 (unknown) would leave no segment at all, and every caller reads the first.
        if duration > 0 { starts = starts.filter { $0 < duration } }
        // The first segment runs from the start of the film. A recording that begins part-way
        // through a group of pictures has its first keyframe later; ffmpeg drops the frames before
        // it, which can't be decoded, and its first file runs on to the second keyframe. A segment
        // of its own before that keyframe would be one no file holds, so playing from the start
        // waited two minutes for it and failed.
        if starts.isEmpty { starts = [0] } else if starts[0] > 0.5 { starts[0] = 0 }
        return SegmentGrid(starts: starts, duration: duration)
    }
}

/// Reads keyframe times with ffprobe (packets only, no decoding) and caches them.
///
/// A scan under way is shared by every load of the same file, the way `MediaProbe` shares
/// probes (2026-12-04). It reads the whole file, which takes minutes for a large one on a
/// network disk, and a seek or a change of track while it ran ("Indexing keyframes…") ended it
/// and started it again from the beginning.
actor KeyframeIndex {
    static let shared = KeyframeIndex()
    private var memory: [String: [Double]] = [:]

    /// A scan, how many loads are waiting for it, and how many have given up on it.
    private struct Scan {
        let serial: Int
        let task: Task<[Double], Error>
        var waiters = 0
        var departures = 0
    }
    private var scans: [String: Scan] = [:]
    private var serial = 0

    /// How long a scan no load waits for any more is kept going: the load given up was usually
    /// replaced by one for the same file (a seek, a change of track), which comes for the scan
    /// within a second or two. One left for good (another video played) is then ended, rather
    /// than reading the rest of a large file from a disk the next video may be on.
    static let abandonedScanGrace = 15.0

    private static var directory: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Driftcast/Keyframes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// The file one version of a video's keyframes are kept in, by its path, its date (a file
    /// replaced under the same name is read again) and the stream.
    nonisolated static func cacheFile(for url: URL, streamIndex: Int) -> URL {
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        let key = SHA256.hash(data: Data("\(url.path)|\(mtime)|\(streamIndex)".utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(String(key.prefix(32)) + ".json")
    }

    /// Not isolated: reading the file's date can block on a slow disk, and that must not hold
    /// up the keyframes of other files.
    nonisolated func keyframes(for url: URL, streamIndex: Int) async throws -> [Double] {
        try await keyframes(url, streamIndex: streamIndex, file: Self.cacheFile(for: url, streamIndex: streamIndex))
    }

    private func keyframes(_ url: URL, streamIndex: Int, file: URL) async throws -> [Double] {
        let key = file.lastPathComponent
        if let m = memory[key] { return m }
        if scans[key] == nil {
            if let data = try? Data(contentsOf: file), let cached = try? JSONDecoder().decode([Double].self, from: data) {
                memory[key] = cached
                return cached
            }
            guard let exe = FFmpeg.ffprobe else { throw FFmpegError.notFound }
            serial += 1
            scans[key] = Scan(serial: serial, task: Task { try await Self.scan(exe, url, streamIndex: streamIndex, saveTo: file) })
        }
        scans[key]?.waiters += 1
        guard let scan = scans[key] else { throw CancellationError() }
        do {
            // A load given up stops waiting for the scan; the scan itself goes on for the next.
            let times = try await withTaskCancellationHandler {
                try await scan.task.value
            } onCancel: {
                Task { await self.leave(key, serial: scan.serial) }
            }
            memory[key] = times
            if scans[key]?.serial == scan.serial { scans[key] = nil }
            return times
        } catch {
            // Failed or ended: the next load reads the file afresh.
            if scans[key]?.serial == scan.serial { scans[key] = nil }
            throw error
        }
    }

    /// A load waiting for the scan was given up. The scan is ended once no load has come for it
    /// within `abandonedScanGrace` of the last one leaving.
    private func leave(_ key: String, serial: Int) async {
        guard var scan = scans[key], scan.serial == serial else { return }
        scan.waiters -= 1
        scan.departures += 1
        scans[key] = scan
        guard scan.waiters <= 0 else { return }
        let departure = scan.departures
        try? await Task.sleep(nanoseconds: UInt64(Self.abandonedScanGrace * 1_000_000_000))
        guard let now = scans[key], now.serial == serial, now.waiters <= 0, now.departures == departure else { return }
        scans[key] = nil
        now.task.cancel()
    }

    private static func scan(_ exe: URL, _ url: URL, streamIndex: Int, saveTo file: URL) async throws -> [Double] {
        let data = try await FFmpeg.run(exe, ["-v", "error", "-select_streams", "\(streamIndex)", "-show_entries",
                                             "packet=pts_time,dts_time,flags", "-of", "csv=p=0", url.path])
        var times: [Double] = []
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count >= 3, f[2].contains("K") else { continue }
            if let t = Double(f[0]) ?? Double(f[1]) { times.append(t) }
        }
        times.sort()
        if let out = try? JSONEncoder().encode(times) { try? out.write(to: file) }
        return times
    }
}
