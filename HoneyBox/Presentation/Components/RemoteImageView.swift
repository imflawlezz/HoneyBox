import SwiftUI

struct RemoteImageView: View {
    let url: URL?
    var kind: MediaCacheKind = .thumb
    var maxPixelSize: CGFloat = 600
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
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
        .task(id: url?.absoluteString) {
            await load()
        }
    }

    private func load() async {
        image = nil
        failed = false
        guard let url else {
            failed = true
            return
        }
        do {
            image = try await MediaCache.shared.image(for: url, kind: kind, maxPixelSize: maxPixelSize)
        } catch {
            failed = true
        }
    }
}
