import Foundation
import Network
import os

struct HTTPRequest: Sendable {
    var method: String
    var path: String
    var headers: [String: String]
    /// Address of the device that made the request ("" when unknown).
    var remote = ""

    static func parse(_ head: Data) -> HTTPRequest? {
        guard let text = String(data: head, encoding: .utf8) ?? String(data: head, encoding: .isoLatin1) else { return nil }
        let lines = text.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        var path = String(parts[1])
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
        path = path.removingPercentEncoding ?? path
        var req = HTTPRequest(method: String(parts[0]).uppercased(), path: path, headers: headers)
        if parts.count >= 3, parts[2] == "HTTP/1.0", headers["connection"]?.lowercased() != "keep-alive" {
            req.headers["connection"] = "close"
        }
        return req
    }
}

struct HTTPResponse: Sendable {
    enum Body: Sendable {
        case none
        case data(Data)
        case file(URL)
    }

    var status: Int
    var headers: [String: String] = [:]
    var body: Body = .none

    static let notFound = HTTPResponse(status: 404, headers: ["Content-Type": "text/plain"], body: .data(Data("Not found".utf8)))

    static func text(_ s: String, type: String, status: Int = 200) -> HTTPResponse {
        HTTPResponse(status: status, headers: ["Content-Type": type, "Cache-Control": "no-cache"], body: .data(Data(s.utf8)))
    }

    static func file(_ url: URL, type: String) -> HTTPResponse {
        HTTPResponse(status: 200, headers: ["Content-Type": type], body: .file(url))
    }
}

/// Minimal HTTP/1.1 server on Network.framework: GET/HEAD/OPTIONS, byte ranges, keep-alive, CORS.
///
/// Connections are bounded (2026-12-04). Before, one was never closed by the server: a
/// Chromecast unplugged mid-film left its kept-alive connections open for good, and any device
/// on the network could open hundreds, using up the files this process may have open (about
/// 256), after which Driftcast couldn't read a segment, start ffmpeg or save the library. Now a
/// device has `Limits.headerSeconds` to send a request's headers, a kept-alive connection is
/// closed after `Limits.idleSeconds` without one, and beyond `Limits.connections` the
/// connection that has waited longest for a request makes way. A response being sent is never
/// cut off while it is moving; only one that makes no progress at all for `stallSeconds`.
final class HTTPServer: @unchecked Sendable {
    typealias Handler = @Sendable (HTTPRequest) async -> HTTPResponse

    struct Limits: Sendable {
        /// Open connections at once. A Chromecast or AVPlayer uses a handful.
        var connections = 64
        /// For a request's headers to arrive, from the connection opening or the request's first byte.
        var headerSeconds: Double = 15
        /// Between requests on a kept-alive connection.
        var idleSeconds: Double = 60
        /// For a part of a response to be taken by the network: the device has stopped reading
        /// (unplugged mid-segment). Half an hour, not nginx's 60 s: a player holding a paused
        /// file stops reading too, and a pause of a few minutes shouldn't cost it its connection
        /// (2026-12-04). Past it, players ask again with a Range when they want the rest.
        var stallSeconds: Double = 1800
    }

    var handler: Handler?
    /// Who may connect, by address: nil admits everyone. `MediaServer` admits only this Mac
    /// and the networks it is on (since 1.1.7 build 24).
    var admits: (@Sendable (String) -> Bool)?
    let limits: Limits
    private let preferredPort: UInt16
    private let queue = DispatchQueue(label: "driftcast.http.listener")
    private let lock = NSLock()
    private var _port: UInt16 = 0
    static let preferredPort: UInt16 = 48_100
    private static let log = Logger(subsystem: "com.leechsoftware.driftcast", category: "server")

    // On `queue`:
    private var listener: NWListener?
    /// Counts listeners started, so that the late news of one replaced since is ignored.
    private var generation = 0
    /// The port the last listener that was running had, tried first when it has to be remade.
    private var lastPort: NWEndpoint.Port?
    private var retryDelay: Double = 1
    private var failuresLogged = 0

    // Under `lock`:
    private var connections: [HTTPConnection] = []

    init(preferredPort: UInt16 = HTTPServer.preferredPort, limits: Limits = Limits()) {
        self.preferredPort = preferredPort
        self.limits = limits
    }

