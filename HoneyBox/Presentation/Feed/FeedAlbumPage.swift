import SwiftUI

struct FeedTag: Identifiable, Equatable {
    let title: String
    let destination: FeedDestination
    var id: FeedDestination { destination }

    static func tags(for characters: [CharacterSummary]) -> [FeedTag] {
        var result: [FeedTag] = []
        var seen = Set<String>()
        func append(_ name: String, destination: FeedDestination) {
            let text = name.drop(while: { $0 == "#" || $0.isWhitespace })
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, seen.insert(text).inserted else { return }
            result.append(FeedTag(title: "#" + text, destination: destination))
        }
        for character in characters {
            append(character.name, destination: .character(character.id))
            if let work = character.work {
                append(work.name, destination: .work(work.id))
            }
        }
        return result
    }
}

struct FeedAlbumPage: View {
    @ObservedObject var env: AppEnvironment
    let album: AlbumDetail
    let isActive: Bool
    @Binding var isMuted: Bool
    let safeInsets: EdgeInsets
    var onNavigate: (FeedDestination) -> Void
    var onFavorite: () async -> Void

    @State private var pageIndex = 0
    @ScaledMetric(relativeTo: .footnote) private var authorMaxWidth: CGFloat = 210

    private var displayTitle: String? {
        let title = album.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return HoneyDateFormatting.titleIsRedundantDate(title, releaseDate: album.releaseDate) ? nil : title
    }

    var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height
            // The swipe surface stays the same size across photos, videos and rotation.
            FeedPagingScrollView(
                axis: .horizontal,
                pageCount: album.mediaItems.count,
                currentIndex: $pageIndex,
                preloadAdjacent: isActive
            ) { index in
                let media = album.mediaItems[index]
                FeedMediaPage(
                    media: media,
                    url: env.api.absoluteURL(for: media.fileUrl),
                    thumbnail: env.api.absoluteURL(for: media.thumbUrl),
                    isActive: isActive && index == pageIndex,
                    isMuted: $isMuted
                )
                .id(media.id)
            }
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.65), .black.opacity(0.8)],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: (landscape ? 110 : 180) + safeInsets.bottom)
                .allowsHitTesting(false)
            }
            .overlay {
                VStack(spacing: 0) {
                    if album.mediaItems.count > 1 {
                        pageIndicator
                            .frame(maxWidth: .infinity, alignment: landscape ? .leading : .center)
                            .allowsHitTesting(false)
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: landscape ? .center : .bottom, spacing: 16) {
                        metadata(landscape: landscape)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        sideActions(horizontal: landscape)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .padding(safeInsets)
            }
        }
        .background(Color.black)
        .clipped()
    }

    private var pageIndicator: some View {
        Text("\(pageIndex + 1) / \(album.mediaItems.count)")
            .font(.caption.weight(.bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.black.opacity(0.56), in: Capsule())
            .accessibilityLabel("Page \(pageIndex + 1) of \(album.mediaItems.count)")
    }

    private func metadata(landscape: Bool) -> some View {
        let date = HoneyDateFormatting.displayDate(fromISODate: album.releaseDate)
        let title = displayTitle
        return VStack(alignment: .leading, spacing: 6) {
            if landscape {
                HStack(spacing: 12) {
                    authorBubble
                        .fixedSize(horizontal: true, vertical: false)
                    tagStrip
                }
                if title != nil || date != nil {
                    HStack(alignment: .center, spacing: 16) {
                        if let title { albumTitle(title) }
                        if let date { releaseDate(date).layoutPriority(1) }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    authorBubble
                    if let date { releaseDate(date) }
                }
                if let title { albumTitle(title) }
                tagStrip
            }
        }
    }

    private func albumTitle(_ title: String) -> some View {
        Text(title)
            .font(.headline.weight(.bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .truncationMode(.tail)
            .allowsHitTesting(false)
    }

    private func releaseDate(_ date: String) -> some View {
        Text(date)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var tagStrip: some View {
        let tags = FeedTag.tags(for: album.characters ?? [])
        if !tags.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(tags) { tag in
                        Button {
                            onNavigate(tag.destination)
                        } label: {
                            Text(tag.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(.black.opacity(0.5), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private var authorBubble: some View {
        let authorID = album.author?.id ?? album.authorId
        return Button {
            if let authorID { onNavigate(.author(authorID)) }
        } label: {
            HStack(spacing: 6) {
                RemoteImageView(
                    url: env.api.absoluteURL(for: album.author?.avatarUrl),
                    kind: .avatar,
                    maxPointSize: 22,
                    loadPriority: isActive ? .userInitiated : .utility
                )
                .frame(width: 22, height: 22)
                .clipShape(Circle())

                Text(album.author?.name ?? "Author")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(.black.opacity(0.5)))
            .honeyGlass(.regular, in: .capsule)
            .contentShape(.interaction, Rectangle().inset(by: -7))
        }
        .buttonStyle(.plain)
        .disabled(authorID == nil)
        .frame(maxWidth: authorMaxWidth, alignment: .leading)
    }

    private func sideActions(horizontal: Bool) -> some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
        return GlassEffectContainer(spacing: 10) {
            layout {
                feedActionButton(
                    systemImage: album.isFavorite == true ? "heart.fill" : "heart",
                    tint: album.isFavorite == true ? .red : .white
                ) {
                    Task { await onFavorite() }
                }
                feedActionButton(systemImage: "rectangle.stack") {
                    onNavigate(.album(album.id))
                }
                if album.mediaItems.indices.contains(pageIndex), album.mediaItems[pageIndex].isVideo {
                    feedActionButton(systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                        isMuted.toggle()
                    }
                }
            }
        }
    }

    private func feedActionButton(
        systemImage: String,
        tint: Color = .white,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(Circle().fill(.black.opacity(0.5)))
                .honeyGlass(.interactive, in: .circle)
        }
        .buttonStyle(.plain)
    }
}

/// Each slide carries its own backdrop so it moves with the foreground.
private struct FeedMediaPage: View {
    let media: MediaItem
    let url: URL?
    let thumbnail: URL?
    let isActive: Bool
    @Binding var isMuted: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            // Only the controls use safe-area insets. Keep the media centered on the full page.
            ZStack {
                if let backgroundURL = thumbnail ?? (media.isVideo ? nil : url) {
                    RemoteImageView(
                        url: backgroundURL, kind: thumbnail == nil ? .full : .thumb,
                        maxPointSize: 240, loadPriority: .utility
                    )
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .scaleEffect(1.12)
                    .blur(radius: 56)
                    .overlay(.black.opacity(0.4))
                }
                if media.isVideo, isActive, let url {
                    VideoPlayerView(url: url, isActive: isActive, isMuted: $isMuted)
                } else if !media.isVideo, let url {
                    RemoteImageView(
                        url: url, kind: .full,
                        maxPointSize: max(size.width, size.height), contentMode: .fit,
                        loadPriority: isActive ? .userInitiated : .utility
                    )
                } else if let thumbnail {
                    RemoteImageView(
                        url: thumbnail, kind: .thumb, maxPointSize: 240,
                        contentMode: .fit, loadPriority: .utility
                    )
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .allowsHitTesting(false)
        }
    }
}
