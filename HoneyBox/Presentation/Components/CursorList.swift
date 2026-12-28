import SwiftUI

/// A cursor belongs to one query. Ignore late responses after a filter change or refresh.
@MainActor @Observable
final class CursorList<Item: Identifiable & Decodable & Sendable, Query: Equatable> where Item.ID == Int {
    private(set) var items: [Item] = []
    private(set) var years: [Int]?
    private(set) var next: String?
    private(set) var error: String?
    private(set) var query: Query?
    private var seen = Set<Int>()
    private var loaded = false
    private var request: UUID?
    var loading: Bool { request != nil }

    func load(_ target: Query, more: Bool = false, refresh: Bool = false,
              fetch: (String?) async throws -> CursorPage<Item>) async {
        if more {
            guard query == target, next != nil, !loading else { return }
        } else if query != target {
            query = target
            items.removeAll()
            seen.removeAll()
            years = nil
            next = nil
            loaded = false
        } else if loaded && !refresh { return }

        let id = UUID()
        let cursor = more ? next : nil
        request = id
        error = nil
        defer { if request == id { request = nil } }
        do {
            let page = try await fetch(cursor)
            try Task.checkCancellation()
            guard request == id else { return }
            if !more {
                seen.removeAll()
                items.removeAll()
                years = page.facets?.years
            }
            items.append(contentsOf: page.items.filter { seen.insert($0.id).inserted })
            next = page.hasMore && page.nextCursor != cursor ? page.nextCursor : nil
            loaded = true
        } catch {
            if request == id && !TaskCancellation.isCancellation(error) {
                self.error = error.localizedDescription
            }
        }
    }
}

typealias AlbumPages = CursorList<AlbumCard, AlbumQuery>

struct PageFooter: View {
    let next: String?
    let error: String?
    let load: () async -> Void
    @State private var visible = false

    var body: some View {
        if error != nil {
            Button("Retry", systemImage: "arrow.clockwise") { Task { await load() } }
                .buttonStyle(.glass)
                .frame(maxWidth: .infinity)
        } else if let next {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 44)
                .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
                .task(id: visible ? next : nil) { if visible { await load() } }
        }
    }
}
