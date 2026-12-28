import SwiftUI

private enum SearchScope: String, CaseIterable {
    case all = "All"
    case albums = "Albums"
    case artists = "Artists"
    case works = "Works"
    case characters = "Characters"

    func count(in data: SearchResponse) -> Int {
        switch self {
        case .all: return data.albums.count + data.authors.count + data.works.count + data.characters.count
        case .albums: return data.albums.count
        case .artists: return data.authors.count
        case .works: return data.works.count
        case .characters: return data.characters.count
        }
    }
}

struct SearchView: View {
    @ObservedObject var env: AppEnvironment
    @State private var query = ""
    @State private var albumFilter: AlbumFilterOption = .all
    @State private var scope: SearchScope = .all
    @State private var albumPages = AlbumPages()
    @State private var searchYears: [Int]?
    @State private var browse: SearchResponse?
    @State private var results: SearchResponse?
    @State private var errorMessage: String?
    @State private var retry = 0

    private struct Request: Hashable {
        let term: String
        let retry: Int
        let offline: Bool
        let scoped: Bool
    }

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let scoped = scope == .albums && term.isEmpty
            ? env.api.supports("albums_catalog")
            : scope != .all && !term.isEmpty && env.api.supports("scoped_search")
        let snapshot = term.isEmpty ? browse : (results?.query == term ? results : nil)
        let data = snapshot.map { snapshot in
            var visible = snapshot
            visible.albums = env.admin.remainingAlbums(snapshot.albums)
            return visible
        }
        VStack(spacing: 0) {
            SearchFilters(selection: $scope)
            if scoped {
                if env.connection.state.isConfirmedOffline {
                    EmptyStateView(title: "You’re offline", message: "Search will resume when you reconnect.", systemImage: "wifi.slash")
                } else {
                    scopedResults(term).id(env.admin.lastReloadRevision)
                }
            } else if let data {
                if scope.count(in: data) > 0 {
                    SearchContent(env: env, data: data, scope: $scope, albumFilter: albumFilter)
                        .id(scope)
                        .refreshable { await load(term, refresh: true) }
                } else {
                    ContentUnavailableView {
                        Label(term.isEmpty ? "Nothing here yet" : "No results for “\(term)”", systemImage: "magnifyingglass")
                    } description: {
                        Text(term.isEmpty ? "Try another category or enter a search." : "Try another name or a shorter search.")
                    } actions: {
                        if scope != .all && SearchScope.all.count(in: data) > 0 {
                            Button("Show all categories") { scope = .all }
                        }
                    }
                }
            } else if env.connection.state.isConfirmedOffline {
                EmptyStateView(title: "You’re offline", message: "Search will resume when you reconnect.", systemImage: "wifi.slash")
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Couldn’t load search", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") { retry += 1 }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Search")
        .toolbar {
            ConnectionToolbar(connection: env.connection)
            if scope == .albums && scoped {
                AlbumFilterToolbar(filter: $albumFilter, albums: albumPages.items,
                                   facetYears: term.isEmpty ? albumPages.years : searchYears)
            } else if scope == .albums, let data, !data.albums.isEmpty {
                AlbumFilterToolbar(filter: $albumFilter, albums: data.albums)
            }
        }
        .searchable(text: $query)
        .autocorrectionDisabled()
        .onChange(of: env.admin.lastReloadRevision) {
            browse = nil
            results = nil
            albumPages = AlbumPages()
            searchYears = nil
            retry += 1
        }
        .task(id: Request(term: term, retry: retry, offline: env.connection.state.isConfirmedOffline, scoped: scoped)) {
            guard !scoped else { return }
            if data == nil && !env.connection.state.isConfirmedOffline { await load(term) }
        }
    }

