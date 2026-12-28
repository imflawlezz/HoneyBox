import SwiftUI

/// Fills a fixed frame without overflowing adjacent grid cells.
struct ConstrainedFillImage: View {
    let url: URL?
    var kind: MediaCacheKind = .thumb
    /// Longest side in points; decoded at `size * displayScale` for Retina sharpness.
    var pointSize: CGFloat
    var cornerRadius: CGFloat = 0

    var body: some View {
        Color.clear
            .overlay {
                RemoteImageView(
                    url: url,
                    kind: kind,
                    maxPointSize: pointSize,
                    contentMode: .fill
                )
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// Square media thumbnail cell for album grids.
struct MediaThumbCell: View {
    let url: URL?
    var isVideo: Bool = false
    var duration: Double?
    var tile: CGFloat

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ConstrainedFillImage(url: url, kind: .thumb, pointSize: tile)
                .frame(width: tile, height: tile)

            if isVideo {
                HStack(spacing: 4) {
                    Image(systemName: "play.fill").font(.caption2)
                    if let duration, duration.isFinite, duration > 0 {
                        Text(Duration.seconds(duration.rounded(.up)).formatted(.time(pattern: .minuteSecond)))
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(.black.opacity(0.58), in: Capsule())
                .padding(7)
            }
        }
        .frame(width: tile, height: tile)
        .clipShape(.rect(cornerRadius: GalleryGridMetrics.mediaCorner))
        .contentShape(.rect(cornerRadius: GalleryGridMetrics.mediaCorner))
    }
}

/// Portrait album cover tile with optional title overlay (Home / author grids).
struct AlbumCoverTile: View {
    let coverURL: URL?
    var title: String
    var subtitle: String?
    var cardWidth: CGFloat
    var cornerRadius: CGFloat = 20
    var showOverlayText: Bool = true
    var isFavorite: Bool = false

    private var cardHeight: CGFloat { cardWidth * 4 / 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: showOverlayText ? 0 : 8) {
            ZStack(alignment: .bottomLeading) {
                ConstrainedFillImage(
                    url: coverURL,
                    kind: .thumb,
                    pointSize: max(cardWidth, cardHeight),
                    cornerRadius: 0
                )
                .frame(width: cardWidth, height: cardHeight)

                if showOverlayText {
                    LinearGradient(
                        colors: [.black.opacity(0.58), .black.opacity(0.2), .clear],
                        startPoint: .bottom,
                        endPoint: .center
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if let subtitle, !subtitle.isEmpty, subtitle != title {
                            Text(subtitle)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(1)
                        }
                    }
                    .shadow(color: .black.opacity(0.45), radius: 2, x: 0, y: 1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                }
            }
            .frame(width: cardWidth, height: cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.headline)
                        .foregroundStyle(.red)
                        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                        .padding(11)
                        .accessibilityLabel("Favorite")
                }
            }
            .contentShape(Rectangle())

            if !showOverlayText {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .frame(width: cardWidth, alignment: .leading)
                if let subtitle, !subtitle.isEmpty, subtitle != title {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: cardWidth, alignment: .leading)
                }
            }
        }
        .frame(width: cardWidth, alignment: .leading)
    }
}

enum GalleryGridMetrics {
    static let horizontalPadding: CGFloat = 12
    static let mediaCorner: CGFloat = 13
    static let mediaSpacing: CGFloat = 6
    static let albumSpacing: CGFloat = 12
    static let albumCorner: CGFloat = 20
    static let homeCardWidth: CGFloat = 148

    static func mediaTileWidth(containerWidth: CGFloat, columns: Int = 3) -> CGFloat {
        let gaps = mediaSpacing * CGFloat(columns - 1)
        let usable = max(0, containerWidth - horizontalPadding * 2 - gaps)
        return floor(usable / CGFloat(columns))
    }

    static func albumTileWidth(containerWidth: CGFloat, columns: Int = 2) -> CGFloat {
        let gaps = albumSpacing * CGFloat(columns - 1)
        let usable = max(0, containerWidth - horizontalPadding * 2 - gaps)
        return floor(usable / CGFloat(columns))
    }
}
