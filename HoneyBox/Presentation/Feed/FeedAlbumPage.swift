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

    private var formattedDate: String? {
        HoneyDateFormatting.displayDate(fromISODate: album.releaseDate)
    }

    private var displayTitle: String? {
        let title = album.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        if HoneyDateFormatting.titleIsRedundantDate(title, releaseDate: album.releaseDate) {
            return nil
        }
        return title
    }

    private var tagChips: [String] {
        var tags: [String] = []
        var seen = Set<String>()
        for character in album.characters ?? [] {
            let name = character.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, seen.insert(name).inserted {
                tags.append(name)
            }
            if let work = character.work?.name.trimmingCharacters(in: .whitespacesAndNewlines),
               !work.isEmpty,
               seen.insert(work).inserted {
                tags.append(work)
            }
        }
        return tags
    }

    var body: some View {
        ZStack {
            Color.black

            TabView(selection: $pageIndex) {
                ForEach(Array(album.mediaItems.enumerated()), id: \.element.id) { index, media in
                    mediaStage(media, index: index)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 10) {
                    authorBubble
                    Spacer(minLength: 8)
                    if album.mediaItems.count > 1 {
                        pageIndicator
                    }
                }

                Spacer(minLength: 0)

                HStack(alignment: .bottom, spacing: 12) {
                    metadataBlock
                    Spacer(minLength: 8)
                    sideActions
                }
            }
            .padding(.horizontal, 16)
            .safeAreaPadding(.top, 10)
            .safeAreaPadding(.bottom, 12)
        }
        .clipped()
        .contentShape(Rectangle())
    }

    // MARK: - Chrome

    private var authorBubble: some View {
        NavigationLink {
            AuthorDetailView(env: env, authorId: album.author?.id ?? album.authorId ?? 0)
        } label: {
            HStack(spacing: 8) {
                RemoteImageView(
                    url: env.api.absoluteURL(for: album.author?.avatarUrl),
                    kind: .avatar,
                    maxPointSize: 28
                )
                .frame(width: 28, height: 28)
                .clipShape(Circle())

                Text(album.author?.name ?? "Author")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.leading, 6)
            .padding(.trailing, 12)
            .padding(.vertical, 6)
            .honeyGlass(.regular, in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private var pageIndicator: some View {
        Text("\(pageIndex + 1) / \(album.mediaItems.count)")
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .honeyGlass(.clear, in: .capsule)
            .accessibilityLabel("Page \(pageIndex + 1) of \(album.mediaItems.count)")
    }

    private var metadataBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let formattedDate {
                Text(formattedDate)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
            }
            if let displayTitle {
                Text(displayTitle)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
            }
            if !tagChips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tagChips, id: \.self) { tag in
                            Text(tag)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .honeyGlass(.clear, in: .capsule)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sideActions: some View {
        HoneyGlassContainer(spacing: 12) {
            VStack(spacing: 12) {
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
                        .frame(width: 46, height: 46)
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
                .frame(width: 46, height: 46)
                .honeyGlass(.interactive, in: .circle)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Media stage (blur ambient + crisp focal)

    @ViewBuilder
    private func mediaStage(_ media: MediaItem, index: Int) -> some View {
        let active = isActive && pageIndex == index
        let blurURL = env.api.absoluteURL(for: media.thumbUrl)
            ?? env.api.absoluteURL(for: media.fileUrl)
        let fileURL = env.api.absoluteURL(for: media.fileUrl)

        ZStack {
            // Edge-to-edge ambient blur of the current page.
            Group {
                if let blurURL {
                    RemoteImageView(
                        url: blurURL,
                        kind: media.thumbUrl != nil ? .thumb : .full,
                        maxPointSize: 480,
                        contentMode: .fill
                    )
                } else {
                    Color.black
                }
            }
            .scaleEffect(1.12)
            .blur(radius: 48)
            .overlay(Color.black.opacity(0.42))
            .ignoresSafeArea()

            // Crisp, uncropped focal content.
            if media.isVideo, let fileURL {
                VideoPlayerView(url: fileURL, isActive: active, isMuted: $isMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let fileURL {
                RemoteImageView(
                    url: fileURL,
                    kind: .full,
                    maxPointSize: 1100,
                    contentMode: .fit
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 8)
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .clipped()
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
