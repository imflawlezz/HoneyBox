import AVFoundation
import SwiftUI

struct ViewerPage: View {
    let media: MediaItem
    let url: URL?
    let displayURL: URL?
    let thumbnail: URL?
    let active: Bool
    let paused: Bool
    let muted: Bool
    let zoomMode: ViewerZoomMode
    let edgeTapsEnabled: Bool
    var onDismiss: () -> Void
    var onTap: (NextEdge?) -> Void
    var onZoom: (ViewerZoomMode) -> Void
    var onAnimation: () -> Void
    var onVideo: (AVPlayer) -> Void
    @State private var actualSize: CGSize?
    @State private var canEnlarge = false

    // Limit a single high-resolution bitmap to about 80 MiB. Keep animated frames small.
    private var decodeLimit: CGFloat {
        let largeStill = media.isAnimated == false && max(media.width ?? 0, media.height ?? 0) > 3072
        guard active, zoomMode != .fit, largeStill || canEnlarge else { return 3072 }
        let ratio = aspect ?? 1
        let budget = (20_000_000 * max(ratio, 1 / ratio)).squareRoot()
        return min(8192, budget)
    }

    private var aspect: CGFloat? {
        if let size = actualSize, size.width > 0, size.height > 0 {
            return size.width / size.height
        }
        guard let width = media.width, let height = media.height, width > 0, height > 0 else { return nil }
        return CGFloat(width) / CGFloat(height)
    }

    var body: some View {
        ZoomableScrollView(
            aspect: aspect, active: active, mode: zoomMode,
            edgeTapsEnabled: edgeTapsEnabled,
            onTap: onTap, onDismiss: onDismiss, onZoom: onZoom
        ) {
            ZStack {
                if media.isVideo {
                    if active {
                        VideoPlayerView(
                            url: url, thumbnail: thumbnail == url ? nil : thumbnail,
                            isPaused: paused, isMuted: muted
                        ) { player, size in
                            if size.width > 0, size.height > 0 { actualSize = size }
                            onVideo(player)
                        }
                    } else if let thumbnail, thumbnail != url {
                        RemoteImageView(url: thumbnail, maxPointSize: 240, contentMode: .fit, loadPriority: .utility)
                    }
                } else if let url {
                    let useOriginal = active && zoomMode != .fit
                    RemoteImageView(
                        url: useOriginal ? url : (displayURL ?? url), fallbackURL: url,
                        kind: .full, maxPixelSize: decodeLimit, contentMode: .fit,
                        loadPriority: active ? .userInitiated : .utility,
                        playback: active ? (paused ? .paused : .playing) : .still
                    ) { asset in
                        if actualSize == nil { actualSize = asset.poster.size }
                        canEnlarge = asset.animation == nil && max(asset.poster.size.width, asset.poster.size.height) >= 3072
                        if asset.animation != nil { onAnimation() }
                    }
                } else {
                    Image(systemName: "wifi.slash").font(.title).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
