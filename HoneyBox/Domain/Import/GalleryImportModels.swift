import Foundation

/// One image discovered in an archive or folder tree (path only — no file bytes).
struct GallerySourceImage: Hashable, Sendable {
    /// Archive-relative path using `/` separators (stable import origin key).
    var relativePath: String
    var fileName: String
}

/// Planned album under an author bucket.
struct GalleryAlbumPlan: Hashable, Sendable {
    /// Original folder name from the archive.
    var folderName: String
    /// Stable matching key (`YYYY-MM-DD` or lowercased title).
    var importFolderKey: String
    var displayTitle: String
    var releaseDate: Date?
    /// Images already ordered for import.
    var images: [GallerySourceImage]

    nonisolated var stableAlbumId: String {
        AlbumIdentity.stableAlbumId(folderKey: importFolderKey)
    }
}

/// Planned author bucket. `suggestedName == nil` means the UI must pick / create an author.
struct GalleryAuthorPlan: Hashable, Sendable {
    var suggestedName: String?
    var albums: [GalleryAlbumPlan]
}

/// Full hierarchical import plan inferred from archive entry paths.
struct GalleryImportManifest: Hashable, Sendable {
    var authors: [GalleryAuthorPlan]
    /// Zip / package file basename without extension (fallback author or single-gallery title).
    var packageBaseName: String
    var totalImageCount: Int

    nonisolated var needsAuthorSelection: Bool {
        authors.contains { $0.suggestedName == nil || ($0.suggestedName?.isEmpty ?? true) }
    }

    nonisolated var primarySuggestedAuthorName: String? {
        let names = authors.compactMap(\.suggestedName).filter { !$0.isEmpty }
        if names.count == 1 { return names[0] }
        return nil
    }
}

/// Staged on-disk result ready for `ImportService` (files extracted under a session directory).
struct StagedGalleryImport: Sendable {
    var manifest: GalleryImportManifest
    /// Maps `GallerySourceImage.relativePath` → extracted file URL.
    var stagedFilesByRelativePath: [String: URL]
    var sessionDirectory: URL
}

/// HoneyBox legacy numbered pack (`N_M.ext` / `N/M.ext`) staged for `importFiles`.
struct StagedNumberedImport: Sendable {
    var files: [URL]
    var sessionDirectory: URL
}

enum PreparedGalleryImport: Sendable {
    case hierarchical(StagedGalleryImport)
    case honeyBoxNumbered(StagedNumberedImport)
}