    /// The port being listened on; 0 while there is none (not started yet, or stopped and
    /// being remade).
    var port: UInt16 {
        lock.lock(); defer { lock.unlock() }
        return _port
    }

    private func setPort(_ value: UInt16) {
        lock.lock(); _port = value; lock.unlock()
    }

    func start() {
        queue.async { self.listen(on: NWEndpoint.Port(rawValue: self.preferredPort) ?? .any) }
    }

    /// On `queue`.
    private func listen(on port: NWEndpoint.Port) {
        generation += 1
        let gen = generation
        listener?.cancel()
        listener = nil
        setPort(0)
        // No allowLocalEndpointReuse (2026-12-04): with it a second copy of Driftcast (a test
        // copy opened with -AllowSecondCopy, or another person logged in on this Mac) could
        // bind 48100 as well and be handed connections meant for the first. Refused the port
        // now, it takes one the system picks, and its URLs carry that one.
        let l: NWListener
        do {
            l = try NWListener(using: .tcp, on: port)
        } catch {
            listenerFailed(gen, on: port, wasReady: false, error)
            return
        }
        l.newConnectionHandler = { [weak self] conn in
            guard let self else { conn.cancel(); return }
            self.accept(conn)
        }
        l.stateUpdateHandler = { [weak self, weak l] state in
            guard let self, gen == self.generation else { return }
            switch state {
            case .ready:
                self.lastPort = l?.port
                self.setPort(l?.port?.rawValue ?? 0)
                self.retryDelay = 1
                self.failuresLogged = 0
            case .waiting(let error):
                // The port is taken: the same as failing. Waiting for any other reason (no
                // network yet) ends in ready by itself.
                if case .posix(let code) = error, code == .EADDRINUSE {
                    self.listenerFailed(gen, on: port, wasReady: false, error)
                }
            case .failed(let error):
                self.listenerFailed(gen, on: port, wasReady: self.port != 0, error)
            default:
                break
            }
        }
        listener = l
        l.start(queue: queue)
    }

