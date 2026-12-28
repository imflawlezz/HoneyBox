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

/// HoneyBase HTTP client bound to a single library.
@MainActor
final class HoneyBaseAPIClient {
    private let connection: ServerConnectionManager
    private let libraryRevision: Int
    private let session: URLSession
    private lazy var adminSession = HoneyBoxURLSessionFactory.makeAPISession(
        requestTimeout: 90, resourceTimeout: 120
    )
    private var artistSummaries: [Int: AuthorSummary] = [:]
    var onFavoriteSnapshot: (([Int: Bool], ContinuousClock.Instant) -> Void)?
    var onCompleteFavorites: ((Set<Int>, ContinuousClock.Instant) -> Void)?
    private let encoder: JSONEncoder

    init(
        connection: ServerConnectionManager,
        session: URLSession = HoneyBoxURLSessionFactory.makeAPISession()
    ) {
        self.connection = connection
        self.libraryRevision = connection.libraryRevision
        self.session = session
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        self.encoder = encoder
    }

    var baseURL: URL? {
        libraryRevision == connection.libraryRevision ? connection.state.baseURL : nil
    }

    private func checkLibrary() throws {
        try Task.checkCancellation()
        guard libraryRevision == connection.libraryRevision else { throw CancellationError() }
    }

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
        let started = ContinuousClock.now
        let home: HomeResponse = try await get("api/home", query: [
            URLQueryItem(name: "recent_limit", value: String(recentLimit)),
            URLQueryItem(name: "favorites_limit", value: String(favoritesLimit)),
            URLQueryItem(name: "recently_viewed_limit", value: String(recentlyViewedLimit)),
            URLQueryItem(name: "random_limit", value: String(randomLimit)),
        ])
        if home.favoriteAlbums.count == home.stats.favoriteAlbums {
            onCompleteFavorites?(Set(home.favoriteAlbums.map(\.id)), started)
        }
        for artist in home.authors { artistSummaries[artist.id] = artist }
        return home
    }

    func randomAlbums(limit: Int = 20) async throws -> [AlbumCard] {
        try await get("api/albums/random", query: [
            URLQueryItem(name: "limit", value: String(limit)),
        ])
    }

    func authors() async throws -> [AuthorSummary] {
        let artists: [AuthorSummary] = try await get("api/authors")
        artistSummaries = Dictionary(artists.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        return artists
    }

    /// The catalog already serves the albums. Reuse the header from Home or Artists.
    func artistHeader(id: Int, summary: AuthorSummary?, refresh: Bool) async throws -> AuthorDetail {
        guard supports("albums_catalog"), supports("preview_collages") else {
            return try await author(id: id)
        }
        var artist = artistSummaries[id] ?? summary
        if refresh || artist == nil {
            _ = try await authors()
            artist = artistSummaries[id]
        }
        guard let artist else { throw HoneyBaseAPIError.httpStatus(404, "Artist not found") }
        return AuthorDetail(id: artist.id, slug: artist.slug, name: artist.name,
                            bio: artist.bio, avatarUrl: artist.avatarUrl, albumCount: artist.albumCount,
                            mediaCount: artist.mediaCount, latestReleaseDate: artist.latestReleaseDate,
                            sources: artist.sources, albums: [], previewThumbUrls: artist.previewThumbUrls)
    }

    func author(id: Int) async throws -> AuthorDetail {
        try await get("api/authors/\(id)")
    }

    func album(id: Int) async throws -> AlbumDetail {
        try await get("api/albums/\(id)")
    }

    func supports(_ capability: String) -> Bool {
        libraryRevision == connection.libraryRevision && connection.supports(capability)
    }

    func feed(limit: Int = 20, offset: Int = 0, seed: Int? = nil,
              cursor: String? = nil, filter: AlbumFilterOption? = nil) async throws -> FeedResponse {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let cursor {
            query.append(.init(name: "cursor", value: cursor))
        } else if seed != nil || offset > 0 {
            query.append(.init(name: "offset", value: String(offset)))
            if let seed { query.append(.init(name: "seed", value: String(seed))) }
        }
        if let filter, supports("feed_filters") { query += AlbumQuery(filter: filter).filters }
        return try await get("api/feed", query: query)
    }

    private func page<T: Decodable & Sendable>(_ path: String, parameters: [URLQueryItem], limit: Int, cursor: String?) async throws -> CursorPage<T> {
        var query = parameters + [URLQueryItem(name: "limit", value: String(limit))]
        if let cursor { query.append(.init(name: "cursor", value: cursor)) }
        return try await get(path, query: query)
    }

    func catalog(_ request: AlbumQuery, cursor: String?, limit: Int = 40) async throws -> CursorPage<AlbumCard> {
        var params = request.parameters
        if !request.isSearch && cursor == nil && supports("albums_facets") {
            params.append(.init(name: "include_facets", value: "true"))
        }
        let started = ContinuousClock.now
        let result: CursorPage<AlbumCard> = try await page(
            request.isSearch ? "api/search/albums" : "api/albums",
            parameters: params, limit: limit, cursor: cursor
        )
        if request.source == .favorites, request.filter == .all, cursor == nil, !result.hasMore {
            onCompleteFavorites?(Set(result.items.map(\.id)), started)
        }
        return result
    }

    func catalogFeed(_ request: AlbumQuery, cursor: String?) async throws -> CursorPage<AlbumDetail> {
        let params = request.parameters + [URLQueryItem(name: "include", value: "media_items")]
        return try await page(request.isSearch ? "api/search/albums" : "api/albums",
                              parameters: params, limit: 10, cursor: cursor)
    }

    func albumBatch(ids: [Int]) async throws -> AlbumBatch {
        var seen = Set<Int>()
        let unique = ids.filter { seen.insert($0).inserted }
        guard !unique.isEmpty, unique.count <= 20 else { throw HoneyBaseAPIError.invalidURL }
        return try await get("api/albums/batch", query: [
            .init(name: "ids", value: unique.map(String.init).joined(separator: ","))
        ])
    }

    func scopedSearch<T: Decodable & Sendable>(scope: String, term: String, cursor: String?) async throws -> CursorPage<T> {
        try await page("api/search/\(scope)", parameters: [.init(name: "q", value: term)], limit: 40, cursor: cursor)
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

    // MARK: - Administration

    func adminRead<T: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        guard UserDefaults.standard.bool(forKey: AppPreferences.adminEnabled) else { throw AdminError.disabled }
        return try await get("api/admin/" + path, query: query)
    }

    func applyAdminChange(_ change: AdminChange) async throws -> AdminReceipt {
        guard UserDefaults.standard.bool(forKey: AppPreferences.adminEnabled) else { throw AdminError.disabled }
        let changeRequest = try change.request(using: encoder)
        // Never replay a mutation on failover. The server might already have committed it.
        let receipt: AdminReceipt = try await withTransportRetry(canReplay: false) {
            // The mode can change while the initial connection probe is in flight.
            guard UserDefaults.standard.bool(forKey: AppPreferences.adminEnabled) else { throw AdminError.disabled }
            var request = URLRequest(url: try makeURL("api/admin/" + changeRequest.path))
            request.httpMethod = changeRequest.method
            request.timeoutInterval = 90
            request.setValue("1", forHTTPHeaderField: "X-HoneyBase-Admin")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let body = changeRequest.body {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = body
            }
            return try await send(request, using: adminSession)
        }
        // Album PATCH returns the updated album instead of an acknowledgement.
        if case .album(let id, _) = change {
            guard receipt.id == id else { throw AdminError.invalidResponse }
        } else if receipt.ok != true { throw AdminError.invalidResponse }
        artistSummaries.removeAll()
        return receipt
    }

    // MARK: - HTTP

    private func makeURL(_ path: String, query: [URLQueryItem] = []) throws -> URL {
        try checkLibrary()
        guard let base = baseURL else { throw HoneyBaseAPIError.notConfigured }
        var components = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            components?.queryItems = query
        }
        guard let url = components?.url else { throw HoneyBaseAPIError.invalidURL }
        return url
    }

    private func get<T: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try await withTransportRetry {
            let url = try makeURL(path, query: query)
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.cachePolicy = .reloadIgnoringLocalCacheData
            return try await send(request)
        }
    }

    private func post<T: Decodable & Sendable>(_ path: String) async throws -> T {
        try await withTransportRetry(canReplay: false) {
            let url = try makeURL(path)
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            return try await send(request)
        }
    }

    private func post<T: Decodable & Sendable>(_ path: String, body: FavoriteToggleRequest) async throws -> T {
        try await withTransportRetry(canReplay: body.isFavorite != nil) {
            let url = try makeURL(path)
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try encoder.encode(body)
            return try await send(request)
        }
    }

    /// Retry eligible requests once after resolving another route to the same library.
    private func withTransportRetry<T>(canReplay: Bool = true, _ body: () async throws -> T) async throws -> T {
        try checkLibrary()
        if baseURL == nil && (!connection.state.isConfirmedOffline || connection.isProbing) {
            await connection.probeNow(reason: "api")
        }
        try checkLibrary()
        let lastProbe = connection.state.lastProbeAt
        do {
            return try await body()
        } catch {
            try checkLibrary()
            if TaskCancellation.isCancellation(error) { throw error }
            guard NetworkRecovery.isTransportFailure(error) else { throw error }
            if connection.state.lastProbeAt == lastProbe {
                await connection.probeNow(reason: "api-transport-retry")
            }
            try checkLibrary()
            guard canReplay, baseURL != nil else { throw error }
            return try await body()
        }
    }

    private func send<T: Decodable & Sendable>(_ request: URLRequest, using transport: URLSession? = nil) async throws -> T {
        let server = baseURL
        let started = ContinuousClock.now
        let (data, response) = try await (transport ?? session).data(for: request)
        try checkLibrary()
        guard let http = response as? HTTPURLResponse else {
            throw HoneyBaseAPIError.httpStatus(-1, nil)
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8)
            throw HoneyBaseAPIError.httpStatus(http.statusCode, body)
        }
        if let server { connection.receivedResponse(from: server) }
        let (value, favorites) = try await Self.decode(T.self, from: data)
        try checkLibrary()
        if !favorites.isEmpty { onFavoriteSnapshot?(favorites, started) }
        return value
    }

    @concurrent
    private static func decode<T: Decodable & Sendable>(_ type: T.Type, from data: Data) async throws -> (T, [Int: Bool]) {
        try Task.checkCancellation()
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let value: T
        do {
            value = try decoder.decode(type, from: data)
        } catch {
            throw HoneyBaseAPIError.decoding(error)
        }
        try Task.checkCancellation()
        // Only album favorites are shared by the library, feed and viewer.
        var favorites: [Int: Bool] = [:]
        func collect(_ cards: [AlbumCard]) {
            for card in cards where card.isFavorite != nil { favorites[card.id] = card.isFavorite }
        }
        func collectDetails(_ albums: [AlbumDetail]) {
            for album in albums where album.isFavorite != nil { favorites[album.id] = album.isFavorite }
        }
        switch value {
        case let home as HomeResponse:
            collect(home.recentAlbums)
            collect(home.favoriteAlbums)
            collect(home.recentlyViewedAlbums)
            collect(home.randomAlbums)
        case let page as CursorPage<AlbumCard>: collect(page.items)
        case let page as CursorPage<AlbumDetail>: collectDetails(page.items)
        case let feed as FeedResponse: collectDetails(feed.items)
        case let batch as AlbumBatch: collectDetails(batch.items)
        case let album as AlbumDetail: collectDetails([album])
        case let search as SearchResponse: collect(search.albums)
        case let author as AuthorDetail: collect(author.albums)
        case let work as WorkDetail: collect(work.albums ?? [])
        case let character as CharacterDetail: collect(character.albums ?? [])
        case let cards as [AlbumCard]: collect(cards)
        default: break
        }
        return (value, favorites)
    }
}
