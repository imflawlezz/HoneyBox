import Combine
import Foundation
import Network

enum ServerConnectionMode: String, Hashable, Sendable {
    case lan
    case tailscale
    case unknown
    case offline

    var displayName: String {
        switch self {
        case .lan: return "LAN"
        case .tailscale: return "Tailscale"
        case .unknown: return "Connected"
        case .offline: return "Offline"
        }
    }
}

struct ServerConnectionState: Hashable, Sendable {
    var baseURL: URL?
    var mode: ServerConnectionMode
    var health: HealthResponse?
    var lastError: String?
    var lastProbeAt: Date?

    // At launch we have no URL yet. Only a completed probe can confirm a loss.
    var isConfirmedOffline: Bool {
        mode == .offline && baseURL == nil && lastProbeAt != nil
    }

    static let offline = ServerConnectionState(
        baseURL: nil,
        mode: .offline,
        health: nil,
        lastError: nil,
        lastProbeAt: nil
    )
}

@MainActor
final class MediaReloadPulse: ObservableObject {
    static let shared = MediaReloadPulse()
    @Published private(set) var generation = 0

    func bump() {
        generation += 1
    }
}

/// Resolves configured routes with /api/health and tracks the active library.
@MainActor
final class ServerConnectionManager: ObservableObject {
    @Published private(set) var state: ServerConnectionState = .offline
    @Published private(set) var isProbing = false
    @Published private(set) var libraryRevision = 0

