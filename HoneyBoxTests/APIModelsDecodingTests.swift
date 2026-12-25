import XCTest
@testable import HoneyBox

final class APIModelsDecodingTests: XCTestCase {
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    func testHealthDecoding() throws {
        let json = """
        {
          "status": "ok",
          "version": "1.0.0",
          "counts": {
            "authors": 1,
            "albums": 195,
            "media": 2351,
            "works": 0,
            "characters": 0
          }
        }
        """.data(using: .utf8)!
        let health = try decoder.decode(HealthResponse.self, from: json)
        XCTAssertEqual(health.status, "ok")
        XCTAssertEqual(health.counts.albums, 195)
    }

    func testAlbumDetailDecodingMatchesContract() throws {
        let json = """
        {
          "id": 1,
          "author_id": 1,
          "folder_name": "2026-12-21",
          "title": "Sample Album",
          "release_date": "2026-12-21",
          "cover_media_id": 1,
          "cover_thumb_url": "/api/media/1/thumb",
          "media_count": 12,
          "has_video": false,
          "source_platform": "local",
          "source_post_id": null,
          "source_url": null,
          "is_favorite": false,
          "view_count": 0,
          "last_viewed_at": null,
          "author": {
            "id": 1,
            "slug": "artist-one",
            "name": "Artist One",
            "avatar_url": "/api/authors/1/avatar"
          },
          "characters": [
            {
              "id": 1,
              "slug": "character-a",
              "name": "Character A",
              "alt_names": "",
              "work": {
                "id": 1,
                "slug": "series-one",
                "name": "Series One",
                "alt_names": ""
              }
            }
          ],
          "media_items": [
            {
              "id": 1,
              "filename": "sample_001.png",
              "kind": "image",
              "mime_type": "image/png",
              "width": 2048,
              "height": 2896,
              "duration_sec": null,
              "size_bytes": 4915200,
              "sort_order": 1,
              "is_favorite": false,
              "thumb_url": "/api/media/1/thumb",
              "file_url": "/api/media/1/file"
            },
            {
              "id": 2,
              "filename": "clip.mp4",
              "kind": "video",
              "mime_type": "video/mp4",
              "width": 1920,
              "height": 1080,
              "duration_sec": 12.5,
              "size_bytes": 1000,
              "sort_order": 2,
              "is_favorite": true,
              "thumb_url": "/api/media/2/thumb",
              "file_url": "/api/media/2/file"
            }
          ]
        }
        """.data(using: .utf8)!

        let album = try decoder.decode(AlbumDetail.self, from: json)
        XCTAssertEqual(album.title, "Sample Album")
        XCTAssertEqual(album.author?.name, "Artist One")
        XCTAssertEqual(album.characters?.first?.work?.name, "Series One")
        XCTAssertEqual(album.mediaItems.count, 2)
        XCTAssertFalse(album.mediaItems[0].isVideo)
        XCTAssertTrue(album.mediaItems[1].isVideo)
    }

    func testHomeResponseDecodesNewSections() throws {
        let json = """
        {
          "stats": {
            "authors": 1,
            "albums": 10,
            "media": 100,
            "works": 0,
            "characters": 0,
            "favorite_albums": 1,
            "favorite_media": 0
          },
          "recent_albums": [
            {
              "id": 1,
              "title": "Recent Album",
              "cover_thumb_url": "/api/media/1/thumb"
            }
          ],
          "favorite_albums": [],
          "recently_viewed_albums": [
            {
              "id": 2,
              "title": "Watched Album",
              "last_viewed_at": "2026-12-24T12:00:00+00:00",
              "cover_thumb_url": "/api/media/2/thumb"
            }
          ],
          "random_albums": [
            {
              "id": 3,
              "title": "Random Album",
              "cover_thumb_url": "/api/media/3/thumb"
            }
          ],
          "authors": []
        }
        """.data(using: .utf8)!

        let home = try decoder.decode(HomeResponse.self, from: json)
        XCTAssertEqual(home.recentAlbums.map(\.id), [1])
        XCTAssertEqual(home.recentlyViewedAlbums.map(\.id), [2])
        XCTAssertEqual(home.recentlyViewedAlbums.first?.title, "Watched Album")
        XCTAssertEqual(home.randomAlbums.map(\.id), [3])
        XCTAssertTrue(home.favoriteAlbums.isEmpty)
        XCTAssertTrue(home.authors.isEmpty)
    }

    func testHomeResponseDefaultsMissingSectionsToEmpty() throws {
        let json = """
        {
          "stats": {
            "authors": 0,
            "albums": 0,
            "media": 0,
            "works": 0,
            "characters": 0,
            "favorite_albums": 0,
            "favorite_media": 0
          },
          "recent_albums": [],
          "favorite_albums": [],
          "authors": []
        }
        """.data(using: .utf8)!

        let home = try decoder.decode(HomeResponse.self, from: json)
        XCTAssertTrue(home.recentlyViewedAlbums.isEmpty)
        XCTAssertTrue(home.randomAlbums.isEmpty)
    }

    func testRandomAlbumsArrayDecoding() throws {
        let json = """
        [
          {
            "id": 9,
            "title": "Shuffle Pick",
            "cover_thumb_url": "/api/media/9/thumb"
          },
          {
            "id": 10,
            "title": "Another Pick",
            "cover_thumb_url": "/api/media/10/thumb"
          }
        ]
        """.data(using: .utf8)!

        let albums = try decoder.decode([AlbumCard].self, from: json)
        XCTAssertEqual(albums.map(\.id), [9, 10])
        XCTAssertEqual(albums.first?.title, "Shuffle Pick")
    }

    func testFeedAndSearchDecoding() throws {
        let feedJSON = """
        {
          "seed": 123456789,
          "items": [],
          "next_offset": 20,
          "has_more": true
        }
        """.data(using: .utf8)!
        let feed = try decoder.decode(FeedResponse.self, from: feedJSON)
        XCTAssertEqual(feed.seed, 123456789)
        XCTAssertEqual(feed.nextOffset, 20)
        XCTAssertEqual(feed.hasMore, true)

        let searchJSON = """
        {
          "query": "Artist One",
          "authors": [],
          "albums": [],
          "characters": [],
          "works": []
        }
        """.data(using: .utf8)!
        let search = try decoder.decode(SearchResponse.self, from: searchJSON)
        XCTAssertEqual(search.query, "Artist One")
    }

    func testRelativeURLResolution() {
        let base = URL(string: "http://honeybase.local:8420")!
        let thumb = RelativeURLResolver.resolve("/api/media/1/thumb", against: base)
        XCTAssertEqual(thumb?.absoluteString, "http://honeybase.local:8420/api/media/1/thumb")

        let absolute = RelativeURLResolver.resolve("https://cdn.example/a.jpg", against: base)
        XCTAssertEqual(absolute?.absoluteString, "https://cdn.example/a.jpg")

        XCTAssertNil(RelativeURLResolver.resolve(nil, against: base))
        XCTAssertNil(RelativeURLResolver.resolve("", against: base))
    }
}
