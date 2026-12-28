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

struct AlbumFilterOption: Equatable {
    enum Media: String { case any, photos, animated }
    enum Views: String { case any, unseen, watched, frequent }

    var favoritesOnly = false
    var media: Media = .any
    var views: Views = .any
    var year: String?

    static let all = Self()
    static let favorites = Self(favoritesOnly: true)

    func matches(_ album: AlbumCard, motion: AlbumMotionIndex? = nil) -> Bool {
        guard matchesMetadata(album) else { return false }
        guard media != .any else { return true }
        let animated = album.motionStatus ?? motion?[AlbumMotionKey(album)]
        return album.mediaCount != 0 && animated == (media == .animated)
    }

    func candidates(in albums: [AlbumCard]) -> [AlbumMotionKey] {
        guard media != .any else { return [] }
        return albums.compactMap {
            $0.motionStatus == nil && $0.mediaCount != 0 && matchesMetadata($0) ? AlbumMotionKey($0) : nil
        }
    }

    private func matchesMetadata(_ album: AlbumCard) -> Bool {
        if favoritesOnly && album.isFavorite != true { return false }
        if let year, album.releaseDate?.hasPrefix(year) != true { return false }
        let count = album.viewCount ?? (album.lastViewedAt == nil ? 0 : 1)
        switch views {
        case .any: return true
        case .unseen: return count == 0
        case .watched: return count > 0
        case .frequent: return count >= 5
        }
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
        filter: AlbumFilterOption,
        motion: AlbumMotionIndex? = nil
    ) -> [AlbumCard] {
        let filtered = filter == .all ? albums : albums.filter { filter.matches($0, motion: motion) }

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
