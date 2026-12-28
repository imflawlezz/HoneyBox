import SwiftUI

struct CharacterDetailView: View {
    @ObservedObject var env: AppEnvironment
    let characterId: Int
    var summary: CharacterSummary? = nil

    private var initial: CharacterDetail? {
        guard let summary, summary.work != nil, summary.previewThumbUrls != nil,
              env.api.supports("albums_catalog") else { return nil }
        return CharacterDetail(id: summary.id, slug: summary.slug, name: summary.name,
                               altNames: summary.altNames, work: summary.work, albumCount: summary.albumCount,
                               previewThumbUrls: summary.previewThumbUrls)
    }

    var body: some View {
        CatalogDetailPage(env: env, source: .character(characterId), initial: initial, fetch: { try await env.api.character(id: characterId) }) { character, width in
            let url = env.api.absoluteURL(for: character.previewThumbUrls?.first ?? character.albums?.artworkPaths.first)
            let portraitWidth = min(158, width * 0.29)
            HStack(spacing: 16) {
                CharacterPortrait(id: character.id, name: character.name, url: url, size: portraitWidth, poster: true)
                    .shadow(color: .black.opacity(0.3), radius: 9, y: 5)
                VStack(alignment: .leading, spacing: 12) {
                    CatalogTitle(name: character.name, aliases: character.altNames)
                    if let work = character.work {
                        NavigationLink {
                            WorkDetailView(env: env, workId: work.id)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "books.vertical.fill")
                                Text(work.name).lineLimit(2).multilineTextAlignment(.leading)
                                Image(systemName: "chevron.forward").font(.caption2.bold())
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .environment(\.colorScheme, .dark)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                LinearGradient(colors: [.purple, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay {
                        if let url {
                            RemoteImageView(url: url, maxPointSize: 160, showsPlaceholder: false)
                                .blur(radius: 28)
                        }
                    }
                    .overlay(.black.opacity(0.48))
            }
            .clipShape(.rect(cornerRadius: 26))
            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
        }
    }
}
