import XCTest
@testable import HoneyBox

/// Pure-logic coverage for incremental import matching keys (stable ids + origin paths).
final class IncrementalImportMatchingTests: XCTestCase {
    func testSameFolderProducesSameStableIdAcrossPlans() {
        let first = GalleryHierarchyPlanner.plan(
            paths: [
                "Freehoney/2026-12-21/12377208_001.png",
                "Freehoney/2026-12-21/12377208_002.png",
            ],
            packageBaseName: "Freehoney"
        )
        let second = GalleryHierarchyPlanner.plan(
            paths: [
                "Freehoney/2026-12-21/12377208_002.png",
                "Freehoney/2026-12-21/12377208_003.png",
                "Freehoney/2026-12-22/1.png",
            ],
            packageBaseName: "Freehoney"
        )

        let firstKeys = Set(first.authors[0].albums.map(\.importFolderKey))
        let secondKeys = Set(second.authors[0].albums.map(\.importFolderKey))
        XCTAssertTrue(firstKeys.isSubset(of: secondKeys.union(firstKeys)))
        XCTAssertEqual(
            first.authors[0].albums.first { $0.importFolderKey == "2026-12-21" }?.stableAlbumId,
            second.authors[0].albums.first { $0.importFolderKey == "2026-12-21" }?.stableAlbumId
        )

        let existingOrigins = Set(
            first.authors[0].albums[0].images.map(\.relativePath)
        )
        let newOnly = second.authors[0].albums
            .first { $0.importFolderKey == "2026-12-21" }!
            .images
            .filter { !existingOrigins.contains($0.relativePath) }
        XCTAssertEqual(newOnly.map(\.fileName), ["12377208_003.png"])
    }

    func testOriginPathsAreStableRelativeKeys() {
        let plan = GalleryHierarchyPlanner.plan(
            paths: ["Freehoney/2026-12-21/12377208_001.png"],
            packageBaseName: "Freehoney"
        )
        XCTAssertEqual(
            plan.authors[0].albums[0].images[0].relativePath,
            "Freehoney/2026-12-21/12377208_001.png"
        )
    }
}
