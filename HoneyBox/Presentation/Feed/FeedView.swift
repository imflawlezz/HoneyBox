import SwiftUI

enum FeedDestination: Hashable {
    case author(Int)
    case album(Int)
    case tag(FeedTag.Destination)
}

/// Retain the full order, restoring evicted album details by ID.
private struct FeedBuffer {
    private(set) var order: [Int] = []
    private(set) var albums: [Int: AlbumDetail] = [:]
    private var seen = Set<Int>()
    private(set) var seed: Int?
    private(set) var nextOffset = 0
    private(set) var nextCursor: String?
    private(set) var hasMore = true

    init(ids: [Int]? = nil) {
        if let ids {
            hasMore = false
            order = ids
        }
    }

    mutating func invalidateDetails() {
        albums.removeAll(keepingCapacity: true)
    }

    mutating func cache(_ album: AlbumDetail, near index: Int) {
        albums[album.id] = album
        trim(near: index)
    }

    mutating func discard(_ ids: Set<Int>, current: Int) -> Int {
        guard !ids.isEmpty else { return current }
        // Keep the same post on screen, or the next surviving one if it was removed.
        let removedBefore = order.prefix(current).count { ids.contains($0) }
        order.removeAll { ids.contains($0) }
        for id in ids { albums.removeValue(forKey: id) }
        // Keep deleted IDs in seen so a frozen cursor cannot reinsert them.
        return min(current - removedBefore, max(0, order.count - 1))
    }

    mutating func append(_ response: FeedResponse, current: Int, cursorMode: Bool) {
        seed = response.seed
        let next = response.nextOffset ?? nextOffset + response.items.count
        let advanced = cursorMode ? response.nextCursor != nil && response.nextCursor != nextCursor : next > nextOffset
        hasMore = advanced && (response.hasMore ?? !response.items.isEmpty)
        nextCursor = cursorMode ? response.nextCursor : nil
        nextOffset = next
        for album in response.items where !album.mediaItems.isEmpty && seen.insert(album.id).inserted {
            order.append(album.id)
            albums[album.id] = album
        }
        trim(near: current)
    }

    private mutating func trim(near current: Int) {
        if albums.count > 62 {
            var keep = Set(order.prefix(10))
            keep.formUnion(order.suffix(36))
            keep.formUnion(order.dropFirst(max(0, current - 2)).prefix(12))
            albums = albums.filter { keep.contains($0.key) }
        }
    }
}

struct FeedView: View {
    @ObservedObject var env: AppEnvironment
    var isFeedTabActive: Bool = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    private let fixedOrder: Bool
    private let catalog: AlbumQuery?
    private var scoped: Bool { fixedOrder || catalog != nil }
    @State private var filter: AlbumFilterOption = .all
    @State private var appliedFilter: AlbumFilterOption = .all
    @State private var years: [Int]?
    @State private var feed: FeedBuffer

    init(env: AppEnvironment, isFeedTabActive: Bool = true, albumIDs: [Int]? = nil, catalog: AlbumQuery? = nil) {
        self.env = env
        self.isFeedTabActive = isFeedTabActive
        fixedOrder = albumIDs != nil
        self.catalog = catalog
        _feed = State(initialValue: FeedBuffer(ids: albumIDs))
    }

    private struct ViewerLaunch: Identifiable {
        let album: AlbumDetail
        let page: Binding<Int>
        var id: Int { album.id }
    }
    private struct EditorLaunch: Identifiable {
        let id: Int
        let editor: AlbumEditorSheet
    }

    @State private var adminTools = AdminAlbumTools()
    @State private var editor: EditorLaunch?
    @State private var loadedRevision = 0
    @State private var viewer: ViewerLaunch?
    @State private var request: Task<FeedResponse, Error>?
    private enum LoadFailure {
        case refresh, more
    }

    @State private var failure: LoadFailure?
    @State private var favoriteError = false
    @State private var currentIndex = 0
    @AppStorage(AppPreferences.feedMuted) private var startMuted = true
    @AppStorage(AppPreferences.feedAhead) private var postsAhead = FeedPrefetcher.postsAhead
    @State private var isMuted = true
    @State private var destination: FeedDestination?
    @State private var prefetcher = FeedPrefetcher()
    @State private var feedGeneration = 0

