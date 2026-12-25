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

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var failed = false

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
        // `url` already encodes the active base host; when LAN ↔ Tailscale flips,
        // absolute URLs change and this task reloads (clearing a prior failure).
        .task(id: taskID, priority: loadPriority) {
            await load()
        }
    }

    private var taskID: String {
        "\(url?.absoluteString ?? "nil")|\(kind.rawValue)|\(MediaCache.bucketedPixelSize(decodeMaxPixelSize))"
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