    @ViewBuilder
    private func scopedResults(_ term: String) -> some View {
        switch scope {
        case .albums:
            GeometryReader { geo in
                ScrollView {
                    AlbumBrowserSection(env: env, albums: [], width: geo.size.width, filter: albumFilter,
                                        source: term.isEmpty ? .library : .search(term), pages: albumPages)
                        .padding(.top, 6)
                        .id(ObjectIdentifier(albumPages))
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable { albumPages = AlbumPages() }
            }
            .task(id: term.isEmpty) {
                guard !term.isEmpty, searchYears == nil, env.api.supports("albums_facets") else { return }
                // Scoped search has no facets. Offer years from the full library.
                searchYears = try? await env.api.catalog(AlbumQuery(), cursor: nil, limit: 1).facets?.years
            }
        case .artists:
            ScopedResults(env: env, scope: $scope, term: term, endpoint: "authors", field: \.authors)
        case .works:
            ScopedResults(env: env, scope: $scope, term: term, endpoint: "works", field: \.works)
        case .characters:
            ScopedResults(env: env, scope: $scope, term: term, endpoint: "characters", field: \.characters)
        case .all:
            EmptyView()
        }
    }

    private func load(_ term: String, refresh: Bool = false) async {
        errorMessage = nil
        do {
            if !term.isEmpty && !refresh { try await Task.sleep(for: .milliseconds(250)) }
            if env.connection.state.baseURL == nil {
                await env.connection.probeNow(reason: "search")
            }
            try Task.checkCancellation()
            if term.isEmpty {
                async let artists = env.api.authors()
                async let works = env.api.works()
                async let characters = env.api.characters()
                async let albums = browseAlbums(refresh: refresh)
                let response = try await SearchResponse(
                    query: "", authors: artists, albums: albums, characters: characters, works: works
                )
                try Task.checkCancellation()
                browse = response
            } else {
                var response = try await env.api.search(query: term, limit: 100)
                try Task.checkCancellation()
                guard term == query.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                response.query = term
                results = response
            }
        } catch {
            if !TaskCancellation.isCancellation(error) {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func browseAlbums(refresh: Bool) async -> [AlbumCard] {
        if !refresh, !env.homeRandomAlbums.isEmpty { return env.homeRandomAlbums.shuffled() }
        guard let home = try? await env.api.home(
            recentLimit: 20, favoritesLimit: 1, recentlyViewedLimit: 1, randomLimit: 20
        ) else { return env.homeRandomAlbums }
        return home.randomAlbums.isEmpty ? home.recentAlbums : home.randomAlbums
    }
}

private struct SearchFilters: View {
    @Binding var selection: SearchScope

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(SearchScope.allCases, id: \.self) { scope in
                        let active = scope == selection
                        Button {
                            selection = scope
                        } label: {
                            Text(scope.rawValue)
                                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                .foregroundStyle(active ? Color(.systemBackground) : Color.primary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(active ? Color.primary : Color(.secondarySystemGroupedBackground), in: Capsule())
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .id(scope)
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: selection) { _, value in
                withAnimation(.easeOut(duration: 0.18)) { reader.scrollTo(value, anchor: .center) }
            }
        }
        .padding(.bottom, 6)
    }
}

private struct ScopedResults<Item: Identifiable & Decodable & Sendable>: View where Item.ID == Int {
    @ObservedObject var env: AppEnvironment
    @Binding var scope: SearchScope
    let term: String
    let endpoint: String
    let field: WritableKeyPath<SearchResponse, [Item]>
    @State private var pages = CursorList<Item, String>()

    var body: some View {
        Group {
            if pages.query != term || (pages.loading && pages.items.isEmpty) {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if pages.items.isEmpty && pages.error != nil {
                Button("Try Again") { Task { await load(refresh: true) } }
                    .buttonStyle(.glass)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if pages.items.isEmpty {
                ContentUnavailableView.search(text: term)
            } else {
                SearchContent(env: env, data: response, scope: $scope, albumFilter: .all,
                              footer: PageFooter(next: pages.next, error: pages.error) {
                                  await load(more: pages.next != nil, refresh: true)
                              })
                    .id(term)
                    .refreshable { await load(refresh: true) }
            }
        }
        .task(id: term) { await load() }
    }

    private var response: SearchResponse {
        var data = SearchResponse(query: term, authors: [], albums: [], characters: [], works: [])
        data[keyPath: field] = pages.items
        return data
    }

    private func load(more: Bool = false, refresh: Bool = false) async {
        await pages.load(term, more: more, refresh: refresh) { cursor in
            if !refresh && !more { try await Task.sleep(for: .milliseconds(250)) }
            return try await env.api.scopedSearch(scope: endpoint, term: term, cursor: cursor)
        }
    }
}

private struct SearchContent: View {
    @ObservedObject var env: AppEnvironment
    let data: SearchResponse
    @Binding var scope: SearchScope
    let albumFilter: AlbumFilterOption
    var footer: PageFooter? = nil

    private var exploring: Bool { data.query.isEmpty && scope == .all }

    var body: some View {
        let artwork = SearchArtwork(albums: data.albums + env.homeRandomAlbums)
        GeometryReader { geo in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if exploring && !data.albums.isEmpty {
                        SearchMosaic(env: env, albums: Array(data.albums.prefix(3)), width: geo.size.width)
                    }
                    if includes(.artists) {
                        section(.artists) {
                            artists
                        }
                    }
                    if scope == .albums {
                        AlbumBrowserSection(env: env, albums: data.albums, width: geo.size.width, filter: albumFilter)
                    } else if !exploring && includes(.albums) {
                        section(.albums) {
                            let limit = max(2, Int(geo.size.width / 180)) * 2
                            AlbumGrid(env: env, albums: visible(data.albums, limit: limit), width: geo.size.width)
                        }
                    }
                    if includes(.works) {
                        section(.works) {
                            let count = max(2, Int(geo.size.width / 190))
                            let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(visible(data.works, limit: count * 2)) { work in
                                    NavigationLink {
                                        WorkDetailView(env: env, workId: work.id, summary: work)
                                    } label: {
                                        SearchWorkCard(work: work, cover: env.api.absoluteURL(for: work.previewThumbUrls?.first ?? artwork.works[work.id]))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 12)
                        }
                    }
                    if includes(.characters) {
                        section(.characters) {
                            characters(artwork)
                        }
                    }
                    footer
                }
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func includes(_ section: SearchScope) -> Bool {
        (scope == .all || scope == section) && section.count(in: data) > 0
    }

    private func visible<Item>(_ items: [Item], limit: Int) -> [Item] {
        scope == .all && items.count < SearchScope.all.count(in: data) ? Array(items.prefix(limit)) : items
    }

    private func section<Content: View>(
        _ category: SearchScope, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let heading = HStack(spacing: 8) {
                Text(category.rawValue)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text(category.count(in: data).formatted() + (footer?.next != nil ? "+" : ""))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: Capsule())
                if scope == .all {
                    Image(systemName: "chevron.forward")
                        .font(.subheadline.bold())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .contentShape(Rectangle())

            if scope == .all {
                Button { scope = category } label: { heading }
                    .buttonStyle(.plain)
            } else {
                heading
            }

            content()
        }
    }

    @ViewBuilder private var artists: some View {
        if scope == .all {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(data.authors) { artist in
                        NavigationLink {
                            AuthorDetailView(env: env, authorId: artist.id, summary: artist)
                        } label: {
                            VStack(spacing: 7) {
                                avatar(artist, size: 66)
                                Text(artist.name)
                                    .font(.caption.weight(.medium))
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                            }
                            .frame(width: 82)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }
        } else {
            LazyVStack(spacing: 8) {
                ForEach(data.authors) { artist in
                    NavigationLink {
                        AuthorDetailView(env: env, authorId: artist.id, summary: artist)
                    } label: {
                        resultRow(name: artist.name) {
                            avatar(artist, size: 52)
                        } subtitle: {
                            ArtistCounts(albums: artist.albumCount, media: artist.mediaCount)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func avatar(_ artist: AuthorSummary, size: CGFloat) -> some View {
        ArtistAvatar(id: artist.id, name: artist.name, url: env.api.absoluteURL(for: artist.avatarUrl), size: size)
    }

    private func characters(_ artwork: SearchArtwork) -> some View {
        LazyVStack(spacing: 8) {
            ForEach(visible(data.characters, limit: 4)) { character in
                NavigationLink {
                    CharacterDetailView(env: env, characterId: character.id, summary: character)
                } label: {
                    resultRow(name: character.name) {
                        CharacterPortrait(
                            id: character.id, name: character.name,
                            url: env.api.absoluteURL(for: character.previewThumbUrls?.first ?? artwork.characters[character.id]), size: 52
                        )
                    } subtitle: {
                        if let work = character.work {
                            Text(work.name).lineLimit(1)
                        } else if let count = character.albumCount {
                            Label(count.formatted(), systemImage: "rectangle.stack.fill")
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
    }

    private func resultRow<Portrait: View, Subtitle: View>(
        name: String, @ViewBuilder portrait: () -> Portrait, @ViewBuilder subtitle: () -> Subtitle
    ) -> some View {
        HStack(spacing: 12) {
            portrait()
            VStack(alignment: .leading, spacing: 5) {
                Text(name)
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                subtitle().font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
    }
}
