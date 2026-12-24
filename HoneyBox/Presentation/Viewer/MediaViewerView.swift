import AVKit
import SwiftUI

struct MediaViewerView: View {
    @ObservedObject var env: AppEnvironment
    let album: AlbumDetail
    let startIndex: Int
    var onAlbumFavoriteChange: (Bool) -> Void
    var onDismiss: () -> Void

    @State private var index: Int
    @State private var isMuted = false
    @State private var mediaFavorite: Bool = false
    @State private var shareItems: [Any] = []
    @State private var showShare = false
    @State private var chromeVisible = true

    init(
        env: AppEnvironment,
        album: AlbumDetail,
        startIndex: Int,
        onAlbumFavoriteChange: @escaping (Bool) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.env = env
        self.album = album
        self.startIndex = startIndex
        self.onAlbumFavoriteChange = onAlbumFavoriteChange
        self.onDismiss = onDismiss
        _index = State(initialValue: startIndex)
    }

    private var current: MediaItem? {
        guard album.mediaItems.indices.contains(index) else { return nil }
        return album.mediaItems[index]
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $index) {
                ForEach(Array(album.mediaItems.enumerated()), id: \.element.id) { i, media in
                    mediaPage(media, isActive: i == index)
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            .ignoresSafeArea()

            if chromeVisible {
                VStack {
                    HStack {
                        Button {
                            onDismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                                .padding(10)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        Spacer()
                        Text("\(index + 1) / \(album.mediaItems.count)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await toggleMediaFavorite() }
                        } label: {
                            Image(systemName: mediaFavorite ? "heart.fill" : "heart")
                                .foregroundStyle(mediaFavorite ? .red : .white)
                                .padding(10)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    Spacer()

                    HStack {
                        if current?.isVideo == true {
                            Button {
                                isMuted.toggle()
                            } label: {
                                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .padding(10)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                        }
                        Spacer()
                        Button {
                            Task { await prepareShare() }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .padding(10)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
        .statusBarHidden(true)
        .onAppear {
            ScreenIdleTimer.setDisabled(true)
            mediaFavorite = current?.isFavorite ?? false
        }
        .onDisappear {
            ScreenIdleTimer.setDisabled(false)
        }
        .onChange(of: index) { _, _ in
            mediaFavorite = current?.isFavorite ?? false
        }
        .sheet(isPresented: $showShare) {
            ActivityView(items: shareItems)
        }
        .simultaneousGesture(
            TapGesture().onEnded { chromeVisible.toggle() }
        )
    }

    @ViewBuilder
    private func mediaPage(_ media: MediaItem, isActive: Bool) -> some View {
        if media.isVideo, let url = env.api.absoluteURL(for: media.fileUrl) {
            VideoPlayerView(url: url, isActive: isActive, isMuted: $isMuted)
        } else if let url = env.api.absoluteURL(for: media.fileUrl) {
            ZoomableScrollView {
                RemoteImageView(url: url, kind: .full, maxPixelSize: 2200, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            ProgressView().tint(.white)
        }
    }

    private func toggleMediaFavorite() async {
        guard let current else { return }
        do {
            let result = try await env.api.toggleMediaFavorite(id: current.id, isFavorite: !mediaFavorite)
            mediaFavorite = result.isFavorite
        } catch {
            // Keep UI quiet; favorite is best-effort in viewer chrome.
        }
    }

    private func prepareShare() async {
        guard let current, let url = env.api.absoluteURL(for: current.fileUrl) else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let ext = current.isVideo ? "mp4" : "jpg"
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("honeybox-share-\(current.id).\(ext)")
            try data.write(to: temp, options: .atomic)
            shareItems = [temp]
            showShare = true
        } catch {
            shareItems = [url]
            showShare = true
        }
    }
}

private struct ActivityView: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
