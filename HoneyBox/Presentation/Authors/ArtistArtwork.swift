import SwiftUI

extension Array where Element == AlbumCard {
    /// Keep a small set of distinct thumbnails, even for very large catalogs.
    var artworkPaths: [String] {
        var paths: [String] = []
        for album in self {
            guard let path = album.coverThumbUrl, !path.isEmpty, !paths.contains(path) else { continue }
            paths.append(path)
            if paths.count == 4 { break }
        }
        return paths
    }
}

private func artistTint(_ id: Int) -> Color {
    let colors: [Color] = [.indigo, .teal, .purple, .blue, .pink, .orange]
    return colors[Int(id.magnitude % UInt(colors.count))]
}

struct ArtistAvatar: View {
    let id: Int
    let name: String
    let url: URL?
    let size: CGFloat

    private var initials: String {
        let letters = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    var body: some View {
        Circle()
            .fill(artistTint(id).gradient)
            .frame(width: size, height: size)
            .overlay {
                Text(initials)
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                if let url {
                    RemoteImageView(url: url, kind: .avatar, maxPointSize: size, showsPlaceholder: false)
                }
            }
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

/// Cut the joins on a diagonal without rotating or stretching the artwork.
private struct ArtworkPanel: Shape {
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let mirrored: Bool

    func path(in rect: CGRect) -> Path {
        let top = mirrored ? rect.maxY : rect.minY
        let bottom = mirrored ? rect.minY : rect.maxY
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + leadingInset, y: top))
        path.addLine(to: CGPoint(x: rect.maxX, y: top))
        path.addLine(to: CGPoint(x: rect.maxX - trailingInset, y: bottom))
        path.addLine(to: CGPoint(x: rect.minX, y: bottom))
        path.closeSubpath()
        return path
    }
}

struct CoverCollage: View {
    let seed: Int
    let covers: [URL]
    var mirrored = false

    var body: some View {
        LinearGradient(
            colors: [artistTint(seed), Color(red: 0.10, green: 0.08, blue: 0.19)],
            startPoint: mirrored ? .topLeading : .topTrailing,
            endPoint: mirrored ? .bottomTrailing : .bottomLeading
        )
        .overlay {
            if !covers.isEmpty {
                GeometryReader { geo in
                    let width = geo.size.width / CGFloat(covers.count)
                    let height = geo.size.height
                    let slant = min(height * 0.16, width * 0.32)
                    ForEach(Array(covers.enumerated()), id: \.offset) { index, url in
                        let left = index == 0 ? 0 : slant / 2
                        let right = index == covers.count - 1 ? 0 : slant / 2
                        let panelWidth = width + left + right
                        Color.clear
                            .frame(width: panelWidth, height: height)
                            .overlay {
                                RemoteImageView(
                                    url: url, maxPointSize: max(panelWidth, height),
                                    loadPriority: .utility, showsPlaceholder: false
                                )
                            }
                            .clipShape(ArtworkPanel(
                                leadingInset: left * 2, trailingInset: right * 2, mirrored: mirrored
                            ))
                            .offset(x: CGFloat(index) * width - left)
                    }
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

struct ArtistCounts: View {
    let albums: Int?
    let media: Int?

    var body: some View {
        HStack(spacing: 14) {
            if let albums {
                Label(albums.formatted(), systemImage: "rectangle.stack.fill")
                    .accessibilityLabel("\(albums) albums")
            }
            if let media {
                Label(media.formatted(), systemImage: "photo.fill")
                    .accessibilityLabel("\(media) media items")
            }
        }
        .monospacedDigit()
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}
