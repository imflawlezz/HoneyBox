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

final class MediaShareExtensionTests: XCTestCase {
    func testPrefersURLPathExtension() {
        let url = URL(string: "https://server.local/api/media/1/file.png")!
        XCTAssertEqual(
            MediaViewerView.shareFileExtension(url: url, mimeType: "image/jpeg", isVideo: false),
            "png"
        )
    }

    func testFallsBackToMIMEType() {
        let url = URL(string: "https://server.local/api/media/1/file")!
        XCTAssertEqual(
            MediaViewerView.shareFileExtension(url: url, mimeType: "image/webp", isVideo: false),
            "webp"
        )
        XCTAssertEqual(
            MediaViewerView.shareFileExtension(url: url, mimeType: "video/quicktime", isVideo: true),
            "mov"
        )
    }

    func testFallsBackToKind() {
        let url = URL(string: "https://server.local/api/media/1/file")!
        XCTAssertEqual(
            MediaViewerView.shareFileExtension(url: url, mimeType: nil, isVideo: true),
            "mp4"
        )
        XCTAssertEqual(
            MediaViewerView.shareFileExtension(url: url, mimeType: nil, isVideo: false),
            "jpg"
        )
    }
}
