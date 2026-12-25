import Foundation

/// The pager already mounts the next album. Warm the disk cache beyond it
/// without retaining more view controllers, full-size bitmaps or video players.
@MainActor
final class FeedPrefetcher {
    static let postsAhead = 5
    private static let maxConcurrent = 2

    struct Request: Hashable {
        let url: URL
        let kind: MediaCacheKind
    }

    static func requests(
        in albums: [AlbumDetail], after index: Int, baseURL: URL?
    ) -> [Request] {
        guard let baseURL, albums.indices.contains(index) else { return [] }
        var result: [Request] = []
        var seen = Set<Request>()

        func append(_ path: String?, kind: MediaCacheKind) {
            guard let url = RelativeURLResolver.resolve(path, against: baseURL) else { return }
            let request = Request(url: url, kind: kind)
            if seen.insert(request).inserted { result.append(request) }
        }

        for album in albums.dropFirst(index + 2).prefix(postsAhead - 1) {
            guard let first = album.mediaItems.first else { continue }
            if !first.isVideo { append(first.fileUrl, kind: .full) }
            if !first.isVideo || first.thumbUrl != first.fileUrl {
                append(first.thumbUrl, kind: .thumb)
            }
            append(album.author?.avatarUrl, kind: .avatar)
        }
        return result
    }

    private var pending: [(request: Request, load: () async -> Void)] = []
    private var running = Set<Request>()

    func update(_ requests: [Request], load: @escaping (Request) async -> Void) {
        // Replace stale work on a fast swipe. Finish shared downloads already in progress.
        pending = requests.filter { !running.contains($0) }.map { request in
            (request, { await load(request) })
        }
        startNext()
    }

    func stop() {
        pending.removeAll()
    }

    private func startNext() {
        while running.count < Self.maxConcurrent, !pending.isEmpty {
            let (request, load) = pending.removeFirst()
            guard running.insert(request).inserted else { continue }
            Task(priority: .utility) { [weak self] in
                await load()
                self?.running.remove(request)
                self?.startNext()
            }
        }
    }
}
