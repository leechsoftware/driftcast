import Darwin
import Foundation
import os
import SystemConfiguration

/// Serves the active stream sessions over HTTP so Chromecast / Apple TV can fetch them.
///
/// Paths (each session has a random id, so nothing else on disk is reachable):
///   /s/<id>/media.<ext>   original file, byte ranges (direct play)
///   /s/<id>/master.m3u8   HLS master with an optional subtitle rendition (AVPlayer / AirPlay)
///   /s/<id>/cast.m3u8     HLS master with CODECS and RESOLUTION attributes (Chromecast)
///   /s/<id>/poster.jpg    artwork for the Chromecast's loading and pause screens
///   /s/<id>/stream.m3u8   complete VOD media playlist (built before conversion starts)
///   /s/<id>/init.mp4, seg00000.m4s ...   produced on demand, see StreamSession
///   /s/<id>/intro-init.mp4, intro-0.m4s   the title card clip (this Mac / AirPlay)
///   /s/<id>/subs.vtt      whole subtitle file (Chromecast text track)
///   /s/<id>/subs.m3u8, subs-N.vtt   segmented subtitles (AVPlayer)
final class MediaServer: @unchecked Sendable {
    static let shared = MediaServer()

    private let http = HTTPServer()
    private let lock = NSLock()
    private var sessions: [String: StreamSession] = [:]
    private var _lastDeviceRequest: Date?
    private var ownAddresses: Set<String> = []
    private var ownAddressesRead = Date.distantPast

    /// When a TV or Chromecast (anything but this Mac) last fetched part of a stream. AVPlayer
    /// on this Mac also uses the server, so requests from our own addresses don't count.
    var lastDeviceRequest: Date? {
        lock.lock(); defer { lock.unlock() }
        return _lastDeviceRequest
    }

    private func noteRequest(from remote: String) {
        guard !remote.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        if Date().timeIntervalSince(ownAddressesRead) > 30 {
            ownAddresses = NetworkUtil.localAddresses()
            ownAddressesRead = Date()
        }
        if !ownAddresses.contains(remote) { _lastDeviceRequest = Date() }
    }

    func start() {
        http.handler = { [weak self] req in
            guard let self else { return .notFound }
            return await self.respond(req)
        }
        // Only this Mac and the networks it is on (since 1.1.7 build 24). A stream's address
        // has a random id nobody outside can guess, but the port answered anyone who could
        // reach it: on a Mac with an address of its own on the internet, that was anyone.
        http.admits = { address in
            let local = NetworkUtil.isLocal(address, subnets: NetworkUtil.subnets())
            if !local { MediaServer.noteRefusal(of: address) }
            return local
        }
        http.start()
    }

    /// The first caller turned away in a run goes in the error log, so that a network the
    /// rule is wrong about (a TV reached through a router) says so somewhere.
    private static let refusalLock = NSLock()
    nonisolated(unsafe) private static var refusalLogged = false
    private static func noteRefusal(of address: String) {
        refusalLock.lock()
        let first = !refusalLogged
        refusalLogged = true
        refusalLock.unlock()
        if first {
            ErrorLog.record("Server", "A connection from \(address.isEmpty ? "an unknown address" : address) was turned away: it isn't on a network this Mac is on.")
        }
    }

    func register(_ session: StreamSession) {
        lock.lock(); sessions[session.id] = session; lock.unlock()
    }

    func unregister(_ session: StreamSession) {
        lock.lock(); sessions[session.id] = nil; lock.unlock()
    }

    /// Stops and forgets every stream but `keep`. At quit this is what ends the ffmpeg of a
    /// stream still starting, which the player doesn't hold yet: one frozen by pacing would
    /// otherwise stay until the Mac restarted, its folder gone and with it the way to find it.
    func stopAll(except keep: StreamSession? = nil) {
        lock.lock()
        let ending = sessions.values.filter { $0 !== keep }
        for s in ending { sessions[s.id] = nil }
        lock.unlock()
        ending.forEach { $0.stop() }
    }

    private func session(_ id: String) -> StreamSession? {
        lock.lock(); defer { lock.unlock() }
        return sessions[id]
    }

    /// The server has no port: it couldn't start, or stopped and hasn't come back yet.
    struct Unavailable: LocalizedError {
        var errorDescription: String? {
            "Driftcast's video server isn't running, so there is nothing for the screen to play. Try again in a moment, or quit and reopen Driftcast."
        }
    }

    /// The address a device fetches `path` from, on the port actually being listened on.
    /// Throws rather than hand out port 0 when the server is down (2026-12-04): a Chromecast
    /// given such a URL waited on nothing, and the failure said nothing of why.
    func url(path: String, host: String) async throws -> URL {
        let port = await http.waitForPort()
        guard port != 0, let url = URL(string: "http://\(host):\(port)\(path)") else { throw Unavailable() }
        return url
    }

