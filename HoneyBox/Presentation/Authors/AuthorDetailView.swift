import SwiftUI

struct AuthorDetailView: View {
    @ObservedObject var env: AppEnvironment
    let authorId: Int

    @State private var detail: AuthorDetail?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var sortOption: AlbumSortOption = .newest
    @State private var filterOption: AlbumFilterOption = .all

    private var displayedAlbums: [AlbumCard] {
        LibraryBrowsing.sortedAlbums(
            detail?.albums ?? [],
            sort: sortOption,
            filter: filterOption
        )
    }

    var body: some View {
        GeometryReader { geo in
            let tile = GalleryGridMetrics.albumTileWidth(containerWidth: geo.size.width)
            let columns = Array(
                repeating: GridItem(.fixed(tile), spacing: GalleryGridMetrics.albumSpacing),
                count: 2
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                        .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
                    sources
                        .padding(.horizontal, GalleryGridMetrics.horizontalPadding)

                    if !(detail?.albums ?? []).isEmpty {
                        Label("Albums", systemImage: "rectangle.stack.fill")
                            .font(.headline)
                            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)

                        LazyVGrid(columns: columns, spacing: GalleryGridMetrics.albumSpacing) {
                            ForEach(displayedAlbums) { album in
                                NavigationLink {
                                    AlbumDetailView(env: env, albumId: album.id)
                                } label: {
                                    AlbumCoverTile(
                                        coverURL: env.api.absoluteURL(for: album.coverThumbUrl),
                                        title: album.title,
                                        subtitle: nil,
                                        cardWidth: tile,
                                        cornerRadius: GalleryGridMetrics.albumCorner,
                                        showOverlayText: true
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
                        .padding(.bottom, 24)
                    }
                }
                .padding(.top, 8)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .navigationTitle(detail?.name ?? "Author")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { albumBrowsingToolbar }
        .task { await load() }
        .refreshable { await load() }
        .overlay {
            if isLoading && detail == nil {
                ProgressView()
            }
        }
        .alert("Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ToolbarContentBuilder
    private var albumBrowsingToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Picker("Filter", selection: $filterOption) {
                    ForEach(AlbumFilterOption.allCases) { option in
                        Label(option.title, systemImage: option.systemImage)
                            .tag(option)
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
            }
            .accessibilityLabel("Filter")

            Menu {
                Picker("Sort", selection: $sortOption) {
                    ForEach(AlbumSortOption.allCases) { option in
                        Label(option.title, systemImage: option.systemImage)
                            .tag(option)
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .accessibilityLabel("Sort")
        }
    }

    @ViewBuilder
    private var header: some View {
        if let detail {
            HStack(alignment: .top, spacing: 16) {
                RemoteImageView(
                    url: env.api.absoluteURL(for: detail.avatarUrl),
                    kind: .avatar,
                    maxPointSize: 88
                )
                .frame(width: 88, height: 88)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 6) {
                    Text(detail.name)
                        .font(.title2.weight(.bold))
                    HStack(spacing: 10) {
                        if let albums = detail.albumCount {
                            Label("\(albums)", systemImage: "rectangle.stack")
                        }
                        if let media = detail.mediaCount {
                            Label("\(media)", systemImage: "photo")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    if let bio = detail.bio, !bio.isEmpty {
                        Text(bio)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var sources: some View {
        if let sources = detail?.sources, !sources.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Links", systemImage: "link")
                    .font(.headline)
                ForEach(sources) { source in
                    if let urlString = source.url, let url = URL(string: urlString) {
                        Link(destination: url) {
                            Label("\(source.platform): \(source.handle)", systemImage: "link")
                                .font(.subheadline)
                        }
                    } else {
                        Text("\(source.platform): \(source.handle)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func load() async {
        guard authorId > 0 else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            detail = try await env.api.author(id: authorId)
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            errorMessage = error.localizedDescription
        }
    }
}
