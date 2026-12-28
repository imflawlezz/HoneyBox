import SwiftUI

enum HomeAlbumSection: String {
    case latest = "Newest"
    case lastWatched = "Last Watched"
    case favorites = "Favorites"
    case random = "Random"

    var symbol: String {
        switch self {
        case .latest: return "clock.fill"
        case .lastWatched: return "clock.arrow.trianglehead.counterclockwise.rotate.90"
        case .favorites: return "heart.fill"
        case .random: return "shuffle"
        }
    }

    var color: Color {
        switch self {
        case .latest: return .orange
        case .lastWatched: return .teal
        case .favorites: return .pink
        case .random: return .purple
        }
    }

    func albums(in home: HomeResponse) -> [AlbumCard] {
        switch self {
        case .latest: return home.recentAlbums
        case .lastWatched: return home.recentlyViewedAlbums
        case .favorites: return home.favoriteAlbums
        case .random: return home.randomAlbums
        }
    }

    func total(in home: HomeResponse) -> Int {
        switch self {
        case .latest: return home.stats.albums
        case .lastWatched: return home.recentlyViewedAlbums.count
        case .favorites: return home.stats.favoriteAlbums
        case .random: return home.randomAlbums.count
        }
    }

    // /api/home stops at 100 and has no offset. Keep its order, then fill in
    // the rest from the complete author catalogs, four requests at a time.
    func remainingAlbums(
        after first: [AlbumCard], authors: [AuthorSummary], total: Int,
        load: @escaping @MainActor @Sendable (Int) async throws -> AuthorDetail
    ) async throws -> [AlbumCard] {
        let included = Dictionary(grouping: first, by: { $0.authorId ?? $0.author?.id })
        var pending = authors.filter { author in
            author.albumCount != (included[author.id]?.count ?? 0)
        }.makeIterator()
        var seen = Set(first.map(\.id))
        var rest: [AlbumCard] = []
        try await withThrowingTaskGroup(of: AuthorDetail.self) { group in
            for _ in 0..<4 {
                guard let author = pending.next() else { break }
                group.addTask { try await load(author.id) }
            }
            while let author = try await group.next() {
                try Task.checkCancellation()
                let ref = AuthorRef(id: author.id, slug: author.slug, name: author.name, avatarUrl: author.avatarUrl)
                for var album in author.albums {
                    if self == .favorites && album.isFavorite != true { continue }
                    if self == .lastWatched && (album.lastViewedAt ?? "").isEmpty { continue }
                    guard seen.insert(album.id).inserted else { continue }
                    if album.author == nil { album.author = ref }
                    rest.append(album)
                }
                if self == .favorites && seen.count >= total {
                    group.cancelAll()
                    break
                }
                if let next = pending.next() {
                    group.addTask { try await load(next.id) }
                }
            }
        }
        return rest.sorted {
            let lhs = self == .lastWatched ? $0.lastViewedAt : $0.releaseDate
            let rhs = self == .lastWatched ? $1.lastViewedAt : $1.releaseDate
            if lhs == rhs { return $0.id > $1.id }
            return (lhs ?? "") > (rhs ?? "")
        }
    }
}

struct HomeAlbumsView: View {
    @ObservedObject var env: AppEnvironment
    let section: HomeAlbumSection
    let preview: [AlbumCard]

    @State private var albums: [AlbumCard]?
    @State private var isLoading = false
    @State private var loadedAll = false
    @State private var deferredFavorites: HomeResponse?
    @State private var expandFavorites = false
    @State private var errorMessage: String?
    @AppStorage(AppPreferences.listMode) private var listMode = false
    @State private var headerVisible = true
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var filter: AlbumFilterOption = .all
    @State private var pages = AlbumPages()

    private var catalog: AlbumQuery? {
        guard env.api.supports("albums_catalog") else { return nil }
        switch section {
        case .latest: return AlbumQuery(filter: filter)
        case .favorites: return AlbumQuery(source: .favorites, filter: filter)
        case .lastWatched: return AlbumQuery(source: .history, filter: filter)
        case .random: return nil
        }
    }

    @State private var loadedRevision = 0

    private struct LoadKey: Equatable {
        let revision: Int
        let catalog: AlbumQuery?
        let offline: Bool
        let expand: Bool
    }

    private func loadPage(_ query: AlbumQuery, more: Bool = false, refresh: Bool = false) async {
        await pages.load(query, more: more, refresh: refresh) { cursor in
            try await env.api.catalog(query, cursor: cursor)
        }
    }

    private var loadedCards: [AlbumCard] {
        let current: [AlbumCard]
        if let catalog {
            current = pages.query == catalog ? pages.items : []
        } else {
            current = albums ?? preview
        }
        let cards = env.admin.remainingAlbums(current).map(env.updatedCard)
        switch section {
        case .favorites: return cards.filter { $0.isFavorite == true }
        case .lastWatched:
            // Reflect confirmed visits without discarding the user's loaded pages or cursor.
            return cards.sorted { ($0.lastViewedAt ?? "") > ($1.lastViewedAt ?? "") }
        default: return cards
        }
    }

