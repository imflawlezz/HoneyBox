import SwiftUI

struct WorkDetailView: View {
    @ObservedObject var env: AppEnvironment
    let workId: Int
    @State private var detail: WorkDetail?
    @State private var errorMessage: String?

    var body: some View {
        GeometryReader { geo in
            let tile = GalleryGridMetrics.albumTileWidth(containerWidth: geo.size.width)
            let columns = Array(
                repeating: GridItem(.fixed(tile), spacing: GalleryGridMetrics.albumSpacing),
                count: 2
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let detail {
                        Text(detail.name)
                            .font(.largeTitle.weight(.bold))
                            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)

                        if let characters = detail.characters, !characters.isEmpty {
                            Text("Characters")
                                .font(.headline)
                                .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
                            ForEach(characters) { character in
                                NavigationLink {
                                    CharacterDetailView(env: env, characterId: character.id)
                                } label: {
                                    Text(character.name)
                                }
                                .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
                            }
                        }

                        if let albums = detail.albums, !albums.isEmpty {
                            Text("Albums")
                                .font(.headline)
                                .padding(.horizontal, GalleryGridMetrics.horizontalPadding)

                            LazyVGrid(columns: columns, spacing: GalleryGridMetrics.albumSpacing) {
                                ForEach(albums) { album in
                                    NavigationLink {
                                        AlbumDetailView(env: env, albumId: album.id)
                                    } label: {
                                        AlbumCoverTile(
                                            coverURL: env.api.absoluteURL(for: album.coverThumbUrl),
                                            title: album.title,
                                            subtitle: album.author?.name,
                                            cardWidth: tile,
                                            cornerRadius: GalleryGridMetrics.albumCorner,
                                            showOverlayText: true
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)
                            .padding(.bottom, 24)
                        }
                    }
                }
                .padding(.top, 8)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .alert("Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func load() async {
        do {
            detail = try await env.api.work(id: workId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
