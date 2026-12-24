import SwiftUI

struct FeedView: View {
    @ObservedObject var env: AppEnvironment
    @State private var items: [AlbumDetail] = []
    @State private var seed: Int?
    @State private var nextOffset = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var currentIndex = 0
    @State private var isMuted = true

    var body: some View {
        GeometryReader { proxy in
            // Insets from the tab content (includes status bar + tab bar clearance).
            let topInset = proxy.safeAreaInsets.top
            let bottomInset = proxy.safeAreaInsets.bottom
            // Exact full-screen page size: extend under status bar and tab bar.
            let pageWidth = proxy.size.width
            let pageHeight = proxy.size.height + topInset + bottomInset

            ZStack {
                Color.black

                if !items.isEmpty {
                    VerticalPagingScrollView(
                        pageCount: items.count,
                        currentIndex: $currentIndex,
                        onIndexChange: { index in
                            guard items.indices.contains(index) else { return }
                            Task { await env.recordAlbumViewOnce(albumId: items[index].id) }
                            if index >= items.count - 3 {
                                Task { await loadMore() }
                            }
                        }
                    ) { index in
                        FeedAlbumPage(
                            env: env,
                            album: items[index],
                            isActive: index == currentIndex,
                            isMuted: $isMuted,
                            topInset: topInset,
                            bottomInset: bottomInset,
                            onFavorite: { await toggleFavorite(albumID: items[index].id) }
                        )
                        .frame(width: pageWidth, height: pageHeight)
                        .clipped()
                    }
                    .frame(width: pageWidth, height: pageHeight)
                    .clipped()
                }
            }
            .frame(width: pageWidth, height: pageHeight)
            .offset(y: -topInset)
            .clipped()
        }
        .background(Color.black)
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await refresh() }
        .task {
            if items.isEmpty { await refresh() }
        }
        .overlay {
            if isLoading && items.isEmpty {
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
        await loadMore(reset: true)
    }

    private func loadMore(reset: Bool = false) async {
        guard !isLoading else { return }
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
            errorMessage = nil
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            await env.connection.probeNow(reason: "feed-retry")
            if Task.isCancelled { return }
            do {
                let response = try await env.api.feed(
                    limit: 10,
                    offset: reset ? 0 : nextOffset,
                    seed: seed
                )
                if Task.isCancelled { return }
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
                errorMessage = nil
            } catch {
                if TaskCancellation.isCancellation(error) { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func toggleFavorite(albumID: Int) async {
        do {
            let result = try await env.api.toggleAlbumFavorite(id: albumID)
            if let idx = items.firstIndex(where: { $0.id == albumID }) {
                items[idx].isFavorite = result.isFavorite
            }
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            errorMessage = error.localizedDescription
        }
    }
}
