import SwiftUI

struct RemoteImageView: View {
    enum Playback { case still, playing, paused }

    let url: URL?
    var fallbackURL: URL? = nil
    var kind: MediaCacheKind = .thumb
    /// Absolute pixel cap. Ignored when `maxPointSize` is set.
    var maxPixelSize: CGFloat = 1080
    /// Longest side in points; decoded at `maxPointSize * displayScale` for Retina.
    var maxPointSize: CGFloat? = nil
    var contentMode: ContentMode = .fill
    var loadPriority: TaskPriority = .userInitiated
    var showsPlaceholder = true
    var playback: Playback = .still
    var onLoad: ((ImageAsset) -> Void)? = nil

    @Environment(\.displayScale) private var displayScale
    @ObservedObject private var reloadPulse = MediaReloadPulse.shared
    @State private var asset: ImageAsset?
    @State private var loadedURL: URL?
    @State private var failed = false
    @State private var retry = 0

    private var decodeMaxPixelSize: CGFloat {
        if let maxPointSize {
            return max(maxPointSize * displayScale, 1)
        }
        return max(maxPixelSize, 1)
    }

    var body: some View {
        Group {
            if let asset {
                if playback != .still, let animation = asset.animation {
                    AnimatedImageView(animation: animation, poster: asset.poster, playing: playback == .playing)
                        .aspectRatio(asset.poster.size.width / asset.poster.size.height, contentMode: contentMode)
                        .id(ObjectIdentifier(animation))
                } else {
                    Image(uiImage: asset.poster)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: contentMode)
                }
            } else if !showsPlaceholder {
                Color.clear
            } else if failed {
                ZStack {
                    Color(.secondarySystemFill)
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            } else {
                ZStack {
                    Color(.secondarySystemFill)
                    ProgressView()
                }
            }
        }
        // Host changes rewrite `url` and restart the load. A later successful
        // probe retries the same URL after a failure.
        .task(id: taskID, priority: loadPriority) {
            await load()
        }
        .onChange(of: reloadPulse.generation) { _, _ in
            if failed { retry += 1 }
        }
    }

    private var taskID: String {
        "\(url?.absoluteString ?? "nil")|\(fallbackURL?.absoluteString ?? "")|\(kind.rawValue)|\(MediaCache.bucketedPixelSize(decodeMaxPixelSize))|\(retry)"
    }

    private func load() async {
        // Preserve the existing frame while a sharper version is decoded on zoom.
        let identity = fallbackURL ?? url
        if loadedURL != identity { asset = nil }
        failed = false
        guard let url else {
            failed = true
            return
        }
        do {
            let loaded: ImageAsset
            do {
                loaded = try await MediaCache.shared.imageAsset(for: url, kind: kind, maxPixelSize: decodeMaxPixelSize)
            } catch {
                guard let fallbackURL, fallbackURL != url, !TaskCancellation.isCancellation(error),
                      !NetworkRecovery.isTransportFailure(error) else { throw error }
                loaded = try await MediaCache.shared.imageAsset(for: fallbackURL, kind: kind, maxPixelSize: decodeMaxPixelSize)
            }
            try Task.checkCancellation()
            loadedURL = identity
            asset = loaded
            onLoad?(loaded)
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            failed = true
        }
    }
}

/// Updating one image layer avoids a SwiftUI layout pass for every frame.
private struct AnimatedImageView: UIViewRepresentable {
    let animation: ImageAnimation
    let poster: UIImage
    let playing: Bool

    func makeUIView(context: Context) -> FrameView {
        let view = FrameView()
        view.image = poster
        view.contentMode = .scaleAspectFit
        return view
    }

    func updateUIView(_ view: FrameView, context: Context) {
        if playing { view.play(animation, poster: poster) }
        else { view.pause() }
    }

    static func dismantleUIView(_ view: FrameView, coordinator: ()) {
        view.pause()
    }

    final class FrameView: UIImageView {
        override var intrinsicContentSize: CGSize { .zero }
        private var task: Task<Void, Never>?
        private var index = 0
        private var deadline = ContinuousClock.now
        private var remaining: Duration?

        func play(_ animation: ImageAnimation, poster: UIImage) {
            guard task == nil else { return }
            deadline = .now + (remaining ?? animation.firstDuration)
            task = Task { [weak self] in
                while !Task.isCancelled, let index = self?.index, let deadline = self?.deadline {
                    guard let next = await animation.next(after: index, poster: poster) else { return }
                    try? await Task.sleep(until: deadline, clock: .continuous)
                    guard !Task.isCancelled else { return }
                    self?.image = next.image
                    self?.index = next.index
                    self?.deadline = max(deadline + next.duration, .now)
                }
            }
        }

        func pause() {
            guard let task else { return }
            task.cancel()
            self.task = nil
            remaining = max(.zero, ContinuousClock.now.duration(to: deadline))
        }
    }
}
