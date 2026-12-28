import SwiftUI

struct WorkDetailView: View {
    @ObservedObject var env: AppEnvironment
    let workId: Int
    var summary: WorkSummary? = nil

    private func load() async throws -> WorkDetail {
        guard env.catalogRevision == 0, let summary, summary.previewThumbUrls != nil, env.api.supports("albums_catalog") else {
            return try await env.api.work(id: workId)
        }
        let characters = try await env.api.characters(workId: workId)
        return WorkDetail(id: workId, slug: summary.slug, name: summary.name,
                          altNames: summary.altNames, characterCount: summary.characterCount,
                          albumCount: summary.albumCount, characters: characters,
                          previewThumbUrls: summary.previewThumbUrls)
    }

    var body: some View {
        CatalogDetailPage(env: env, source: .work(workId), fetch: load) { work, width in
            let albums = work.albums ?? []
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Work", systemImage: "books.vertical.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .glassEffect(.regular, in: .capsule)
                        .environment(\.colorScheme, .dark)
                    Spacer(minLength: 50)
                    CatalogTitle(name: work.name, aliases: work.altNames)
                }
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: min(290, width * 0.55), alignment: .leading)
                .background {
                    CoverCollage(seed: work.id, covers: (work.previewThumbUrls ?? albums.artworkPaths).compactMap { env.api.absoluteURL(for: $0) })
                        .overlay {
                            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                        }
                }
                .clipShape(.rect(cornerRadius: 26))
                .padding(.horizontal, GalleryGridMetrics.horizontalPadding)

                if let characters = work.characters, !characters.isEmpty {
                    let artwork = SearchArtwork(albums: albums)
                    Text("Characters")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, 16)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(characters) { character in
                                NavigationLink {
                                    CharacterDetailView(env: env, characterId: character.id, summary: character)
                                } label: {
                                    VStack(spacing: 7) {
                                        CharacterPortrait(
                                            id: character.id, name: character.name,
                                            url: env.api.absoluteURL(for: character.previewThumbUrls?.first ?? artwork.characters[character.id]),
                                            size: 66
                                        )
                                        Text(character.name)
                                            .font(.caption.weight(.medium))
                                            .multilineTextAlignment(.center)
                                            .lineLimit(2)
                                    }
                                    .frame(width: 82)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                    .padding(.top, -8)
                }
            }
        }
    }
}
