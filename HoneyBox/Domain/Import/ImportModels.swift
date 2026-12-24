import Foundation

struct ImportReport: Sendable {
    var importedImages: Int
    var skippedInvalidNames: Int
    var skippedDuplicates: Int
    var albumsTouched: Set<String>
    var messages: [String]
}

enum ImportProgressPhase: String, Sendable {
    case copying
    case thumbnails
}

enum ImportGalleryError: Error, LocalizedError {
    case emptyTitle
    case noImages
    case authorRequired

    var errorDescription: String? {
        switch self {
        case .emptyTitle: "Enter a gallery name."
        case .noImages: "No images to import."
        case .authorRequired: "Choose or create an artist for this import."
        }
    }
}

protocol LibraryImporting: Sendable {
    func importFiles(
        authorId: String,
        fileURLs: [URL],
        onProgress: (@MainActor (ImportProgressPhase, Int, Int, String) -> Void)?
    ) async throws -> ImportReport

    func importNewGallery(
        authorId: String,
        displayTitle: String,
        fileURLs: [URL],
        onProgress: (@MainActor (ImportProgressPhase, Int, Int, String) -> Void)?
    ) async throws -> ImportReport

    func appendLooseImages(
        authorId: String,
        albumId: String,
        fileURLs: [URL]
    ) async throws -> ImportReport

    /// Import a staged hierarchical Author → Album → Images plan (zip / folder tree).
    /// `authorIds` must align 1:1 with `staged.manifest.authors`.
    func importHierarchical(
        staged: StagedGalleryImport,
        authorIds: [String],
        onProgress: (@MainActor (ImportProgressPhase, Int, Int, String) -> Void)?
    ) async throws -> ImportReport
}