    var body: some View {
        let collection = loadedCards
        let items = filter == .all ? collection : collection.filter { filter.matches($0, motion: env.motion) }
        let keys = catalog != nil || env.api.supports("animation_metadata") || filter.media == .any ? [] : filter.candidates(in: collection)
        let checking = keys.contains { env.motion[$0] == nil }
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 16) {
                    if checking { AlbumMotionScan(env: env, keys: keys) }
                    if !items.isEmpty {
                        collectionHeader(items, width: geo.size.width)
                            .onScrollVisibilityChange { headerVisible = $0 }
                        if let errorMessage, !expandFavorites { retryRow(errorMessage) }
                        if listMode {
                            albumList(items)
                        } else {
                            AlbumGrid(env: env, albums: items, width: geo.size.width)
                        }
                        if expandFavorites {
                            if isLoading { ProgressView() }
                            if let errorMessage { retryRow(errorMessage) }
                        }
                    }
                    if let catalog, pages.query == catalog, pages.next != nil || !items.isEmpty {
                        PageFooter(next: pages.next, error: pages.error) {
                            await loadPage(catalog, more: pages.next != nil, refresh: true)
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .onScrollGeometryChange(for: Bool.self) { scroll in
                deferredFavorites != nil &&
                    scroll.visibleRect.maxY + scroll.containerSize.height * 2 >= scroll.contentSize.height
            } action: { _, nearEnd in
                if nearEnd { expandFavorites = true }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(headerVisible && !items.isEmpty ? "" : section.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ConnectionToolbar(connection: env.connection)
            if !collection.isEmpty || filter != .all {
                AlbumFilterToolbar(filter: $filter, albums: collection, showFavorites: section != .favorites,
                                   facetYears: pages.years)
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        listMode.toggle()
                    } label: {
                        Image(systemName: listMode ? "square.grid.2x2" : "list.bullet")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(listMode ? "Show grid" : "Show list")
                }
            }
        }
        .overlay {
            if items.isEmpty && !checking && pages.next == nil {
                if isLoading || pages.loading || pages.query != catalog {
                    ProgressView()
                } else if env.connection.state.isConfirmedOffline {
                    EmptyStateView(title: "Collection unavailable", message: "Your albums will appear when the server reconnects.")
                } else if let message = pages.error ?? errorMessage {
                    retryRow(message)
                } else if filter != .all {
                    ContentUnavailableView {
                        Label("No matching albums", systemImage: "line.3.horizontal.decrease")
                    } actions: {
                        Button("Reset Filters") { filter = .all }
                            .buttonStyle(.glass)
                    }
                } else if section == .favorites {
                    EmptyStateView(title: "No Favorites", message: "Tap the heart on an album to save it here.", systemImage: "heart")
                } else if section == .lastWatched {
                    EmptyStateView(title: "No history yet", message: "Albums you open will appear here.", systemImage: section.symbol)
                } else {
                    EmptyStateView(title: "No Albums", message: "New albums will appear here.")
                }
            }
        }
        .task(id: LoadKey(revision: env.admin.lastReloadRevision, catalog: catalog, offline: env.connection.state.isConfirmedOffline, expand: expandFavorites)) {
            guard !env.connection.state.isConfirmedOffline else { return }
            let revision = env.admin.lastReloadRevision
            if section == .random, albums != nil, loadedRevision == revision { return }
            await load(refresh: loadedRevision != revision)
            if !Task.isCancelled { loadedRevision = revision }
        }
        .onChange(of: filter) {
            if deferredFavorites != nil { expandFavorites = true }
        }
        .refreshable { await load(refresh: true) }
    }

    private func collectionHeader(_ items: [AlbumCard], width: CGFloat) -> some View {
        let covers = Array(items.artworkPaths.prefix(3))
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Image(systemName: section.symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(section.color)
                    .frame(width: 42, height: 42)
                    .background(.background.opacity(0.7), in: Circle())
                    .padding(.bottom, 8)
                Text(section.rawValue)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    let count = filter == .all ? deferredFavorites?.stats.favoriteAlbums ?? items.count : items.count
                    Text(pages.next != nil ? "\(count.formatted())+ albums" : (count == 1 ? "1 album" : "\(count.formatted()) albums"))
                    if isLoading || pages.loading { ProgressView().controlSize(.mini) }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize && !covers.isEmpty {
                let size = min(90, width * 0.19)
                AlbumCoverStack(env: env, covers: covers, size: size)
            }
        }
        .padding(20)
        .background {
            LinearGradient(
                colors: [section.color.opacity(0.1), section.color.opacity(0.29)],
                startPoint: .bottomLeading, endPoint: .topTrailing
            )
        }
        .clipShape(.rect(cornerRadius: 26))
        .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
    }

    private func albumList(_ items: [AlbumCard]) -> some View {
        LazyVStack(spacing: 9) {
            ForEach(items) { album in
                NavigationLink {
                    AlbumDetailView(env: env, albumId: album.id)
                } label: {
                    HStack(spacing: 12) {
                        ConstrainedFillImage(url: env.api.absoluteURL(for: album.coverThumbUrl), pointSize: 84, cornerRadius: 12)
                            .frame(width: 66, height: 84)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(album.title)
                                .font(.system(.headline, design: .rounded, weight: .semibold))
                                .lineLimit(2)
                            if let name = album.author?.name {
                                Text(name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            let date = section == .lastWatched ? album.lastViewedAt : album.releaseDate
                            if let formatted = HoneyDateFormatting.displayDate(fromISODate: date), date != album.title {
                                Label(formatted, systemImage: section == .lastWatched ? "clock" : "calendar")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if env.isFavorite(album) {
                            Image(systemName: "heart.fill").foregroundStyle(.red).accessibilityLabel("Favorite")
                        }
                        Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
                    }
                    .padding(10)
                    .padding(.trailing, 4)
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
                    .contentShape(.rect(cornerRadius: 20))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
    }

    private func retryRow(_ message: String) -> some View {
        VStack(spacing: 10) {
            Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Try Again") { Task { await load(refresh: true) } }
                .buttonStyle(.glass)
        }
        .padding()
    }

    private func load(refresh: Bool = false) async {
        if let catalog {
            await loadPage(catalog, refresh: refresh)
            return
        }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let home: HomeResponse
            if expandFavorites, !refresh, let deferredFavorites {
                home = deferredFavorites
            } else {
                home = try await env.api.home(
                    recentLimit: section == .latest ? 100 : 1,
                    favoritesLimit: section == .favorites ? 100 : 1,
                    recentlyViewedLimit: section == .lastWatched ? 100 : 1,
                    randomLimit: section == .random ? 100 : 1
                )
            }
            var first = section.albums(in: home)
            if section == .random, first.isEmpty {
                first = try await env.api.randomAlbums(limit: 100)
            }
            try Task.checkCancellation()
            deferredFavorites = nil
            if section == .favorites && refresh { env.cacheFavorites(nil) }
            let needsMore = section == .lastWatched
                ? first.count == 100 && home.stats.albums > first.count
                : first.count < section.total(in: home)
            if needsMore {
                if section == .favorites {
                    if let cached = env.cachedFavorites(first: first, total: home.stats.favoriteAlbums) {
                        albums = cached
                        return
                    }
                    // Legacy favorites have no cursor. Load artist pages only on demand.
                    if !expandFavorites && filter == .all && !first.isEmpty {
                        albums = first
                        deferredFavorites = home
                        return
                    }
                }
                // Returning from an album usually only changes the first page.
                // Reuse the tail instead of requesting every artist again.
                if section != .favorites, !refresh, loadedAll, let previous = albums,
                   section == .lastWatched || (previous.count == section.total(in: home)
                    && previous.prefix(first.count).map(\.id) == first.map(\.id)) {
                    let shown = Set(first.map(\.id))
                    albums = first + previous.filter { !shown.contains($0.id) }
                    return
                }
                if albums == nil { albums = first }
                let authors = home.authors.count < home.stats.authors ? try await env.api.authors() : home.authors
                let rest = try await section.remainingAlbums(after: first, authors: authors, total: section.total(in: home)) { [api = env.api] id in
                    try await api.author(id: id)
                }
                try Task.checkCancellation()
                albums = first + rest
                if section == .favorites, albums?.count == home.stats.favoriteAlbums {
                    env.cacheFavorites(albums)
                }
            } else {
                albums = first
            }
            loadedAll = true
        } catch {
            if !TaskCancellation.isCancellation(error) { errorMessage = error.localizedDescription }
        }
    }
}

struct AlbumCoverStack: View {
    let env: AppEnvironment
    let covers: [String]
    let size: CGFloat

    var body: some View {
        ZStack {
            ForEach(Array(covers.enumerated().reversed()), id: \.offset) { index, path in
                let step = Double(index) - Double(covers.count - 1) / 2
                ConstrainedFillImage(url: env.api.absoluteURL(for: path), pointSize: size * 4 / 3, cornerRadius: 11)
                    .frame(width: size, height: size * 4 / 3)
                    .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(0.5)) }
                    .shadow(color: .black.opacity(0.23), radius: 5, y: 3)
                    .rotationEffect(.degrees(13 * step))
                    .offset(x: CGFloat(step) * size * 0.29, y: step == 0 ? -3 : 2)
            }
        }
        .frame(width: size * 1.65)
        .accessibilityHidden(true)
    }
}
