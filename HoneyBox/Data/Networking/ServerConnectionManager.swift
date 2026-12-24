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

    static let offline = ServerConnectionState(
        baseURL: nil,
        mode: .offline,
        health: nil,
        lastError: nil,
        lastProbeAt: nil
    )
}

/// Probes configured HoneyBase candidate URLs via `GET /api/health` and picks the first reachable one.
/// Short timeouts favour LAN; Tailscale candidates are tried next when away from home.
@MainActor
final class ServerConnectionManager: ObservableObject {
    @Published private(set) var state: ServerConnectionState = .offline
    @Published private(set) var isProbing = false

    let urlStore: ServerURLStore

    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "dev.imflawlezz.HoneyBox.pathMonitor")
    private var probeTask: Task<Void, Never>?
    private let lanTimeout: TimeInterval
    private let remoteTimeout: TimeInterval
    private let session: URLSession

    init(
        urlStore: ServerURLStore,
        lanTimeout: TimeInterval = 1.5,
        remoteTimeout: TimeInterval = 4.0,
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
        startPathMonitor()
    }

    deinit {
        pathMonitor.cancel()
    }

    func startPathMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor in
                self?.scheduleProbe(reason: "network-change")
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    func scheduleProbe(reason: String) {
        probeTask?.cancel()
        probeTask = Task { [weak self] in
            // Debounce rapid path updates.
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            await self?.probeNow(reason: reason)
        }
    }

    @discardableResult
    func probeNow(reason: String = "manual") async -> ServerConnectionState {
        isProbing = true
        defer { isProbing = false }

        let candidates = urlStore.probeURLStrings()
        guard !candidates.isEmpty else {
            state = ServerConnectionState(
                baseURL: nil,
                mode: .offline,
                health: nil,
                lastError: "Add a HoneyBase server URL in Settings.",
                lastProbeAt: Date()
            )
            return state
        }

        // Keep the previous live connection while probing so a cancelled refresh
        // never flashes Offline or wipes the active URL.
        let previous = state
        var lastError: String?
        for candidate in candidates {
            if Task.isCancelled {
                return previous
            }
            guard let base = Self.normalizeBaseURL(candidate) else {
                lastError = "Invalid URL: \(candidate)"
                continue
            }
            let timeout = Self.looksLikeLAN(base) ? lanTimeout : remoteTimeout
            do {
                let health = try await Self.probeHealth(
                    baseURL: base,
                    session: session,
                    timeout: timeout
                )
                let mode = Self.inferMode(for: base)
                state = ServerConnectionState(
                    baseURL: base,
                    mode: mode,
                    health: health,
                    lastError: nil,
                    lastProbeAt: Date()
                )
                return state
            } catch {
                if TaskCancellation.isCancellation(error) {
                    return previous
                }
                lastError = Self.diagnosticMessage(for: base, error: error)
            }
        }

        if Task.isCancelled {
            return previous
        }

        state = ServerConnectionState(
            baseURL: nil,
            mode: .offline,
            health: nil,
            lastError: lastError ?? "No HoneyBase server reachable.",
            lastProbeAt: Date()
        )
        return state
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

    // MARK: - Pure helpers (testable)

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
        guard var components = URLComponents(string: value) else { return nil }
        let scheme = (components.scheme ?? "http").lowercased()
        guard scheme == "http" || scheme == "https" else { return nil }
        components.scheme = scheme
        // Strip trailing slash for stable joining; keep host/port/path as entered.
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

    nonisolated static func probeHealth(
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
