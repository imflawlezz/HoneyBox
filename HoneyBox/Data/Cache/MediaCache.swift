import CryptoKit
import Foundation
import UIKit

enum MediaCacheKind: String, Sendable {
    case thumb
    case avatar
    case full
}

/// Bounded memory (`NSCache`) + disk LRU cache for thumbs, avatars, and viewed full images.
actor MediaCache {
    static let shared = MediaCache()

    /// Bump when decode strategy / keying changes so stale soft thumbs are discarded.
    static let diskCacheVersion = "v3-retina-sizebucket"

    private final class MemoryEntry {
        let image: ImageAsset
        let expires: Date
        init(_ image: ImageAsset, expires: Date) {
            self.image = image
            self.expires = expires
        }
    }
    private let memory = NSCache<NSString, MemoryEntry>()
    private let fileManager = FileManager.default
    private let rootURL: URL
    private var limitBytes: Int64
    // Estimate remaining space between LRU scans to avoid one scan per write.
    private var remainingDiskBytes: Int64 = 0
    private let ioSession: URLSession
    private weak var connection: ServerConnectionManager?
    private struct TransferKey: Hashable {
        let url: URL
        let etag: String?
    }
    private struct Payload: Sendable {
        let data: Data
        let validation: PreviewValidation
        let unchanged: Bool
    }
    private struct Download {
        let task: Task<Payload, Error>
        var consumers: Set<UUID> = []
    }

    private var inflightDownloads: [TransferKey: Download] = [:]
    private var generation = 0
    private let decoders = [ImageDecodeWorker(), ImageDecodeWorker()]
    private var nextDecoder = 0

    init(
        limitBytes: Int64 = ServerURLStore.defaultDiskCacheLimitBytes,
        rootURL: URL? = nil,
        session: URLSession = HoneyBoxURLSessionFactory.makeMediaSession()
    ) {
        self.limitBytes = limitBytes
        self.ioSession = session
        if let rootURL {
            self.rootURL = rootURL
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            self.rootURL = caches.appendingPathComponent(
                "HoneyBoxMediaCache-\(Self.diskCacheVersion)",
                isDirectory: true
            )
            for legacyName in ["HoneyBoxMediaCache", "HoneyBoxMediaCache-v2-retina1080"] {
                let legacy = caches.appendingPathComponent(legacyName, isDirectory: true)
                try? fileManager.removeItem(at: legacy)
            }
        }
        memory.totalCostLimit = 120 * 1024 * 1024
        memory.countLimit = 500
        try? fileManager.createDirectory(at: self.rootURL, withIntermediateDirectories: true)
    }

    func setConnection(_ connection: ServerConnectionManager) {
        self.connection = connection
    }

    func setDiskLimitBytes(_ bytes: Int64) {
        limitBytes = max(bytes, 16 * 1024 * 1024)
        enforceDiskLimit()
    }

    func diskUsageBytes() -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            if values?.isDirectory == true { continue }
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    func clearAll() {
        generation += 1
        memory.removeAllObjects()
        for download in inflightDownloads.values {
            download.task.cancel()
        }
        inflightDownloads.removeAll()
        try? fileManager.removeItem(at: rootURL)
        try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        remainingDiskBytes = 0
    }

    /// Foreground decoders can join a prefetch without starting another transfer.
    func prefetch(url: URL, kind: MediaCacheKind) async {
        let revision = generation
        let identity = await connection?.cacheIdentity(for: url) ?? url
        let fileURL = diskURL(forKey: diskCacheKey(for: identity, kind: kind))
        guard !Task.isCancelled, revision == generation, !fileManager.fileExists(atPath: fileURL.path),
              let payload = try? await downloadData(from: url),
              !Task.isCancelled, generation == revision,
              !fileManager.fileExists(atPath: fileURL.path),
              ImageDecoder.isImage(payload.data) else { return }
        store(payload.data, at: fileURL)
        if kind != .full { payload.validation.write(to: fileURL) }
    }

    func isAnimatedImage(at url: URL) async throws -> Bool {
        try Task.checkCancellation()
        let identity = await connection?.cacheIdentity(for: url) ?? url
        let file = diskURL(forKey: diskCacheKey(for: identity, kind: .full))
        if let data = try? Data(contentsOf: file, options: .mappedIfSafe),
           let animated = ImageAnimation.isAnimated(data, complete: true) {
            return animated
        }
        let revision = generation
        var request = URLRequest(url: url)
        request.setValue("bytes=0-16383", forHTTPHeaderField: "Range")
        let (prefix, response) = try await ioSession.data(for: request)
        guard let http = response as? HTTPURLResponse, [200, 206].contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let complete = http.statusCode == 200 || prefix.count < 16384
        if let result = ImageAnimation.isAnimated(prefix, complete: complete) { return result }
        guard !complete else { throw URLError(.cannotDecodeContentData) }
        // Some formats only reveal a second frame beyond the first range.
        let data = try await downloadData(from: url).data
        guard let result = ImageAnimation.isAnimated(data, complete: true) else {
            throw URLError(.cannotDecodeContentData)
        }
        if revision == generation, !fileManager.fileExists(atPath: file.path) { store(data, at: file) }
        return result
    }

    func image(
        for url: URL,
        kind: MediaCacheKind,
        maxPixelSize: CGFloat
    ) async throws -> UIImage {
        try await imageAsset(for: url, kind: kind, maxPixelSize: maxPixelSize).poster
    }

    func imageAsset(
        for url: URL,
        kind: MediaCacheKind,
        maxPixelSize: CGFloat
    ) async throws -> ImageAsset {
        try Task.checkCancellation()
        let revision = generation
        let identity = await connection?.cacheIdentity(for: url) ?? url
        guard generation == revision, !Task.isCancelled else { throw CancellationError() }
        let memKey = memoryCacheKey(for: identity, kind: kind, maxPixelSize: maxPixelSize)
        let cached = memory.object(forKey: memKey as NSString)
        if let cached, cached.expires > Date() { return cached.image }

        let fileURL = diskURL(forKey: diskCacheKey(for: identity, kind: kind))
        var bytes = try? Data(contentsOf: fileURL, options: .mappedIfSafe)
        var expires = Date.distantFuture
        if kind != .full, bytes != nil {
            let previous = PreviewValidation.read(from: fileURL)
            expires = previous?.expires ?? .distantPast
            if expires <= Date() {
                do {
                    let result = try await downloadData(from: url, etag: previous?.etag)
                    guard revision == generation else { throw CancellationError() }
                    if !result.unchanged {
                        guard ImageDecoder.isImage(result.data) else { throw URLError(.cannotDecodeContentData) }
                        store(result.data, at: fileURL, replacing: bytes?.count ?? 0)
                        bytes = result.data
                    }
                    result.validation.write(to: fileURL)
                    expires = result.validation.expires
                } catch {
                    guard NetworkRecovery.isTransportFailure(error) else { throw error }
                    // A flaky connection should not blank an existing cover.
                    expires = Date().addingTimeInterval(60)
                }
            }
        }

        func remember(_ image: ImageAsset) -> ImageAsset {
            memory.setObject(MemoryEntry(image, expires: expires), forKey: memKey as NSString, cost: image.memoryCost)
            return image
        }

        if let bytes {
            if let image = try await decode(bytes, kind: kind, size: maxPixelSize, revision: revision) {
                touch(fileURL)
                return remember(image)
            }
            try? fileManager.removeItem(at: fileURL)
        }

        let payload = try await downloadData(from: url)
        guard let image = try await decode(payload.data, kind: kind, size: maxPixelSize, revision: revision) else {
            throw URLError(.cannotDecodeContentData)
        }

        // A prefetch or another decode size may already have saved the shared download.
        if !fileManager.fileExists(atPath: fileURL.path) {
            store(payload.data, at: fileURL)
            if kind != .full { payload.validation.write(to: fileURL) }
        }
        if kind != .full { expires = payload.validation.expires }
        return remember(image)
    }

    private func decode(_ data: Data, kind: MediaCacheKind, size: CGFloat, revision: Int) async throws -> ImageAsset? {
        guard generation == revision else { throw CancellationError() }
        let worker = decoders[nextDecoder]
        nextDecoder = (nextDecoder + 1) % decoders.count
        let image = try await worker.decode(data, maxPixelSize: size, animated: kind == .full)
        try Task.checkCancellation()
        guard generation == revision else { throw CancellationError() }
        return image
    }

    // MARK: - Downloads

    private func downloadData(from url: URL, etag: String? = nil) async throws -> Payload {
        let key = TransferKey(url: url, etag: etag)
        try Task.checkCancellation()
        let consumer = UUID()
        let task: Task<Payload, Error>
        if let existing = inflightDownloads[key] {
            task = existing.task
        } else {
            task = Task {
                do {
                    return try await fetch(key)
                } catch {
                    guard NetworkRecovery.isTransportFailure(error) else { throw error }
                    try await Task.sleep(for: .milliseconds(350))
                    if let connection, !(await connection.shouldRetryMedia(url)) { throw error }
                    try Task.checkCancellation()
                    return try await fetch(key)
                }
            }
            inflightDownloads[key] = Download(task: task)
        }
        inflightDownloads[key]?.consumers.insert(consumer)
        defer { release(key, consumer: consumer) }
        return try await withTaskCancellationHandler {
            let data = try await task.value
            try Task.checkCancellation()
            return data
        } onCancel: {
            Task { await self.release(key, consumer: consumer) }
        }
    }

    // A visible image and a prefetch can share a request. Only the last one may cancel it.
    private func release(_ key: TransferKey, consumer: UUID) {
        guard inflightDownloads[key]?.consumers.remove(consumer) != nil,
              inflightDownloads[key]?.consumers.isEmpty == true else { return }
        inflightDownloads.removeValue(forKey: key)?.task.cancel()
    }

    private func fetch(_ key: TransferKey) async throws -> Payload {
        var request = URLRequest(url: key.url)
        request.setValue(key.etag, forHTTPHeaderField: "If-None-Match")
        let (data, response) = try await ioSession.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) || (http.statusCode == 304 && key.etag != nil) else {
            throw URLError(.badServerResponse)
        }
        return Payload(data: data, validation: PreviewValidation(http, previous: key.etag),
                       unchanged: http.statusCode == 304)
    }

    // MARK: - Disk LRU

    /// Shared with unit tests so eviction stays identical to production.
    nonisolated static func evictLRU(
        entries: [(url: URL, size: Int64, modified: Date)],
        limitBytes: Int64
    ) -> [URL] {
        let total = entries.reduce(Int64(0)) { $0 + $1.size }
        guard total > limitBytes else { return [] }

        let sorted = entries.sorted { $0.modified < $1.modified }
        var remaining = total
        var toDelete: [URL] = []
        for entry in sorted {
            guard remaining > limitBytes else { break }
            toDelete.append(entry.url)
            remaining -= entry.size
        }
        return toDelete
    }

    /// Buckets decode size so tiny differences do not explode memory keys,
    /// while blur vs full still stay distinct.
    nonisolated static func bucketedPixelSize(_ maxPixelSize: CGFloat) -> Int {
        let raw = max(maxPixelSize, 1)
        let bucket = Int((raw / 64.0).rounded(.up) * 64.0)
        return max(bucket, 64)
    }

    private func store(_ data: Data, at fileURL: URL, replacing oldSize: Int = 0) {
        // A single oversized file must not evict the entire library of previews.
        guard data.count <= limitBytes else {
            if oldSize > 0, (try? fileManager.removeItem(at: fileURL)) != nil {
                remainingDiskBytes += Int64(oldSize)
            }
            return
        }
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return
        }
        remainingDiskBytes -= Int64(data.count - oldSize)
        if remainingDiskBytes < 0 { enforceDiskLimit() }
    }

    private func enforceDiskLimit() {
        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var entries: [(url: URL, size: Int64, modified: Date)] = []
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]),
                  values.isDirectory != true
            else { continue }
            entries.append((
                url: url,
                size: Int64(values.fileSize ?? 0),
                modified: values.contentModificationDate ?? .distantPast
            ))
        }

        remainingDiskBytes = limitBytes - entries.reduce(0) { $0 + $1.size }
        guard remainingDiskBytes < 0 else { return }
        // Evict in batches so successive prefetch writes rarely require another scan.
        let reserve = min(limitBytes / 8, 128 * 1024 * 1024)
        let doomed = Set(Self.evictLRU(entries: entries, limitBytes: limitBytes - reserve))
        for entry in entries where doomed.contains(entry.url) {
            do {
                try fileManager.removeItem(at: entry.url)
                remainingDiskBytes += entry.size
            } catch {
                continue
            }
        }
    }

    private func diskCacheKey(for url: URL, kind: MediaCacheKind) -> String {
        encodeKey("\(Self.diskCacheVersion)|disk|\(kind.rawValue)|\(url.absoluteString)")
    }

    private func memoryCacheKey(for url: URL, kind: MediaCacheKind, maxPixelSize: CGFloat) -> String {
        let bucket = Self.bucketedPixelSize(maxPixelSize)
        return "\(Self.diskCacheVersion)|mem|\(kind.rawValue)|\(bucket)|\(url.absoluteString)"
    }

    private func encodeKey(_ raw: String) -> String {
        // Keep existing short cache names, but never exceed the filesystem
        // component limit for long CDN URLs and query strings.
        let bytes = Data(raw.utf8)
        let key = bytes.count > 189 ? Data(SHA256.hash(data: bytes)) : bytes
        return key.base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
    }

    private func diskURL(forKey key: String) -> URL {
        rootURL.appendingPathComponent(key, isDirectory: false)
    }

    private func touch(_ url: URL) {
        try? fileManager.setAttributes(
            [.modificationDate: Date()],
            ofItemAtPath: url.path
        )
    }
}
