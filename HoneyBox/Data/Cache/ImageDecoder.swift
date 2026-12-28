import Foundation
import ImageIO
import UIKit

/// Keep expensive ImageIO work off the cache actor and bound parallel bitmap allocations.
actor ImageDecodeWorker {
    func decode(_ data: Data, maxPixelSize: CGFloat, animated: Bool) throws -> ImageAsset? {
        try Task.checkCancellation()
        return ImageDecoder.decode(data: data, maxPixelSize: maxPixelSize, includeAnimation: animated)
    }
}

/// A poster is always available, including while its animation is off screen.
nonisolated final class ImageAsset: Sendable {
    let poster: UIImage
    let animation: ImageAnimation?
    let memoryCost: Int

    init(poster: UIImage, animation: ImageAnimation? = nil, encodedBytes: Int = 0) {
        self.poster = poster
        self.animation = animation
        self.memoryCost = ImageDecoder.memoryCost(for: poster) + (animation == nil ? 0 : encodedBytes)
    }
}

enum ImageDecoder {
    /// Header-only check so prefetch can reject non-image payloads without decoding.
    nonisolated static func isImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }

    nonisolated static func decode(data: Data, maxPixelSize: CGFloat, includeAnimation: Bool) -> ImageAsset? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let poster = thumbnail(source, index: 0, maxPixelSize: maxPixelSize) else {
            return UIImage(data: data).map { ImageAsset(poster: $0) }
        }
        let animation = includeAnimation ? ImageAnimation(source: source, maxPixelSize: maxPixelSize) : nil
        return ImageAsset(poster: poster, animation: animation, encodedBytes: data.count)
    }

    nonisolated static func thumbnail(_ source: CGImageSource, index: Int, maxPixelSize: CGFloat) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixelSize, 1),
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    nonisolated static func memoryCost(for image: UIImage) -> Int {
        guard let cgImage = image.cgImage else {
            return max(1, Int(image.size.width * image.size.height * 4))
        }
        return cgImage.bytesPerRow * cgImage.height
    }
}
