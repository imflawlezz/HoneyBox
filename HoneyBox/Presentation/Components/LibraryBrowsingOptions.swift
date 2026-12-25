import Foundation

enum AlbumSortOption: String, CaseIterable, Identifiable {
    case newest
    case oldest
    case title
    case mostViewed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest: return "Newest"
        case .oldest: return "Oldest"
        case .title: return "Title"
        case .mostViewed: return "Most Viewed"
        }
    }

    var systemImage: String {
        switch self {
        case .newest: return "arrow.down"
        case .oldest: return "arrow.up"
        case .title: return "text.alignleft"
        case .mostViewed: return "eye"
        }
    }
}

enum AlbumFilterOption: String, CaseIterable, Identifiable {
    case all
    case favorites

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .favorites: return "Favorites"
        }
    }

    var systemImage: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .favorites: return "heart.fill"
        }
    }

    var filterIcon: String {
        self == .favorites ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease"
    }
}

enum AuthorSortOption: String, CaseIterable, Identifiable {
    case name
    case albums
    case media

    var id: String { rawValue }

    var title: String {
        switch self {
        case .name: return "Name"
        case .albums: return "Albums"
        case .media: return "Media"
        }
    }

    var systemImage: String {
        switch self {
        case .name: return "person"
        case .albums: return "rectangle.stack"
        case .media: return "photo.stack"
        }
    }
}

enum LibraryBrowsing {
    static func sortedAlbums(
        _ albums: [AlbumCard],
        sort: AlbumSortOption,
        filter: AlbumFilterOption
    ) -> [AlbumCard] {
        let filtered: [AlbumCard]
        switch filter {
        case .all:
            filtered = albums
        case .favorites:
            filtered = albums.filter { $0.isFavorite == true }
        }

        return filtered.sorted { lhs, rhs in
            switch sort {
            case .newest:
                return (lhs.releaseDate ?? "") > (rhs.releaseDate ?? "")
            case .oldest:
                return (lhs.releaseDate ?? "") < (rhs.releaseDate ?? "")
            case .title:
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            case .mostViewed:
                return (lhs.viewCount ?? 0) > (rhs.viewCount ?? 0)
            }
        }
    }

    static func sortedAuthors(
        _ authors: [AuthorSummary],
        sort: AuthorSortOption
    ) -> [AuthorSummary] {
        authors.sorted { lhs, rhs in
            switch sort {
            case .name:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .albums:
                return (lhs.albumCount ?? 0) > (rhs.albumCount ?? 0)
            case .media:
                return (lhs.mediaCount ?? 0) > (rhs.mediaCount ?? 0)
            }
        }
    }
}
