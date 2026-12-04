import CryptoKit
import Foundation

/// Grabs single frames with ffmpeg: posters for playlist rows and previews while scrubbing.
/// Works for every container ffmpeg reads (AVFoundation can't open MKV, AVI, ...).
actor Thumbnailer {
    static let shared = Thumbnailer()

    /// Longest one grab may take (2026-12-04). A frame takes well under a second even from a
    /// network disk; a grab from a disk that stopped answering held one of the three places for
    /// good, and three of them held up every grab after, the poster a video start waited for
    /// included.
    static let grabTimeout = 15.0

    private var memory: [String: Data] = [:]
    private var order: [String] = []
    private let limiter = AsyncLimiter(3)
    /// The player's own grabs (the poster of the video starting), which don't wait behind the
    /// playlist's posters and previews.
    private let playbackLimiter = AsyncLimiter(1)

    private static var posterDirectory: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Driftcast/Posters", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// JPEG data for the frame nearest `time`, scaled to `width` pixels wide. `forPlayback` is
    /// the player asking, for the video starting.
    func frame(_ url: URL, at time: Double, width: Int = 320, forPlayback: Bool = false) async -> Data? {
        let key = "\(url.path)#\(Int(time / 2))#\(width)"
        if let d = memory[key] { return d }
        guard let exe = FFmpeg.ffmpeg else { return nil }
        let limiter = forPlayback ? playbackLimiter : self.limiter
        await limiter.acquire()
        let position = String(format: "%.2f", max(0, time))
        let rest = ["-i", url.path, "-frames:v", "1", "-an", "-sn", "-vf", "scale=\(width):-2",
                    "-f", "image2pipe", "-c:v", "mjpeg", "-q:v", "5", "pipe:1"]
        let common = ["-hide_banner", "-nostdin", "-loglevel", "error"]
        // The nearest keyframe is close enough for a thumbnail and needs one decoded frame, not
        // the hundred or so back to it, which matters a great deal for 4K HEVC on an older Mac.
        var data: Data?
        var timedOut = false
        do {
            data = try await FFmpeg.run(exe, common + ["-noaccurate_seek", "-skip_frame", "nokey", "-ss", position] + rest,
                                        timeout: Self.grabTimeout)
        } catch is FFmpeg.TimedOut {
            timedOut = true
        } catch {}
        // Close to the end of a file there may be no keyframe left to land on. Not after a grab
        // that ran out of time: the disk isn't answering, and a second one would wait as long.
        if data?.isEmpty != false, !timedOut, !Task.isCancelled {
            data = try? await FFmpeg.run(exe, common + ["-ss", position] + rest, timeout: Self.grabTimeout)
        }
        await limiter.release()
        guard let data, !data.isEmpty else { return nil }
        memory[key] = data
        order.append(key)
        if order.count > 300 { memory[order.removeFirst()] = nil }
        return data
    }

    /// A poster frame about 10% in, cached on disk keyed by path and modification date. Not
    /// isolated: reading the file's date can block on a disk that stopped answering, and that
    /// must not hold up grabs from other files.
    nonisolated func poster(for url: URL, duration: Double, forPlayback: Bool = false) async -> Data? {
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        let digest = SHA256.hash(data: Data("\(url.path)|\(mtime)".utf8)).map { String(format: "%02x", $0) }.joined()
        let file = Self.posterDirectory.appendingPathComponent(String(digest.prefix(32)) + ".jpg")
        if let d = try? Data(contentsOf: file) { return d }
        let t = duration > 0 ? min(duration * 0.1, 300) : 5
        guard let d = await frame(url, at: t, width: 320, forPlayback: forPlayback) else { return nil }
        try? d.write(to: file)
        return d
    }
}