    static func contentType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "webm": return "video/webm"
        case "mkv": return "video/x-matroska"
        case "m3u8": return "application/vnd.apple.mpegurl"
        case "m4s": return "video/iso.segment"
        case "vtt": return "text/vtt; charset=utf-8"
        default: return "application/octet-stream"
        }
    }

    /// Every request a device makes is logged (Console: subsystem com.leechsoftware.driftcast),
    /// which is the only way to see what a TV asked for when it shows nothing.
    private static let log = Logger(subsystem: "com.leechsoftware.driftcast", category: "server")

    private func respond(_ req: HTTPRequest) async -> HTTPResponse {
        let started = Date()
        noteRequest(from: req.remote)
        let resp = await route(req)
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        let agent = req.headers["user-agent"] ?? "-"
        let range = req.headers["range"] ?? "-"
        Self.log.info("\(req.method, privacy: .public) \(req.path, privacy: .public) -> \(resp.status) in \(ms) ms, range \(range, privacy: .public), from \(req.remote, privacy: .public), agent \(agent, privacy: .public)")
        return resp
    }

    private func route(_ req: HTTPRequest) async -> HTTPResponse {
        if req.method == "OPTIONS" { return HTTPResponse(status: 204) }
        guard req.method == "GET" || req.method == "HEAD" else { return .notFound }
        let comps = req.path.split(separator: "/").map(String.init)
        guard comps.count == 3, comps[0] == "s", let session = session(comps[1]) else { return .notFound }
        let name = comps[2]
        guard !name.contains(".."), !name.contains("\\") else { return .notFound }

        if name.hasPrefix("media.") {
            return .file(session.source, type: Self.contentType(forExtension: session.source.pathExtension))
        }
        switch name {
        case "master.m3u8":
            return .text(session.masterPlaylist(), type: Self.contentType(forExtension: "m3u8"))
        case "cast.m3u8":
            guard let text = session.castPlaylist() else { return .notFound }
            return .text(text, type: Self.contentType(forExtension: "m3u8"))
        case "poster.jpg":
            guard let data = session.poster else { return .notFound }
            return HTTPResponse(status: 200, headers: ["Content-Type": "image/jpeg"], body: .data(data))
        case "intro-init.mp4":
            guard let data = session.introInit() else { return .notFound }
            return HTTPResponse(status: 200, headers: ["Content-Type": "video/mp4"], body: .data(data))
        case "intro-0.m4s":
            guard let data = session.introSegment() else { return .notFound }
            return HTTPResponse(status: 200, headers: ["Content-Type": Self.contentType(forExtension: "m4s")], body: .data(data))
        case "stream.m3u8":
            guard let text = session.mediaPlaylist() else { return .notFound }
            return .text(text, type: Self.contentType(forExtension: "m3u8"))
        case "init.mp4":
            guard let data = session.initSegment() else { return HTTPResponse(status: 503) }
            return HTTPResponse(status: 200, headers: ["Content-Type": "video/mp4"], body: .data(data))
        case "subs.vtt":
            return .text(session.subtitleDocument(), type: Self.contentType(forExtension: "vtt"))
        case "subs.m3u8":
            return .text(session.subtitlePlaylist(), type: Self.contentType(forExtension: "m3u8"))
        case "subs-card.vtt":
            return .text(session.subtitleCard(), type: Self.contentType(forExtension: "vtt"))
        default:
            break
        }
        if name.hasPrefix("subs-"), name.hasSuffix(".vtt"), let n = Int(name.dropFirst(5).dropLast(4)) {
            return .text(session.subtitleSegment(n), type: Self.contentType(forExtension: "vtt"))
        }

        // Media segment: produced (and rebased onto the stream timeline) on demand.
        if name.hasPrefix("seg"), name.hasSuffix(".m4s"), let n = Int(name.dropFirst(3).dropLast(4)) {
            do {
                let data = try await session.segment(n)
                return HTTPResponse(status: 200, headers: ["Content-Type": Self.contentType(forExtension: "m4s")], body: .data(data))
            } catch {
                session.logFailure(segment: n, error: error)
                return HTTPResponse(status: 503, headers: ["Content-Type": "text/plain"], body: .data(Data(error.localizedDescription.utf8)))
            }
        }
        return .notFound
    }
}

enum NetworkUtil {
    /// A network this Mac is on: an interface's address and its mask, 4 or 16 bytes each.
    struct Subnet: Equatable, Sendable {
        var address: [UInt8]
        var mask: [UInt8]
    }

