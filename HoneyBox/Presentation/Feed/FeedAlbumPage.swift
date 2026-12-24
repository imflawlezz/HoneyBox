import SwiftUI

struct FeedAlbumPage: View {
    @ObservedObject var env: AppEnvironment
    let album: AlbumDetail
    var isActive: Bool
    @Binding var isMuted: Bool
    var onFavorite: () async -> Void
    var onOpenAlbum: () -> Void

    @State private var pageIndex = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $pageIndex) {
                ForEach(Array(album.mediaItems.enumerated()), id: \.element.id) { index, media in
                    mediaPage(media, index: index)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            VStack(spacing: 12) {
                if album.mediaItems.count > 1 {
                    HStack(spacing: 4) {
                        ForEach(0..<album.mediaItems.count, id: \.self) { i in
                            Capsule()
                                .fill(i == pageIndex ? Color.white : Color.white.opacity(0.35))
                                .frame(width: i == pageIndex ? 16 : 6, height: 4)
                        }
                    }
                    .padding(.bottom, 4)
                }

                HStack(alignment: .bottom, spacing: 12) {
                    NavigationLink {
                        AuthorDetailView(env: env, authorId: album.author?.id ?? album.authorId ?? 0)
                    } label: {
                        HStack(spacing: 10) {
                            RemoteImageView(
                                url: env.api.absoluteURL(for: album.author?.avatarUrl),
                                kind: .avatar,
                                maxPixelSize: 120
                            )
                            .frame(width: 40, height: 40)
                            .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.author?.name ?? "Author")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text(album.title)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                                if let date = album.releaseDate {
                                    Text(date)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 8)

                    VStack(spacing: 16) {
                        Button {
                            Task { await onFavorite() }
                        } label: {
                            Image(systemName: (album.isFavorite ?? false) ? "heart.fill" : "heart")
                                .font(.title2)
                                .foregroundStyle((album.isFavorite ?? false) ? .red : .white)
                        }

                        NavigationLink {
                            AlbumDetailView(env: env, albumId: album.id)
                        } label: {
                            Image(systemName: "rectangle.stack")
                                .font(.title2)
                                .foregroundStyle(.white)
                        }
                    }
                }

                if let characters = album.characters, !characters.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(characters) { character in
                                Text(characterBadge(character))
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(.ultraThinMaterial, in: Capsule())
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
            .background(
                LinearGradient(
                    colors: [.clear, .black.opacity(0.65)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .bottom)
            )
        }
        .background(Color.black)
    }

    @ViewBuilder
    private func mediaPage(_ media: MediaItem, index: Int) -> some View {
        let active = isActive && pageIndex == index
        if media.isVideo, let url = env.api.absoluteURL(for: media.fileUrl) {
            VideoPlayerView(url: url, isActive: active, isMuted: $isMuted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
        } else {
            RemoteImageView(
                url: env.api.absoluteURL(for: media.fileUrl) ?? env.api.absoluteURL(for: media.thumbUrl),
                kind: .full,
                maxPixelSize: 1600,
                contentMode: .fit
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
        }
    }

    private func characterBadge(_ character: CharacterSummary) -> String {
        if let work = character.work?.name {
            return "\(character.name) · \(work)"
        }
        return character.name
    }
}