    /// The listener couldn't start, or stopped after it was running. Until 2026-12-04 the old
    /// port was kept and nothing was tried again, so a Chromecast was then handed a URL that
    /// nothing answered. Now the port reads 0 (`MediaServer.url` then fails with a reason)
    /// and the listener is made again: at once on a port the system picks if the one asked
    /// for is taken, otherwise after a short wait, on the port it had, so that URLs already
    /// handed out work again.
    private func listenerFailed(_ gen: Int, on port: NWEndpoint.Port, wasReady: Bool, _ error: Error) {
        guard gen == generation else { return }
        generation += 1
        let next = generation
        listener?.cancel()
        listener = nil
        setPort(0)
        Self.log.error("listener on port \(port.rawValue) failed: \(ErrorLog.describe(error), privacy: .public)")
        if !wasReady, port != .any {
            listen(on: .any)
            return
        }
        // Said in the error log, a few times in a row at most: a TV that can't reach this Mac
        // may be explained by it.
        if failuresLogged < 3 {
            failuresLogged += 1
            ErrorLog.record("Video server", "port \(port.rawValue), restarting", error: error)
        }
        let again = wasReady ? (lastPort ?? port) : (NWEndpoint.Port(rawValue: preferredPort) ?? .any)
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 30)
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.generation == next else { return }
            self.listen(on: again)
        }
    }

    /// Waits up to `seconds` for a port; 0 if there is still none.
    func waitForPort(upTo seconds: Double = 5) async -> UInt16 {
        let end = Date().addingTimeInterval(seconds)
        while true {
            let p = port
            if p != 0 || Date() >= end { return p }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    /// An endpoint's IP without port, interface scope or IPv4-in-IPv6 prefix; "" when it has none.
    static func address(of endpoint: NWEndpoint) -> String {
        guard case .hostPort(let host, _) = endpoint else { return "" }
        var text = "\(host)"
        if let scope = text.firstIndex(of: "%") { text = String(text[..<scope]) }
        if text.lowercased().hasPrefix("::ffff:") { text = String(text.dropFirst(7)) }
        return text
    }

    // MARK: Connections

    /// On `queue`. Past the limit, the connection that has waited longest for a request (one
    /// idle between requests, or one that never sent any) is closed to make room; if every
    /// one is answering a request, the new one is turned away.
    private func accept(_ conn: NWConnection) {
        guard let handler else { conn.cancel(); return }
        if let admits, !admits(Self.address(of: conn.endpoint)) {
            Self.log.error("refused a connection from outside the local network")
            conn.start(queue: queue)
            conn.cancel()
            return
        }
        var evicted: HTTPConnection?
        lock.lock()
        if connections.count >= limits.connections {
            var oldest: (connection: HTTPConnection, since: Date)?
            for c in connections {
                if let since = c.waitingSince, oldest.map({ since < $0.since }) ?? true { oldest = (c, since) }
            }
            if let oldest {
                connections.removeAll { $0 === oldest.connection }
                evicted = oldest.connection
            }
        }
        let admitted = connections.count < limits.connections
        var fresh: HTTPConnection?
        if admitted {
            let c = HTTPConnection(connection: conn, handler: handler, limits: limits) { [weak self] gone in self?.forget(gone) }
            connections.append(c)
            fresh = c
        }
        lock.unlock()
        evicted?.closeSoon()
        if let fresh {
            fresh.start()
        } else {
            Self.log.error("refused a connection: \(self.limits.connections) are open and all busy")
            // Started only to be closed, so that the device hears at once that it was.
            conn.start(queue: queue)
            conn.cancel()
        }
    }

    private func forget(_ c: HTTPConnection) {
        lock.lock(); connections.removeAll { $0 === c }; lock.unlock()
    }

    /// How many connections are open (for the tests).
    var openConnections: Int {
        lock.lock(); defer { lock.unlock() }
        return connections.count
    }
}

private final class HTTPConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let handler: HTTPServer.Handler
    private let limits: HTTPServer.Limits
    private let onClose: @Sendable (HTTPConnection) -> Void
    private let queue: DispatchQueue
    private static let headerEnd = Data("\r\n\r\n".utf8)
    private static let chunkSize = 1 << 20
    private static let maxHead = 64 * 1024

    // On `queue`:
    private var buffer = Data()
    private var closed = false
    /// A request is being answered, from its headers being read to its response's last byte.
    private var busy = false
    /// Works out the current request's response. Canceled when the device hangs up first: the
    /// player gave up on it (a seek, a stop), and ffmpeg needn't go on making a segment for it.
    private var work: Task<Void, Never>?
    /// Set when the clock for a request's headers is running; later bytes don't restart it,
    /// or a device sending one byte at a time could hold the connection for ever.
    private var headerClock = false
    /// One timer per connection for whichever limit applies now (headers, idle, stalled send).
    private let timer: DispatchSourceTimer
    private var due: DispatchTime?

    // Under `waitingLock`, for the server choosing a connection to close.
    private let waitingLock = NSLock()
    private var _waitingSince: Date?
    /// Since when the connection has been waiting for a request; nil while one is answered.
    var waitingSince: Date? {
        waitingLock.lock(); defer { waitingLock.unlock() }
        return _waitingSince
    }

    init(connection: NWConnection, handler: @escaping HTTPServer.Handler, limits: HTTPServer.Limits,
         onClose: @escaping @Sendable (HTTPConnection) -> Void) {
        self.connection = connection
        self.handler = handler
        self.limits = limits
        self.onClose = onClose
        let queue = DispatchQueue(label: "driftcast.http.connection")
        self.queue = queue
        timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .distantFuture)
        timer.setEventHandler { [weak self] in self?.timeUp() }
        // A dispatch source released while suspended crashes: it runs from the start.
        timer.resume()
        _waitingSince = Date()
    }

    deinit { timer.cancel() }

    func start() {
        connection.stateUpdateHandler = { [self] state in
            switch state {
            case .failed, .cancelled:
                connection.stateUpdateHandler = nil
                close()
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.async { [self] in
            // A device that opens a connection sends its request straight away.
            arm(limits.headerSeconds)
            headerClock = true
            read()
        }
    }

    /// Ends the connection and the work for its request. On `queue`.
    private func close() {
        guard !closed else { return }
        closed = true
        disarm()
        work?.cancel()
        work = nil
        setWaiting(false)
        connection.cancel()
        onClose(self)
    }

    /// From the server, to make room for a new connection.
    func closeSoon() { queue.async { [self] in close() } }

    private func setWaiting(_ waiting: Bool) {
        waitingLock.lock()
        _waitingSince = waiting ? (_waitingSince ?? Date()) : nil
        waitingLock.unlock()
    }

    private func arm(_ seconds: Double) {
        let at = DispatchTime.now() + seconds
        due = at
        timer.schedule(deadline: at)
    }

    private func disarm() {
        due = nil
        timer.schedule(deadline: .distantFuture)
    }

    private func timeUp() {
        guard let due else { return }   // cleared since
        // A firing already on its way when the timer was set again waits for the new time.
        if DispatchTime.now() < due { timer.schedule(deadline: due); return }
        close()
    }

    /// The caller's IP without port, interface scope or IPv4-in-IPv6 prefix.
    private var remoteAddress: String { HTTPServer.address(of: connection.endpoint) }

    /// Keeps one receive waiting at all times, also while a request is answered (2026-12-04):
    /// that is how a device hanging up is noticed then, and its work canceled. Before, nothing
    /// was read while the handler ran, and a segment nobody wanted any more was made anyway.
    /// The end of the stream counts as hanging up, as nginx takes it: players never close
    /// their sending side and then wait for an answer.
    private func read() {
        guard !closed else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [self] data, _, complete, error in
            guard !closed else { return }
            if error != nil { close(); return }
            if let data, !data.isEmpty {
                let wasEmpty = buffer.isEmpty
                buffer.append(data)
                if buffer.count > Self.maxHead { close(); return }
                if !busy, wasEmpty, !headerClock {
                    arm(limits.headerSeconds)
                    headerClock = true
                }
            }
            if complete { close(); return }
            nextRequest()
            read()
        }
    }

    /// Starts on the next request once its headers are all in. On `queue`.
    private func nextRequest() {
        guard !closed, !busy, let r = buffer.range(of: Self.headerEnd) else { return }
        let head = buffer[..<r.lowerBound]
        buffer.removeSubrange(..<r.upperBound)
        guard var req = HTTPRequest.parse(Data(head)) else { close(); return }
        req.remote = remoteAddress
        busy = true
        headerClock = false
        setWaiting(false)
        // No limit while the response is worked out: a segment may take ffmpeg a while.
        disarm()
        let handler = self.handler
        work = Task { [self] in
            let resp = await handler(req)
            queue.async { [self] in
                work = nil
                guard !closed else { return }
                send(resp, for: req)
            }
        }
    }

    private static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 204: return "No Content"
        case 206: return "Partial Content"
        case 404: return "Not Found"
        case 416: return "Range Not Satisfiable"
        case 503: return "Service Unavailable"
        default: return "Error"
        }
    }

    private func send(_ response: HTTPResponse, for req: HTTPRequest) {
        let keepAlive = req.headers["connection"]?.lowercased() != "close"
        var status = response.status
        var headers = response.headers
        headers["Access-Control-Allow-Origin"] = "*"
        headers["Access-Control-Allow-Methods"] = "GET, HEAD, OPTIONS"
        headers["Access-Control-Allow-Headers"] = "Content-Type, Range, Accept-Encoding"
        headers["Access-Control-Expose-Headers"] = "Content-Length, Content-Range, Accept-Ranges"
        headers["Connection"] = keepAlive ? "keep-alive" : "close"
        headers["Server"] = "Driftcast"

        var fileRange: (url: URL, start: UInt64, length: UInt64)?
        var bodyData: Data?

        switch response.body {
        case .none:
            headers["Content-Length"] = "0"
        case .data(let d):
            // Players sometimes ask for part of an init segment or a playlist with a Range
            // header; honoring it is cheap and some refuse a 200 when they asked for a 206.
            // Only for a 200: a 503 or 404 sliced into a 206 told the player its segment had
            // arrived, made of the error's text, instead of a failure it could try again.
            let size = UInt64(d.count)
            headers["Accept-Ranges"] = "bytes"
            if status == 200, let range = req.headers["range"], let (s, e) = Self.parseRange(range, size: size) {
                if s >= size || e < s {
                    status = 416
                    headers["Content-Range"] = "bytes */\(size)"
                    headers["Content-Length"] = "0"
                } else {
                    status = 206
                    headers["Content-Range"] = "bytes \(s)-\(e)/\(size)"
                    let slice = d.subdata(in: Int(s)..<Int(e + 1))
                    headers["Content-Length"] = "\(slice.count)"
                    bodyData = slice
                }
            } else {
                headers["Content-Length"] = "\(d.count)"
                bodyData = d
            }
        case .file(let url):
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value ?? 0
            headers["Accept-Ranges"] = "bytes"
            if let range = req.headers["range"], let (s, e) = Self.parseRange(range, size: size) {
                if s >= size || e < s {
                    status = 416
                    headers["Content-Range"] = "bytes */\(size)"
                    headers["Content-Length"] = "0"
                } else {
                    status = 206
                    headers["Content-Range"] = "bytes \(s)-\(e)/\(size)"
                    headers["Content-Length"] = "\(e - s + 1)"
                    fileRange = (url, s, e - s + 1)
                }
            } else {
                headers["Content-Length"] = "\(size)"
                fileRange = (url, 0, size)
            }
        }

        var head = "HTTP/1.1 \(status) \(Self.reason(status))\r\n"
        for (k, v) in headers { head += "\(k): \(v)\r\n" }
        head += "\r\n"
        let isHead = req.method == "HEAD"

        arm(limits.stallSeconds)
        connection.send(content: Data(head.utf8), completion: .contentProcessed { [self] error in
            if error != nil { close(); return }
            if isHead { finish(keepAlive); return }
            if let d = bodyData {
                sendData(d) { [self] ok in
                    if ok { finish(keepAlive) } else { close() }
                }
            } else if let f = fileRange {
                sendFile(f.url, from: f.start, length: f.length) { [self] ok in
                    if ok { finish(keepAlive) } else { close() }
                }
            } else {
                finish(keepAlive)
            }
        })
    }

    private func finish(_ keepAlive: Bool) {
        guard !closed else { return }
        if keepAlive {
            busy = false
            setWaiting(true)
            // Part of the next request may be in already: its headers are on the clock.
            headerClock = !buffer.isEmpty
            arm(headerClock ? limits.headerSeconds : limits.idleSeconds)
            nextRequest()
        } else {
            arm(limits.stallSeconds)
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [self] _ in close() })
        }
    }

    /// In pieces, like a file, so that a response that is moving is never taken for one that
    /// has stalled: the stall limit starts again with each piece.
    private func sendData(_ data: Data, done: @escaping (Bool) -> Void) {
        var offset = data.startIndex

        func pump() {
            if closed { done(false); return }
            if offset >= data.endIndex { done(true); return }
            let end = min(offset + Self.chunkSize, data.endIndex)
            let chunk = data[offset..<end]
            offset = end
            arm(limits.stallSeconds)
            connection.send(content: chunk, completion: .contentProcessed { error in
                if error != nil { done(false) } else { pump() }
            })
        }
        pump()
    }

    private func sendFile(_ url: URL, from start: UInt64, length: UInt64, done: @escaping (Bool) -> Void) {
        guard length > 0 else { done(true); return }
        guard let fh = try? FileHandle(forReadingFrom: url) else { done(false); return }
        do { try fh.seek(toOffset: start) } catch { try? fh.close(); done(false); return }
        var remaining = length

        func pump() {
            if closed { try? fh.close(); done(false); return }
            if remaining == 0 { try? fh.close(); done(true); return }
            let n = Int(min(remaining, UInt64(Self.chunkSize)))
            let chunk = (try? fh.read(upToCount: n)) ?? Data()
            if chunk.isEmpty { try? fh.close(); done(false); return }
            remaining -= UInt64(chunk.count)
            arm(limits.stallSeconds)
            connection.send(content: chunk, completion: .contentProcessed { error in
                if error != nil { try? fh.close(); done(false) } else { pump() }
            })
        }
        pump()
    }

    /// "bytes=0-499", "bytes=500-", "bytes=-500" -> inclusive (start, end).
    static func parseRange(_ header: String, size: UInt64) -> (UInt64, UInt64)? {
        guard header.hasPrefix("bytes=") else { return nil }
        let spec = header.dropFirst(6).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, size > 0 else { return nil }
        if parts[0].isEmpty, let suffix = UInt64(parts[1]) {
            let len = min(suffix, size)
            return (size - len, size - 1)
        }
        guard let s = UInt64(parts[0]) else { return nil }
        let e = UInt64(parts[1]).map { min($0, size - 1) } ?? size - 1
        return (s, e)
    }
}
