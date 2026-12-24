import SwiftUI

struct AuthorsListView: View {
    @ObservedObject var env: AppEnvironment
    @State private var authors: [AuthorSummary] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var query = ""

    private var filtered: [AuthorSummary] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return authors }
        return authors.filter {
            $0.name.lowercased().contains(q) || $0.slug.lowercased().contains(q)
        }
    }

    var body: some View {
        List {
            ForEach(filtered) { author in
                NavigationLink {
                    AuthorDetailView(env: env, authorId: author.id)
                } label: {
                    HStack(spacing: 12) {
                        RemoteImageView(
                            url: env.api.absoluteURL(for: author.avatarUrl),
                            kind: .avatar,
                            maxPixelSize: 160
                        )
                        .frame(width: 52, height: 52)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 4) {
                            Text(author.name)
                                .font(.body.weight(.semibold))
                            HStack(spacing: 8) {
                                if let albums = author.albumCount {
                                    Text("\(albums) альб.")
                                }
                                if let media = author.mediaCount {
                                    Text("\(media) медиа")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            if let bio = author.bio, !bio.isEmpty {
                                Text(bio)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Авторы")
        .searchable(text: $query, prompt: "Имя автора")
        .refreshable { await load() }
        .task { await load() }
        .overlay {
            if isLoading && authors.isEmpty {
                ProgressView()
            } else if authors.isEmpty, let errorMessage {
                EmptyStateView(title: "Нет авторов", message: errorMessage)
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if env.connection.state.baseURL == nil {
                await env.connection.probeNow(reason: "authors")
            }
            authors = try await env.api.authors()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
