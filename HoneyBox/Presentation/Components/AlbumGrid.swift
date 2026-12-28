import SwiftUI

struct AlbumCoverLink: View {
    @ObservedObject var env: AppEnvironment
    let album: AlbumCard
    let width: CGFloat
    var showsArtist = true

    var body: some View {
        NavigationLink {
            AlbumDetailView(env: env, albumId: album.id)
        } label: {
            AlbumCoverTile(
                coverURL: env.api.absoluteURL(for: album.coverThumbUrl),
                title: album.title,
                subtitle: showsArtist ? album.author?.name : nil,
                cardWidth: width,
                cornerRadius: GalleryGridMetrics.albumCorner,
                isFavorite: env.isFavorite(album)
            )
        }
        .buttonStyle(.plain)
    }
}

struct AlbumGrid: View {
    let env: AppEnvironment
    let albums: [AlbumCard]
    let width: CGFloat
    var showsArtist = true

    var body: some View {
        let count = max(2, Int(width / 180))
        let tile = max(1, GalleryGridMetrics.albumTileWidth(containerWidth: width, columns: count))
        let spacing = GalleryGridMetrics.albumSpacing
        let columns = Array(repeating: GridItem(.fixed(tile), spacing: spacing), count: count)
        LazyVGrid(columns: columns, spacing: spacing) {
            ForEach(albums) { album in
                AlbumCoverLink(env: env, album: album, width: tile, showsArtist: showsArtist)
            }
        }
        .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
    }
}

struct AlbumBrowserSection: View {
    @ObservedObject var env: AppEnvironment
    let albums: [AlbumCard]
    let width: CGFloat
    let filter: AlbumFilterOption
    var source: AlbumQuery.Source? = nil
    var pages: AlbumPages? = nil
    var showsArtist = true
    @AppStorage(AppPreferences.albumSort) private var sortOption: AlbumSortOption = .newest

    private struct FeedSelection: Identifiable {
        let id = UUID()
        let albumIDs: [Int]?
        let catalog: AlbumQuery?
    }
    @State private var selection: FeedSelection?

    private var query: AlbumQuery? {
        guard let source, pages != nil else { return nil }
        let request = AlbumQuery(source: source, filter: filter, sort: sortOption)
        return env.api.supports(request.isSearch ? "scoped_search" : "albums_catalog") ? request : nil
    }

    private func load(_ query: AlbumQuery, more: Bool = false) async {
        guard let pages else { return }
        await pages.load(query, more: more, refresh: pages.error != nil) { cursor in
            if query.isSearch && cursor == nil { try await Task.sleep(for: .milliseconds(250)) }
            return try await env.api.catalog(query, cursor: cursor)
        }
    }

    var body: some View {
        let request = query
        let server = request == nil ? nil : pages
        let ready = server?.query == request
        let loaded = server.map { ready ? $0.items : [] } ?? albums
        let cards = env.admin.remainingAlbums(loaded).map(env.updatedCard)
        let displayed = request != nil
            ? cards.filter { filter.matches($0) }
            : LibraryBrowsing.sortedAlbums(cards, sort: sortOption, filter: filter, motion: env.motion)
        let keys = request != nil || env.api.supports("animation_metadata") ? [] : filter.candidates(in: cards)
        let checking = keys.contains { env.motion[$0] == nil }
        VStack(spacing: 12) {
            albumHeading(displayed)
            if checking { AlbumMotionScan(env: env, keys: keys) }
            if !displayed.isEmpty {
                AlbumGrid(env: env, albums: displayed, width: width, showsArtist: showsArtist)
            } else if !ready || server?.loading == true {
                ProgressView()
            } else if !checking && server?.error == nil && server?.next == nil {
                Text(filter == .all ? "No albums yet" : "No matching albums")
                    .foregroundStyle(.secondary)
                    .padding()
            }
            if let request, let server, ready {
                PageFooter(next: server.next, error: server.error) {
                    await load(request, more: server.next != nil)
                }
            }
        }
        .task(id: env.connection.state.isConfirmedOffline ? nil : request) {
            if let request, !env.connection.state.isConfirmedOffline { await load(request) }
        }
        .padding(.bottom, 24)
        .fullScreenCover(item: $selection) { snapshot in
            NavigationStack {
                FeedView(env: env, albumIDs: snapshot.albumIDs, catalog: snapshot.catalog)
            }
        }
    }

    private func albumHeading(_ displayed: [AlbumCard]) -> some View {
        let count = displayed.count
        return HStack(spacing: 7) {
            Text(filter == .favorites ? "Favorites" : "Albums")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            Text(count.formatted() + (query != nil && pages?.next != nil ? "+" : ""))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.quaternary, in: Capsule())
            Spacer(minLength: 0)
            if displayed.contains(where: { $0.mediaCount != 0 }) {
                Button("Play Feed", systemImage: "play.square.stack.fill") {
                    let ids = query == nil ? displayed.filter { $0.mediaCount != 0 }.map(\.id) : nil
                    selection = FeedSelection(albumIDs: ids, catalog: query)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Open albums in feed")
            }
            if query?.isSearch != true {
                LibraryMenu(title: "Sort albums by", selection: $sortOption)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.regular)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
    }
}
