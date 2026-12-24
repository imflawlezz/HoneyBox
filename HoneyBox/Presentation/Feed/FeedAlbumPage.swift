import SwiftUI

struct FeedAlbumPage: View {
    @ObservedObject var env: AppEnvironment
    let album: AlbumDetail
    var isActive: Bool
    @Binding var isMuted: Bool
    var topInset: CGFloat
    var bottomInset: CGFloat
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
        GeometryReader { geo in
            let size = geo.size

            ZStack {
                Color.black

                TabView(selection: $pageIndex) {
                    ForEach(Array(album.mediaItems.enumerated()), id: \.element.id) { index, media in
                        mediaStage(media, index: index, size: size)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                // Top-center numeric page indicator (below status bar / Dynamic Island).
                VStack {
                    if album.mediaItems.count > 1 {
                        pageIndicator
                            .padding(.top, topInset + 8)
                    }
                    Spacer(minLength: 0)
                }

                // Bottom-left metadata + bottom-right actions, strictly above the tab bar.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)

                    ZStack(alignment: .bottom) {
                        LinearGradient(
                            colors: [
                                .clear,
                                .black.opacity(0.28),
                                .black.opacity(0.72),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 240)
                        .allowsHitTesting(false)

                        HStack(alignment: .bottom, spacing: 12) {
                            metadataStack
                            Spacer(minLength: 8)
                            sideActions
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, bottomInset + 12)
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .background(Color.black)
        .clipped()
        .contentShape(Rectangle())
    }

    // MARK: - Chrome

    private var pageIndicator: some View {
        Text("\(pageIndex + 1) / \(album.mediaItems.count)")
            .font(.caption.weight(.bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(.black.opacity(0.62))
            )
            .overlay(
                Capsule()
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
            )
            .accessibilityLabel("Page \(pageIndex + 1) of \(album.mediaItems.count)")
    }

    private var metadataStack: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 1. Author pill + normalized date
            HStack(spacing: 8) {
                authorBubble
                if let formattedDate {
                    Text(formattedDate)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                        .lineLimit(1)
                }
            }

            // 2. Gallery / album title
            if let displayTitle {
                Text(displayTitle)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                    .lineLimit(2)
            }

            // 3. Character / work tags (directly above tab bar)
            if !tagChips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tagChips, id: \.self) { tag in
                            Text(tag)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(.black.opacity(0.5)))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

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
            .padding(.leading, 5)
            .padding(.trailing, 12)
            .padding(.vertical, 5)
            .background(Capsule().fill(.black.opacity(0.5)))
            .honeyGlass(.regular, in: .capsule)
        }
        .buttonStyle(.plain)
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
                        .background(Circle().fill(.black.opacity(0.5)))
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
                .background(Circle().fill(.black.opacity(0.5)))
                .honeyGlass(.interactive, in: .circle)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Media stage

    @ViewBuilder
    private func mediaStage(_ media: MediaItem, index: Int, size: CGSize) -> some View {
        let active = isActive && pageIndex == index
        let blurURL = env.api.absoluteURL(for: media.thumbUrl)
            ?? env.api.absoluteURL(for: media.fileUrl)
        let fileURL = env.api.absoluteURL(for: media.fileUrl)

        ZStack {
            // Edge-to-edge ambient blur (scaledToFill + clip).
            Group {
                if let blurURL {
                    RemoteImageView(
                        url: blurURL,
                        kind: media.thumbUrl != nil ? .thumb : .full,
                        maxPointSize: 520,
                        contentMode: .fill
                    )
                } else {
                    Color.black
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .scaleEffect(1.12)
            .blur(radius: 56)
            .overlay(Color.black.opacity(0.4))
            .frame(width: size.width, height: size.height)
            .clipped()

            // Crisp foreground — entire image fits with zero cropping.
            if media.isVideo, let fileURL {
                VideoPlayerView(url: fileURL, isActive: active, isMuted: $isMuted)
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else if let fileURL {
                Color.clear
                    .frame(width: size.width, height: size.height)
                    .overlay {
                        RemoteImageView(
                            url: fileURL,
                            kind: .full,
                            maxPointSize: 1200,
                            contentMode: .fit
                        )
                    }
                    .clipped()
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(width: size.width, height: size.height)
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
