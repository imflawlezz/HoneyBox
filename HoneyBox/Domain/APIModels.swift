import Foundation
import UniformTypeIdentifiers

// MARK: - Shared

nonisolated struct LibraryCounts: Codable, Hashable, Sendable {
    var authors: Int
    var albums: Int
    var media: Int
    var works: Int
    var characters: Int
}

nonisolated struct HealthResponse: Codable, Hashable, Sendable {
    var status: String
    var version: String
    var counts: LibraryCounts
    var libraryId: UUID?
    var capabilities: [String]?
}

nonisolated struct HomeStats: Codable, Hashable, Sendable {
    var authors: Int
    var albums: Int
    var media: Int
    var works: Int
    var characters: Int
    var favoriteAlbums: Int
    var favoriteMedia: Int
}

nonisolated struct HomeResponse: Decodable, Hashable, Sendable {
    var stats: HomeStats
    var recentAlbums: [AlbumCard]
    var favoriteAlbums: [AlbumCard]
    /// Albums with `last_viewed_at`, newest first. Empty when none / older servers omit the key.
    var recentlyViewedAlbums: [AlbumCard]
    /// Random album sample from `/api/home`. Empty when older servers omit the key.
    var randomAlbums: [AlbumCard]
    var authors: [AuthorSummary]

    init(
        stats: HomeStats,
        recentAlbums: [AlbumCard] = [],
        favoriteAlbums: [AlbumCard] = [],
        recentlyViewedAlbums: [AlbumCard] = [],
        randomAlbums: [AlbumCard] = [],
        authors: [AuthorSummary] = []
    ) {
        self.stats = stats
        self.recentAlbums = recentAlbums
        self.favoriteAlbums = favoriteAlbums
        self.recentlyViewedAlbums = recentlyViewedAlbums
        self.randomAlbums = randomAlbums
        self.authors = authors
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stats = try container.decode(HomeStats.self, forKey: .stats)
        recentAlbums = try container.decodeIfPresent([AlbumCard].self, forKey: .recentAlbums) ?? []
        favoriteAlbums = try container.decodeIfPresent([AlbumCard].self, forKey: .favoriteAlbums) ?? []
        recentlyViewedAlbums = try container.decodeIfPresent([AlbumCard].self, forKey: .recentlyViewedAlbums) ?? []
        randomAlbums = try container.decodeIfPresent([AlbumCard].self, forKey: .randomAlbums) ?? []
        authors = try container.decodeIfPresent([AuthorSummary].self, forKey: .authors) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case stats
        case recentAlbums
        case favoriteAlbums
        case recentlyViewedAlbums
        case randomAlbums
        case authors
    }
}

// MARK: - Authors

nonisolated struct AuthorSource: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var platform: String
    var handle: String
    var url: String?
    var avatarUrl: String?
    var isAvatarSource: Bool?
    var syncEnabled: Bool?
    var lastSyncedAt: String?
}

nonisolated struct AuthorRef: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var avatarUrl: String?
}

nonisolated struct AuthorSummary: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var bio: String?
    var avatarUrl: String?
    var albumCount: Int?
    var mediaCount: Int?
    var latestReleaseDate: String?
    var sources: [AuthorSource]?
    var previewThumbUrls: [String]?
}

nonisolated struct AuthorDetail: Codable, Hashable, Identifiable, Sendable {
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
    var previewThumbUrls: [String]?
}

// MARK: - Works / Characters

nonisolated struct WorkRef: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var altNames: String?
}

nonisolated struct WorkSummary: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var altNames: String?
    var characterCount: Int?
    var albumCount: Int?
    var previewThumbUrls: [String]?
}

nonisolated struct WorkDetail: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var altNames: String?
    var characterCount: Int?
    var albumCount: Int?
    var characters: [CharacterSummary]?
    var albums: [AlbumCard]?
    var previewThumbUrls: [String]?
}

nonisolated struct CharacterSummary: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var altNames: String?
    var work: WorkRef?
    var albumCount: Int?
    var previewThumbUrls: [String]?
}

nonisolated struct CharacterDetail: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var slug: String
    var name: String
    var altNames: String?
    var work: WorkRef?
    var albumCount: Int?
    var albums: [AlbumCard]?
    var previewThumbUrls: [String]?
}

// MARK: - Albums / Media

