import Foundation

/// The pager already mounts the next album. Warm the disk cache beyond it
/// without retaining more view controllers, full-size bitmaps or video players.
@MainActor
final class FeedPrefetcher {
    nonisolated static let postsAhead = 5
    private static let maxConcurrent = 2

    struct Request: Hashable {
        let url: URL
        let kind: MediaCacheKind
    }

    static func requests(
        in albums: [AlbumDetail], after index: Int, baseURL: URL?, postsAhead: Int = FeedPrefetcher.postsAhead
    ) -> [Request] {
        guard postsAhead > 1, let baseURL, albums.indices.contains(index) else { return [] }
        let targets = Array(albums.dropFirst(index + 2).prefix(postsAhead - 1))
        return requests(for: targets, baseURL: baseURL)
    }

    static func requests(for albums: [AlbumDetail], baseURL: URL?) -> [Request] {
        guard let baseURL else { return [] }
        var result: [Request] = []
        var seen = Set<Request>()

        func append(_ path: String?, kind: MediaCacheKind) {
            guard let url = RelativeURLResolver.resolve(path, against: baseURL) else { return }
            let request = Request(url: url, kind: kind)
            if seen.insert(request).inserted { result.append(request) }
        }

        for album in albums {
            guard let first = album.mediaItems.first else { continue }
            if !first.isVideo { append(first.feedPath, kind: .full) }
            if first.thumbUrl != first.fileUrl {
                append(first.thumbnailPath, kind: .thumb)
            }
            append(album.author?.avatarUrl, kind: .avatar)
        }
        return result
    }

    private var pending: [(request: Request, load: () async -> Void)] = []
    private var running: [Request: Task<Void, Never>] = [:]

    func update(_ requests: [Request], retaining near: [Request] = [], load: @escaping (Request) async -> Void) {
        // Allow an in-flight download to finish as the pager mounts its page.
        let needed = Set(requests).union(near)
        for (request, task) in running where !needed.contains(request) {
            task.cancel()
            running.removeValue(forKey: request)
        }
        pending = requests.filter { running[$0] == nil }.map { request in
            (request, { await load(request) })
        }
        startNext()
    }

    func stop() {
        pending.removeAll()
        for task in running.values { task.cancel() }
        running.removeAll()
    }

    private func startNext() {
        while running.count < Self.maxConcurrent, !pending.isEmpty {
            let (request, load) = pending.removeFirst()
            guard running[request] == nil else { continue }
            running[request] = Task(priority: .utility) { [weak self] in
                guard !Task.isCancelled else { return }
                await load()
                guard !Task.isCancelled else { return }
                self?.running.removeValue(forKey: request)
                self?.startNext()
            }
        }
    }
}
