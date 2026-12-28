import SwiftUI

struct AlbumDetailView: View {
    @ObservedObject var env: AppEnvironment
    let albumId: Int
    @State private var album: AlbumDetail?
    @State private var errorMessage: String?
    @State private var retry = 0
    @State private var viewerIndex: Int?
    private var isFavorite: Bool { album.map { env.isFavorite($0) } ?? false }
    @State private var titleVisible = true

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                if let album {
                    VStack(alignment: .leading, spacing: 14) {
                        header(album, width: geo.size.width)
                            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
                        let albumTags = FeedTag.tags(for: album.characters ?? [])
                        if !albumTags.isEmpty {
                            tags(albumTags)
                        }
                        gallery(album.mediaItems, width: geo.size.width)
                            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(titleVisible ? "" : (album?.title ?? "Album"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ConnectionToolbar(connection: env.connection)
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await toggleFavorite() }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(isFavorite ? .red : .primary)
                }
                .disabled(album == nil || env.pendingFavorites.contains(albumId))
                .accessibilityLabel(isFavorite ? "Remove album from favorites" : "Add album to favorites")
            }
        }
        .task(id: "\(retry)|\(env.connection.state.isConfirmedOffline)") {
            if !env.connection.state.isConfirmedOffline, album == nil { await load() }
        }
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
                    onDismiss: { _ in viewerIndex = nil }
                )
            }
        }
        .overlay {
            if album == nil {
                DetailPlaceholder(offline: env.connection.state.isConfirmedOffline, error: errorMessage) { retry += 1 }
            }
        }
        .alert("Error", isPresented: Binding(
            get: { album != nil && errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func header(_ album: AlbumDetail, width: CGFloat) -> some View {
        let title = album.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let coverIndex = album.mediaItems.firstIndex { $0.id == album.coverMediaId }
            ?? album.mediaItems.firstIndex { $0.thumbUrl != nil && $0.thumbUrl == album.coverThumbUrl }
            ?? album.mediaItems.indices.first
        let cover = coverIndex.map { album.mediaItems[$0] }
        let thumbnail = cover?.thumbnailPath ?? album.coverThumbUrl
        let display = cover.flatMap { $0.displayUrl == nil ? nil : $0.feedPath }
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)

        return Button {
            viewerIndex = coverIndex
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                Text(title.isEmpty ? "Album" : title)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .onScrollVisibilityChange { titleVisible = $0 }
                if let date = album.releaseDate, !date.isEmpty, date != title {
                    Label(date, systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
            .padding(.top, 78)
            .padding([.horizontal, .bottom], 20)
            .frame(maxWidth: .infinity, minHeight: min(300, width * 0.65), alignment: .bottomLeading)
            .background {
                LinearGradient(colors: [.indigo, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay {
                        if let url = env.api.absoluteURL(for: display ?? thumbnail) {
                            RemoteImageView(url: url, fallbackURL: env.api.absoluteURL(for: thumbnail),
                                            kind: display == nil ? .thumb : .full,
                                            maxPointSize: width, showsPlaceholder: false)
                        }
                    }
                    .clipped()
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.16), location: 0),
                                .init(color: .clear, location: 0.32),
                                .init(color: .black.opacity(0.82), location: 1)
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    }
            }
            .overlay(alignment: .topTrailing) {
                if coverIndex != nil {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .honeyGlass(.interactive, in: .circle)
                        .environment(\.colorScheme, .dark)
                        .padding(14)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(coverIndex == nil)
        .accessibilityHint(coverIndex == nil ? "" : "Open cover in viewer")
        .overlay(alignment: .topLeading) {
            if let artist = album.author {
                NavigationLink {
                    AuthorDetailView(env: env, authorId: artist.id)
                } label: {
                    HStack(spacing: 8) {
                        ArtistAvatar(id: artist.id, name: artist.name,
                                     url: env.api.absoluteURL(for: artist.avatarUrl), size: 30)
                        Text(artist.name)
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.forward").font(.caption2.bold())
                    }
                    .foregroundStyle(.white)
                    .padding(4)
                    .padding(.trailing, 9)
                    .honeyGlass(.interactive, in: .capsule)
                    .environment(\.colorScheme, .dark)
                    .frame(minHeight: 44)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 11)
                .padding(.leading, 14)
                .padding(.trailing, 64)
            }
        }
    }

    private func tags(_ tags: [FeedTag]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tags) { tag in
                    NavigationLink {
                        tag.destination.view(in: env)
                    } label: {
                        HStack(spacing: 3) {
                            Text("#").foregroundStyle(.tint)
                            Text(String(tag.title.dropFirst()))
                        }
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .honeyGlass(.interactive)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
        }
        .scrollClipDisabled()
    }

    private func gallery(_ items: [MediaItem], width: CGFloat) -> some View {
        let count = max(3, Int(width / 136))
        let tile = max(1, GalleryGridMetrics.mediaTileWidth(containerWidth: width, columns: count))
        let spacing = GalleryGridMetrics.mediaSpacing
        let columns = Array(repeating: GridItem(.fixed(tile), spacing: spacing), count: count)
        let videos = items.filter(\.isVideo).count
        let photos = items.count - videos
        return VStack(spacing: 12) {
            HStack(spacing: 14) {
                Text("Gallery")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if photos > 0 {
                    Label(photos.formatted(), systemImage: "photo.fill")
                        .accessibilityLabel("\(photos) photos")
                        .foregroundStyle(.secondary)
                }
                if videos > 0 {
                    Label(videos.formatted(), systemImage: "video.fill")
                        .accessibilityLabel("\(videos) videos")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 4)

            if items.isEmpty {
                ContentUnavailableView("No media", systemImage: "photo.on.rectangle")
            } else {
                LazyVGrid(columns: columns, spacing: spacing) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, media in
                        mediaTile(media, index: index, tile: tile)
                    }
                }
            }
        }
    }

    @ViewBuilder private func mediaTile(_ media: MediaItem, index: Int, tile: CGFloat) -> some View {
        Button {
            viewerIndex = index
        } label: {
            MediaThumbCell(url: env.api.absoluteURL(for: media.thumbnailPath),
                           isVideo: media.isVideo, duration: media.durationSec, tile: tile)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(media.isVideo ? "Video \(index + 1)" : "Photo \(index + 1)")
    }

    private func load() async {
        errorMessage = nil
        do {
            let loaded = try await env.api.album(id: albumId)
            try Task.checkCancellation()
            let firstVisit = album == nil
            album = loaded
            if firstVisit { env.recordView(albumId) }
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            errorMessage = error.localizedDescription
        }
    }

    private func toggleFavorite() async {
        do {
            if let album { try await env.toggleFavorite(album) }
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
