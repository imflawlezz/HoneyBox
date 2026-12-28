import XCTest
@testable import HoneyBox

final class MediaCacheLRUTests: XCTestCase {
    func testEvictsOldestUntilUnderLimit() {
        let older = Date(timeIntervalSince1970: 100)
        let mid = Date(timeIntervalSince1970: 200)
        let newer = Date(timeIntervalSince1970: 300)
        let entries = [
            (url: URL(fileURLWithPath: "/tmp/a"), size: Int64(40), modified: older),
            (url: URL(fileURLWithPath: "/tmp/b"), size: Int64(40), modified: mid),
            (url: URL(fileURLWithPath: "/tmp/c"), size: Int64(40), modified: newer),
        ]
        // Total 120, limit 50 → must delete a and b (80 bytes) to get under 50.
        let doomed = MediaCache.evictLRU(entries: entries, limitBytes: 50)
        XCTAssertEqual(doomed.map(\.lastPathComponent), ["a", "b"])
    }

    func testNoEvictionWhenUnderLimit() {
        let entries = [
            (url: URL(fileURLWithPath: "/tmp/a"), size: Int64(10), modified: Date()),
            (url: URL(fileURLWithPath: "/tmp/b"), size: Int64(10), modified: Date()),
        ]
        XCTAssertTrue(MediaCache.evictLRU(entries: entries, limitBytes: 100).isEmpty)
    }
}
