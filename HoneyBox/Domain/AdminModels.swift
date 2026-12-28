import Foundation

nonisolated enum AdminKind: String, CaseIterable, Identifiable, Sendable {
    case albums, authors, works, characters
    var id: String { rawValue }
    var title: String { self == .authors ? "Artists" : rawValue.capitalized }
    var singular: String { String(title.dropLast()) }
    var symbol: String {
        switch self {
        case .albums: "rectangle.stack.fill"
        case .authors: "person.2.fill"
        case .works: "books.vertical.fill"
        case .characters: "person.crop.square.fill"
        }
    }
}

nonisolated struct AdminStats: Decodable, Sendable {
    let albums, authors, works, characters, media, untaggedAlbums: Int
}

// Fields shared by the admin list and the editor. The existing viewer loads the files.
nonisolated struct AdminAlbum: Decodable, Identifiable, Sendable {
    let id, authorId: Int
    let authorName, folderName, title: String
    let releaseDate, coverThumbUrl: String?
    let coverMediaId: Int?
    let actualMediaCount: Int
    let isFavorite: Bool
    let characters: [AdminTag]
    var label: String { title.isEmpty ? folderName : title }
}

nonisolated struct AdminAlbumPage: Decodable, Sendable {
    let items: [AdminAlbum]
    let total, page, pageSize, pages: Int
}

nonisolated struct AdminAlbumQuery: Hashable, Sendable {
    var authorId: Int?
    var workId: Int?
    var characterId: Int?
    var untagged = false
    var q = ""
    var sort = "newest"

    func parameters(page: Int, limit: Int) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "page", value: String(page)),
                     URLQueryItem(name: "page_size", value: String(limit)),
                     URLQueryItem(name: "sort", value: sort)]
        if !q.isEmpty { items.append(.init(name: "q", value: String(q.prefix(200)))) }
        if untagged { items.append(.init(name: "untagged", value: "true")) }
        if let authorId { items.append(.init(name: "author_id", value: String(authorId))) }
        if let workId { items.append(.init(name: "work_id", value: String(workId))) }
        if let characterId { items.append(.init(name: "character_id", value: String(characterId))) }
        return items
    }
}

nonisolated struct AdminTag: Decodable, Identifiable, Sendable {
    let id: Int
    let name: String
    let workId: Int
    let workName: String
    let authorAlbumCount, albumCount: Int?
    let altNames: String?

    var entry: AdminEntry {
        AdminEntry(id: id, name: name, subtitle: workName, altNames: altNames, workId: workId,
                   count: authorAlbumCount ?? albumCount)
    }
}

nonisolated struct AdminLink: Codable, Equatable, Sendable {
    let key = UUID()
    var id: Int?
    var platform: String
    var handle: String
    var url: String
    var syncEnabled: Bool?

    enum CodingKeys: String, CodingKey { case id, platform, handle, url, syncEnabled }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encode(platform, forKey: .platform)
        try c.encode(handle, forKey: .handle)
        try c.encode(url, forKey: .url)
    }
}

nonisolated struct AdminArtistPatch: Encodable, Sendable {
    var name: String?
    var bio: String?
    var links: [AdminLink]?
}

nonisolated struct AdminNewCharacter: Encodable, Hashable, Sendable {
    let characterName: String
    let workId: Int?
    let workName: String?
}

nonisolated struct AdminTagPatch: Encodable, Sendable {
    var name: String?
    var altNames: String?
    var workId: Int?
}

nonisolated struct AdminAlbumPatch: Encodable, Sendable {
    var title: String?
    var releaseDate: String?
    var coverMediaId: Int?
    // Omit untouched fields. An explicit null clears the date on the server.
    var clearReleaseDate = false

    enum CodingKeys: String, CodingKey { case title, releaseDate, coverMediaId }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(title, forKey: .title)
        if clearReleaseDate { try c.encodeNil(forKey: .releaseDate) }
        else { try c.encodeIfPresent(releaseDate, forKey: .releaseDate) }
        try c.encodeIfPresent(coverMediaId, forKey: .coverMediaId)
    }
}

nonisolated enum AdminChange: Sendable {
    case album(Int, AdminAlbumPatch)
    case artist(Int, AdminArtistPatch)
    case tag(AdminKind, Int, AdminTagPatch)
    case assign(Int, ids: [Int], new: [AdminNewCharacter])
    case merge(AdminKind, source: Int, target: Int)
    case delete(AdminKind, Int)
    case removeMedia([Int])

    struct Assignment: Encodable { let characterIds: [Int]; let new: [AdminNewCharacter] }
    struct Merge: Encodable { let sourceId: Int; let targetId: Int }
    struct Batch: Encodable { let ids: [Int] }

    func request(using encoder: JSONEncoder) throws -> (method: String, path: String, body: Data?) {
        switch self {
        case .album(let id, let patch):
            return ("PATCH", "albums/\(id)", try encoder.encode(patch))
        case .artist(let id, let patch):
            return ("PATCH", "authors/\(id)", try encoder.encode(patch))
        case .tag(let kind, let id, let patch):
            guard kind == .works || kind == .characters else { throw AdminError.invalid }
            return ("PATCH", "\(kind.rawValue)/\(id)", try encoder.encode(patch))
        case .assign(let id, let ids, let new):
            let assignment = Assignment(characterIds: ids, new: new)
            return ("PUT", "albums/\(id)/characters", try encoder.encode(assignment))
        case .merge(let kind, let source, let target):
            guard source != target, kind == .works || kind == .characters else { throw AdminError.invalid }
            return ("POST", "\(kind.rawValue)/merge", try encoder.encode(Merge(sourceId: source, targetId: target)))
        case .delete(let kind, let id):
            return ("DELETE", "\(kind.rawValue)/\(id)", nil)
        case .removeMedia(let ids):
            guard let first = ids.first else { throw AdminError.invalid }
            if ids.count == 1 { return ("DELETE", "media/\(first)", nil) }
            return ("POST", "media/batch-delete", try encoder.encode(Batch(ids: ids)))
        }
    }
}

nonisolated enum AdminError: LocalizedError {
    case invalid, disabled, invalidResponse, failed(String)
    var errorDescription: String? {
        switch self {
        case .invalid: "Check the selected items."
        case .invalidResponse: "Unexpected server response. Refresh before trying again."
        case .disabled: "Turn on Admin Mode in the menu."
        case .failed(let reason): reason
        }
    }
}

nonisolated struct AdminReceipt: Decodable, Sendable {
    let id: Int?
    let ok: Bool?
    let albumDeleted: Bool?
    let deletedAlbumIds, missingMediaIds: [Int]?
    let fileErrors: [String]?
}

nonisolated struct AdminArtist: Decodable, Identifiable, Sendable {
    let id: Int
    let name, bio: String
    let avatarUrl: String?
    let albumCount, mediaCount, untaggedCount: Int
    let links: [AdminLink]
}

nonisolated struct AdminTags: Decodable, Sendable {
    let works: [WorkSummary]
    let characters: [AdminTag]
}

nonisolated struct AdminEntry: Identifiable, Sendable {
    let id: Int
    let name: String
    var subtitle: String?
    var thumbnail: String?
    var altNames: String?
    var workId: Int?
    var count: Int?
    var characterCount: Int?

    func matches(_ text: String) -> Bool {
        text.isEmpty || name.localizedCaseInsensitiveContains(text)
            || subtitle?.localizedCaseInsensitiveContains(text) == true
            || altNames?.localizedCaseInsensitiveContains(text) == true
    }
}
