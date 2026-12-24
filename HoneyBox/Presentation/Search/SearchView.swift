import SwiftUI

struct SearchView: View {
    @ObservedObject var env: AppEnvironment
    @State private var query = ""
    @State private var results: SearchResponse?
    @State private var works: [WorkSummary] = []
    @State private var characters: [CharacterSummary] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var browseMode: BrowseMode = .works

    private enum BrowseMode: String, CaseIterable, Identifiable {
        case works = "Серии"
        case characters = "Персонажи"
        var id: String { rawValue }
    }

    var body: some View {
        List {
            if let results, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchResults(results)
            } else {
                browseSection
            }
        }
        .navigationTitle("Поиск")
        .searchable(text: $query, prompt: "Авторы, альбомы, серии…")
        .onChange(of: query) { _, newValue in
            Task { await search(newValue) }
        }
        .task {
            await loadBrowse()
        }
        .refreshable {
            await loadBrowse()
            if !query.isEmpty { await search(query) }
        }
    }

    @ViewBuilder
    private var browseSection: some View {
        Section {
            Picker("Browse", selection: $browseMode) {
                ForEach(BrowseMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }

        if browseMode == .works {
            Section("Серии / работы") {
                ForEach(works) { work in
                    NavigationLink {
                        WorkDetailView(env: env, workId: work.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(work.name)
                            HStack {
                                if let c = work.characterCount { Text("\(c) перс.") }
                                if let a = work.albumCount { Text("\(a) альб.") }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } else {
            Section("Персонажи") {
                ForEach(characters) { character in
                    NavigationLink {
                        CharacterDetailView(env: env, characterId: character.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(character.name)
                            if let work = character.work?.name {
                                Text(work)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func searchResults(_ results: SearchResponse) -> some View {
        if !results.authors.isEmpty {
            Section("Авторы") {
                ForEach(results.authors) { author in
                    NavigationLink {
                        AuthorDetailView(env: env, authorId: author.id)
                    } label: {
                        Text(author.name)
                    }
                }
            }
        }
        if !results.albums.isEmpty {
            Section("Альбомы") {
                ForEach(results.albums) { album in
                    NavigationLink {
                        AlbumDetailView(env: env, albumId: album.id)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(album.title)
                            if let name = album.author?.name {
                                Text(name).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        if !results.works.isEmpty {
            Section("Серии") {
                ForEach(results.works) { work in
                    NavigationLink {
                        WorkDetailView(env: env, workId: work.id)
                    } label: {
                        Text(work.name)
                    }
                }
            }
        }
        if !results.characters.isEmpty {
            Section("Персонажи") {
                ForEach(results.characters) { character in
                    NavigationLink {
                        CharacterDetailView(env: env, characterId: character.id)
                    } label: {
                        Text(character.name)
                    }
                }
            }
        }
        if results.authors.isEmpty && results.albums.isEmpty && results.works.isEmpty && results.characters.isEmpty {
            Section {
                Text("Ничего не найдено")
                    .foregroundStyle(.secondary)
            }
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
            results = try await env.api.search(query: q)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadBrowse() async {
        do {
            if env.connection.state.baseURL == nil {
                await env.connection.probeNow(reason: "search")
            }
            async let w = env.api.works()
            async let c = env.api.characters()
            works = try await w
            characters = try await c
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
