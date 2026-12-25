import XCTest
@testable import HoneyBox

final class FeedPrefetchTests: XCTestCase {
    private let base = URL(string: "https://feed.test")!

    @MainActor
    func testWarmsFirstMediaBeyondMountedNeighborInScrollOrder() {
        let author = AuthorRef(id: 1, slug: "fox", name: "Fox", avatarUrl: "/avatar")
        let albums = (0..<9).map { id in
            AlbumDetail(id: id, title: "Post", author: author, mediaItems: [
                MediaItem(id: id, kind: id == 4 ? "video" : "image",
                          thumbUrl: "/thumb/\(id)", fileUrl: "/file/\(id)"),
                MediaItem(id: 20 + id, fileUrl: "/second/\(id)"),
            ])
        }

        let requests = FeedPrefetcher.requests(in: albums, after: 1, baseURL: base)
        XCTAssertEqual(requests.map(\.url.path), [
            "/file/3", "/thumb/3", "/avatar", "/thumb/4",
            "/file/5", "/thumb/5", "/file/6", "/thumb/6",
        ])
        XCTAssertEqual(requests.map(\.kind), [.full, .thumb, .avatar, .thumb, .full, .thumb, .full, .thumb])
        XCTAssertTrue(FeedPrefetcher.requests(in: albums, after: 7, baseURL: base).isEmpty)
        XCTAssertTrue(FeedPrefetcher.requests(in: albums, after: 1, baseURL: nil).isEmpty)
    }

    @MainActor
    func testRapidJumpReplacesQueuedWorkAndKeepsOnlyTwoInFlight() async {
        let prefetcher = FeedPrefetcher()
        let requests = (0..<5).map { FeedPrefetcher.Request(url: base.appending(path: "\($0)"), kind: .full) }
        var started: [FeedPrefetcher.Request] = []
        let finished = expectation(description: "Only the running pair and the new post load")
        finished.expectedFulfillmentCount = 3
        let load: (FeedPrefetcher.Request) async -> Void = { request in
            started.append(request)
            finished.fulfill()
        }

        // Jump before the first two tasks run.
        prefetcher.update(Array(requests.prefix(4)), load: load)
        prefetcher.update([requests[1], requests[4]]) { request in
            XCTAssertEqual(request, requests[4])
            await load(request)
        }
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(Set(started), [requests[0], requests[1], requests[4]])
    }

    func testPrefetchedImageCanBeOpenedOfflineAndInvalidDataIsSkipped() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ImageStub.self]
        let cache = MediaCache(rootURL: root, session: URLSession(configuration: config))
        let photo = base.appending(path: "photo")
        await cache.prefetch(url: base.appending(path: "invalid"), kind: .thumb)
        await cache.prefetch(url: photo, kind: .full)
        let size = await cache.diskUsageBytes()
        XCTAssertEqual(size, Int64(ImageStub.png.count))

        config.protocolClasses = [OfflineStub.self]
        let offline = MediaCache(rootURL: root, session: URLSession(configuration: config))
        let image = try await offline.image(for: photo, kind: .full, maxPixelSize: 512)
        XCTAssertNotNil(image.cgImage)
    }

    func testPrefetchRespectsDiskLimit() async {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ImageStub.self]
        let limit = Int64(ImageStub.png.count * 2)
        let cache = MediaCache(limitBytes: limit, rootURL: root, session: URLSession(configuration: config))
        for id in 0..<4 {
            await cache.prefetch(url: base.appending(path: "\(id)"), kind: .full)
        }
        let size = await cache.diskUsageBytes()
        XCTAssertEqual(size, limit)
    }
}

private class OfflineStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

private final class ImageStub: OfflineStub, @unchecked Sendable {
    nonisolated static let png = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    )!

    override func startLoading() {
        let url = request.url!
        let data = url.lastPathComponent == "invalid" ? Data("invalid".utf8) : Self.png
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
