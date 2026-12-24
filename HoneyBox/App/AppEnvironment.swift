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

    init(
        urlStore: ServerURLStore? = nil,
        mediaCache: MediaCache = .shared
    ) {
        let store = urlStore ?? ServerURLStore()
        self.urlStore = store
        self.connection = ServerConnectionManager(urlStore: store)
        self.api = HoneyBaseAPIClient(connection: self.connection)
        self.mediaCache = mediaCache
    }

    func bootstrap() async {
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

    func recordAlbumViewOnce(albumId: Int) async {
        guard !viewedAlbumIDsThisSession.contains(albumId) else { return }
        viewedAlbumIDsThisSession.insert(albumId)
        do {
            _ = try await api.recordAlbumView(id: albumId)
        } catch {
            viewedAlbumIDsThisSession.remove(albumId)
        }
    }
}
