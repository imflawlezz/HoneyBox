import SwiftUI

struct AlbumMotionKey: Hashable {
    let id: Int
    let cover: Int?
    let count: Int?

    init(_ album: AlbumCard) {
        id = album.id
        cover = album.coverMediaId
        count = album.mediaCount
    }
}

/// Resolve missing motion flags for older HoneyBase libraries.
@Observable
final class AlbumMotionIndex {
    private var results: [AlbumMotionKey: Bool] = [:]
    subscript(key: AlbumMotionKey) -> Bool? { results[key] }

    func scan(_ keys: [AlbumMotionKey], env: AppEnvironment) async {
        var pending = keys.filter { results[$0] == nil }[...]
        while !pending.isEmpty && !Task.isCancelled {
            let batch = pending.prefix(4)
            pending = pending.dropFirst(batch.count)
            await withTaskGroup(of: (AlbumMotionKey, Bool?).self) { group in
                for key in batch {
                    group.addTask { @MainActor in
                        (key, try? await Self.containsMotion(key.id, env: env))
                    }
                }
                for await (key, result) in group {
                    if let result { results[key] = result }
                }
            }
        }
    }

    private static func containsMotion(_ id: Int, env: AppEnvironment) async throws -> Bool {
        let album = try await env.api.album(id: id)
        if let motion = album.hasMotion { return motion }
        if album.hasVideo == true || album.mediaItems.contains(where: { $0.isVideo || $0.isAnimated == true || ($0.durationSec ?? 0) > 0 }) {
            return true
        }
        var unresolved: Error?
        for item in album.mediaItems where item.isAnimated == nil {
            try Task.checkCancellation()
            let mime = item.mimeType?.lowercased()
            if mime == "image/jpeg" || mime == "image/bmp" { continue }
            guard env.api.baseURL != nil else { throw HoneyBaseAPIError.notConfigured }
            do {
                guard let url = env.api.absoluteURL(for: item.originalPath) else { throw URLError(.badURL) }
                if try await env.mediaCache.isAnimatedImage(at: url) { return true }
            } catch {
                if TaskCancellation.isCancellation(error) { throw error }
                // A later animated image can still confirm a match despite a broken file.
                unresolved = error
            }
        }
        if let unresolved { throw unresolved }
        return false
    }
}

struct AlbumMotionScan: View {
    @ObservedObject var env: AppEnvironment
    let keys: [AlbumMotionKey]
    @State private var retry = 0
    @State private var failed = false

    private struct Request: Equatable {
        let keys: [AlbumMotionKey]
        let server: URL?
        let retry: Int
    }

    var body: some View {
        Group {
            if env.connection.state.isConfirmedOffline {
                Label("Offline", systemImage: "wifi.slash").foregroundStyle(.secondary)
            } else if failed {
                Button("Retry media check", systemImage: "arrow.clockwise") { retry += 1 }
                    .buttonStyle(.glass)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: Request(keys: keys, server: env.api.baseURL, retry: retry)) {
            guard env.api.baseURL != nil else { return }
            failed = false
            await env.motion.scan(keys, env: env)
            if !Task.isCancelled { failed = keys.contains { env.motion[$0] == nil } }
        }
    }
}
