import SwiftUI

/// Captures real Dynamic Island / tab-bar insets from a GeometryReader that does
/// **not** use `.ignoresSafeArea()`. Hosted feed cards get `safeAreaInsets == 0`
/// (UIHostingController + UIScrollView), so chrome must use these measured values.
private struct FeedSafeAreaKey: PreferenceKey {
    static let defaultValue = EdgeInsets()
    static func reduce(value: inout EdgeInsets, nextValue: () -> EdgeInsets) {
        value = nextValue()
    }
}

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
    /// Measured outside `.ignoresSafeArea()` — never trust hosted SwiftUI safe areas.
    @State private var safeInsets = EdgeInsets()

    var body: some View {
        ZStack {
            // Probe stays in the tab’s safe layout region so insets stay real
            // (Dynamic Island top + Liquid Glass tab bar bottom).
            GeometryReader { proxy in
                Color.clear.preference(
                    key: FeedSafeAreaKey.self,
                    value: EdgeInsets(
                        top: proxy.safeAreaInsets.top,
                        leading: proxy.safeAreaInsets.leading,
                        bottom: proxy.safeAreaInsets.bottom,
                        trailing: proxy.safeAreaInsets.trailing
                    )
                )
            }
            .allowsHitTesting(false)

            Color.black.ignoresSafeArea()

            if !items.isEmpty {
                VerticalPagingScrollView(
                    pageCount: items.count,
                    currentIndex: $currentIndex,
                    safeInsets: safeInsets,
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
                        safeInsets: safeInsets,
                        onFavorite: { await toggleFavorite(albumID: items[index].id) }
                    )
                }
                // Only the pager paints under Island / tab bar; chrome uses `safeInsets`.
                .ignoresSafeArea()
            }
        }
        .onPreferenceChange(FeedSafeAreaKey.self) { safeInsets = $0 }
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
