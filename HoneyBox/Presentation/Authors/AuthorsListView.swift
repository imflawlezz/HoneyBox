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
                            maxPointSize: 52
                        )
                        .frame(width: 52, height: 52)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 4) {
                            Text(author.name)
                                .font(.body.weight(.semibold))
                            HStack(spacing: 8) {
                                if let albums = author.albumCount {
                                    Text("\(albums) albums")
                                }
                                if let media = author.mediaCount {
                                    Text("\(media) media")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Authors")
        .searchable(text: $query, prompt: "Author")
        .refreshable { await load() }
        .task { await load() }
        .overlay {
            if isLoading && authors.isEmpty {
                ProgressView()
            } else if authors.isEmpty, let errorMessage {
                EmptyStateView(title: "No Authors", message: errorMessage)
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if env.connection.state.baseURL == nil {
                await env.connection.probeNow(reason: "authors")
                if Task.isCancelled { return }
            }
            authors = try await env.api.authors()
            errorMessage = nil
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            await env.connection.probeNow(reason: "authors-retry")
            if Task.isCancelled { return }
            do {
                authors = try await env.api.authors()
                errorMessage = nil
            } catch {
                if TaskCancellation.isCancellation(error) { return }
                errorMessage = error.localizedDescription
            }
        }
    }
}
