import SwiftUI

struct SearchView: View {
    @ObservedObject var env: AppEnvironment
    @State private var query = ""
    @State private var results: SearchResponse?
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?

    @State private var browseAuthors: [AuthorSummary] = []
    @State private var browseWorks: [WorkSummary] = []
    @State private var browseCharacters: [CharacterSummary] = []

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Group {
            if trimmedQuery.isEmpty {
                browseContent
            } else if let errorMessage, results == nil, !isSearching {
                ContentUnavailableView(
                    "Search Failed",
                    systemImage: "wifi.exclamationmark",
                    description: Text(errorMessage)
                )
            } else if isSearching && results == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let results {
                resultsContent(results)
            } else {
                ContentUnavailableView("Search", systemImage: "magnifyingglass")
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Galleries, authors, characters…")
        .onChange(of: query) { _, newValue in
            scheduleSearch(newValue)
        }
        .onDisappear {
            searchTask?.cancel()
            searchTask = nil
        }
        .task { await loadBrowse() }
    }

    // MARK: - Browse (empty query)

    private var browseContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if browseAuthors.isEmpty && browseWorks.isEmpty && browseCharacters.isEmpty {
                    ContentUnavailableView("Search", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    if !browseAuthors.isEmpty {
                        authorCarousel(title: "Authors", authors: browseAuthors)
                    }
                    if !browseWorks.isEmpty {
                        entityCarousel(
                            title: "Works",
                            systemImage: "books.vertical.fill",
                            accent: .indigo,
                            items: browseWorks.map {
                                EntityCardItem(
                                    id: $0.id,
                                    title: $0.name,
                                    subtitle: countLabel(albums: $0.albumCount, characters: $0.characterCount)
                                )
                            }
                        ) { id in
                            WorkDetailView(env: env, workId: id)
                        }
                    }
                    if !browseCharacters.isEmpty {
                        entityCarousel(
                            title: "Characters",
                            systemImage: "person.fill",
                            accent: .pink,
                            items: browseCharacters.map {
                                EntityCardItem(
                                    id: $0.id,
                                    title: $0.name,
                                    subtitle: $0.work?.name ?? countLabel(albums: $0.albumCount, characters: nil)
                                )
                            }
                        ) { id in
                            CharacterDetailView(env: env, characterId: id)
                        }
                    }
                }
            }
            .padding(.vertical, 12)
        }
    }

    // MARK: - Results

    private func resultsContent(_ results: SearchResponse) -> some View {
        let empty = results.albums.isEmpty
            && results.authors.isEmpty
            && results.characters.isEmpty
            && results.works.isEmpty

        return ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if empty {
                    ContentUnavailableView("No Results", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    if !results.authors.isEmpty {
                        authorCarousel(title: "Authors", authors: results.authors)
                    }
                    if !results.albums.isEmpty {
                        galleryCarousel(albums: results.albums)
                    }
                    if !results.characters.isEmpty {
                        entityCarousel(
                            title: "Characters",
                            systemImage: "person.fill",
                            accent: .pink,
                            items: results.characters.map {
                                EntityCardItem(
                                    id: $0.id,
                                    title: $0.name,
                                    subtitle: $0.work?.name ?? countLabel(albums: $0.albumCount, characters: nil)
                                )
                            }
                        ) { id in
                            CharacterDetailView(env: env, characterId: id)
                        }
                    }
                    if !results.works.isEmpty {
                        entityCarousel(
                            title: "Works",
                            systemImage: "books.vertical.fill",
                            accent: .indigo,
                            items: results.works.map {
                                EntityCardItem(
                                    id: $0.id,
                                    title: $0.name,
                                    subtitle: countLabel(albums: $0.albumCount, characters: $0.characterCount)
                                )
                            }
                        ) { id in
                            WorkDetailView(env: env, workId: id)
                        }
                    }
                }
            }
            .padding(.vertical, 12)
        }
    }

    // MARK: - Carousels

    private func authorCarousel(title: String, authors: [AuthorSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title, systemImage: "person.2.fill")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(authors) { author in
                        NavigationLink {
                            AuthorDetailView(env: env, authorId: author.id)
                        } label: {
                            VStack(spacing: 8) {
                                RemoteImageView(
                                    url: env.api.absoluteURL(for: author.avatarUrl),
                                    kind: .avatar,
                                    maxPointSize: 72
                                )
                                .frame(width: 72, height: 72)
                                .clipShape(Circle())

                                Text(author.name)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 80)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func galleryCarousel(albums: [AlbumCard]) -> some View {
        let cardWidth: CGFloat = 132
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Galleries", systemImage: "rectangle.stack.fill")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(albums) { album in
                        NavigationLink {
                            AlbumDetailView(env: env, albumId: album.id)
                        } label: {
                            AlbumCoverTile(
                                coverURL: env.api.absoluteURL(for: album.coverThumbUrl),
                                title: album.title,
                                subtitle: album.author?.name,
                                cardWidth: cardWidth,
                                cornerRadius: 16,
                                showOverlayText: false
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func entityCarousel<Destination: View>(
        title: String,
        systemImage: String,
        accent: Color,
        items: [EntityCardItem],
        @ViewBuilder destination: @escaping (Int) -> Destination
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title, systemImage: systemImage)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { item in
                        NavigationLink {
                            destination(item.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: systemImage)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .background(accent.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    if let subtitle = item.subtitle, !subtitle.isEmpty {
                                        Text(subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(12)
                            .frame(width: 200, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color(.secondarySystemGroupedBackground))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.title3.bold())
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 16)
    }

    private func countLabel(albums: Int?, characters: Int?) -> String? {
        var parts: [String] = []
        if let albums { parts.append("\(albums) albums") }
        if let characters { parts.append("\(characters) characters") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - Data

    private func loadBrowse() async {
        do {
            if env.connection.state.baseURL == nil {
                await env.connection.probeNow(reason: "search-browse")
            }
            async let authors = env.api.authors()
            async let works = env.api.works()
            async let characters = env.api.characters()
            browseAuthors = Array(try await authors.prefix(24))
            browseWorks = Array(try await works.prefix(24))
            browseCharacters = Array(try await characters.prefix(24))
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            // Keep empty browse strips; search still works when connected.
        }
    }

    private func scheduleSearch(_ raw: String) {
        searchTask?.cancel()
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 1 else {
            results = nil
            errorMessage = nil
            isSearching = false
            return
        }

        searchTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await performSearch(q)
        }
    }

    private func performSearch(_ q: String) async {
        isSearching = true
        errorMessage = nil
        defer {
            if !Task.isCancelled {
                isSearching = false
            }
        }
        do {
            if env.connection.state.baseURL == nil {
                await env.connection.probeNow(reason: "search")
                guard !Task.isCancelled else { return }
            }
            let response = try await env.api.search(query: q)
            guard !Task.isCancelled else { return }
            // Drop stale responses if the user kept typing.
            let current = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard current == q else { return }
            results = response
            errorMessage = nil
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            let current = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard current == q else { return }
            errorMessage = error.localizedDescription
            results = nil
        }
    }
}

private struct EntityCardItem: Identifiable {
    let id: Int
    let title: String
    let subtitle: String?
}
