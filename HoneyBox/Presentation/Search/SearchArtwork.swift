import SwiftUI

struct SearchMosaic: View {
    let env: AppEnvironment
    let albums: [AlbumCard]
    let width: CGFloat

    var body: some View {
        let height = min(300, width * 0.62)
        let wide = width >= 640
        HStack(spacing: 7) {
            if let first = albums.first {
                tile(first, height: height, featured: true)
            }
            if albums.count > 1 {
                let layout = wide ? AnyLayout(HStackLayout(spacing: 7)) : AnyLayout(VStackLayout(spacing: 7))
                layout {
                    ForEach(albums.dropFirst()) { album in
                        tile(album, height: wide || albums.count < 3 ? height : (height - 7) / 2, featured: false)
                    }
                }
                .frame(width: max(1, (width - 31) * (wide ? 0.56 : 0.36)))
            }
        }
        .clipShape(.rect(cornerRadius: 24))
        .padding(.horizontal, 12)
    }

    private func tile(_ album: AlbumCard, height: CGFloat, featured: Bool) -> some View {
        NavigationLink {
            AlbumDetailView(env: env, albumId: album.id)
        } label: {
            LinearGradient(colors: [.indigo, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                .frame(height: height)
                .overlay {
                    if let url = env.api.absoluteURL(for: album.coverThumbUrl) {
                        RemoteImageView(url: url, maxPointSize: max(height, width * 0.45), showsPlaceholder: false)
                    }
                }
                .overlay {
                    if featured {
                        LinearGradient(colors: [.clear, .black.opacity(0.84)], startPoint: .center, endPoint: .bottom)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if featured {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(album.title)
                                .font(.system(.title3, design: .rounded, weight: .bold))
                                .lineLimit(2)
                            if let artist = album.author {
                                Text(artist.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .padding(16)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if album.isFavorite == true {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.red)
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .padding(10)
                    }
                }
                .clipShape(.rect(cornerRadius: 12))
                .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel([album.title, album.author?.name].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Summary endpoints have no cover of their own. Use only albums tagged with
/// the matching work or character, without requesting a detail page per row.
struct SearchArtwork {
    private(set) var works: [Int: String] = [:]
    private(set) var characters: [Int: String] = [:]

    init(albums: [AlbumCard]) {
        for album in albums {
            guard let path = album.coverThumbUrl, !path.isEmpty else { continue }
            for character in album.characters ?? [] {
                if characters[character.id] == nil { characters[character.id] = path }
                if let id = character.work?.id, works[id] == nil { works[id] = path }
            }
        }
    }
}

struct CharacterPortrait: View {
    let id: Int
    let name: String
    let url: URL?
    let size: CGFloat
    var poster = false

    var body: some View {
        let height = poster ? size * 4 / 3 : size
        let radius = poster ? 18 : size / 2
        let tint = Color(hue: Double(id.magnitude % 17) / 17, saturation: 0.53, brightness: 0.77)
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(tint.gradient)
            .frame(width: size, height: height)
            .overlay {
                Text(name.prefix(1).uppercased())
                    .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                if let url {
                    RemoteImageView(url: url, maxPointSize: height, showsPlaceholder: false)
                }
            }
            .clipShape(.rect(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(poster ? 0.48 : 0.15), lineWidth: 1)
            }
            .accessibilityHidden(true)
    }
}

struct SearchWorkCard: View {
    let work: WorkSummary
    let cover: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Spacer(minLength: 30)
            Text(work.name)
                .font(.system(.headline, design: .rounded, weight: .bold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            HStack(spacing: 12) {
                if let count = work.albumCount {
                    Label(count.formatted(), systemImage: "rectangle.stack.fill")
                        .accessibilityLabel("\(count) albums")
                }
                if let count = work.characterCount {
                    Label(count.formatted(), systemImage: "person.2.fill")
                        .accessibilityLabel("\(count) characters")
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.white.opacity(0.9))
            .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .bottomLeading)
        .background {
            let hues: [Color] = [.indigo, .teal, .purple, .pink, .blue, .orange]
            let tint = hues[Int(work.id.magnitude % UInt(hues.count))]
            LinearGradient(colors: [tint, tint.opacity(0.75)], startPoint: .bottomLeading, endPoint: .topTrailing)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "books.vertical.fill")
                        .font(.system(size: 92))
                        .rotationEffect(.degrees(14))
                        .foregroundStyle(.white.opacity(0.19))
                        .offset(x: 10, y: -8)
                }
                .overlay {
                    if let cover {
                        RemoteImageView(url: cover, maxPointSize: 260, showsPlaceholder: false)
                    }
                }
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                }
        }
        .clipShape(.rect(cornerRadius: 19))
        .contentShape(.rect(cornerRadius: 19))
    }
}
