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
        GeometryReader { geo in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, album in
                        FeedAlbumPage(
                            env: env,
                            album: album,
                            isActive: index == currentIndex,
                            isMuted: $isMuted,
                            onFavorite: { await toggleFavorite(albumID: album.id) },
                            onOpenAlbum: {}
                        )
                        .frame(width: geo.size.width, height: geo.size.height)
                        .id(album.id)
                        .onAppear {
                            currentIndex = index
                            Task { await env.recordAlbumViewOnce(albumId: album.id) }
                            if index >= items.count - 3 {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .refreshable { await refresh() }
            .background(Color.black)
        }
        .ignoresSafeArea(edges: .bottom)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isMuted.toggle()
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
            }
        }
        .task {
            if items.isEmpty {
                await refresh()
            }
        }
        .overlay {
            if isLoading && items.isEmpty {
                ProgressView().tint(.white)
            } else if items.isEmpty, let errorMessage {
                EmptyStateView(title: "Фид недоступен", message: errorMessage, systemImage: "wifi.exclamationmark")
                    .foregroundStyle(.white)
            }
        }
    }

    private func refresh() async {
        seed = nil
        nextOffset = 0
        hasMore = true
        items = []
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
            }
            let response = try await env.api.feed(limit: 10, offset: reset ? 0 : nextOffset, seed: seed)
            seed = response.seed
            nextOffset = response.nextOffset ?? ((reset ? 0 : nextOffset) + response.items.count)
            hasMore = response.hasMore ?? !response.items.isEmpty
            if reset {
                items = response.items
            } else {
                let existing = Set(items.map(\.id))
                items.append(contentsOf: response.items.filter { !existing.contains($0.id) })
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleFavorite(albumID: Int) async {
        do {
            let result = try await env.api.toggleAlbumFavorite(id: albumID)
            if let idx = items.firstIndex(where: { $0.id == albumID }) {
                items[idx].isFavorite = result.isFavorite
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