nonisolated struct AlbumCard: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var authorId: Int?
    var folderName: String?
    var title: String
    var releaseDate: String?
    var coverMediaId: Int?
    var coverThumbUrl: String?
    var mediaCount: Int?
    var hasVideo: Bool?
    var hasAnimatedImages: Bool?
    var hasMotion: Bool?
    var sourcePlatform: String?
    var sourcePostId: String?
    var sourceUrl: String?
    var isFavorite: Bool?
    var viewCount: Int?
    var lastViewedAt: String?
    var author: AuthorRef?
    var characters: [CharacterSummary]?
}

extension AlbumCard {
    var motionStatus: Bool? {
        if hasVideo == true || hasAnimatedImages == true { return true }
        return hasMotion ?? (hasVideo == false ? hasAnimatedImages : nil)
    }
}

nonisolated struct MediaItem: Codable, Hashable, Identifiable, Sendable {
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
    var isAnimated: Bool?
    var contentVersion: String?
    var displayUrl: String?
    var displayWidth: Int?
    var displayHeight: Int?
    var displaySizeBytes: Int?

    // Keep prefetch and rendering on exactly the same resource and cache key.
    var originalPath: String? { versioned(fileUrl) }
    var thumbnailPath: String? { versioned(thumbUrl) }
    var feedPath: String? {
        guard !isVideo, isAnimated != true, let displayUrl, !displayUrl.isEmpty else { return originalPath }
        return versioned(displayUrl)
    }

    private func versioned(_ path: String?) -> String? {
        guard let path, let contentVersion, !contentVersion.isEmpty,
              var parts = URLComponents(string: path), parts.host == nil,
              parts.path.hasPrefix("/api/media/"),
              parts.queryItems?.contains(where: { $0.name == "v" }) != true else { return path }
        parts.queryItems = (parts.queryItems ?? []) + [URLQueryItem(name: "v", value: contentVersion)]
        return parts.string ?? path
    }

    var isVideo: Bool {
        let mime = mimeType?.lowercased() ?? ""
        if kind?.lowercased() == "video" || mime.hasPrefix("video/") || mime.contains("mpegurl") { return true }
        if mime.hasPrefix("image/") { return false }
        // Older libraries can return a generic MIME type and an extensionless stream URL.
        for path in [filename, fileUrl].compactMap({ $0 }) {
            let ext = (URL(string: path)?.pathExtension ?? (path as NSString).pathExtension).lowercased()
            guard !ext.isEmpty else { continue }
            if ["m4v", "mp4", "mov", "mkv", "avi", "webm", "3gp", "m3u8"].contains(ext) { return true }
            if let type = UTType(filenameExtension: ext) {
                if type.conforms(to: .movie) { return true }
                if type.conforms(to: .image) { return false }
            }
        }
        return false
    }
}

nonisolated struct AlbumDetail: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var authorId: Int?
    var folderName: String?
    var title: String
    var releaseDate: String?
    var coverMediaId: Int?
    var coverThumbUrl: String?
    var mediaCount: Int?
    var hasVideo: Bool?
    var hasAnimatedImages: Bool?
    var hasMotion: Bool?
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

nonisolated struct FeedResponse: Codable, Hashable, Sendable {
    var seed: Int
    var items: [AlbumDetail]
    var nextOffset: Int?
    var hasMore: Bool?
    var nextCursor: String?
}

nonisolated struct CatalogFacets: Decodable, Sendable {
    let years: [Int]
}

nonisolated struct CursorPage<Item: Decodable & Sendable>: Decodable, Sendable {
    var items: [Item]
    let nextCursor: String?
    let hasMore: Bool
    let facets: CatalogFacets?
}

nonisolated struct AlbumBatch: Decodable, Sendable {
    let items: [AlbumDetail]
    let missingIds: [Int]
}

nonisolated struct AlbumViewResponse: Codable, Hashable, Sendable {
    var albumId: Int
    var viewCount: Int
    var lastViewedAt: String?
}

nonisolated struct AlbumFavoriteResponse: Codable, Hashable, Sendable {
    var albumId: Int
    var isFavorite: Bool
}

nonisolated struct MediaFavoriteResponse: Codable, Hashable, Sendable {
    var mediaId: Int
    var isFavorite: Bool
}

nonisolated struct FavoriteToggleRequest: Codable, Hashable, Sendable {
    var isFavorite: Bool?
}

nonisolated struct SearchResponse: Codable, Hashable, Sendable {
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
