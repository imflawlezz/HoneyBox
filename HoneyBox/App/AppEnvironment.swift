import Combine
import Foundation
import SwiftUI

@MainActor
final class AppEnvironment: ObservableObject {
    let urlStore: ServerURLStore
    let connection: ServerConnectionManager
    let api: HoneyBaseAPIClient
    let mediaCache: MediaCache

    /// Album IDs already recorded as viewed this app session (feed debounce).
    private var viewedAlbumIDsThisSession: Set<Int> = []
    /// Survives Home reloads and navigation; replaced only by Shuffle.
    @Published private(set) var homeRandomAlbums: [AlbumCard] = []
    private var cancellables: Set<AnyCancellable> = []

    init(
        urlStore: ServerURLStore? = nil,
        mediaCache: MediaCache = .shared
    ) {
        let store = urlStore ?? ServerURLStore()
        self.urlStore = store
        self.connection = ServerConnectionManager(urlStore: store)
        self.api = HoneyBaseAPIClient(connection: self.connection)
        self.mediaCache = mediaCache

        // Nested ObservableObjects do not auto-invalidate views observing only `env`.
        store.objectWillChange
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
        if !urlStore.needsServerSetup {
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

    func replaceHomeRandomAlbums(_ albums: [AlbumCard]) {
        homeRandomAlbums = albums
    }

    func recordAlbumViewOnce(albumId: Int) async {
        guard !viewedAlbumIDsThisSession.contains(albumId) else { return }
        viewedAlbumIDsThisSession.insert(albumId)
        do {
            _ = try await api.recordAlbumView(id: albumId)
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            viewedAlbumIDsThisSession.remove(albumId)
        }
    }
}
