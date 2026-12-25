import SwiftUI

struct AlbumCoverLink: View {
    let env: AppEnvironment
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
                isFavorite: album.isFavorite == true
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
    let env: AppEnvironment
    let albums: [AlbumCard]
    let width: CGFloat
    let filter: AlbumFilterOption
    var showsArtist = true
    @State private var sortOption: AlbumSortOption = .newest

    var body: some View {
        let displayed = LibraryBrowsing.sortedAlbums(albums, sort: sortOption, filter: filter)
        VStack(spacing: 12) {
            albumHeading(count: displayed.count)
            if displayed.isEmpty {
                Text(filter == .favorites ? "No favorite albums yet" : "No albums yet")
                    .foregroundStyle(.secondary)
                    .padding()
            } else {
                AlbumGrid(env: env, albums: displayed, width: width, showsArtist: showsArtist)
            }
        }
        .padding(.bottom, 24)
    }

    private func albumHeading(count: Int) -> some View {
        HStack(spacing: 7) {
            Text(filter == .favorites ? "Favorites" : "Albums")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(count.formatted())
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.quaternary, in: Capsule())
            Spacer(minLength: 0)
            LibraryMenu(title: "Sort albums by", selection: $sortOption)
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.regular)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
    }
}
