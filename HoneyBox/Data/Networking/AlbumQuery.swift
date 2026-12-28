import Foundation

struct AlbumQuery: Equatable {
    enum Source: Equatable {
        case library, favorites, history
        case author(Int), work(Int), character(Int)
        case search(String)
    }

    var source: Source = .library
    var filter: AlbumFilterOption = .all
    var sort: AlbumSortOption = .newest

    var isSearch: Bool {
        if case .search = source { return true }
        return false
    }

    var filters: [URLQueryItem] {
        var items: [URLQueryItem] = []
        switch source {
        case .author(let id): items.append(.init(name: "author_id", value: String(id)))
        case .work(let id): items.append(.init(name: "work_id", value: String(id)))
        case .character(let id): items.append(.init(name: "character_id", value: String(id)))
        default: break
        }
        if filter.favoritesOnly || source == .favorites { items.append(.init(name: "favorite", value: "true")) }
        if let year = filter.year { items.append(.init(name: "year", value: year)) }
        if filter.media != .any { items.append(.init(name: "media", value: filter.media.rawValue)) }
        if filter.views != .any { items.append(.init(name: "views", value: filter.views.rawValue)) }
        return items
    }

    var parameters: [URLQueryItem] {
        if case .search(let term) = source {
            return filters + [.init(name: "q", value: term)]
        }
        let order = source == .history ? "last_viewed" : (sort == .mostViewed ? "most_viewed" : sort.rawValue)
        return filters + [.init(name: "sort", value: order)]
    }
}