    private var playbackAllowed: Bool {
        isFeedTabActive && scenePhase == .active && destination == nil && viewer == nil && editor == nil
            && adminTools.deletion == nil && !adminTools.action.running
    }

    private var offline: Bool { env.connection.state.isConfirmedOffline }

    private var upcomingIDs: [Int] {
        guard playbackAllowed, !offline, postsAhead > 1 else { return [] }
        return Array(feed.order.dropFirst(currentIndex + 2).prefix(postsAhead - 1))
    }

    private var prefetchRequests: [FeedPrefetcher.Request] {
        FeedPrefetcher.requests(for: upcomingIDs.compactMap { feed.albums[$0] }, baseURL: env.api.baseURL)
    }

    private struct LoadKey: Equatable {
        let offline: Bool
        let filter: AlbumFilterOption
    }

    private struct PrefetchKey: Equatable {
        let ids: [Int]
        let generation: Int
    }

    private struct Refill: Equatable {
        let index: Int
        let cursor: String?
        let offset: Int
    }

    private var refill: Refill? {
        guard playbackAllowed, !offline, appliedFilter == filter, feed.hasMore, feed.seed != nil,
              feed.order.count - currentIndex - 1 <= postsAhead + 1 else { return nil }
        return Refill(index: currentIndex, cursor: feed.nextCursor, offset: feed.nextOffset)
    }

