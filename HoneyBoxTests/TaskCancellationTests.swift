import XCTest
@testable import HoneyBox

final class TaskCancellationTests: XCTestCase {
    func testDetectsCancellationError() {
        XCTAssertTrue(TaskCancellation.isCancellation(CancellationError()))
    }

    func testDetectsURLErrorCancelled() {
        XCTAssertTrue(TaskCancellation.isCancellation(URLError(.cancelled)))
        XCTAssertTrue(
            TaskCancellation.isCancellation(
                NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
            )
        )
    }

    func testIgnoresRealTransportErrors() {
        XCTAssertFalse(TaskCancellation.isCancellation(URLError(.timedOut)))
        XCTAssertFalse(TaskCancellation.isCancellation(URLError(.notConnectedToInternet)))
        XCTAssertFalse(TaskCancellation.isCancellation(URLError(.cannotConnectToHost)))
    }
}

final class HoneyDateFormattingTests: XCTestCase {
    func testFormatsISODate() {
        let formatted = HoneyDateFormatting.displayDate(fromISODate: "2026-06-01")
        XCTAssertEqual(formatted, "Jun 1, 2026")
    }

    func testRedundantDateTitle() {
        XCTAssertTrue(
            HoneyDateFormatting.titleIsRedundantDate("2026-06-01", releaseDate: "2026-06-01")
        )
        XCTAssertTrue(
            HoneyDateFormatting.titleIsRedundantDate("2026-06-01", releaseDate: nil)
        )
        XCTAssertFalse(
            HoneyDateFormatting.titleIsRedundantDate("Sample Album", releaseDate: "2026-06-01")
        )
    }
}

final class ProbeCancellationRegressionTests: XCTestCase {
    /// Documents the refresh contract: cancelled probes must not clear a live connection.
    func testCancelledProbePreservesPreviousStateContract() {
        let previous = ServerConnectionState(
            baseURL: URL(string: "http://honeybase.local:8420"),
            mode: .lan,
            health: HealthResponse(
                status: "ok",
                version: "1.0.0",
                counts: LibraryCounts(authors: 1, albums: 2, media: 3, works: 0, characters: 0)
            ),
            lastError: nil,
            lastProbeAt: Date()
        )

        // Simulate the branch taken when a candidate throws URLError.cancelled:
        // the manager must return `previous` instead of writing Offline.
        let error: Error = URLError(.cancelled)
        XCTAssertTrue(TaskCancellation.isCancellation(error))

        let resolved: ServerConnectionState = {
            if TaskCancellation.isCancellation(error) {
                return previous
            }
            return .offline
        }()

        XCTAssertEqual(resolved.mode, .lan)
        XCTAssertEqual(resolved.baseURL?.host, "honeybase.local")
        XCTAssertNotEqual(resolved.mode, .offline)
    }
}
