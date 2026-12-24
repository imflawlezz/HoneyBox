import XCTest
@testable import HoneyBox

final class AlbumDateParserTests: XCTestCase {
    func testCanonicalKeys() {
        XCTAssertEqual(AlbumDateParser.canonicalDateKey(from: "2026-12-21"), "2026-12-21")
        XCTAssertEqual(AlbumDateParser.canonicalDateKey(from: "26.12.21"), "2026-12-21")
        XCTAssertEqual(AlbumDateParser.canonicalDateKey(from: "2025_04_01"), "2025-04-01")
        XCTAssertEqual(AlbumDateParser.canonicalDateKey(from: "20250401"), "2025-04-01")
        XCTAssertNil(AlbumDateParser.canonicalDateKey(from: "Summer Set"))
    }

    func testDisplayTitlePrefersISO() {
        XCTAssertEqual(AlbumDateParser.displayTitle(from: "26.12.21"), "2026-12-21")
        XCTAssertEqual(AlbumDateParser.displayTitle(from: " Behind the Scenes "), "Behind the Scenes")
    }

    func testReleaseDate() {
        let date = AlbumDateParser.releaseDate(from: "2025-04-01")
        XCTAssertNotNil(date)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        XCTAssertEqual(cal.component(.year, from: date!), 2025)
        XCTAssertEqual(cal.component(.month, from: date!), 4)
        XCTAssertEqual(cal.component(.day, from: date!), 1)
    }
}
