import SwiftUI

struct AuthorsListView: View {
    @ObservedObject var env: AppEnvironment
    @State private var authors: [AuthorSummary] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @AppStorage(AppPreferences.artistSort) private var sortOption: AuthorSortOption = .name
    @State private var artwork: [Int: [String]] = [:]
    @State private var generation = 0

    private var displayed: [AuthorSummary] {
        LibraryBrowsing.sortedAuthors(authors, sort: sortOption)
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 16)], spacing: 16) {
                ForEach(Array(displayed.enumerated()), id: \.element.id) { index, author in
                    NavigationLink {
                        AuthorDetailView(env: env, authorId: author.id, summary: author)
                    } label: {
                        ArtistCard(
                            author: author,
                            avatar: env.api.absoluteURL(for: author.avatarUrl),
                            covers: (author.previewThumbUrls ?? artwork[author.id] ?? []).compactMap { env.api.absoluteURL(for: $0) },
                            mirrored: !index.isMultiple(of: 2)
                        )
                    }
                    .buttonStyle(.plain)
                    .task(id: generation, priority: .utility) { await loadArtwork(for: author) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Artists")
        .toolbar {
            ConnectionToolbar(connection: env.connection)
            ToolbarItem(placement: .topBarTrailing) {
                LibraryMenu(title: "Sort artists by", selection: $sortOption, icon: "arrow.up.arrow.down")
            }
        }
        .refreshable { await load(refresh: true) }
        .task(id: "\(env.connection.state.isConfirmedOffline)-\(env.catalogRevision)") {
            if !env.connection.state.isConfirmedOffline { await load() }
        }
        .overlay {
            if authors.isEmpty && env.connection.state.isConfirmedOffline {
                EmptyStateView(title: "You’re offline", message: "Artists will appear when you reconnect.", systemImage: "wifi.slash")
            } else if isLoading && authors.isEmpty {
                ProgressView()
            } else if authors.isEmpty {
                EmptyStateView(title: "No Artists", message: errorMessage ?? "Your artists will appear here.", systemImage: "person.2")
            }
        }
    }

    private func loadArtwork(for author: AuthorSummary) async {
        guard author.previewThumbUrls == nil, author.albumCount != 0, artwork[author.id] == nil else { return }
        // Skip cards passing through the viewport during a fast scroll.
        do {
            try await Task.sleep(for: .milliseconds(120))
            let detail = try await env.api.author(id: author.id)
            try Task.checkCancellation()
            artwork[author.id] = Array(detail.albums.artworkPaths.prefix(3))
        } catch {
            // Artwork is optional. The card remains usable with its gradient.
        }
    }

    private func load(refresh: Bool = false) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let updated = try await env.api.authors()
            try Task.checkCancellation()
            if refresh || updated != authors {
                artwork.removeAll()
                generation += 1
            }
            authors = updated
            errorMessage = nil
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            errorMessage = error.localizedDescription
        }
    }
}

private struct ArtistCard: View {
    let author: AuthorSummary
    let avatar: URL?
    let covers: [URL]
    let mirrored: Bool

    private var portrait: some View {
        ArtistAvatar(id: author.id, name: author.name, url: avatar, size: 62)
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
    }

    var body: some View {
        let edge: HorizontalAlignment = mirrored ? .trailing : .leading
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        HStack(spacing: 12) {
            if !mirrored { portrait }
            VStack(alignment: edge, spacing: 5) {
                Text(author.name)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                ArtistCounts(albums: author.albumCount, media: author.mediaCount)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            if mirrored { portrait }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 178, alignment: mirrored ? .bottomTrailing : .bottomLeading)
        .background {
            CoverCollage(seed: author.id, covers: covers, mirrored: mirrored)
                .overlay {
                    LinearGradient(
                        colors: [.black.opacity(0.34), .black.opacity(0.08), .clear],
                        startPoint: mirrored ? .trailing : .leading,
                        endPoint: mirrored ? .leading : .trailing
                    )
                }
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.12), .black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }
}
