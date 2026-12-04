import Foundation
import Network

struct CastDeviceInfo: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var model: String
    var endpoint: NWEndpoint
    /// The TXT record's `ca` bitmask: 1 video out, 4 audio out, 32 speaker group.
    var capabilities: Int?

    static let videoOut = 1
    static let audioOut = 4
    static let multizoneGroup = 32

    static func == (a: CastDeviceInfo, b: CastDeviceInfo) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var isGroup: Bool {
        if let capabilities { return capabilities & Self.multizoneGroup != 0 }
        return model.lowercased().contains("group")
    }
    var isAudioOnly: Bool { Self.isAudioOnly(model: model, capabilities: capabilities) }
    var symbol: String {
        if isGroup { return "hifispeaker.2" }
        return isAudioOnly ? "hifispeaker" : "tv"
    }

    /// Chromecast Audio, Google Home / Nest speakers and cast groups have no screen; Nest Hubs
    /// do, and play video. The device says so itself in its `ca` flags; the model name is the
    /// fallback for records without them.
    static func isAudioOnly(model: String, capabilities: Int? = nil) -> Bool {
        if let capabilities, capabilities != 0 { return capabilities & videoOut == 0 }
        let m = model.lowercased()
        if m.contains("hub") || m.contains("display") { return false }
        return m.contains("group") || m.contains("audio") || m.contains("speaker") || m.contains("nest") || m.contains("home")
            || m.contains("soundbar") || m.contains("link") || m.contains("stanmore")
    }
}

/// Browses Bonjour for `_googlecast._tcp`. The TXT record carries `fn` (friendly name),
/// `md` (model), `id` (stable device id) and `ca` (capability flags).
@MainActor
final class CastDiscovery: ObservableObject {
    @Published var devices: [CastDeviceInfo] = []
    @Published var isBrowsing = false
    @Published var problem: String?
    /// True once a search has run long enough that finding nothing means there's nothing to
    /// find. Chromecasts answer within a second or two; a menu still "searching" minutes later
    /// on a network without one says nothing useful.
    @Published private(set) var searchedAWhile = false

    private var browser: NWBrowser?
    private var settle: Task<Void, Never>?
    /// The search started again after it failed (see `searchFailed`).
    private var retry: Task<Void, Never>?
    private var retryDelay: Double = 2
    private var failureLogged = false

    func start() {
        guard browser == nil else { return }
        retry?.cancel()
        retry = nil
        let params = NWParameters()
        params.includePeerToPeer = false
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: "_googlecast._tcp", domain: nil), using: params)
        b.browseResultsChangedHandler = { [weak self, weak b] results, _ in
            var byID: [String: CastDeviceInfo] = [:]
            for r in results {
                guard case .service(let serviceName, _, _, _) = r.endpoint else { continue }
                var name = serviceName, model = "Chromecast", id = serviceName
                var capabilities: Int?
                if case .bonjour(let txt) = r.metadata {
                    name = txt["fn"] ?? name
                    model = txt["md"] ?? model
                    id = txt["id"] ?? id
                    capabilities = txt["ca"].flatMap { Int($0) }
                }
                byID[id] = CastDeviceInfo(id: id, name: name, model: model, endpoint: r.endpoint, capabilities: capabilities)
            }
            let list = byID.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            Task { @MainActor in
                // A search replaced since has the say.
                guard let self, let b, self.browser === b else { return }
                self.devices = list
            }
        }
        b.stateUpdateHandler = { [weak self, weak b] state in
            Task { @MainActor in
                guard let self, let b, self.browser === b else { return }
                switch state {
                case .ready:
                    self.isBrowsing = true
                    self.problem = nil
                    self.retryDelay = 2
                    self.failureLogged = false
                case .failed(let e):
                    self.searchFailed(b, e)
                case .waiting(let e): self.problem = e.localizedDescription
                default: break
                }
            }
        }
        browser = b
        b.start(queue: .main)
        searchedAWhile = false
        settle?.cancel()
        settle = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            self?.searchedAWhile = true
        }
    }

    func restart() {
        retry?.cancel()
        retry = nil
        browser?.cancel()
        browser = nil
        devices = []
        start()
    }

    /// A failed search is started again by itself after a short wait (2026-12-04). It used to
    /// stay failed with its browser kept, so that `start` did nothing: after mDNSResponder
    /// restarted, a TV switched on later never appeared until Driftcast was reopened. The
    /// devices it had found are forgotten, as Search Again does: those still there are found
    /// again within a second or two, and one that has gone would otherwise stay in the menu.
    private func searchFailed(_ failed: NWBrowser, _ error: NWError) {
        // Logged once until a search works again, not at every attempt.
        if !failureLogged {
            failureLogged = true
            ErrorLog.record("Chromecast search", error: error)
        }
        failed.cancel()
        browser = nil
        isBrowsing = false
        devices = []
        problem = error.localizedDescription
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 60)
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.browser == nil else { return }
            self.start()
        }
    }
}
