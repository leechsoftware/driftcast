import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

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
    /// the player asking, for the video starting. `exact` decodes up to the frame at `time`
    /// itself rather than taking the keyframe before it, which in a video with few keyframes
    /// can be seconds earlier: the black first frame of a screen recording, say.
    ///
    /// Frames are remembered by two-second stretches, which is close enough for a preview
    /// under the pointer. `ownPlace` remembers this one by its own hundredth of a second: the
    /// poster's three tries of a clip a few seconds long fell in one stretch, the second and
    /// third were answered with the first's black frame, and the clip was put down as having
    /// no picture at all.
    func frame(_ url: URL, at time: Double, width: Int = 320, forPlayback: Bool = false, exact: Bool = false,
               ownPlace: Bool = false) async -> Data? {
        let place = ownPlace ? "\(Int((time * 100).rounded()))c" : "\(Int(time / 2))"
        let key = "\(url.path)#\(place)#\(width)" + (exact ? "#exact" : "")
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
            let seek = exact ? ["-ss", position] : ["-noaccurate_seek", "-skip_frame", "nokey", "-ss", position]
            data = try await FFmpeg.run(exe, common + seek + rest, timeout: Self.grabTimeout)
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

    /// A poster frame about 10% in, cached on disk keyed by path, modification date and width
    /// (320 for the list; the details panel asks for a larger one). Not isolated: reading the
    /// file's date can block on a disk that stopped answering, and that must not hold up grabs
    /// from other files.
    ///
    /// Never a black frame (2026-12-05: the user's screen recordings showed black in the list
    /// and the details panel). Nil when the video has nothing else to show; that is kept on disk
    /// as an empty file, so it isn't looked for again.
    nonisolated func poster(for url: URL, duration: Double, width: Int = 320, forPlayback: Bool = false) async -> Data? {
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        let digest = SHA256.hash(data: Data("\(url.path)|\(mtime)".utf8)).map { String(format: "%02x", $0) }.joined()
        let file = Self.posterDirectory.appendingPathComponent(String(digest.prefix(32)) + (width == 320 ? "" : "-\(width)") + ".jpg")
        if let d = try? Data(contentsOf: file) {
            if d.isEmpty { return nil }
            // One kept before black frames were passed over is taken again.
            if !Self.isBlank(d) { return d }
        }
        let (found, onlyBlank) = await shownFrame(url, duration: duration, width: width, forPlayback: forPlayback)
        // All at once or not at all: a write cut short (a full disk) could leave an empty file,
        // which says "nothing to show" for good.
        if let found {
            try? found.write(to: file, options: .atomic)
        } else if onlyBlank {
            try? Data().write(to: file, options: .atomic)
        }
        return found
    }

    /// The first frame worth showing, from about 10% in, then 30% and 50%. At each place the
    /// quick grab (the keyframe before it) comes first; when that is black, the frame at the
    /// place itself. `onlyBlank` says every frame tried was black, as opposed to a grab that
    /// failed (a disk that stopped answering), which isn't remembered.
    private nonisolated func shownFrame(_ url: URL, duration: Double, width: Int, forPlayback: Bool) async -> (frame: Data?, onlyBlank: Bool) {
        let places = duration > 0 ? [min(duration * 0.1, 300), duration * 0.3, duration * 0.5] : [5]
        for t in places {
            guard let quick = await frame(url, at: t, width: width, forPlayback: forPlayback, ownPlace: true) else { return (nil, false) }
            if !Self.isBlank(quick) { return (quick, false) }
            guard let exact = await frame(url, at: t, width: width, forPlayback: forPlayback, exact: true, ownPlace: true) else { return (nil, false) }
            if !Self.isBlank(exact) { return (exact, false) }
            if Task.isCancelled { return (nil, false) }
        }
        return (nil, true)
    }

    /// A frame with nothing to see: black, or a fade as near to it as makes no difference (no
    /// pixel brighter than about a tenth). Read from a copy 64 pixels wide.
    nonisolated static func isBlank(_ jpeg: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width > 0 else { return false }
        let width = 64, height = max(1, image.height * 64 / image.width)
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn && (pixels.max() ?? 0) <= 26
    }
}