    var body: some View {
        GeometryReader { geometry in
            if !feed.order.isEmpty {
                pager(insets: geometry.safeAreaInsets)
                    .ignoresSafeArea(.container)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .overlay {
            if feed.order.isEmpty { emptyFeed }
        }
        .overlay(alignment: .topLeading) {
            if scoped {
                Button("Close feed", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .environment(\.colorScheme, .dark)
                    .padding(.leading, 14)
                    .padding(.top, 4)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !scoped && env.api.supports("feed_filters") {
                AlbumFilterMenu(filter: $filter, facetYears: years)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .environment(\.colorScheme, .dark)
                    .padding(.trailing, 14)
                    .padding(.top, 4)
                    .task(id: offline) {
                        guard !offline, years == nil, env.api.supports("albums_facets") else { return }
                        years = try? await env.api.catalog(AlbumQuery(), cursor: nil, limit: 1).facets?.years
                    }
            }
        }
        .fullScreenCover(item: $viewer) { launch in
            MediaViewerView(env: env, album: launch.album, startIndex: launch.page.wrappedValue) { index in
                launch.page.wrappedValue = index
                viewer = nil
            }
        }
        .modifier(AdminDeletionControls(store: env.admin, tools: adminTools))
        .adminOperation(adminTools.action)
        .sheet(item: $editor) { launch in
            if env.adminEnabled {
                AlbumEditor(env: env, id: launch.id, editor: launch.editor, queue: false, advance: {})
            }
        }
        .onChange(of: playbackAllowed && !offline ? env.catalogRevision : nil, initial: true) { _, revision in
            guard let revision, revision != loadedRevision else { return }
            let needsReload = loadedRevision < env.admin.lastReloadRevision
            loadedRevision = revision
            guard !feed.order.isEmpty else { return }
            let previousCount = feed.order.count
            discard(env.admin.removedAlbums)
            guard needsReload || previousCount != feed.order.count else { return }
            request?.cancel()
            request = nil
            if needsReload { feed.invalidateDetails() }
            feedGeneration += 1
            if !fixedOrder && (feed.order.isEmpty || refill != nil) {
                Task { await load(reset: feed.order.isEmpty) }
            }
        }
        .task(id: PrefetchKey(ids: upcomingIDs, generation: feedGeneration)) {
            let missing = upcomingIDs.filter { feed.albums[$0] == nil }
            guard !missing.isEmpty else { return }
            if env.api.supports("albums_batch") {
                guard let batch = try? await env.api.albumBatch(ids: missing), !Task.isCancelled else { return }
                var unavailable = Set(batch.missingIds)
                for album in batch.items {
                    if album.mediaItems.isEmpty { unavailable.insert(album.id) }
                    else { feed.cache(album, near: currentIndex) }
                }
                discard(unavailable)
                return
            }
            guard fixedOrder else { return }
            for id in missing {
                if Task.isCancelled { return }
                do {
                    let album = try await env.api.album(id: id)
                    guard !Task.isCancelled else { return }
                    if album.mediaItems.isEmpty { discard([id]) }
                    else { feed.cache(album, near: currentIndex) }
                } catch HoneyBaseAPIError.httpStatus(404, _) {
                    if !Task.isCancelled { discard([id]) }
                } catch {
                    continue
                }
            }
        }
        .onChange(of: startMuted, initial: true) { _, value in isMuted = value }
        .onChange(of: prefetchRequests, initial: true) { _, requests in
            let near = feed.order.dropFirst(currentIndex).prefix(2).compactMap { feed.albums[$0] }
            let keep = playbackAllowed && !offline ? FeedPrefetcher.requests(for: near, baseURL: env.api.baseURL) : []
            prefetcher.update(requests, retaining: keep) { [cache = env.mediaCache] request in
                await cache.prefetch(url: request.url, kind: request.kind)
            }
        }
        .onDisappear {
            prefetcher.stop()
            request?.cancel()
            request = nil
        }
        .onChange(of: refill, initial: true) { _, target in
            if let target {
                Task { if target == refill { await load(reset: false) } }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $destination) { target in
            switch target {
            case .author(let id): AuthorDetailView(env: env, authorId: id)
            case .album(let id): AlbumDetailView(env: env, albumId: id)
            case .tag(let tag): tag.view(in: env)
            }
        }
        .refreshable { await load(reset: true) }
        .task(id: LoadKey(offline: offline, filter: filter)) {
            guard !fixedOrder, !offline else { return }
            if appliedFilter != filter {
                request?.cancel()
                feed = FeedBuffer()
                currentIndex = 0
                feedGeneration += 1
                appliedFilter = filter
            }
            if feed.order.isEmpty { await load(reset: true) }
        }
        .overlay(alignment: .top) {
            if !feed.order.isEmpty, !offline, let failure {
                Button {
                    Task { await load(reset: failure == .refresh) }
                } label: {
                    Label(failure == .refresh ? "Retry refresh" : "Retry loading more posts", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glass)
                .padding(.top, 6)
            }
        }
        .alert("Couldn’t update favorites", isPresented: $favoriteError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func pager(insets: EdgeInsets) -> some View {
        // UIKit may lay out an old page count during refresh. Capture matching data.
        let buffer = feed
        let refresh: () async -> Void = { await load(reset: true) }
        return FeedPagingScrollView(
            axis: .vertical, pageCount: buffer.order.count, currentIndex: $currentIndex,
            generation: feedGeneration, preloadAdjacent: playbackAllowed,
            onRefresh: fixedOrder ? nil : refresh, refreshTopInset: insets.top
        ) { index in
            let id = buffer.order[index]
            let active = index == currentIndex && playbackAllowed
            FeedPost(env: env, id: id, cached: buffer.albums[id], onMissing: { discard([id]) }) { album in
                FeedAlbumPage(
                    env: env, album: album, isActive: active,
                    preloadVideo: playbackAllowed && index == currentIndex + 1,
                    isMuted: $isMuted, safeInsets: insets,
                    onNavigate: { destination = $0 },
                    onFavorite: { await toggleFavorite(album) },
                    onEdit: { editor = EditorLaunch(id: album.id, editor: $0) },
                    onDelete: {
                        guard env.adminEnabled, !offline, !env.admin.saving else { return }
                        adminTools.deletion = .init(album)
                    },
                    onOpenViewer: { viewer = ViewerLaunch(album: album, page: $0) },
                    showsClose: scoped, isInViewer: viewer?.id == id
                )
            }
            .id(id)
        }
    }

    private func discard(_ ids: Set<Int>) {
        guard !ids.isEmpty else { return }
        currentIndex = feed.discard(ids, current: currentIndex)
    }

    @ViewBuilder
    private var emptyFeed: some View {
        if offline {
            EmptyStateView(title: "You’re offline", message: "The feed will reload when you reconnect.", systemImage: "wifi.slash")
                .foregroundStyle(.white)
        } else if fixedOrder {
            ContentUnavailableView("No posts available", systemImage: "photo.stack")
                .environment(\.colorScheme, .dark)
        } else if request != nil || (feed.seed == nil && failure == nil) {
            ProgressView().tint(.white)
        } else {
            ContentUnavailableView {
                Label(failure == nil ? (filter == .all ? "No posts yet" : "No matching posts") : "Feed unavailable",
                      systemImage: failure == nil ? "photo.stack" : "wifi.exclamationmark")
            } actions: {
                if filter != .all {
                    Button("Reset Filters") { filter = .all }
                        .buttonStyle(.glass)
                }
                Button("Reload") { Task { await load(reset: true) } }
                    .buttonStyle(.glass)
            }
            .environment(\.colorScheme, .dark)
        }
    }

    private func load(reset: Bool) async {
        guard !fixedOrder, !Task.isCancelled else { return }
        if reset {
            request?.cancel()
        } else if request != nil || !feed.hasMore {
            return
        }
        let offset = reset ? 0 : feed.nextOffset
        let seed = reset ? nil : feed.seed
        let cursor = reset ? nil : feed.nextCursor
        let selectedFilter = filter
        let task = Task<FeedResponse, Error> { [api = env.api] in
            if let catalog {
                let page = try await api.catalogFeed(catalog, cursor: cursor)
                return FeedResponse(seed: 0, items: page.items, hasMore: page.hasMore, nextCursor: page.nextCursor)
            }
            do {
                return try await api.feed(limit: 10, offset: offset, seed: seed, cursor: cursor, filter: selectedFilter)
            } catch HoneyBaseAPIError.httpStatus(410, _) where cursor != nil {
                // Restart the expired session while keeping already visible posts in place.
                return try await api.feed(limit: 10, filter: selectedFilter)
            }
        }
        request = task
        failure = nil
        defer { if request == task { request = nil } }
        do {
            let response = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: { task.cancel() }
            guard request == task, !Task.isCancelled, selectedFilter == filter else { return }
            let cursorMode = catalog != nil || env.api.supports("feed_cursor")
            if reset {
                var updated = FeedBuffer()
                updated.append(response, current: 0, cursorMode: cursorMode)
                feed = updated
                currentIndex = 0
                feedGeneration += 1
            } else {
                feed.append(response, current: currentIndex, cursorMode: cursorMode)
            }
        } catch {
            guard request == task, !TaskCancellation.isCancellation(error) else { return }
            failure = reset ? .refresh : .more
        }
    }

    private func toggleFavorite(_ album: AlbumDetail) async {
        do {
            try await env.toggleFavorite(album)
        } catch {
            if !TaskCancellation.isCancellation(error) { favoriteError = true }
        }
    }
}

private struct FeedPost<Content: View>: View {
    @ObservedObject var env: AppEnvironment
    let id: Int
    let cached: AlbumDetail?
    let onMissing: () -> Void
    @ViewBuilder let content: (AlbumDetail) -> Content
    @State private var restored: AlbumDetail?
    @State private var error: String?
    @State private var retry = 0

    var body: some View {
        let offline = env.connection.state.isConfirmedOffline
        Group {
            if let album = cached ?? restored {
                if album.mediaItems.isEmpty {
                    ContentUnavailableView("No media", systemImage: "photo.on.rectangle")
                        .environment(\.colorScheme, .dark)
                } else {
                    content(album)
                }
            } else {
                DetailPlaceholder(offline: offline, error: error) { retry += 1 }
                    .environment(\.colorScheme, .dark)
            }
        }
        .task(id: "\(id)|\(retry)|\(offline)|\(cached == nil)") {
            guard !offline, cached == nil, restored == nil else { return }
            error = nil
            do {
                let album = try await env.api.album(id: id)
                try Task.checkCancellation()
                if album.mediaItems.isEmpty { onMissing() }
                else { restored = album }
            } catch HoneyBaseAPIError.httpStatus(404, _) {
                if !Task.isCancelled { onMissing() }
            } catch {
                if !TaskCancellation.isCancellation(error) { self.error = error.localizedDescription }
            }
        }
    }
}
