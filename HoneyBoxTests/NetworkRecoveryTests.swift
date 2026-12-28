import XCTest
@testable import HoneyBox

final class NetworkRecoveryTests: XCTestCase {
    func testDetectsTransportFailures() {
        XCTAssertTrue(NetworkRecovery.isTransportFailure(URLError(.timedOut)))
        XCTAssertTrue(NetworkRecovery.isTransportFailure(URLError(.cannotConnectToHost)))
        XCTAssertTrue(NetworkRecovery.isTransportFailure(URLError(.networkConnectionLost)))
        XCTAssertTrue(NetworkRecovery.isTransportFailure(URLError(.notConnectedToInternet)))
        XCTAssertTrue(NetworkRecovery.isTransportFailure(URLError(.dnsLookupFailed)))
    }

    func testIgnoresNonTransportFailures() {
        XCTAssertFalse(NetworkRecovery.isTransportFailure(URLError(.badServerResponse)))
        XCTAssertFalse(NetworkRecovery.isTransportFailure(URLError(.cancelled)))
        XCTAssertFalse(NetworkRecovery.isTransportFailure(CancellationError()))
    }
}

final class MediaCacheKeyingTests: XCTestCase {
    func testBucketedPixelSizeSeparatesBlurFromFull() {
        let blur = MediaCache.bucketedPixelSize(240 * 3) // ~720 at 3x
        let full = MediaCache.bucketedPixelSize(1200 * 3)
        XCTAssertNotEqual(blur, full)
        XCTAssertEqual(MediaCache.bucketedPixelSize(65), 128)
        XCTAssertEqual(MediaCache.bucketedPixelSize(64), 64)
        XCTAssertEqual(MediaCache.bucketedPixelSize(1), 64)
    }
}
