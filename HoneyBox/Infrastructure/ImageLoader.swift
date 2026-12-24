import Foundation
import ImageIO
import UIKit

enum ImageLoaderError: Error {
    case cannotCreateImageSource
    case cannotDecodeImage
}

final class ImageLoader: @unchecked Sendable {
    /// File layout only; safe to use from background (e.g. import thumbnails).
    nonisolated private let storage: StorageService
    private let thumbCache = NSCache<NSString, UIImage>()
    private let fullCache = NSCache<NSString, UIImage>()
    /// Bounded decoder pool — large PNG libraries must not decode unbounded in parallel.
    private let decodeSemaphore = DispatchSemaphore(value: 4)
    private let queue = DispatchQueue(label: "dev.imflawlezz.HoneyBox.ImageLoader", qos: .userInitiated, attributes: .concurrent)

    /// Viewer decode edge; screen-sized is enough for fit-to-screen + moderate zoom.
    nonisolated static let fullDecodeMaxPixel: CGFloat = 2048

    init(storage: StorageService) {
        self.storage = storage
        thumbCache.countLimit = 300
        thumbCache.totalCostLimit = 96 * 1024 * 1024
        fullCache.countLimit = 12
        fullCache.totalCostLimit = 128 * 1024 * 1024
    }

    private func cacheKey(authorId: String, albumId: String, fileName: String, kind: String) -> NSString {
        "\(authorId)/\(albumId)/\(kind)/\(fileName)" as NSString
    }

    func invalidateCaches() {
        thumbCache.removeAllObjects()
        fullCache.removeAllObjects()
    }

    func evict(authorId: String, albumId: String, fileName: String) {
        let thumbName = AlbumCoverNaming.thumbnailFileName(forImageFileName: fileName)
        let prefixes = [
            "\(authorId)/\(albumId)/f/\(fileName)",
            "\(authorId)/\(albumId)/t/\(thumbName)",
        ]
        // NSCache has no prefix API — clear full cache entry by known key; thumbs use variable edges.
        fullCache.removeObject(forKey: cacheKey(authorId: authorId, albumId: albumId, fileName: fileName, kind: "f"))
        // Drop all thumb variants by clearing when unsure of edge (cheap vs wrong image).
        for edge in [280, 360, 420, 512, 720, 900, 1100] as [Int] {
            let key = "\(authorId)/\(albumId)/t/\(thumbName)/\(edge)" as NSString
            thumbCache.removeObject(forKey: key)
        }
        _ = prefixes
    }

    func imageURL(authorId: String, albumId: String, fileName: String) -> URL {
        StoragePaths.imagesDirectory(root: storage.rootURL, authorId: authorId, albumId: albumId)
            .appendingPathComponent(fileName, isDirectory: false)
    }

