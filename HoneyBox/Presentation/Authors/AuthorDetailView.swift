import SwiftUI

struct AuthorDetailView: View {
    @ObservedObject var env: AppEnvironment
    let authorId: Int

    @State private var detail: AuthorDetail?
    @State private var errorMessage: String?
    @State private var isLoading = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                sources
                albumsGrid
            }
            .padding(16)
        }
        .navigationTitle(detail?.name ?? "Автор")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .overlay {
            if isLoading && detail == nil {
                ProgressView()
            }
        }
        .alert("Ошибка", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var header: some View {
        if let detail {
            HStack(alignment: .top, spacing: 16) {
                RemoteImageView(
                    url: env.api.absoluteURL(for: detail.avatarUrl),
                    kind: .avatar,
                    maxPixelSize: 240
                )
                .frame(width: 88, height: 88)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 6) {
                    Text(detail.name)
                        .font(.title2.weight(.bold))
                    HStack(spacing: 10) {
                        if let albums = detail.albumCount {
                            Label("\(albums)", systemImage: "rectangle.stack")
                        }
                        if let media = detail.mediaCount {
                            Label("\(media)", systemImage: "photo")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    if let bio = detail.bio, !bio.isEmpty {
                        Text(bio)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var sources: some View {
        if let sources = detail?.sources, !sources.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ссылки")
                    .font(.headline)
                ForEach(sources) { source in
                    if let urlString = source.url, let url = URL(string: urlString) {
                        Link(destination: url) {
                            Label("\(source.platform): \(source.handle)", systemImage: "link")
                                .font(.subheadline)
                        }
                    } else {
                        Text("\(source.platform): \(source.handle)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var albumsGrid: some View {
        if let albums = detail?.albums {
            VStack(alignment: .leading, spacing: 12) {
                Text("Альбомы")
                    .font(.headline)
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
                                .frame(maxWidth: .infinity)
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

    private func load() async {
        guard authorId > 0 else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            detail = try await env.api.author(id: authorId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
