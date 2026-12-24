import SwiftUI

struct SearchView: View {
    @ObservedObject var env: AppEnvironment
    @State private var query = ""
    @State private var results: SearchResponse?
    @State private var isSearching = false
    @State private var errorMessage: String?

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Group {
            if trimmedQuery.isEmpty {
                ContentUnavailableView("Search", systemImage: "magnifyingglass")
            } else if let results {
                List {
                    categorizedResults(results)
                }
                .listStyle(.insetGrouped)
            } else if isSearching {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("Search", systemImage: "magnifyingglass")
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Galleries, authors, characters…")
        .onChange(of: query) { _, newValue in
            Task { await search(newValue) }
        }
    }

    @ViewBuilder
    private func categorizedResults(_ results: SearchResponse) -> some View {
        if !results.albums.isEmpty {
            Section("Galleries") {
                ForEach(results.albums) { album in
                    NavigationLink {
                        AlbumDetailView(env: env, albumId: album.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(album.title)
                            if let name = album.author?.name {
                                Text(name).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        if !results.authors.isEmpty {
            Section("Authors") {
                ForEach(results.authors) { author in
                    NavigationLink {
                        AuthorDetailView(env: env, authorId: author.id)
                    } label: {
                        Text(author.name)
                    }
                }
            }
        }
        if !results.characters.isEmpty {
            Section("Characters") {
                ForEach(results.characters) { character in
                    NavigationLink {
                        CharacterDetailView(env: env, characterId: character.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(character.name)
                            if let work = character.work?.name {
                                Text(work).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        if !results.works.isEmpty {
            Section("Works") {
                ForEach(results.works) { work in
                    NavigationLink {
                        WorkDetailView(env: env, workId: work.id)
                    } label: {
                        Text(work.name)
                    }
                }
            }
        }
        if results.albums.isEmpty && results.authors.isEmpty && results.characters.isEmpty && results.works.isEmpty {
            ContentUnavailableView("No Results", systemImage: "magnifyingglass")
                .listRowBackground(Color.clear)
        }
    }

    private func search(_ raw: String) async {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 1 else {
            results = nil
            return
        }
        isSearching = true
        defer { isSearching = false }
        do {
            if env.connection.state.baseURL == nil {
                await env.connection.probeNow(reason: "search")
            }
            results = try await env.api.search(query: q)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
