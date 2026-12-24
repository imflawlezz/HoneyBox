import XCTest
@testable import HoneyBox

final class ImageOrderKeyTests: XCTestCase {
    func testPostIdOrderingAcrossPosts() {
        let names = [
            "9644093_003.png",
            "9643874_015.png",
            "9643874_001.png",
            "9644093_001.png",
            "9643874_002.png",
        ]
        XCTAssertEqual(
            ImageOrderKey.sortedFileNames(names),
            [
                "9643874_001.png",
                "9643874_002.png",
                "9643874_015.png",
                "9644093_001.png",
                "9644093_003.png",
            ]
        )
    }

    func testNaturalNumericOrdering() {
        let names = ["10.png", "2.png", "001.png", "1.png"]
        XCTAssertEqual(
            ImageOrderKey.sortedFileNames(names),
            ["001.png", "1.png", "2.png", "10.png"]
        )
    }

    func testNaturalSortFallback() {
        XCTAssertTrue(NaturalSort.isAscending("album2", "album10"))
        XCTAssertFalse(NaturalSort.isAscending("album10", "album2"))
    }
}
