import Foundation

// MARK: - Shared

struct LibraryCounts: Codable, Hashable, Sendable {
    var authors: Int
    var albums: Int
    var media: Int
    var works: Int
    var characters: Int
}

struct HealthResponse: Codable, Hashable, Sendable {
    var status: String
    var version: String
    var counts: LibraryCounts
}

struct HomeStats: Codable, Hashable, Sendable {
    var authors: Int
    var albums: Int
    var media: Int
    var works: Int
    var characters: Int
    var favoriteAlbums: Int
    var favoriteMedia: Int
}

struct HomeResponse: Codable, Hashable, Sendable {
    var stats: HomeStats
    var recentAlbums: [AlbumCard]
    var favoriteAlbums: [AlbumCard]
    var authors: [AuthorSummary]
}

// MARK: - Authors

struct AuthorSource: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var platform: String
    var handle: String
    var url: String?
    var avatarUrl: String?
    var isAvatarSource: Bool?
    var syncEnabled: Bool?
    var lastSyncedAt: String?
}

struct AuthorRef: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var avatarUrl: String?
}

struct AuthorSummary: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var bio: String?
    var avatarUrl: String?
    var albumCount: Int?
    var mediaCount: Int?
    var latestReleaseDate: String?
    var sources: [AuthorSource]?
}

struct AuthorDetail: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var bio: String?
    var avatarUrl: String?
    var albumCount: Int?
    var mediaCount: Int?
    var latestReleaseDate: String?
    var sources: [AuthorSource]?
    var albums: [AlbumCard]
}

// MARK: - Works / Characters

struct WorkRef: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var altNames: String?
}

struct WorkSummary: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var altNames: String?
    var characterCount: Int?
    var albumCount: Int?
}

struct WorkDetail: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var altNames: String?
    var characterCount: Int?
    var albumCount: Int?
    var characters: [CharacterSummary]?
    var albums: [AlbumCard]?
}

struct CharacterSummary: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var altNames: String?
    var work: WorkRef?
    var albumCount: Int?
}

struct CharacterDetail: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var altNames: String?
    var work: WorkRef?
    var albumCount: Int?
    var albums: [AlbumCard]?
}

// MARK: - Albums / Media

struct AlbumCard: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var authorId: Int?
    var folderName: String?
    var title: String
    var releaseDate: String?
    var coverMediaId: Int?
    var coverThumbUrl: String?
    var mediaCount: Int?
    var hasVideo: Bool?
    var sourcePlatform: String?
    var sourcePostId: String?
    var sourceUrl: String?
    var isFavorite: Bool?
    var viewCount: Int?
    var lastViewedAt: String?
    var author: AuthorRef?
    var characters: [CharacterSummary]?
}

struct MediaItem: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var filename: String?
    var kind: String?
    var mimeType: String?
    var width: Int?
    var height: Int?
    var durationSec: Double?
    var sizeBytes: Int64?
    var sortOrder: Int?
    var isFavorite: Bool?
    var thumbUrl: String?
    var fileUrl: String?

    var isVideo: Bool {
        if let kind, kind.lowercased() == "video" { return true }
        if let mimeType, mimeType.lowercased().hasPrefix("video/") { return true }
        return false
    }
}

struct AlbumDetail: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var authorId: Int?
    var folderName: String?
    var title: String
    var releaseDate: String?
    var coverMediaId: Int?
    var coverThumbUrl: String?
    var mediaCount: Int?
    var hasVideo: Bool?
    var sourcePlatform: String?
    var sourcePostId: String?
    var sourceUrl: String?
    var isFavorite: Bool?
    var viewCount: Int?
    var lastViewedAt: String?
    var author: AuthorRef?
    var characters: [CharacterSummary]?
    var mediaItems: [MediaItem]
}

struct FeedResponse: Codable, Hashable, Sendable {
    var seed: Int
    var items: [AlbumDetail]
    var nextOffset: Int?
    var hasMore: Bool?
}

struct AlbumViewResponse: Codable, Hashable, Sendable {
    var albumId: Int
    var viewCount: Int
    var lastViewedAt: String?
}

struct AlbumFavoriteResponse: Codable, Hashable, Sendable {
    var albumId: Int
    var isFavorite: Bool
}

struct MediaFavoriteResponse: Codable, Hashable, Sendable {
    var mediaId: Int
    var isFavorite: Bool
}

struct FavoriteToggleRequest: Codable, Hashable, Sendable {
    var isFavorite: Bool?
}

struct SearchResponse: Codable, Hashable, Sendable {
    var query: String
    var authors: [AuthorSummary]
    var albums: [AlbumCard]
    var characters: [CharacterSummary]
    var works: [WorkSummary]
}

// MARK: - URL helpers

enum RelativeURLResolver {
    /// Resolves a relative API path (e.g. `/api/media/1/thumb`) against a server base URL.
    static func resolve(_ relativeOrAbsolute: String?, against baseURL: URL) -> URL? {
        guard let relativeOrAbsolute, !relativeOrAbsolute.isEmpty else { return nil }
        if let absolute = URL(string: relativeOrAbsolute), absolute.scheme != nil {
            return absolute
        }
        let path = relativeOrAbsolute.hasPrefix("/") ? relativeOrAbsolute : "/" + relativeOrAbsolute
        return URL(string: path, relativeTo: baseURL)?.absoluteURL
    }
}
