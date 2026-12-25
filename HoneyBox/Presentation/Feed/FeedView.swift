import SwiftUI

enum FeedDestination: Hashable {
    case author(Int)
    case album(Int)
    case tag(FeedTag.Destination)
}

struct FeedView: View {
    @ObservedObject var env: AppEnvironment
    /// False when another tab is selected — pauses any active Feed video.
    var isFeedTabActive: Bool = true
    var isSceneActive: Bool = true

    @State private var items: [AlbumDetail] = []
    @State private var seed: Int?
    @State private var nextOffset = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var currentIndex = 0
    @State private var isMuted = true
    @State private var destination: FeedDestination?
    @State private var prefetcher = FeedPrefetcher()
    /// Bumped on pull-to-refresh so pager hosts reset per-page horizontal index.
    @State private var feedGeneration = 0

    private var playbackAllowed: Bool {
        isFeedTabActive && isSceneActive && destination == nil
    }

    private var prefetchRequests: [FeedPrefetcher.Request] {
        guard playbackAllowed else { return [] }
        return FeedPrefetcher.requests(in: items, after: currentIndex, baseURL: env.api.baseURL)
    }

    // Ask for another batch while the full prefetch window still fits.
    private var refillIndex: Int? {
        guard playbackAllowed, hasMore, items.indices.contains(currentIndex),
              items.count - currentIndex - 1 <= FeedPrefetcher.postsAhead + 1 else { return nil }
        return currentIndex
    }

    var body: some View {
        GeometryReader { geometry in
            if !items.isEmpty {
                // Read the tab's safe area before extending the pager under the bars.
                let safeInsets = geometry.safeAreaInsets
                FeedPagingScrollView(
                    axis: .vertical,
                    pageCount: items.count,
                    currentIndex: $currentIndex,
                    generation: feedGeneration,
                    preloadAdjacent: playbackAllowed,
                    onIndexChange: { index in
                        guard items.indices.contains(index) else { return }
                        let albumID = items[index].id
                        Task { await env.recordAlbumViewOnce(albumId: albumID) }
                    },
                    onRefresh: { await refresh() },
                    refreshTopInset: safeInsets.top
                ) { index in
                    let album = items[index]
                    FeedAlbumPage(
                        env: env,
                        album: album,
                        isActive: index == currentIndex && playbackAllowed,
                        isMuted: $isMuted,
                        safeInsets: safeInsets,
                        onNavigate: { destination = $0 },
                        onFavorite: { await toggleFavorite(albumID: album.id) }
                    )
                    .id(album.id)
                }
                .ignoresSafeArea(.container)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .onChange(of: prefetchRequests, initial: true) { _, requests in
            prefetcher.update(requests) { [cache = env.mediaCache] request in
                await cache.prefetch(url: request.url, kind: request.kind)
            }
        }
        .onDisappear { prefetcher.stop() }
        .onChange(of: refillIndex, initial: true) { _, index in
            if index != nil { Task { await loadMore() } }
        }
        .toolbar(.hidden, for: .navigationBar)
        // Pages live in separate UIHostingControllers. Push onto the tab's stack here.
        .navigationDestination(item: $destination) { target in
            switch target {
            case .author(let id): AuthorDetailView(env: env, authorId: id)
            case .album(let id): AlbumDetailView(env: env, albumId: id)
            case .tag(let tag): tag.view(in: env)
            }
        }
        .refreshable { await refresh() }
        .task(id: env.connection.state.isConfirmedOffline) {
            guard !env.connection.state.isConfirmedOffline else { return }
            if items.isEmpty { await refresh() }
            else if errorMessage != nil, refillIndex != nil { await loadMore() }
        }
        .overlay {
            if items.isEmpty && env.connection.state.isConfirmedOffline {
                EmptyStateView(title: "You’re offline", message: "The feed will reload when you reconnect.", systemImage: "wifi.slash")
                    .foregroundStyle(.white)
            } else if isLoading && items.isEmpty {
                ProgressView().tint(.white)
            } else if items.isEmpty, errorMessage != nil {
                EmptyStateView(
                    title: "Feed unavailable",
                    message: errorMessage ?? "",
                    systemImage: "wifi.exclamationmark"
                )
                .foregroundStyle(.white)
            }
        }
    }

    private func refresh() async {
        seed = nil
        nextOffset = 0
        hasMore = true
        feedGeneration += 1
        await loadMore(reset: true)
    }

    private func loadMore(reset: Bool = false) async {
        if reset {
            while isLoading {
                try? await Task.sleep(for: .milliseconds(40))
                if Task.isCancelled { return }
            }
        } else if isLoading {
            return
        }
        guard hasMore || reset else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            if env.connection.state.baseURL == nil {
                await env.connection.probeNow(reason: "feed")
                if Task.isCancelled { return }
            }
            let response = try await env.api.feed(
                limit: 10,
                offset: reset ? 0 : nextOffset,
                seed: seed
            )
            if Task.isCancelled { return }
            applyFeedResponse(response, reset: reset)
            errorMessage = nil
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            // Transport retry is handled inside HoneyBaseAPIClient; surface remaining failures.
            errorMessage = error.localizedDescription
        }
    }

    private func applyFeedResponse(_ response: FeedResponse, reset: Bool) {
        seed = response.seed
        nextOffset = response.nextOffset ?? ((reset ? 0 : nextOffset) + response.items.count)
        hasMore = response.hasMore ?? !response.items.isEmpty
        if reset {
            items = response.items
            currentIndex = 0
        } else {
            let existing = Set(items.map(\.id))
            items.append(contentsOf: response.items.filter { !existing.contains($0.id) })
        }
    }

    private func toggleFavorite(albumID: Int) async {
        do {
            guard let album = items.first(where: { $0.id == albumID }) else { return }
            let result = try await env.api.toggleAlbumFavorite(id: albumID, isFavorite: album.isFavorite.map { !$0 })
            if let idx = items.firstIndex(where: { $0.id == albumID }) {
                items[idx].isFavorite = result.isFavorite
            }
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            errorMessage = error.localizedDescription
        }
    }
}
