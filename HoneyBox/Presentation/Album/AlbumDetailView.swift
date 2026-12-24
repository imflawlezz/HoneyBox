import SwiftUI

struct AlbumDetailView: View {
    @ObservedObject var env: AppEnvironment
    let albumId: Int

    @State private var album: AlbumDetail?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var viewerIndex: Int?
    @State private var isFavorite = false

    var body: some View {
        GeometryReader { geo in
            let tile = GalleryGridMetrics.mediaTileWidth(containerWidth: geo.size.width)
            let columns = Array(
                repeating: GridItem(.fixed(tile), spacing: GalleryGridMetrics.mediaSpacing),
                count: 3
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let album {
                        header(album)
                            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)

                        LazyVGrid(columns: columns, spacing: GalleryGridMetrics.mediaSpacing) {
                            ForEach(Array(album.mediaItems.enumerated()), id: \.element.id) { index, media in
                                Button {
                                    viewerIndex = index
                                } label: {
                                    MediaThumbCell(
                                        url: env.api.absoluteURL(for: media.thumbUrl),
                                        isVideo: media.isVideo,
                                        tile: tile
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
                        .padding(.bottom, 24)
                    }
                }
                .padding(.top, 6)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .navigationTitle(album?.title ?? "Album")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await toggleFavorite() }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(isFavorite ? .red : .primary)
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .fullScreenCover(item: Binding(
            get: { viewerIndex.map { MediaViewerLaunch(index: $0) } },
            set: { viewerIndex = $0?.index }
        )) { launch in
            if let album {
                MediaViewerView(
                    env: env,
                    album: album,
                    startIndex: launch.index,
                    onAlbumFavoriteChange: { isFavorite = $0 },
                    onDismiss: { viewerIndex = nil }
                )
            }
        }
        .overlay {
            if isLoading && album == nil {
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

    private func header(_ album: AlbumDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let author = album.author {
                NavigationLink {
                    AuthorDetailView(env: env, authorId: author.id)
                } label: {
                    HStack(spacing: 10) {
                        RemoteImageView(
                            url: env.api.absoluteURL(for: author.avatarUrl),
                            kind: .avatar,
                            maxPointSize: 36
                        )
                        .frame(width: 36, height: 36)
                        .clipShape(Circle())
                        Text(author.name)
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .buttonStyle(.plain)
            }

            let title = album.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let date = album.releaseDate?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let date, !date.isEmpty, date != title {
                Text(date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let characters = album.characters, !characters.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(characters) { character in
                            NavigationLink {
                                CharacterDetailView(env: env, characterId: character.id)
                            } label: {
                                Text(character.name)
                                    .font(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .honeyGlass(.regular, in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await env.api.album(id: albumId)
            album = loaded
            isFavorite = loaded.isFavorite ?? false
            await env.recordAlbumViewOnce(albumId: albumId)
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            errorMessage = error.localizedDescription
        }
    }

    private func toggleFavorite() async {
        do {
            let result = try await env.api.toggleAlbumFavorite(id: albumId, isFavorite: !isFavorite)
            isFavorite = result.isFavorite
            album?.isFavorite = result.isFavorite
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            errorMessage = error.localizedDescription
        }
    }
}

private struct MediaViewerLaunch: Identifiable {
    var index: Int
    var id: Int { index }
}
