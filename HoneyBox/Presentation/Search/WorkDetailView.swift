import SwiftUI

struct WorkDetailView: View {
    @ObservedObject var env: AppEnvironment
    let workId: Int
    @State private var detail: WorkDetail?
    @State private var errorMessage: String?

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let detail {
                    Text(detail.name)
                        .font(.largeTitle.weight(.bold))
                    if let alt = detail.altNames, !alt.isEmpty {
                        Text(alt).foregroundStyle(.secondary)
                    }

                    if let characters = detail.characters, !characters.isEmpty {
                        Text("Персонажи").font(.headline)
                        ForEach(characters) { character in
                            NavigationLink {
                                CharacterDetailView(env: env, characterId: character.id)
                            } label: {
                                Text(character.name)
                            }
                        }
                    }

                    if let albums = detail.albums, !albums.isEmpty {
                        Text("Альбомы").font(.headline)
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(albums) { album in
                                NavigationLink {
                                    AlbumDetailView(env: env, albumId: album.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        RemoteImageView(
                                            url: env.api.absoluteURL(for: album.coverThumbUrl),
                                            kind: .thumb,
                                            maxPixelSize: 500
                                        )
                                        .aspectRatio(0.8, contentMode: .fill)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        Text(album.title)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(2)
                                            .foregroundStyle(.primary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .alert("Ошибка", isPresented: Binding(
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
