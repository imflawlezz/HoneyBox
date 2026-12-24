import XCTest
@testable import HoneyBox

final class AlbumIdentityAndCoverTests: XCTestCase {
    func testStableIds() {
        XCTAssertEqual(AlbumIdentity.stableAlbumId(folderKey: "2026-12-21"), "album_2026-12-21")
        XCTAssertEqual(AlbumIdentity.importFolderKey(from: "26.12.21"), "2026-12-21")
        XCTAssertTrue(AlbumIdentity.stableAlbumId(folderKey: "Summer Set").hasPrefix("album_"))
    }

    func testCoverNaming() {
        XCTAssertEqual(
            AlbumCoverNaming.thumbnailFileName(forImageFileName: "img_0007.png"),
            "thumb_0007.jpg"
        )
        XCTAssertEqual(
            AlbumCoverNaming.coverThumbnailFileName(fromOrderedImages: ["img_0001.webp", "img_0002.webp"]),
            "thumb_0001.jpg"
        )
        XCTAssertNil(AlbumCoverNaming.coverThumbnailFileName(fromOrderedImages: []))
    }

    func testAlbumMetaDecodesLegacyWithoutOrigins() throws {
        let json = """
        {
          "schemaVersion": 1,
          "id": "album_1",
          "order": 1,
          "displayTitle": "#1",
          "createdAt": "2025-01-01T00:00:00Z",
          "updatedAt": "2025-01-01T00:00:00Z",
          "images": ["img_0001.jpg"]
        }
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let meta = try decoder.decode(AlbumMetaFile.self, from: json)
        XCTAssertEqual(meta.images, ["img_0001.jpg"])
        XCTAssertTrue(meta.importOrigins.isEmpty)
        XCTAssertNil(meta.importFolderKey)
    }
}
