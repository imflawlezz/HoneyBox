import Combine
import Foundation
import SwiftUI

@MainActor
final class AppEnvironment: ObservableObject {
    let urlStore: ServerURLStore
    let connection: ServerConnectionManager
    let api: HoneyBaseAPIClient
    let mediaCache: MediaCache
    let motion = AlbumMotionIndex()

    @Published private var recentViews: [Int: AlbumViewResponse] = [:]
    private var pendingViews = Set<Int>()
    private var lastView: (id: Int, date: Date)?
    // Home keeps the same random selection across visits.
    @Published private(set) var homeRandomAlbums: [AlbumCard] = []
    @Published private(set) var catalogRevision = 0
    let admin: AdminStore
    @Published var adminEnabled = UserDefaults.standard.bool(forKey: AppPreferences.adminEnabled) {
        didSet { UserDefaults.standard.set(adminEnabled, forKey: AppPreferences.adminEnabled) }
    }
    private var albumFavorites: [Int: (value: Bool, observed: ContinuousClock.Instant)] = [:]
    @Published private(set) var pendingFavorites = Set<Int>()
    private var favoriteCatalog: (albums: [AlbumCard], savedAt: Date)?
    private var cancellables: Set<AnyCancellable> = []

    init(connection: ServerConnectionManager, mediaCache: MediaCache = .shared) {
        self.urlStore = connection.urlStore
        self.connection = connection
        self.api = HoneyBaseAPIClient(connection: connection)
        self.mediaCache = mediaCache
        admin = AdminStore(api: api)
        admin.didChange = { [weak self] in self?.invalidateCatalog() }
        api.onFavoriteSnapshot = { [weak self] values, started in
            self?.mergeFavorites(values, started: started)
        }

        api.onCompleteFavorites = { [weak self] ids, started in
            guard let self else { return }
            // Only a complete, unfiltered list can prove a favorite was removed elsewhere.
            var removed: [Int: Bool] = [:]
            for (id, state) in self.albumFavorites where state.value && !ids.contains(id) {
                removed[id] = false
            }
            self.mergeFavorites(removed, started: started)
        }

        urlStore.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        connection.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    func bootstrap() async {
        await mediaCache.setConnection(connection)
        await mediaCache.setDiskLimitBytes(urlStore.diskCacheLimitBytes)
        if !Task.isCancelled, !urlStore.needsServerSetup, connection.state.baseURL == nil {
            await connection.probeNow(reason: "launch")
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        if phase == .active, !urlStore.needsServerSetup {
            connection.scheduleProbe(reason: "foreground")
        }
    }

    func seedHomeRandomAlbumsIfNeeded(_ albums: [AlbumCard]) {
        guard homeRandomAlbums.isEmpty, !albums.isEmpty else { return }
        homeRandomAlbums = albums
    }

    private func invalidateCatalog() {
        homeRandomAlbums = admin.lastReloadRevision == admin.revision ? [] : admin.remainingAlbums(homeRandomAlbums)
        favoriteCatalog = nil
        catalogRevision = admin.revision
    }

    func replaceHomeRandomAlbums(_ albums: [AlbumCard]) {
        homeRandomAlbums = albums
    }

    func isFavorite(_ album: AlbumDetail) -> Bool {
        albumFavorites[album.id]?.value ?? album.isFavorite ?? false
    }

    func isFavorite(_ album: AlbumCard) -> Bool {
        albumFavorites[album.id]?.value ?? album.isFavorite ?? false
    }

    func cachedFavorites(first: [AlbumCard], total: Int) -> [AlbumCard]? {
        guard let catalog = favoriteCatalog, catalog.savedAt.timeIntervalSinceNow > -120,
              catalog.albums.count == total,
              catalog.albums.prefix(first.count).map(\.id) == first.map(\.id) else { return nil }
        return first + catalog.albums.dropFirst(first.count)
    }

    func cacheFavorites(_ albums: [AlbumCard]?) {
        favoriteCatalog = albums.map { ($0, Date()) }
    }

    func toggleFavorite(_ album: AlbumDetail) async throws {
        guard pendingFavorites.insert(album.id).inserted else { return }
        defer { pendingFavorites.remove(album.id) }
        let result = try await api.toggleAlbumFavorite(id: album.id, isFavorite: !isFavorite(album))
        favoriteCatalog = nil
        albumFavorites[album.id] = (result.isFavorite, .now)
    }

    // A GET started before a completed local write must never roll that write back.
    private func mergeFavorites(_ values: [Int: Bool], started: ContinuousClock.Instant) {
        var changed = false
        for (id, value) in values where !pendingFavorites.contains(id) {
            if let previous = albumFavorites[id] {
                guard previous.observed <= started else { continue }
                if previous.value != value { changed = true }
            }
            albumFavorites[id] = (value, started)
        }
        if changed {
            favoriteCatalog = nil
            objectWillChange.send()
        }
    }

    func updatedCard(_ album: AlbumCard) -> AlbumCard {
        var card = album
        card.isFavorite = isFavorite(album)
        if let visit = recentViews[album.id], visit.viewCount >= (album.viewCount ?? 0) {
            card.viewCount = visit.viewCount
            card.lastViewedAt = visit.lastViewedAt
        }
        return card
    }

    // Opening the viewer and album from one feed post counts as one visit.
    func recordView(_ id: Int) {
        guard api.baseURL != nil else { return }
        if let lastView, lastView.id == id, lastView.date.timeIntervalSinceNow > -30 { return }
        guard pendingViews.insert(id).inserted else { return }
        let started = Date()
        lastView = (id, started)
        Task {
            defer { pendingViews.remove(id) }
            do {
                let visit = try await api.recordAlbumView(id: id)
                recentViews[id] = visit
            } catch {
                if lastView?.date == started { lastView = nil }
            }
        }
    }
}
