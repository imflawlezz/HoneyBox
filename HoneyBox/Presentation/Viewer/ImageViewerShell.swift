import SwiftUI

struct ImageViewerShell: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var env: HoneyBoxEnvironment
    let authorId: String
    let authorName: String
    let albumId: String
    let albumTitle: String

    @State private var names: [String]
    @State private var index: Int
    @State private var scrollPosition: String?
    @State private var showImmersive = false
    @State private var showDeleteConfirm = false
    @State private var chromeHidden: Bool = false
    @State private var lockHorizontalPaging = false
    @State private var actionError: String?

    init(
        env: HoneyBoxEnvironment,
        authorId: String,
        authorName: String,
        albumId: String,
        albumTitle: String,
        imageNames: [String],
        startIndex: Int
    ) {
        self.env = env
        self.authorId = authorId
        self.authorName = authorName
        self.albumId = albumId
        self.albumTitle = albumTitle
        _names = State(initialValue: imageNames)
        let initial = min(startIndex, max(0, imageNames.count - 1))
        _index = State(initialValue: initial)
        _scrollPosition = State(initialValue: imageNames.indices.contains(initial) ? imageNames[initial] : nil)
    }

    private var isFavorite: Bool {
        env.librarySnapshot.favoriteAlbums.contains(ImageRef.globalAlbumKey(authorId: authorId, albumId: albumId))
    }

    private var currentFileName: String? {
        names.indices.contains(index) ? names[index] : nil
    }

    var body: some View {
        GeometryReader { geo in
            let activeName = scrollPosition ?? currentFileName
            ZStack {
                Color.black.ignoresSafeArea()

                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(Array(names.enumerated()), id: \.element) { _, name in
                            ImagePageView(
                                env: env,
                                ref: ImageRef(authorId: authorId, albumId: albumId, fileName: name),
                                isActivePage: name == activeName,
                                parentScrollLocked: $lockHorizontalPaging
                            )
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .id(name)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollTargetLayout()
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $scrollPosition)
                .scrollDisabled(lockHorizontalPaging)
                .onChange(of: scrollPosition) { _, newValue in
                    guard let newValue, let idx = names.firstIndex(of: newValue) else { return }
                    index = idx
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                TapGesture().onEnded {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        chromeHidden.toggle()
                    }
                }
            )
            .onAppear {
                if names.indices.contains(index) {
                    scrollPosition = names[index]
                }
            }
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .tabBar)
        .toolbar(chromeHidden ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(chromeHidden)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text("\(albumTitle) by \(authorName)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(index + 1) / \(max(names.count, 1))")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await toggleFavorite() }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(isFavorite ? Color.red : Color.white)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isFavorite ? "Unfavorite album" : "Favorite album")
                .disabled(names.isEmpty)
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        Task { await setAsAvatar() }
                    } label: {
                        Label("Set as artist avatar", systemImage: "person.crop.circle")
                            .symbolRenderingMode(.monochrome)
                    }
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Delete photo", systemImage: "trash")
                            .symbolRenderingMode(.monochrome)
                            .foregroundStyle(.red)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .tint(.primary)
                .accessibilityLabel("More")
                .disabled(names.isEmpty)
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showImmersive = true
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentColor)
                .clipShape(Circle())
                .accessibilityLabel("Play")
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .confirmationDialog("Delete photo?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete photo", role: .destructive) {
                Task { await deleteCurrentPhoto() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the photo from this device.")
        }
        .task(id: index) { await persistContinueReading(index) }
        .alert("Viewer", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
        .fullScreenCover(isPresented: $showImmersive) {
            ImmersiveViewerShell(
                env: env,
                authorId: authorId,
                authorName: authorName,
                albumId: albumId,
                albumTitle: albumTitle,
                imageNames: names,
                startIndex: index
            )
        }
    }

    private func toggleFavorite() async {
        do {
            try await env.toggleAlbumFavorite(authorId: authorId, albumId: albumId)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func setAsAvatar() async {
        guard let fileName = currentFileName else { return }
        do {
            try await env.setAuthorAvatarFromAlbumImage(authorId: authorId, albumId: albumId, fileName: fileName)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func deleteCurrentPhoto() async {
        guard let fileName = currentFileName else { return }
        do {
            try await env.deleteAlbumImage(authorId: authorId, albumId: albumId, fileName: fileName)
            names.removeAll { $0 == fileName }
            index = min(index, max(0, names.count - 1))
            scrollPosition = names.indices.contains(index) ? names[index] : nil
            if names.isEmpty {
                dismiss()
            }
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func persistContinueReading(_ value: Int) async {
        guard !names.isEmpty else { return }
        do {
            try await env.setContinueReading(authorId: authorId, albumId: albumId, imageIndex: value)
        } catch {
            // Non-fatal; avoid spamming alerts on every swipe.
        }
    }
}

private struct ImagePageView: View {
    @ObservedObject var env: HoneyBoxEnvironment
    let ref: ImageRef
    let isActivePage: Bool
    @Binding var parentScrollLocked: Bool
    @State private var still: CGImage?
    @State private var gif: AnimatedGIF?

    var body: some View {
        Group {
            if let gif {
                ZoomableGifView(gif: gif, playbackID: ref.fileName, isActive: isActivePage, parentScrollLocked: $parentScrollLocked)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(ref.fileName)
            } else if let still {
                ZoomableImageView(cgImage: still, isActive: isActivePage, parentScrollLocked: $parentScrollLocked)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(ref.fileName)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: "\(ref.fileName)-\(isActivePage)") {
            guard isActivePage else {
                // Keep neighboring LazyHStack pages light — drop decoded bitmaps when inactive.
                still = nil
                gif = nil
                return
            }
            await load()
        }
    }

    private func load() async {
        let requested = ref.fileName
        let ext = (ref.fileName as NSString).pathExtension.lowercased()
        if ImageLoader.supportsAnimatedPlaybackExtension(ext),
           let g = try? await env.images.loadAnimatedRaster(ref: ref)
        {
            guard !Task.isCancelled, requested == ref.fileName else { return }
            gif = g
            still = nil
            return
        }
        let cg = try? await env.images.loadFullCGImage(ref: ref)
        guard !Task.isCancelled, requested == ref.fileName else { return }
        still = cg
        gif = nil
    }
}

