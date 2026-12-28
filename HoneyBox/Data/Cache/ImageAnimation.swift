import ImageIO
import UIKit

/// ImageIO owns the encoded data. Each player requests just its next frame.
actor ImageAnimation {
    struct Frame: Sendable {
        let index: Int
        let image: UIImage
        let duration: Duration
    }

    private let source: CGImageSource
    private let count: Int
    private let maxPixelSize: CGFloat
    nonisolated let firstDuration: Duration

    init?(source: CGImageSource, maxPixelSize: CGFloat) {
        let count = CGImageSourceGetCount(source)
        // Exclude multi-page documents and still photos with auxiliary images.
        guard count > 1, let delay = Self.delay(source, index: 0) else { return nil }
        self.source = source
        self.count = count
        self.maxPixelSize = maxPixelSize
        firstDuration = delay
    }

    func next(after index: Int, poster: UIImage) -> Frame? {
        guard !Task.isCancelled else { return nil }
        let next = (index + 1) % count
        if next == 0 { return Frame(index: 0, image: poster, duration: firstDuration) }
        guard let image = ImageDecoder.thumbnail(source, index: next, maxPixelSize: maxPixelSize) else {
            return nil
        }
        let duration = Self.delay(source, index: next) ?? firstDuration
        CGImageSourceRemoveCacheAtIndex(source, next)
        return Frame(index: next, image: image, duration: duration)
    }

    /// Avoid decoding frames or downloading a large still when its header settles the question.
    nonisolated static func isAnimated(_ data: Data, complete: Bool) -> Bool? {
        if !complete {
            if data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) {
                // In APNG the animation control chunk must precede the first image data.
                var offset = 8
                while offset + 8 <= data.count {
                    let type = data[offset + 4 ..< offset + 8]
                    if type.elementsEqual("IDAT".utf8) { return false }
                    if type.elementsEqual("acTL".utf8), offset + 12 <= data.count {
                        return data[offset + 8 ..< offset + 12].reduce(0) { $0 * 256 + Int($1) } > 1
                    }
                    let length = data[offset ..< offset + 4].reduce(0) { $0 * 256 + Int($1) }
                    offset += 12 + length
                }
                return nil
            }
            if data.count > 20, data[8..<12].elementsEqual("WEBP".utf8) {
                return data[12..<16].elementsEqual("VP8X".utf8) && data[20] & 0x02 != 0
            }
            if data.starts(with: [0xff, 0xd8]) { return false }
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        if CGImageSourceGetCount(source) > 1, delay(source, index: 0) != nil { return true }
        return complete ? false : nil
    }

    private nonisolated static func delay(_ source: CGImageSource, index: Int) -> Duration? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return nil
        }
        // Identify the container from the bytes, including extensionless /api/media URLs.
        let formats = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
            (kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSUnclampedDelayTime, kCGImagePropertyHEICSDelayTime),
            (kCGImagePropertyAVISDictionary, kCGImagePropertyHEICSUnclampedDelayTime, kCGImagePropertyHEICSDelayTime)
        ]
        for (format, rawKey, key) in formats {
            guard let metadata = properties[format] as? [CFString: Any] else { continue }
            let delay = (metadata[rawKey] as? Double) ?? (metadata[key] as? Double) ?? 0
            guard delay.isFinite, delay > 0, delay < 86_400 else { return .milliseconds(100) }
            return .seconds(max(delay, 1.0 / 120))
        }
        return nil
    }
}
