import SwiftUI

struct AlbumDetailView: View {
    @ObservedObject var env: AppEnvironment
    let albumId: Int

    @State private var album: AlbumDetail?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var viewerIndex: Int?
    @State private var isFavorite = false

    private let columns = [
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let album {
                    header(album)
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(Array(album.mediaItems.enumerated()), id: \.element.id) { index, media in
                            Button {
                                viewerIndex = index
                            } label: {
                                ZStack(alignment: .bottomTrailing) {
                                    RemoteImageView(
                                        url: env.api.absoluteURL(for: media.thumbUrl),
                                        kind: .thumb,
                                        maxPixelSize: 400
                                    )
                                    .aspectRatio(1, contentMode: .fill)
                                    .clipped()

                                    if media.isVideo {
                                        Image(systemName: "play.circle.fill")
                                            .symbolRenderingMode(.hierarchical)
                                            .foregroundStyle(.white)
                                            .padding(6)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .navigationTitle(album?.title ?? "Альбом")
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
            get: {
                viewerIndex.map { MediaViewerLaunch(index: $0) }
            },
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
        .alert("Ошибка", isPresented: Binding(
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
                            maxPixelSize: 120
                        )
                        .frame(width: 36, height: 36)
                        .clipShape(Circle())
                        Text(author.name)
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .buttonStyle(.plain)
            }
            if let date = album.releaseDate {
                Text(date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let characters = album.characters, !characters.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(characters) { character in
                            NavigationLink {
                                CharacterDetailView(env: env, characterId: character.id)
                            } label: {
                                Text(character.name)
                                    .font(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color(.secondarySystemFill), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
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
            errorMessage = error.localizedDescription
        }
    }

    private func toggleFavorite() async {
        do {
            let result = try await env.api.toggleAlbumFavorite(id: albumId, isFavorite: !isFavorite)
            isFavorite = result.isFavorite
            album?.isFavorite = result.isFavorite
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct MediaViewerLaunch: Identifiable {
    var index: Int
    var id: Int { index }
}
