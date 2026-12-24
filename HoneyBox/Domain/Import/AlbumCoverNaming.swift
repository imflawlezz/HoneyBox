import Foundation

/// Single place for deriving thumbnail names from library image file names.
enum AlbumCoverNaming: Sendable {
    nonisolated static func thumbnailFileName(forImageFileName imageFileName: String) -> String {
        let stem = (imageFileName as NSString).deletingPathExtension
        if stem.hasPrefix("img_") {
            let suffix = stem.dropFirst(4)
            return "thumb_\(suffix).jpg"
        }
        return "thumb_\(stem).jpg"
    }

    nonisolated static func coverThumbnailFileName(fromOrderedImages images: [String]) -> String? {
        guard let first = images.first else { return nil }
        return thumbnailFileName(forImageFileName: first)
    }
}
