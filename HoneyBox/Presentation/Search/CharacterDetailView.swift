import SwiftUI

struct CharacterDetailView: View {
    @ObservedObject var env: AppEnvironment
    let characterId: Int
    @State private var detail: CharacterDetail?
    @State private var errorMessage: String?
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
                VStack(alignment: .leading, spacing: 16) {
                    if let detail {
                        Text(detail.name)
                            .font(.largeTitle.weight(.bold))
                            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)

                        if let work = detail.work {
                            NavigationLink {
                                WorkDetailView(env: env, workId: work.id)
                            } label: {
                                Label(work.name, systemImage: "books.vertical")
                                    .font(.subheadline)
                            }
                            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
                        }

                        if !(detail.albums ?? []).isEmpty {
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
                                            subtitle: album.author?.name,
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
                }
                .padding(.top, 8)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { albumBrowsingToolbar }
        .task { await load() }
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

    private func load() async {
        do {
            detail = try await env.api.character(id: characterId)
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            errorMessage = error.localizedDescription
        }
    }
}
