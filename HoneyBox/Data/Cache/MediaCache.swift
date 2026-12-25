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

    private let memory = NSCache<NSString, UIImage>()
    private let fileManager = FileManager.default
    private let rootURL: URL
    private var limitBytes: Int64
    // Conservative free space from the last LRU scan. Avoid walking the cache
    // directory for each thumbnail, avatar and photo in a prefetch batch.
    private var remainingDiskBytes: Int64 = 0
    private let ioSession: URLSession
    private weak var connection: ServerConnectionManager?
    private var inflightDownloads: [String: Task<Data, Error>] = [:]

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
            // Drop previous unversioned / older cache folders if present.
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
        memory.removeAllObjects()
        for (_, task) in inflightDownloads {
            task.cancel()
        }
        inflightDownloads.removeAll()
        try? fileManager.removeItem(at: rootURL)
        try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        remainingDiskBytes = 0
    }

    /// Fetch encoded bytes only. If the user swipes here mid-download, image(for:)
    /// joins the same request and decodes at the actual viewport size.
    func prefetch(url: URL, kind: MediaCacheKind) async {
        let fileURL = diskURL(forKey: diskCacheKey(for: url, kind: kind))
        guard !fileManager.fileExists(atPath: fileURL.path),
              let data = try? await downloadData(from: url),
              !fileManager.fileExists(atPath: fileURL.path),
              ImageDecoder.isImage(data) else { return }
        store(data, at: fileURL)
    }

    func image(
        for url: URL,
        kind: MediaCacheKind,
        maxPixelSize: CGFloat
    ) async throws -> UIImage {
        let memKey = memoryCacheKey(for: url, kind: kind, maxPixelSize: maxPixelSize)
        if let cached = memory.object(forKey: memKey as NSString) {
            return cached
        }

        let diskKey = diskCacheKey(for: url, kind: kind)
        let fileURL = diskURL(forKey: diskKey)
        if let data = try? Data(contentsOf: fileURL) {
            if let image = ImageDecoder.downsample(data: data, maxPixelSize: maxPixelSize) {
                touch(fileURL)
                memory.setObject(image, forKey: memKey as NSString, cost: ImageDecoder.memoryCost(for: image))
                return image
            }
            try? fileManager.removeItem(at: fileURL)
        }

        let data = try await downloadData(from: url)
        guard let image = ImageDecoder.downsample(data: data, maxPixelSize: maxPixelSize) else {
            throw URLError(.cannotDecodeContentData)
        }

        // A prefetch or another decode size may already have saved the shared download.
        if !fileManager.fileExists(atPath: fileURL.path) {
            store(data, at: fileURL)
        }
        memory.setObject(image, forKey: memKey as NSString, cost: ImageDecoder.memoryCost(for: image))
        return image
    }

    // MARK: - Downloads

    private func downloadData(from url: URL) async throws -> Data {
        let key = url.absoluteString
        if let existing = inflightDownloads[key] {
            return try await existing.value
        }

        let task = Task<Data, Error> {
            do {
                return try await fetch(url)
            } catch {
                guard NetworkRecovery.isTransportFailure(error) else { throw error }
                try await Task.sleep(for: .milliseconds(350))
                if let connection, !(await connection.shouldRetryMedia(url)) { throw error }
                try Task.checkCancellation()
                return try await fetch(url)
            }
        }
        inflightDownloads[key] = task
        defer { inflightDownloads[key] = nil }
        return try await task.value
    }

    private func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await ioSession.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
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

    private func store(_ data: Data, at fileURL: URL) {
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return
        }
        remainingDiskBytes -= Int64(data.count)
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
        let doomed = Set(Self.evictLRU(entries: entries, limitBytes: limitBytes))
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
        raw.data(using: .utf8)!.base64EncodedString()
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
