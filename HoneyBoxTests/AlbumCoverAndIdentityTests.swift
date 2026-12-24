import XCTest
@testable import HoneyBox

final class AlbumCoverAndIdentityExtraTests: XCTestCase {
    func testStableIdUsesImportFolderKey() {
        let plan = GalleryAlbumPlan(
            folderName: "26.12.21",
            importFolderKey: "2026-12-21",
            displayTitle: "2026-12-21",
            releaseDate: AlbumDateParser.releaseDate(from: "2026-12-21"),
            images: []
        )
        XCTAssertEqual(plan.stableAlbumId, "album_2026-12-21")
    }

    func testImportOriginsClearedKeyConcept() {
        var meta = AlbumMetaFile(
            schemaVersion: 2,
            id: "album_1",
            order: 1,
            displayTitle: "Test",
            createdAt: Date(),
            updatedAt: Date(),
            lastOpenedAt: nil,
            images: ["img_0001.png", "img_0002.png"],
            importOrigins: [
                "img_0001.png": "Freehoney/a/1.png",
                "img_0002.png": "Freehoney/a/2.png",
            ]
        )
        meta.images.removeAll { $0 == "img_0001.png" }
        meta.importOrigins.removeValue(forKey: "img_0001.png")
        XCTAssertEqual(meta.images, ["img_0002.png"])
        XCTAssertEqual(meta.importOrigins.keys.sorted(), ["img_0002.png"])
    }
}
