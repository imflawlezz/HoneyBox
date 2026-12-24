import SwiftUI

struct AuthorsListView: View {
    @ObservedObject var env: AppEnvironment
    @State private var authors: [AuthorSummary] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var query = ""
    @State private var sortOption: AuthorSortOption = .name

    private var displayed: [AuthorSummary] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base: [AuthorSummary]
        if q.isEmpty {
            base = authors
        } else {
            base = authors.filter {
                $0.name.lowercased().contains(q) || $0.slug.lowercased().contains(q)
            }
        }
        return LibraryBrowsing.sortedAuthors(base, sort: sortOption)
    }

    var body: some View {
        List {
            ForEach(displayed) { author in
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
                                    Label("\(albums)", systemImage: "rectangle.stack")
                                }
                                if let media = author.mediaCount {
                                    Label("\(media)", systemImage: "photo")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .labelStyle(.titleAndIcon)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Authors")
        .searchable(text: $query, prompt: "Author")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort", selection: $sortOption) {
                        ForEach(AuthorSortOption.allCases) { option in
                            Label(option.title, systemImage: option.systemImage)
                                .tag(option)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .accessibilityLabel("Sort")
            }
        }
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
