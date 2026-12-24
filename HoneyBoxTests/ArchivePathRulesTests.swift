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

    func testRejectsZipSlipPaths() {
        XCTAssertTrue(ArchivePathRules.isUnsafeArchivePath("../evil.png"))
        XCTAssertTrue(ArchivePathRules.isUnsafeArchivePath("/etc/passwd"))
        XCTAssertTrue(ArchivePathRules.isUnsafeArchivePath("foo/../../etc/passwd"))
        XCTAssertFalse(ArchivePathRules.isUnsafeArchivePath("Freehoney/2026-12-21/a.png"))
    }

    func testDestinationURLStaysInsideRoot() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hb-zip-slip-test", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let ok = try ArchivePathRules.destinationURL(root: root, entryPath: "a/b.png")
        XCTAssertTrue(ok.path.hasPrefix(root.standardizedFileURL.path))

        XCTAssertThrowsError(try ArchivePathRules.destinationURL(root: root, entryPath: "../outside.png"))
    }
}