    func thumbnailURL(authorId: String, albumId: String, fileName: String) -> URL {
        StoragePaths.thumbnailsDirectory(root: storage.rootURL, authorId: authorId, albumId: albumId)
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// Extensions that *may* be animated; still verify frame count before loading playback metadata.
    static func supportsAnimatedPlaybackExtension(_ ext: String) -> Bool {
        switch ext.lowercased() {
        case "gif", "webp", "png": return true
        default: return false
        }
    }

    func loadThumbnailUIImage(
        authorId: String,
        albumId: String,
        thumbFileName: String,
        decodeMaxEdge: CGFloat = 280
    ) async throws -> UIImage? {
        let edge = min(max(64, decodeMaxEdge), 1024)
        let key = "\(authorId)/\(albumId)/t/\(thumbFileName)/\(Int(edge))" as NSString
        if let hit = thumbCache.object(forKey: key) { return hit }
        let url = thumbnailURL(authorId: authorId, albumId: albumId, fileName: thumbFileName)
        let image = try await decodeDownsampled(url: url, maxPixel: edge)
        if let image {
            thumbCache.setObject(image, forKey: key, cost: imageCost(image))
        }
        return image
    }

    func loadFullUIImage(ref: ImageRef) async throws -> UIImage? {
        let key = cacheKey(authorId: ref.authorId, albumId: ref.albumId, fileName: ref.fileName, kind: "f")
        if let hit = fullCache.object(forKey: key) { return hit }
        let url = imageURL(authorId: ref.authorId, albumId: ref.albumId, fileName: ref.fileName)
        let ext = (ref.fileName as NSString).pathExtension.lowercased()
        if Self.supportsAnimatedPlaybackExtension(ext) {
            let image = try await decodeAnimatedRepresentativeForFullCache(url: url, ext: ext)
            if let image {
                fullCache.setObject(image, forKey: key, cost: imageCost(image))
                return image
            }
        }
        let image = try await decodeDownsampled(url: url, maxPixel: Self.fullDecodeMaxPixel)
        if let image {
            fullCache.setObject(image, forKey: key, cost: imageCost(image))
        }
        return image
    }

    func loadFullCGImage(ref: ImageRef) async throws -> CGImage? {
        try await loadFullUIImage(ref: ref)?.cgImage
    }

    func loadThumbnailCGImage(
        authorId: String,
        albumId: String,
        thumbFileName: String,
        decodeMaxEdge: CGFloat = 280
    ) async throws -> CGImage? {
        try await loadThumbnailUIImage(
            authorId: authorId,
            albumId: albumId,
            thumbFileName: thumbFileName,
            decodeMaxEdge: decodeMaxEdge
        )?.cgImage
    }

    func loadDownsampledCGImage(url: URL, maxPixel: CGFloat) async throws -> CGImage? {
        try await decodeDownsampled(url: url, maxPixel: maxPixel)?.cgImage
    }

    func loadAnimatedRaster(ref: ImageRef, maxFrames: Int = AnimatedRasterDecoder.defaultMaxPlaybackFrames) async throws -> AnimatedGIF? {
        let url = imageURL(authorId: ref.authorId, albumId: ref.albumId, fileName: ref.fileName)
        let ext = (ref.fileName as NSString).pathExtension.lowercased()
        guard Self.supportsAnimatedPlaybackExtension(ext) else { return nil }
        return try await withCheckedThrowingContinuation { cont in
            queue.async {
                self.decodeSemaphore.wait()
                defer { self.decodeSemaphore.signal() }
                cont.resume(with: Result {
                    // Skip expensive metadata for single-frame PNG/WebP.
                    if ext == "png" || ext == "webp" {
                        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                              CGImageSourceGetCount(source) > 1
                        else { return nil }
                    }
                    return try AnimatedRasterDecoder.loadPlaybackMetadata(
                        url: url,
                        ext: ext,
                        maxPlaybackFrames: maxFrames,
                        maxDecodedPixelDimension: 2048
                    )
                })
            }
        }
    }

    nonisolated func generateThumbnailJPEG(fromImageAt source: URL, to destination: URL, maxPixel: CGFloat = 768, quality: CGFloat = 0.88) throws {
        try storage.createDirectory(at: destination.deletingLastPathComponent())
        guard let data = try Self.downsampledJPEGData(url: source, maxPixel: maxPixel, quality: quality) else {
            throw ImageLoaderError.cannotDecodeImage
        }
        try data.write(to: destination, options: .atomic)
    }

    private func imageCost(_ image: UIImage) -> Int {
        let scale = max(image.scale, 1)
        return Int(image.size.width * scale * image.size.height * scale * 4)
    }

    private func decodeDownsampled(url: URL, maxPixel: CGFloat) async throws -> UIImage? {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                self.decodeSemaphore.wait()
                defer { self.decodeSemaphore.signal() }
                do {
                    let img = try Self.downsampledUIImage(url: url, maxPixel: maxPixel)
                    cont.resume(returning: img)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    private func decodeAnimatedRepresentativeForFullCache(url: URL, ext: String) async throws -> UIImage? {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                self.decodeSemaphore.wait()
                defer { self.decodeSemaphore.signal() }
                let sourceOptions: [NSString: Any] = [kCGImageSourceShouldCache: false]
                guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
                    cont.resume(returning: nil)
                    return
                }
                let count = CGImageSourceGetCount(source)
                guard count > 0 else {
                    cont.resume(returning: nil)
                    return
                }
                let useFirstFrame: Bool
                switch ext.lowercased() {
                case "gif":
                    useFirstFrame = true
                case "webp", "png":
                    useFirstFrame = count > 1
                default:
                    useFirstFrame = false
                }
                guard useFirstFrame else {
                    cont.resume(returning: nil)
                    return
                }
                let thumbOpts: [NSString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: false,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: Int(Self.fullDecodeMaxPixel)
                ]
                guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) else {
                    cont.resume(returning: nil)
                    return
                }
                cont.resume(returning: UIImage(cgImage: cg))
            }
        }
    }

    /// ImageIO thumbnail from URL — avoids loading the whole file into `Data`.
    private nonisolated static func downsampledUIImage(url: URL, maxPixel: CGFloat) throws -> UIImage? {
        let options: [NSString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options as CFDictionary) else {
            return nil
        }
        return thumbnailUIImage(from: source, maxPixel: maxPixel)
    }

    private nonisolated static func downsampledJPEGData(url: URL, maxPixel: CGFloat, quality: CGFloat) throws -> Data? {
        guard let image = try downsampledUIImage(url: url, maxPixel: maxPixel),
              let jpeg = image.jpegData(compressionQuality: quality)
        else { return nil }
        return jpeg
    }

    private nonisolated static func thumbnailUIImage(from source: CGImageSource, maxPixel: CGFloat) -> UIImage? {
        let maxSize = max(1, Int(maxPixel))
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [NSString: Any],
           let width = props[kCGImagePropertyPixelWidth] as? CGFloat,
           let height = props[kCGImagePropertyPixelHeight] as? CGFloat
        {
            let maxSide = max(width, height)
            let scale = min(1, maxPixel / maxSide)
            let target = max(1, Int(max(width, height) * scale))
            let downOpts: [NSString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: false,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: target
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, downOpts as CFDictionary) {
                return UIImage(cgImage: cg)
            }
        }
        // Fallback when dimensions are missing.
        let downOpts: [NSString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, downOpts as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }
}

extension ImageLoader: ImageLoading {}
