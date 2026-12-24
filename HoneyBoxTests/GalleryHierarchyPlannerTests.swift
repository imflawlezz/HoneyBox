import XCTest
@testable import HoneyBox

final class GalleryHierarchyPlannerTests: XCTestCase {
    func testAuthorAlbumDateHierarchy() {
        let paths = [
            "Freehoney/2026-12-21/12377208_001.png",
            "Freehoney/2026-12-21/12377208_002.png",
            "Freehoney/2026-12-18/999_001.png",
            "__MACOSX/Freehoney/._x.png",
            "Freehoney/.DS_Store",
        ]
        let plan = GalleryHierarchyPlanner.plan(paths: paths, packageBaseName: "Freehoney")
        XCTAssertEqual(plan.authors.count, 1)
        XCTAssertEqual(plan.authors[0].suggestedName, "Freehoney")
        XCTAssertEqual(plan.authors[0].albums.count, 2)
        // Newest date first
        XCTAssertEqual(plan.authors[0].albums[0].displayTitle, "2026-12-21")
        XCTAssertEqual(plan.authors[0].albums[0].images.map(\.fileName), [
            "12377208_001.png",
            "12377208_002.png",
        ])
        XCTAssertEqual(plan.authors[0].albums[1].displayTitle, "2026-12-18")
        XCTAssertEqual(plan.totalImageCount, 3)
    }

    func testDateAlbumsAtRootNeedAuthor() {
        let paths = [
            "2026-12-21/a_001.png",
            "2026-12-18/b_001.png",
        ]
        let plan = GalleryHierarchyPlanner.plan(paths: paths, packageBaseName: "FreehoneyDump")
        XCTAssertTrue(plan.needsAuthorSelection)
        XCTAssertEqual(plan.authors.count, 1)
        XCTAssertNil(plan.authors[0].suggestedName)
        XCTAssertEqual(plan.authors[0].albums.map(\.displayTitle), ["2026-12-21", "2026-12-18"])
    }

    func testMultipleAuthors() {
        let paths = [
            "Freehoney/2025-01-01/1.png",
            "OtherCreator/Looks/shot.png",
        ]
        let plan = GalleryHierarchyPlanner.plan(paths: paths, packageBaseName: "mix")
        XCTAssertEqual(plan.authors.count, 2)
        let names = Set(plan.authors.compactMap(\.suggestedName))
        XCTAssertEqual(names, ["Freehoney", "OtherCreator"])
    }

    func testHoneyBoxNumberedDetection() {
        XCTAssertTrue(
            GalleryHierarchyPlanner.isUniformHoneyBoxNumberedLayout(paths: [
                "3_12.jpg",
                "3_13.jpg",
                "4/1.png",
            ])
        )
        XCTAssertFalse(
            GalleryHierarchyPlanner.isUniformHoneyBoxNumberedLayout(paths: [
                "3_12.jpg",
                "Freehoney/2026-12-21/x.png",
            ])
        )
    }

    func testStableAlbumIds() {
        let plan = GalleryHierarchyPlanner.plan(
            paths: ["Freehoney/2025-04-01/9643874_001.png"],
            packageBaseName: "x"
        )
        XCTAssertEqual(plan.authors[0].albums[0].stableAlbumId, "album_2025-04-01")
        XCTAssertEqual(plan.authors[0].albums[0].importFolderKey, "2025-04-01")
    }

    func testPostIdOrderingWithinSharedDateFolder() {
        let paths = [
            "Freehoney/2025-04-01/9644093_003.png",
            "Freehoney/2025-04-01/9643874_015.png",
            "Freehoney/2025-04-01/9643874_001.png",
            "Freehoney/2025-04-01/9644093_001.png",
        ]
        let plan = GalleryHierarchyPlanner.plan(paths: paths, packageBaseName: "Freehoney")
        XCTAssertEqual(
            plan.authors[0].albums[0].images.map(\.fileName),
            [
                "9643874_001.png",
                "9643874_015.png",
                "9644093_001.png",
                "9644093_003.png",
            ]
        )
    }
}
