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
        after first: [AlbumCard], authors: [AuthorSummary],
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
                    guard seen.insert(album.id).inserted else { continue }
                    if album.author == nil { album.author = ref }
                    rest.append(album)
                }
                if let next = pending.next() {
                    group.addTask { try await load(next.id) }
                }
            }
        }
        return rest.sorted {
            if $0.releaseDate == $1.releaseDate { return $0.id > $1.id }
            return ($0.releaseDate ?? "") > ($1.releaseDate ?? "")
        }
    }
}

struct HomeAlbumsView: View {
    @ObservedObject var env: AppEnvironment
    let section: HomeAlbumSection
    let preview: [AlbumCard]

    @State private var albums: [AlbumCard]?
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var errorMessage: String?

    var body: some View {
        GeometryReader { geo in
            let count = max(2, Int(geo.size.width / 180))
            let width = GalleryGridMetrics.albumTileWidth(containerWidth: geo.size.width, columns: count)
            let spacing = GalleryGridMetrics.albumSpacing
            let columns = Array(repeating: GridItem(.fixed(width), spacing: spacing), count: count)
            ScrollView {
                LazyVGrid(columns: columns, spacing: spacing) {
                    ForEach(albums ?? preview) { album in
                        HomeAlbumLink(env: env, album: album, width: width)
                    }
                }
                .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
                .padding(.vertical, 12)
                if isLoading {
                    ProgressView().padding()
                }
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.secondary)
                    Button("Try Again") { Task { await load() } }
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(section.rawValue)
        .overlay {
            if hasLoaded && albums?.isEmpty == true && !isLoading && errorMessage == nil {
                if section == .favorites {
                    EmptyStateView(title: "No Favorites", message: "Tap the heart on an album to save it here.", systemImage: "heart")
                } else if section == .lastWatched {
                    EmptyStateView(title: "No Last Watched", message: "Albums you open will appear here.", systemImage: "clock")
                } else {
                    EmptyStateView(title: "No Albums", message: "New albums will appear here.")
                }
            }
        }
        .task { if !hasLoaded { await load() } }
        .refreshable { await load() }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let home = try await env.api.home(
                recentLimit: section == .latest ? 100 : 1,
                favoritesLimit: section == .favorites ? 100 : 1,
                recentlyViewedLimit: section == .lastWatched ? 100 : 1,
                randomLimit: section == .random ? 100 : 1
            )
            var first = section.albums(in: home)
            if section == .random, first.isEmpty {
                first = try await env.api.randomAlbums(limit: 100)
            }
            albums = first
            if section == .latest || section == .favorites, first.count < section.total(in: home) {
                let authors = home.authors.count < home.stats.authors ? try await env.api.authors() : home.authors
                let rest = try await section.remainingAlbums(after: first, authors: authors) { [api = env.api] id in
                    try await api.author(id: id)
                }
                albums = first + rest
            }
            hasLoaded = true
        } catch {
            if !TaskCancellation.isCancellation(error) { errorMessage = error.localizedDescription }
        }
    }
}

struct HomeAlbumLink: View {
    let env: AppEnvironment
    let album: AlbumCard
    let width: CGFloat

    var body: some View {
        NavigationLink {
            AlbumDetailView(env: env, albumId: album.id)
        } label: {
            AlbumCoverTile(
                coverURL: env.api.absoluteURL(for: album.coverThumbUrl),
                title: album.title,
                subtitle: album.author?.name,
                cardWidth: width,
                cornerRadius: GalleryGridMetrics.albumCorner
            )
        }
        .buttonStyle(.plain)
    }
}
