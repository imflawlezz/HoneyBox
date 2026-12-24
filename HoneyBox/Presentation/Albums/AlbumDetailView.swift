import SwiftUI

struct AlbumDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var env: HoneyBoxEnvironment
    let authorId: String
    let authorName: String
    let albumId: String
    let albumTitle: String

    @State private var meta: AlbumMetaFile?
    @State private var loadFailed = false
    @State private var isLoading = true
    @State private var viewerSelection: ViewerSelection?
    @State private var immersiveSelection: ImmersiveSelection?
    @State private var actionError: String?
    @State private var albumMissing = false

    private var isFavorite: Bool {
        env.librarySnapshot.favoriteAlbums.contains(ImageRef.globalAlbumKey(authorId: authorId, albumId: albumId))
    }

    private var resolvedAlbumTitle: String {
        env.librarySnapshot.albumsByAuthor[authorId]?.first(where: { $0.id == albumId })?.displayTitle
            ?? meta?.displayTitle
            ?? albumTitle
    }

    private var albumFingerprint: String {
        let summary = env.librarySnapshot.albumsByAuthor[authorId]?.first(where: { $0.id == albumId })
        let updated = summary?.updatedAt.timeIntervalSince1970 ?? 0
        let count = summary?.imageCount ?? -1
        let title = summary?.displayTitle ?? albumTitle
        return "\(albumId)|\(updated)|\(count)|\(title)"
    }

    var body: some View {
        mainContent
        .navigationTitle("\(resolvedAlbumTitle) by \(authorName)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text("\(resolvedAlbumTitle) by \(authorName)")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\((meta?.images.count ?? 0)) Photos")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await toggleFavorite() }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(isFavorite ? Color.red : Color.primary)
                }
                .tint(.primary)
                .accessibilityLabel(isFavorite ? "Unfavorite album" : "Favorite album")
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    AlbumEditView(env: env, authorId: authorId, authorName: authorName, albumId: albumId, albumTitle: resolvedAlbumTitle)
                } label: {
                    Image(systemName: "square.and.pencil")
                        .foregroundStyle(.primary)
                }
                .tint(.primary)
                .accessibilityLabel("Edit album")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    immersiveSelection = ImmersiveSelection(startIndex: 0)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Circle())
                .accessibilityLabel("Play")
                .disabled(meta?.images.isEmpty != false)
            }
        }
        .task(id: albumFingerprint) { await load() }
        .onAppear {
            // After edit deletes the album, fingerprint may vanish — leave detail.
            if albumMissing { dismiss() }
        }
        .alert("Album", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
        .navigationDestination(item: $viewerSelection) { selection in
            let names = meta?.images ?? []
            ImageViewerShell(
                env: env,
                authorId: authorId,
                authorName: authorName,
                albumId: albumId,
                albumTitle: resolvedAlbumTitle,
                imageNames: names,
                startIndex: selection.startIndex
            )
            .onDisappear { viewerSelection = nil }
        }
        .fullScreenCover(item: $immersiveSelection) { selection in
            let names = meta?.images ?? []
            ImmersiveViewerShell(
                env: env,
                authorId: authorId,
                authorName: authorName,
                albumId: albumId,
                albumTitle: resolvedAlbumTitle,
                imageNames: names,
                startIndex: selection.startIndex
            )
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        if isLoading && meta == nil {
            ProgressView("Loading album…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if loadFailed {
            ContentUnavailableView {
                Label("Couldn't load album", systemImage: "exclamationmark.triangle")
            } description: {
                Text("The album metadata may be missing or unreadable.")
            } actions: {
                Button("Retry") { Task { await load() } }
            }
        } else if let meta, !meta.images.isEmpty {
            albumGrid(meta: meta)
        } else {
            EmptyStateView(systemImage: "photo", title: "Empty album", message: "Import images or add files from edit mode.")
        }
    }

    private func albumGrid(meta: AlbumMetaFile) -> some View {
        let horizontalPadding: CGFloat = 12
        return GeometryReader { geo in
            let contentWidth = max(0, geo.size.width - horizontalPadding * 2)
            ScrollView {
                if contentWidth > 0 {
                    let spacing: CGFloat = 6
                    let tile = floor((contentWidth - spacing * 2) / 3)
                    let columns = Array(repeating: GridItem(.fixed(tile), spacing: spacing), count: 3)
                    let edge = min(512, ceil(tile * 3))

                    LazyVGrid(columns: columns, spacing: spacing) {
                        ForEach(Array(meta.images.enumerated()), id: \.element) { index, name in
                            Button {
                                viewerSelection = ViewerSelection(startIndex: index)
                            } label: {
                                AlbumImageThumbCell(
                                    env: env,
                                    authorId: authorId,
                                    albumId: albumId,
                                    fileName: name,
                                    decodeMaxEdge: edge
                                )
                                .frame(width: tile, height: tile)
                                .clipped()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, 6)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
    }

    private func load() async {
        isLoading = true
        loadFailed = false
        // Album removed from index (e.g. deleted in Edit) — leave.
        let stillListed = env.librarySnapshot.albumsByAuthor[authorId]?.contains(where: { $0.id == albumId }) ?? false
        if !stillListed, meta != nil {
            albumMissing = true
            dismiss()
            return
        }
        do {
            try await env.markAlbumOpened(authorId: authorId, albumId: albumId)
            let m = try await env.loadAlbumMeta(authorId: authorId, albumId: albumId)
            meta = m
            isLoading = false
        } catch {
            meta = nil
            loadFailed = true
            isLoading = false
        }
    }

    private func toggleFavorite() async {
        do {
            try await env.toggleAlbumFavorite(authorId: authorId, albumId: albumId)
        } catch {
            actionError = error.localizedDescription
        }
    }
}

private struct ViewerSelection: Identifiable, Hashable {
    let startIndex: Int
    var id: Int { startIndex }
}

private struct ImmersiveSelection: Identifiable {
    let startIndex: Int
    var id: Int { startIndex }
}
