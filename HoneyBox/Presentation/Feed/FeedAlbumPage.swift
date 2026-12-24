import SwiftUI

struct FeedAlbumPage: View {
    @ObservedObject var env: AppEnvironment
    let album: AlbumDetail
    var isActive: Bool
    @Binding var isMuted: Bool
    /// Real Dynamic Island / tab-bar insets measured outside UIHostingController.
    var safeInsets: EdgeInsets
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
            // Safe content band between Island and tab bar.
            let topPad = safeInsets.top + 8
            let bottomPad = safeInsets.bottom + 12

            ZStack {
                Color.black

                // Horizontal media pages — blur bleeds full page; focal stays in safe band.
                TabView(selection: $pageIndex) {
                    ForEach(Array(album.mediaItems.enumerated()), id: \.element.id) { index, media in
                        mediaStage(
                            media,
                            index: index,
                            pageSize: size,
                            topPad: topPad,
                            bottomPad: bottomPad
                        )
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                // ALL chrome strictly inside the safe vertical band.
                VStack(spacing: 0) {
                    if album.mediaItems.count > 1 {
                        pageIndicator
                            .frame(maxWidth: .infinity)
                            .padding(.top, topPad)
                    } else {
                        Color.clear.frame(height: topPad)
                    }

                    Spacer(minLength: 0)

                    bottomChrome
                        .padding(.bottom, bottomPad)
                }
                .frame(width: size.width, height: size.height)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .background(Color.black)
        .clipped()
        .contentShape(Rectangle())
        .onChange(of: album.id) { _, _ in
            pageIndex = 0
        }
    }

    // MARK: - Chrome (safe-area constrained)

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

    private var bottomChrome: some View {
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
            .frame(height: 220)
            .allowsHitTesting(false)

            HStack(alignment: .bottom, spacing: 12) {
                metadataStack
                Spacer(minLength: 8)
                sideActions
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 4)
        }
    }

    private var metadataStack: some View {
        VStack(alignment: .leading, spacing: 8) {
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

            if let displayTitle {
                Text(displayTitle)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                    .lineLimit(2)
            }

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
    private func mediaStage(
        _ media: MediaItem,
        index: Int,
        pageSize: CGSize,
        topPad: CGFloat,
        bottomPad: CGFloat
    ) -> some View {
        let active = isActive && pageIndex == index
        let blurURL = env.api.absoluteURL(for: media.thumbUrl)
            ?? env.api.absoluteURL(for: media.fileUrl)
        let fileURL = env.api.absoluteURL(for: media.fileUrl)

        ZStack {
            // ONLY the blur bleeds edge-to-edge (under Island + tab bar).
            Group {
                if let blurURL {
                    RemoteImageView(
                        url: blurURL,
                        kind: media.thumbUrl != nil ? .thumb : .full,
                        maxPointSize: 240,
                        contentMode: .fill
                    )
                } else {
                    Color.black
                }
            }
            .frame(width: pageSize.width, height: pageSize.height)
            .clipped()
            .scaleEffect(1.12)
            .blur(radius: 56)
            .overlay(Color.black.opacity(0.4))
            .frame(width: pageSize.width, height: pageSize.height)
            .clipped()

            // Focal media: centered inside the safe vertical band only.
            Color.clear
                .frame(width: pageSize.width, height: pageSize.height)
                .padding(.top, topPad + 28)
                .padding(.bottom, bottomPad + 120)
                .overlay {
                    if media.isVideo, let fileURL {
                        VideoPlayerView(url: fileURL, isActive: active, isMuted: $isMuted)
                            .clipped()
                    } else if let fileURL {
                        RemoteImageView(
                            url: fileURL,
                            kind: .full,
                            maxPointSize: 1200,
                            contentMode: .fit
                        )
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                .clipped()
        }
        .frame(width: pageSize.width, height: pageSize.height)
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
