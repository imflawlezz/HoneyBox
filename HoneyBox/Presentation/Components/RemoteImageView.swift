import SwiftUI

struct RemoteImageView: View {
    let url: URL?
    var kind: MediaCacheKind = .thumb
    /// Absolute pixel cap. Ignored when `maxPointSize` is set.
    var maxPixelSize: CGFloat = 1080
    /// Longest side in points; decoded at `maxPointSize * displayScale` for Retina.
    var maxPointSize: CGFloat? = nil
    var contentMode: ContentMode = .fill
    var loadPriority: TaskPriority = .userInitiated
    var showsPlaceholder = true

    @Environment(\.displayScale) private var displayScale
    @ObservedObject private var reloadPulse = MediaReloadPulse.shared
    @State private var image: UIImage?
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
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: contentMode)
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
        "\(url?.absoluteString ?? "nil")|\(kind.rawValue)|\(MediaCache.bucketedPixelSize(decodeMaxPixelSize))|\(retry)"
    }

    private func load() async {
        image = nil
        failed = false
        guard let url else {
            failed = true
            return
        }
        do {
            image = try await MediaCache.shared.image(
                for: url,
                kind: kind,
                maxPixelSize: decodeMaxPixelSize
            )
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            failed = true
        }
    }
}
