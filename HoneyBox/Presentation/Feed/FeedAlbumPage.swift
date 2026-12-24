import SwiftUI

struct FeedAlbumPage: View {
    @ObservedObject var env: AppEnvironment
    let album: AlbumDetail
    var isActive: Bool
    @Binding var isMuted: Bool
    var onFavorite: () async -> Void

    @State private var pageIndex = 0

    private var currentMedia: MediaItem? {
        guard album.mediaItems.indices.contains(pageIndex) else { return album.mediaItems.first }
        return album.mediaItems[pageIndex]
    }

    private var showsMute: Bool {
        currentMedia?.isVideo == true
    }

    private var metadataLines: [String] {
        var lines: [String] = []
        let title = album.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = album.releaseDate?.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty {
            lines.append(title)
        }
        if let date, !date.isEmpty, date != title {
            lines.append(date)
        }
        return lines
    }

    var body: some View {
        ZStack {
            Color.black

            TabView(selection: $pageIndex) {
                ForEach(Array(album.mediaItems.enumerated()), id: \.element.id) { index, media in
                    mediaPage(media, index: index)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            VStack(spacing: 0) {
                topChrome
                    .padding(.horizontal, 14)
                    .padding(.top, 8)

                Spacer(minLength: 0)

                HStack(alignment: .bottom) {
                    Spacer(minLength: 0)
                    sideActions
                }
                .padding(.horizontal, 14)

                if album.mediaItems.count > 1 {
                    pageDots
                        .padding(.top, 14)
                }

                if let characters = album.characters, !characters.isEmpty {
                    characterRow(characters)
                        .padding(.top, 10)
                }
            }
            .padding(.bottom, 12)
            .safeAreaPadding(.top, 4)
            .safeAreaPadding(.bottom, 4)
        }
        .clipped()
        .contentShape(Rectangle())
    }

    private var topChrome: some View {
        HStack(alignment: .center, spacing: 12) {
            NavigationLink {
                AuthorDetailView(env: env, authorId: album.author?.id ?? album.authorId ?? 0)
            } label: {
                HStack(spacing: 10) {
                    RemoteImageView(
                        url: env.api.absoluteURL(for: album.author?.avatarUrl),
                        kind: .avatar,
                        maxPointSize: 40
                    )
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.author?.name ?? "Author")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        ForEach(metadataLines, id: \.self) { line in
                            Text(line)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(1)
                        }
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .honeyGlass(.regular, in: .rect(18))
    }

    private var sideActions: some View {
        HoneyGlassContainer(spacing: 14) {
            VStack(spacing: 14) {
                feedActionButton(
                    systemImage: (album.isFavorite ?? false) ? "heart.fill" : "heart",
                    tint: (album.isFavorite ?? false) ? .red : .white
                ) {
                    Task { await onFavorite() }
                }

                NavigationLink {
                    AlbumDetailView(env: env, albumId: album.id)
                } label: {
                    Image(systemName: "rectangle.stack")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .honeyGlass(.interactive, in: .circle)
                }
                .buttonStyle(.plain)

                if showsMute {
                    feedActionButton(
                        systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        tint: .white
                    ) {
                        isMuted.toggle()
                    }
                }
            }
        }
    }

    private func feedActionButton(
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .honeyGlass(.interactive, in: .circle)
        }
        .buttonStyle(.plain)
    }

    private var pageDots: some View {
        HStack(spacing: 5) {
            ForEach(0..<album.mediaItems.count, id: \.self) { i in
                Capsule()
                    .fill(i == pageIndex ? Color.white : Color.white.opacity(0.35))
                    .frame(width: i == pageIndex ? 14 : 5, height: 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .honeyGlass(.clear, in: .capsule)
    }

    private func characterRow(_ characters: [CharacterSummary]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(characters) { character in
                    Text(characterBadge(character))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .honeyGlass(.clear, in: .capsule)
                }
            }
            .padding(.horizontal, 14)
        }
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
                maxPointSize: 900,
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

/// Wraps `GlassEffectContainer` on iOS 26+; plain content otherwise.
struct HoneyGlassContainer<Content: View>: View {
    var spacing: CGFloat = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}
