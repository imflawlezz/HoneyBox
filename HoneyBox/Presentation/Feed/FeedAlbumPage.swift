import SwiftUI

struct FeedAlbumPage: View {
    @ObservedObject var env: AppEnvironment
    let album: AlbumDetail
    let isActive: Bool
    let preloadVideo: Bool
    @Binding var isMuted: Bool
    let safeInsets: EdgeInsets
    var onNavigate: (FeedDestination) -> Void
    var onFavorite: () async -> Void
    var onEdit: (AlbumEditorSheet) -> Void
    var onDelete: () -> Void

    var onOpenViewer: (Binding<Int>) -> Void
    var showsClose: Bool
    var isInViewer: Bool
    @State private var pageIndex = 0
    @State private var engaged = false
    @AppStorage(AppPreferences.feedLoop) private var loop = false
    @State private var holding = false
    @ScaledMetric(relativeTo: .footnote) private var authorMaxWidth: CGFloat = 210

    private var displayTitle: String? {
        let title = album.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return HoneyDateFormatting.titleIsRedundantDate(title, releaseDate: album.releaseDate) ? nil : title
    }

    var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height
            FeedPagingScrollView(
                axis: .horizontal,
                pageCount: album.mediaItems.count,
                currentIndex: $pageIndex,
                preloadAdjacent: isActive,
                loops: loop
            ) { [holding, isMuted] index in
                let media = album.mediaItems[index]
                FeedMediaPage(
                    media: media,
                    url: env.api.absoluteURL(for: media.feedPath),
                    original: env.api.absoluteURL(for: media.originalPath),
                    thumbnail: env.api.absoluteURL(for: media.thumbnailPath),
                    contentInsets: landscape ? EdgeInsets() : safeInsets,
                    isActive: isActive && index == pageIndex,
                    preloadVideo: (preloadVideo && index == pageIndex) ||
                        (isActive && index != pageIndex &&
                         (index == pageIndex + 1 || (loop && index == 0 && pageIndex == album.mediaItems.count - 1))),
                    isPaused: holding,
                    isMuted: isMuted
                )
                .equatable()
                .id(media.id)
            }
            .contentShape(Rectangle())
            .gesture(FeedHoldGesture(holding: $holding))
            .gesture(FeedTapGesture {
                guard isActive, !holding else { return }
                if !engaged { env.recordView(album.id) }
                engaged = true
                onOpenViewer($pageIndex)
            })
            .onChange(of: pageIndex) { holding = false }
            .onChange(of: isActive) {
                holding = false
                if !isActive && !isInViewer { engaged = false }
            }
            .task(id: isActive && !env.connection.state.isConfirmedOffline) {
                guard isActive, !engaged, !env.connection.state.isConfirmedOffline else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard !Task.isCancelled, !engaged else { return }
                engaged = true
                env.recordView(album.id)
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
                            .padding(.leading, landscape && showsClose ? 48 : 0)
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
                            onNavigate(.tag(tag.destination))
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

                Text(album.author?.name ?? "Artist")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(.black.opacity(0.5)))
            .glassEffect(.regular, in: .capsule)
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
                    systemImage: env.isFavorite(album) ? "heart.fill" : "heart",
                    tint: env.isFavorite(album) ? .red : .white
                ) {
                    Task { await onFavorite() }
                }
                .disabled(env.pendingFavorites.contains(album.id))
                let openAlbum = feedActionButton(systemImage: "rectangle.stack") {
                    onNavigate(.album(album.id))
                }
                .accessibilityLabel("Open album")
                if env.adminEnabled {
                    openAlbum.contextMenu {
                        Button("Edit Details", systemImage: "pencil") { onEdit(.details) }
                        Button("Edit Tags", systemImage: "tag") { onEdit(.tags) }
                        Divider()
                        Button("Delete Album", systemImage: "trash", role: .destructive, action: onDelete)
                            .disabled(env.connection.state.isConfirmedOffline || env.admin.saving)
                    }
                } else {
                    openAlbum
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
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
    }
}

private final class FeedPress: UILongPressGestureRecognizer {}

private struct FeedTapGesture: UIGestureRecognizerRepresentable {
    let open: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            otherGestureRecognizer is FeedPress
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let tap = UITapGestureRecognizer()
        tap.delegate = context.coordinator
        return tap
    }

    func handleUIGestureRecognizerAction(_ tap: UITapGestureRecognizer, context: Context) {
        if tap.state == .ended { open() }
    }
}

private struct FeedHoldGesture: UIGestureRecognizerRepresentable {
    @Binding var holding: Bool

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = FeedPress()
        press.minimumPressDuration = 0.18
        press.allowableMovement = 10
        press.cancelsTouchesInView = false
        return press
    }

    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        switch press.state {
        case .began: holding = true
        case .ended, .cancelled, .failed: holding = false
        default: break
        }
    }
}

/// Each slide carries its own backdrop so it moves with the foreground.
private struct FeedMediaPage: View, Equatable {
    let media: MediaItem
    let url: URL?
    let original: URL?
    let thumbnail: URL?
    let contentInsets: EdgeInsets
    let isActive: Bool
    let preloadVideo: Bool
    let isPaused: Bool
    let isMuted: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let video = media.isVideo
            let preview = thumbnail == url ? nil : thumbnail
            ZStack {
                if let backgroundURL = preview ?? (video ? nil : url) {
                    RemoteImageView(
                        url: backgroundURL, kind: preview == nil ? .full : .thumb,
                        maxPixelSize: 240, loadPriority: .utility, showsPlaceholder: false
                    )
                    // Blur a small texture once instead of filtering a full Retina viewport.
                    .frame(width: size.width / 4, height: size.height / 4)
                    .clipped()
                    .blur(radius: 14, opaque: true)
                    .drawingGroup()
                    .scaleEffect(4.48)
                    .frame(width: size.width, height: size.height)
                    .overlay(.black.opacity(0.4))
                }
                Group {
                    if video, isActive || preloadVideo {
                        VideoPlayerView(url: url, thumbnail: preview, isPaused: isPaused,
                                        isMuted: isMuted, preloading: preloadVideo)
                    } else if !video, let url {
                        RemoteImageView(
                            url: url, fallbackURL: original, kind: .full,
                            maxPointSize: max(size.width, size.height), contentMode: .fit,
                            loadPriority: isActive ? .userInitiated : .utility,
                            playback: isActive ? (isPaused ? .paused : .playing) : .still
                        )
                    } else if let thumbnail = preview {
                        RemoteImageView(
                            url: thumbnail, kind: .thumb, maxPointSize: 240,
                            contentMode: .fit, loadPriority: .utility
                        )
                    } else {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(contentInsets)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .allowsHitTesting(false)
        }
    }
}
