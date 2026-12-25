import Foundation

enum HoneyBaseAPIError: LocalizedError {
    case notConfigured
    case invalidURL
    case httpStatus(Int, String?)
    case decoding(Error)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "HoneyBase server is not configured or offline."
        case .invalidURL:
            return "Could not build a valid API URL."
        case .httpStatus(let code, let body):
            if let body, !body.isEmpty { return "HTTP \(code): \(body)" }
            return "HTTP \(code)"
        case .decoding(let error):
            return "Decoding error: \(error.localizedDescription)"
        }
    }
}

/// Thin async client for the HoneyBase `snake_case` JSON API.
@MainActor
final class HoneyBaseAPIClient {
    private let connection: ServerConnectionManager
    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    init(
        connection: ServerConnectionManager,
        session: URLSession = HoneyBoxURLSessionFactory.makeAPISession()
    ) {
        self.connection = connection
        self.session = session
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        self.decoder = decoder
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        self.encoder = encoder
    }

    var baseURL: URL? { connection.state.baseURL }

    func absoluteURL(for relativeOrAbsolute: String?) -> URL? {
        guard let baseURL else { return nil }
        return RelativeURLResolver.resolve(relativeOrAbsolute, against: baseURL)
    }

    // MARK: - Endpoints

    func health() async throws -> HealthResponse {
        try await get("api/health")
    }

    func home(
        recentLimit: Int = 20,
        favoritesLimit: Int = 20,
        recentlyViewedLimit: Int = 20,
        randomLimit: Int = 20
    ) async throws -> HomeResponse {
        try await get("api/home", query: [
            URLQueryItem(name: "recent_limit", value: String(recentLimit)),
            URLQueryItem(name: "favorites_limit", value: String(favoritesLimit)),
            URLQueryItem(name: "recently_viewed_limit", value: String(recentlyViewedLimit)),
            URLQueryItem(name: "random_limit", value: String(randomLimit)),
        ])
    }

    /// Random album sample for in-place Home shuffle (`GET /api/albums/random`).
    func randomAlbums(limit: Int = 20) async throws -> [AlbumCard] {
        try await get("api/albums/random", query: [
            URLQueryItem(name: "limit", value: String(limit)),
        ])
    }

    func authors() async throws -> [AuthorSummary] {
        try await get("api/authors")
    }

    func author(id: Int) async throws -> AuthorDetail {
        try await get("api/authors/\(id)")
    }

    func album(id: Int) async throws -> AlbumDetail {
        try await get("api/albums/\(id)")
    }

    func feed(limit: Int = 20, offset: Int = 0, seed: Int? = nil) async throws -> FeedResponse {
        var query = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        if let seed {
            query.append(URLQueryItem(name: "seed", value: String(seed)))
        }
        return try await get("api/feed", query: query)
    }

    @discardableResult
    func recordAlbumView(id: Int) async throws -> AlbumViewResponse {
        try await post("api/albums/\(id)/view")
    }

    @discardableResult
    func toggleAlbumFavorite(id: Int, isFavorite: Bool? = nil) async throws -> AlbumFavoriteResponse {
        try await post("api/albums/\(id)/favorite", body: FavoriteToggleRequest(isFavorite: isFavorite))
    }

    @discardableResult
    func toggleMediaFavorite(id: Int, isFavorite: Bool? = nil) async throws -> MediaFavoriteResponse {
        try await post("api/media/\(id)/favorite", body: FavoriteToggleRequest(isFavorite: isFavorite))
    }

    func search(query: String, limit: Int = 20) async throws -> SearchResponse {
        try await get("api/search", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: String(limit)),
        ])
    }

    func works() async throws -> [WorkSummary] {
        try await get("api/works")
    }

    func work(id: Int) async throws -> WorkDetail {
        try await get("api/works/\(id)")
    }

    func characters(workId: Int? = nil) async throws -> [CharacterSummary] {
        var query: [URLQueryItem] = []
        if let workId {
            query.append(URLQueryItem(name: "work_id", value: String(workId)))
        }
        return try await get("api/characters", query: query)
    }

    func character(id: Int) async throws -> CharacterDetail {
        try await get("api/characters/\(id)")
    }

    // MARK: - HTTP

    private func makeURL(_ path: String, query: [URLQueryItem] = []) throws -> URL {
        guard let base = connection.state.baseURL else { throw HoneyBaseAPIError.notConfigured }
        var components = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            components?.queryItems = query
        }
        guard let url = components?.url else { throw HoneyBaseAPIError.invalidURL }
        return url
    }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try await withTransportRetry {
            let url = try makeURL(path, query: query)
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            return try await send(request)
        }
    }

    private func post<T: Decodable>(_ path: String) async throws -> T {
        try await withTransportRetry(canReplay: false) {
            let url = try makeURL(path)
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            return try await send(request)
        }
    }

    private func post<T: Decodable>(_ path: String, body: FavoriteToggleRequest) async throws -> T {
        try await withTransportRetry(canReplay: body.isFavorite != nil) {
            let url = try makeURL(path)
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try encoder.encode(body)
            return try await send(request)
        }
    }

    /// On LAN/Tailscale transport failure, re-probe once and rebuild the URL against the new base.
    private func withTransportRetry<T>(canReplay: Bool = true, _ body: () async throws -> T) async throws -> T {
        if baseURL == nil && (!connection.state.isConfirmedOffline || connection.isProbing) {
            await connection.probeNow(reason: "api")
        }
        try Task.checkCancellation()
        let lastProbe = connection.state.lastProbeAt
        do {
            return try await body()
        } catch {
            if TaskCancellation.isCancellation(error) { throw error }
            guard NetworkRecovery.isTransportFailure(error) else { throw error }
            if connection.state.lastProbeAt == lastProbe {
                await connection.probeNow(reason: "api-transport-retry")
            }
            try Task.checkCancellation()
            guard canReplay, baseURL != nil else { throw error }
            return try await body()
        }
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let server = baseURL
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HoneyBaseAPIError.httpStatus(-1, nil)
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8)
            throw HoneyBaseAPIError.httpStatus(http.statusCode, body)
        }
        if let server { connection.receivedResponse(from: server) }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw HoneyBaseAPIError.decoding(error)
        }
    }
}