    /// The network of every interface that is up, tunnels included (theirs hold only the
    /// other end).
    static func subnets() -> [Subnet] {
        var result: [Subnet] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard Int32(ptr.pointee.ifa_flags) & IFF_UP != 0, let addr = ptr.pointee.ifa_addr, let mask = ptr.pointee.ifa_netmask,
                  let a = bytes(of: addr), let m = bytes(of: mask, family: Int32(addr.pointee.sa_family)), a.count == m.count else { continue }
            result.append(Subnet(address: a, mask: m))
        }
        return result
    }

    /// The address in a socket address, as bytes. A netmask's own family field isn't always
    /// filled in, so the address's is given for it.
    private static func bytes(of sa: UnsafeMutablePointer<sockaddr>, family: Int32? = nil) -> [UInt8]? {
        switch family ?? Int32(sa.pointee.sa_family) {
        case AF_INET:
            return sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin_addr) { Array($0) } }
        case AF_INET6:
            return sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) } }
        default:
            return nil
        }
    }

    /// An address written out ("192.168.1.20", "fe80::1"), as bytes; nil when it isn't one.
    static func bytes(ofAddress text: String) -> [UInt8]? {
        var v4 = in_addr()
        if inet_pton(AF_INET, text, &v4) == 1 { return withUnsafeBytes(of: v4) { Array($0) } }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, text, &v6) == 1 { return withUnsafeBytes(of: v6) { Array($0) } }
        return nil
    }

    /// Whether `address` is this Mac, or on a network it is on: the ranges kept for home and
    /// office networks (10, 172.16 to 172.31, 192.168, link-local, and IPv6's fe80 and fc00),
    /// the range carriers and private networks between machines share (100.64 to 100.127),
    /// or the network of one of this Mac's interfaces, which covers an office that gives its
    /// machines addresses from the internet's own ranges. What can't be read as an address
    /// isn't local.
    static func isLocal(_ address: String, subnets: [Subnet]) -> Bool {
        guard let a = bytes(ofAddress: address) else { return false }
        if a.count == 4 {
            if a[0] == 127 || a[0] == 10 || (a[0] == 172 && (16...31).contains(a[1])) || (a[0] == 192 && a[1] == 168)
                || (a[0] == 169 && a[1] == 254) || (a[0] == 100 && (64...127).contains(a[1])) { return true }
        } else {
            if a.dropLast().allSatisfy({ $0 == 0 }) && a.last == 1 { return true }   // ::1
            if a[0] == 0xFE && a[1] & 0xC0 == 0x80 { return true }                     // fe80::/10
            if a[0] & 0xFE == 0xFC { return true }                                     // fc00::/7
        }
        return subnets.contains { net in
            // A mask that covers next to nothing (a default route) would let everyone in.
            let bits = net.mask.reduce(0) { $0 + $1.nonzeroBitCount }
            guard net.address.count == a.count, bits >= (a.count == 4 ? 8 : 16) else { return false }
            return zip(zip(a, net.address), net.mask).allSatisfy { $0.0 & $1 == $0.1 & $1 }
        }
    }

    /// Every address this Mac answers to, loopback included, as plain text.
    static func localAddresses() -> Set<String> {
        var result: Set<String> = ["127.0.0.1", "::1"]
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let addr = ptr.pointee.ifa_addr else { continue }
            let family = Int32(addr.pointee.sa_family)
            guard family == AF_INET || family == AF_INET6 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            var ip = String(cString: host)
            if let scope = ip.firstIndex(of: "%") { ip = String(ip[..<scope]) }
            result.insert(ip)
        }
        return result
    }

    /// The interface macOS routes through by default ("en0"), from the system configuration
    /// store, which follows the service order in Network Settings.
    static func primaryInterfaceName() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "Driftcast" as CFString, nil, nil),
              let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any] else { return nil }
        return global["PrimaryInterface"] as? String
    }

    /// Interfaces that reach other networks rather than the home network: VPNs and the like.
    static func isTunnel(_ name: String) -> Bool {
        ["utun", "ipsec", "ppp", "gif", "stf", "tap", "tun", "awdl", "llw", "bridge", "vmnet", "vnic"].contains { name.hasPrefix($0) }
    }

    /// The Mac's LAN IPv4 address: the address of the primary interface when it is a real
    /// network link, else the first live Wi-Fi / Ethernet (en*) address, never a VPN tunnel
    /// unless nothing else is up. A TV or Chromecast fetches the video from this address, so
    /// an unplugged Ethernet port or a VPN picked here would leave the TV waiting forever.
    static func primaryIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var candidates: [(name: String, ip: String)] = []
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            // RUNNING tells an unplugged Ethernet port (still UP) from one that carries traffic.
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0,
                  let addr = ptr.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            if ip.hasPrefix("169.254.") { continue }
            candidates.append((String(cString: ptr.pointee.ifa_name), ip))
        }
        if let primary = primaryInterfaceName(), !isTunnel(primary), let match = candidates.first(where: { $0.name == primary }) {
            return match.ip
        }
        return candidates.first { $0.name.hasPrefix("en") }?.ip
            ?? candidates.first { !isTunnel($0.name) }?.ip
            ?? candidates.first?.ip
    }
}
