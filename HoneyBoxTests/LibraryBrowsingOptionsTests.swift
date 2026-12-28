import XCTest
@testable import HoneyBox

final class LibraryBrowsingOptionsTests: XCTestCase {
    func testAlbumSortAndFilter() {
        let albums = [
            makeAlbum(id: 1, title: "Beta", releaseDate: "2024-01-01", favorite: true, views: 2),
            makeAlbum(id: 2, title: "Alpha", releaseDate: "2025-06-01", favorite: false, views: 10),
            makeAlbum(id: 3, title: "Gamma", releaseDate: "2023-01-01", favorite: true, views: 5),
        ]

        let newest = LibraryBrowsing.sortedAlbums(albums, sort: .newest, filter: .all)
        XCTAssertEqual(newest.map(\.id), [2, 1, 3])

        let title = LibraryBrowsing.sortedAlbums(albums, sort: .title, filter: .all)
        XCTAssertEqual(title.map(\.id), [2, 1, 3])

        let favorites = LibraryBrowsing.sortedAlbums(albums, sort: .mostViewed, filter: .favorites)
        XCTAssertEqual(favorites.map(\.id), [3, 1])
    }

    func testAuthorSort() {
        let authors = [
            AuthorSummary(
                id: 1,
                slug: "b",
                name: "Beta",
                bio: nil,
                avatarUrl: nil,
                albumCount: 2,
                mediaCount: 20,
                latestReleaseDate: nil,
                sources: nil
            ),
            AuthorSummary(
                id: 2,
                slug: "a",
                name: "Alpha",
                bio: nil,
                avatarUrl: nil,
                albumCount: 5,
                mediaCount: 3,
                latestReleaseDate: nil,
                sources: nil
            ),
        ]

        XCTAssertEqual(
            LibraryBrowsing.sortedAuthors(authors, sort: .name).map(\.id),
            [2, 1]
        )
        XCTAssertEqual(
            LibraryBrowsing.sortedAuthors(authors, sort: .albums).map(\.id),
            [2, 1]
        )
        XCTAssertEqual(
            LibraryBrowsing.sortedAuthors(authors, sort: .media).map(\.id),
            [1, 2]
        )
    }

    private func makeAlbum(
        id: Int,
        title: String,
        releaseDate: String,
        favorite: Bool,
        views: Int
    ) -> AlbumCard {
        AlbumCard(
            id: id,
            authorId: nil,
            folderName: nil,
            title: title,
            releaseDate: releaseDate,
            coverMediaId: nil,
            coverThumbUrl: nil,
            mediaCount: nil,
            hasVideo: nil,
            sourcePlatform: nil,
            sourcePostId: nil,
            sourceUrl: nil,
            isFavorite: favorite,
            viewCount: views,
            lastViewedAt: nil,
            author: nil,
            characters: nil
        )
    }
}
