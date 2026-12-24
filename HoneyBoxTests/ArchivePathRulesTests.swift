import XCTest
@testable import HoneyBox

final class ArchivePathRulesTests: XCTestCase {
    func testFiltersMacOSJunk() {
        XCTAssertTrue(ArchivePathRules.isJunkPath("__MACOSX/._foo.png"))
        XCTAssertTrue(ArchivePathRules.isJunkPath("Freehoney/.__MACOSX/x.png"))
        XCTAssertTrue(ArchivePathRules.isJunkPath("Freehoney/.DS_Store"))
        XCTAssertTrue(ArchivePathRules.isJunkPath("Freehoney/._2026-12-21"))
        XCTAssertTrue(ArchivePathRules.isJunkPath(".hidden/file.png"))
        XCTAssertFalse(ArchivePathRules.isJunkPath("Freehoney/2026-12-21/12377208_001.png"))
    }

    func testSupportedImagePaths() {
        XCTAssertTrue(ArchivePathRules.isSupportedImagePath("a/b/c.PNG"))
        XCTAssertTrue(ArchivePathRules.isSupportedImagePath("x.webp"))
        XCTAssertFalse(ArchivePathRules.isSupportedImagePath("notes.txt"))
        XCTAssertFalse(ArchivePathRules.isSupportedImagePath("__MACOSX/foo.png"))
    }

    func testPathComponents() {
        let parts = ArchivePathRules.pathComponents(of: "Freehoney/2026-12-21/12377208_001.png")
        XCTAssertEqual(parts?.directories, ["Freehoney", "2026-12-21"])
        XCTAssertEqual(parts?.fileName, "12377208_001.png")
    }
}
