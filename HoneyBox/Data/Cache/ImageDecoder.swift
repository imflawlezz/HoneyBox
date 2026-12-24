import Foundation
import ImageIO
import UIKit

enum ImageDecoder {
    /// Downsamples image data via ImageIO for display, avoiding full-resolution decode spikes.
    nonisolated static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary) else {
            return UIImage(data: data)
        }

        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixelSize, 1),
        ]

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return UIImage(data: data)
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
