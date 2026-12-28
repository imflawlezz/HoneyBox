import SwiftUI

struct AdminAlbumList: View {
    @ObservedObject var env: AppEnvironment
    private var store: AdminStore { env.admin }
    @Environment(\.dismiss) private var dismiss
    private let baseFilter: AdminAlbumQuery
    @State private var filter: AdminAlbumQuery
    @State private var pages = CursorList<AdminAlbum, Request>()
    @State private var showingFilters = false
    @State private var destination: AdminAlbumRoute?
    private let limit = 48

    private struct Request: Equatable {
        let filter: AdminAlbumQuery
        let revision: Int
    }

    init(env: AppEnvironment, filter: AdminAlbumQuery = AdminAlbumQuery()) {
        self.env = env
        baseFilter = filter
        _filter = State(initialValue: filter)
    }

    private var request: Request { Request(filter: filter, revision: store.lastReloadRevision) }

    var body: some View {
        let albums = store.remainingAlbums(pages.items)
        List {
            if filter != baseFilter {
                Button("Reset Filters", systemImage: "xmark.circle.fill") { filter = baseFilter }
            }
            if pages.query == request {
                ForEach(albums) { album in
                    Button {
                        let index = albums.firstIndex { $0.id == album.id } ?? 0
                        destination = AdminAlbumRoute(id: album.id, queue: filter.untagged ? filter : nil,
                                                      index: index)
                    } label: {
                        AdminEntryRow(kind: .albums, entry: AdminEntry(
                            id: album.id, name: album.label,
                            subtitle: [album.authorName, album.releaseDate].compactMap { $0 }.joined(separator: " · "),
                            thumbnail: album.coverThumbUrl, count: album.actualMediaCount
                        ))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(.isLink)
                }
                if !albums.isEmpty || pages.next != nil {
                    PageFooter(next: pages.next, error: pages.error) {
                        await load(more: pages.next != nil, refresh: true)
                    }
                    .listRowBackground(Color.clear)
                }
            }
        }
        .overlay {
            if pages.query != request || (pages.loading && albums.isEmpty) {
                ProgressView()
            } else if albums.isEmpty && pages.next == nil {
                if let error = pages.error {
                    DetailPlaceholder(offline: false, error: error) { Task { await load(refresh: true) } }
                } else {
                    ContentUnavailableView("No matching albums", systemImage: "rectangle.stack")
                        .allowsHitTesting(false)
                }
            }
        }
        .navigationTitle(filter.untagged ? "Untagged" : "Albums")
        .navigationDestination(item: $destination) { route in
            AdminAlbumDestination(env: env, route: route)
        }
        .searchable(text: $filter.q, prompt: "Search albums")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Filters", systemImage: filter == AdminAlbumQuery() ?
                       "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                    showingFilters = true
                }
            }
        }
        .sheet(isPresented: $showingFilters) {
            AdminLoad(resource: .filters) { AdminFilterSheet(initial: filter) { filter = $0 } }
        }
        .task(id: request) {
            guard env.adminEnabled else { dismiss(); return }
            await load()
        }
        .onChange(of: env.adminEnabled) { if !env.adminEnabled { dismiss() } }
        .refreshable { await load(refresh: true) }
    }

    private func load(more: Bool = false, refresh: Bool = false) async {
        let target = request
        // The admin API uses numbered pages. After a deletion the next unseen row
        // can be on the previous page. CursorList deduplicates that overlap by ID.
        let offset = more ? store.remainingAlbums(pages.items).count : 0
        await pages.load(target, more: more, refresh: refresh) { cursor in
            if !target.filter.q.isEmpty && !more && !refresh { try await Task.sleep(for: .milliseconds(260)) }
            let number = offset / limit + 1
            let result: AdminAlbumPage = try await store.api.adminRead(
                "albums", query: target.filter.parameters(page: number, limit: limit)
            )
            let next = result.page < result.pages
            let continuation = (cursor.flatMap(Int.init) ?? 0) + 1
            return CursorPage(items: result.items, nextCursor: String(continuation),
                              hasMore: next && !result.items.isEmpty, facets: nil)
        }
    }
}

private struct AdminFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AdminStore.self) private var store
    @State private var draft: AdminAlbumQuery
    let apply: (AdminAlbumQuery) -> Void

    init(initial: AdminAlbumQuery, apply: @escaping (AdminAlbumQuery) -> Void) {
        _draft = State(initialValue: initial)
        self.apply = apply
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Sort By", selection: $draft.sort) {
                        Text("Newest").tag("newest")
                        Text("Oldest").tag("oldest")
                        Text("Title").tag("title")
                        Text("Most Media").tag("media_desc")
                        Text("Least Media").tag("media_asc")
                    }
                    Toggle("Untagged Only", isOn: $draft.untagged)
                        .onChange(of: draft.untagged) {
                            if draft.untagged { draft.workId = nil; draft.characterId = nil }
                        }
                }
                Section {
                    option(.authors, id: $draft.authorId)
                    if !draft.untagged {
                        option(.works, id: $draft.workId)
                        option(.characters, id: $draft.characterId)
                    }
                }
                Button("Reset Filters") { draft = AdminAlbumQuery(q: draft.q) }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply", systemImage: "checkmark") { apply(draft); dismiss() }
                }
            }
        }
    }

    private func option(_ kind: AdminKind, id: Binding<Int?>) -> some View {
        NavigationLink {
            AdminPicker(kind: kind, selection: id.wrappedValue) { item in
                id.wrappedValue = item.id
                if kind == .characters { draft.workId = item.workId }
                if kind == .works { draft.characterId = nil }
            }
        } label: {
            LabeledContent(kind.singular, value: store.entries(kind).first { $0.id == id.wrappedValue }?.name ?? "All")
        }
    }
}

private struct AdminAlbumRoute: Hashable {
    let id: Int
    let queue: AdminAlbumQuery?
    let index: Int
}

/// Reuse the regular album screen. Refresh the queue after each assignment
/// because removing a tagged album shifts page boundaries on the server.
private struct AdminAlbumDestination: View {
    @ObservedObject var env: AppEnvironment
    let route: AdminAlbumRoute
    @Environment(\.dismiss) private var dismiss
    @State private var nextId: Int?
    @State private var advancing = false
    @State private var error: String?

    private var nextAction: (() -> Void)? {
        guard route.queue != nil else { return nil }
        return { advance() }
    }

    var body: some View {
        let id = nextId ?? route.id
        AlbumDetailView(env: env, albumId: id, administrative: true,
                        adminQueueNext: nextAction)
            .id(id)
            .disabled(advancing)
            .overlay {
                if advancing { ProgressView().padding().background(.regularMaterial, in: Circle()) }
            }
            .alert("Couldn’t load the next album", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("Back to Albums") { dismiss() }
                Button("Retry") { advance() }
            } message: { Text(error ?? "") }
    }

    private func advance() {
        guard let query = route.queue, !advancing else { return }
        advancing = true
        Task {
            defer { advancing = false }
            do {
                // Tagging removes one row. Its successor now occupies the same offset.
                let params = query.parameters(page: route.index + 1, limit: 1)
                let page: AdminAlbumPage = try await env.api.adminRead("albums", query: params)
                if let first = page.items.first { nextId = first.id }
                else { dismiss() }
            } catch { self.error = AdminStore.message(error) }
        }
    }
}