    let urlStore: ServerURLStore

    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "dev.imflawlezz.HoneyBox.pathMonitor")
    private var probeTask: Task<Void, Never>?
    private var activeProbe: Task<Void, Never>?
    private var probingAddresses: [String] = []
    private var lastAPIResponse: Date?
    private var lastConnectedBase: URL?
    private var lastHealth: HealthResponse?

    func supports(_ capability: String) -> Bool {
        lastHealth?.capabilities?.contains(capability) == true
    }

    /// Canonical cache address only. External URLs and legacy servers keep their origin.
    func cacheIdentity(for url: URL) -> URL {
        guard let library = lastHealth?.libraryId, let base = lastConnectedBase,
              url.scheme == base.scheme, url.host == base.host, url.port == base.port,
              url.path.hasPrefix("/api/media/") || url.path.hasPrefix("/api/authors/"),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.scheme = "honeybox"
        parts.host = library.uuidString.lowercased()
        parts.port = nil
        return parts.url ?? url
    }
    private var addressChanges: AnyCancellable?
    private let lanTimeout: TimeInterval
    private let remoteTimeout: TimeInterval
    private let session: URLSession

    init(
        urlStore: ServerURLStore,
        lanTimeout: TimeInterval = 2.5,
        remoteTimeout: TimeInterval = 5.0,
        session: URLSession? = nil
    ) {
        self.urlStore = urlStore
        self.lanTimeout = lanTimeout
        self.remoteTimeout = remoteTimeout
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.waitsForConnectivity = false
            config.timeoutIntervalForRequest = remoteTimeout
            config.timeoutIntervalForResource = remoteTimeout
            self.session = URLSession(configuration: config)
        }
        addressChanges = urlStore.$candidateURLs.removeDuplicates().dropFirst()
            .sink { [weak self] _ in self?.resetConnection() }
        startPathMonitor()
    }

    deinit {
        pathMonitor.cancel()
    }

    private func resetConnection() {
        probeTask?.cancel()
        activeProbe?.cancel()
        activeProbe = nil
        isProbing = false
        lastConnectedBase = nil
        lastHealth = nil
        lastAPIResponse = nil
        state = .offline
        libraryRevision += 1
    }

    func startPathMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleProbe(reason: "network-change")
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    func scheduleProbe(reason: String) {
        probeTask?.cancel()
        probeTask = Task { [weak self] in
            let scheduled = Date()
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self,
                  Self.shouldRunScheduledProbe(
                    reason: reason,
                    lastProbeAt: self.state.lastProbeAt,
                    scheduledAt: scheduled
                  ) else { return }
            await self.probeNow(reason: reason, force: reason == "network-change")
        }
    }

    @discardableResult
    func probeNow(reason: String = "manual", force: Bool = false) async -> ServerConnectionState {
        guard !Task.isCancelled else { return state }
        let candidates = urlStore.candidateURLs
        if force || probingAddresses != candidates || activeProbe == nil {
            // Probes belong to the connection, independent of one screen's lifetime.
            activeProbe?.cancel()
            probingAddresses = candidates
            isProbing = true
            activeProbe = Task {
                await self.checkServers(candidates)
                guard !Task.isCancelled else { return }
                self.activeProbe = nil
                self.isProbing = false
            }
        }

        // A path change can replace the launch probe. Wait for its successor
        // instead of returning a transient nil base URL to the first screen.
        while let activeProbe, !Task.isCancelled, probingAddresses == candidates {
            await activeProbe.value
        }
        return state
    }

    func receivedResponse(from base: URL) {
        if base == state.baseURL { lastAPIResponse = Date() }
    }

    func shouldRetryMedia(_ url: URL) async -> Bool {
        guard let base = state.baseURL else { return false }
        guard base.host == url.host, base.port == url.port, base.scheme == url.scheme else {
            // External image hosts do not determine the library's availability.
            return !urlStore.candidateURLs.compactMap(Self.normalizeBaseURL).contains {
                $0.host == url.host && $0.port == url.port && $0.scheme == url.scheme
            }
        }
        if isProbing || (state.lastProbeAt ?? .distantPast).timeIntervalSinceNow < -2 {
            await probeNow(reason: "media")
        }
        // Same-host recovery retries this URL. A new base reloads through the image task ID.
        return state.baseURL == base
    }

    private func checkServers(_ candidates: [String]) async {
        guard !candidates.isEmpty else {
            state = ServerConnectionState(
                baseURL: nil,
                mode: .offline,
                health: nil,
                lastError: "Add a HoneyBase server URL in Settings.",
                lastProbeAt: nil
            )
            return
        }

        let started = Date()
        let servers = candidates.compactMap(Self.normalizeBaseURL)
        let current = state.baseURL.flatMap { servers.contains($0) ? $0 : nil }
        var lastError: String?
        // Try fallbacks immediately. Confirm a failure on the previously working route
        // before clearing it, especially while switching between Wi-Fi and cellular.
        for (index, base) in (servers + [current].compactMap { $0 }).enumerated() {
            if index == servers.count {
                if (lastAPIResponse ?? .distantPast) >= started { return }
                try? await Task.sleep(for: .milliseconds(500))
            }
            guard !Task.isCancelled, candidates == urlStore.candidateURLs else { return }
            do {
                let health = try await Self.probeHealth(
                    baseURL: base, session: session,
                    timeout: Self.looksLikeLAN(base) ? lanTimeout : remoteTimeout
                )
                guard !Task.isCancelled, candidates == urlStore.candidateURLs else { return }
                // A route may change without changing the library, or vice versa.
                if let previous = lastConnectedBase {
                    let sameLibrary: Bool
                    if let id = health.libraryId {
                        sameLibrary = lastHealth?.libraryId == id
                    } else {
                        sameLibrary = lastHealth?.libraryId == nil && previous == base
                    }
                    if !sameLibrary { libraryRevision += 1 }
                    if !sameLibrary || previous != base { lastAPIResponse = nil }
                }
                lastConnectedBase = base
                lastHealth = health
                state = ServerConnectionState(
                    baseURL: base, mode: Self.inferMode(for: base), health: health,
                    lastError: nil, lastProbeAt: Date()
                )
                MediaReloadPulse.shared.bump()
                return
            } catch {
                if TaskCancellation.isCancellation(error) { return }
                lastError = Self.diagnosticMessage(for: base, error: error)
            }
        }

        guard !Task.isCancelled, candidates == urlStore.candidateURLs,
              current == nil || (lastAPIResponse ?? .distantPast) < started else { return }
        state = ServerConnectionState(
            baseURL: nil,
            mode: .offline,
            health: nil,
            lastError: lastError ?? "No HoneyBase server reachable.",
            lastProbeAt: Date()
        )
    }

    nonisolated static func diagnosticMessage(for baseURL: URL, error: Error) -> String {
        let host = baseURL.host ?? baseURL.absoluteString
        let scheme = (baseURL.scheme ?? "?").lowercased()
        if let urlError = error as? URLError {
            switch urlError.code {
            case .appTransportSecurityRequiresSecureConnection:
                return "\(host): ATS blocked plain HTTP. Use https:// or allow arbitrary loads."
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid, .clientCertificateRejected:
                return "\(host): TLS failed for \(scheme). Check Tailscale Serve / certificate."
            case .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet, .timedOut:
                return "\(host): \(urlError.localizedDescription) (\(scheme))"
            default:
                break
            }
        }
        return "\(host): \(error.localizedDescription) (\(scheme))"
    }

    // MARK: - URL handling

    /// Normalizes user-entered base URLs.
    /// - Preserves explicit `https://` and `http://` (never strips HTTPS or injects `:8420`).
    /// - Scheme-less Tailscale hosts (`.ts.net` / `100.x`) default to `https://`.
    /// - Scheme-less LAN hosts default to `http://`.
    nonisolated static func normalizeBaseURL(_ string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var value = trimmed
        if !value.contains("://") {
            let lower = value.lowercased()
            let looksTailscale = lower.contains(".ts.net") || lower.hasPrefix("100.")
            value = (looksTailscale ? "https://" : "http://") + value
        }
        guard var components = URLComponents(string: value),
              let host = components.host, !host.isEmpty,
              components.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        let scheme = (components.scheme ?? "http").lowercased()
        guard scheme == "http" || scheme == "https" else { return nil }
        components.scheme = scheme
        let path = components.path
        if path.hasSuffix("/"), path != "/" {
            components.path = String(path.dropLast())
        } else if path == "/" {
            components.path = ""
        }
        return components.url
    }

    nonisolated static func looksLikeLAN(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        if host.hasSuffix(".local") { return true }
        if host.hasPrefix("192.168.") { return true }
        if host.hasPrefix("10.") { return true }
        if host.range(of: #"^172\.(1[6-9]|2\d|3[0-1])\."#, options: .regularExpression) != nil {
            return true
        }
        return false
    }

    nonisolated static func looksLikeTailscale(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        if host.hasSuffix(".ts.net") { return true }
        if host.hasPrefix("100.") { return true }
        return false
    }

    nonisolated static func inferMode(for url: URL) -> ServerConnectionMode {
        if looksLikeLAN(url) { return .lan }
        if looksLikeTailscale(url) { return .tailscale }
        return .unknown
    }

    nonisolated static func shouldRunScheduledProbe(
        reason: String,
        lastProbeAt: Date?,
        scheduledAt: Date
    ) -> Bool {
        if reason == "network-change" { return true }
        return (lastProbeAt ?? .distantPast) < scheduledAt
    }

    /// Priority-order probe: returns the first reachable base URL.
    nonisolated static func selectReachableBaseURL(
        candidates: [String],
        isReachable: (URL) -> Bool
    ) -> URL? {
        for candidate in candidates {
            guard let url = normalizeBaseURL(candidate) else { continue }
            if isReachable(url) { return url }
        }
        return nil
    }

    @concurrent
    static func probeHealth(
        baseURL: URL,
        session: URLSession,
        timeout: TimeInterval
    ) async throws -> HealthResponse {
        let healthURL = baseURL.appending(path: "api/health")
        var request = URLRequest(url: healthURL)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw URLError(.badServerResponse, userInfo: [
                NSLocalizedDescriptionKey: "Health check failed (\(code))",
            ])
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(HealthResponse.self, from: data)
    }
}
