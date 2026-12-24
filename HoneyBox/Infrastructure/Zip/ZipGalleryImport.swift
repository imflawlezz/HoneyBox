import Foundation
import ZIPFoundation

enum ZipGalleryImportError: Error, LocalizedError {
    case invalidArchive
    case noImagesInArchive
    case honeyBoxBackupUseSettingsRestore

    var errorDescription: String? {
        switch self {
        case .invalidArchive:
            "The selected file is not a readable .zip archive."
        case .noImagesInArchive:
            "No supported images were found in the archive (jpg, png, webp, gif)."
        case .honeyBoxBackupUseSettingsRestore:
            "This .zip looks like a full HoneyBox library backup. Restore it from Settings instead."
        }
    }
}

/// Scans and extracts creator gallery archives into a staged hierarchical (or numbered) import.
enum ZipGalleryImport {
    /// Prepare a gallery zip: detect HoneyBox numbered packs vs Author/Album folder trees.
    /// Extraction is sequential (one entry at a time) to keep peak memory low for multi‑GB archives.
    static func prepareImport(
        zipURL: URL,
        onProgress: (@Sendable (Int, Int, String) -> Void)? = nil
    ) throws -> PreparedGalleryImport {
        let archive: Archive
        do {
            archive = try Archive(url: zipURL, accessMode: .read)
        } catch {
            throw ZipGalleryImportError.invalidArchive
        }

        if looksLikeHoneyBoxFullBackup(archive: archive) {
            throw ZipGalleryImportError.honeyBoxBackupUseSettingsRestore
        }

        let imageEntries = allImageFileEntries(in: archive)
        guard !imageEntries.isEmpty else {
            throw ZipGalleryImportError.noImagesInArchive
        }

        let paths = imageEntries.map(\.path)
        let packageBaseName = zipURL.deletingPathExtension().lastPathComponent

        if GalleryHierarchyPlanner.isUniformHoneyBoxNumberedLayout(paths: paths) {
            let (files, session) = try extractNumberedToStaging(
                archive: archive,
                entries: imageEntries,
                onProgress: onProgress
            )
            return .honeyBoxNumbered(StagedNumberedImport(files: files, sessionDirectory: session))
        }

        let manifest = GalleryHierarchyPlanner.plan(paths: paths, packageBaseName: packageBaseName)
        let (stagedMap, session) = try extractHierarchicalToStaging(
            archive: archive,
            entries: imageEntries,
            onProgress: onProgress
        )
        return .hierarchical(
            StagedGalleryImport(
                manifest: manifest,
                stagedFilesByRelativePath: stagedMap,
                sessionDirectory: session
            )
        )
    }

    // MARK: - Extract

    private static func makeSessionRoot() throws -> URL {
        let session = UUID().uuidString
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(ImportSecurityStaging.stagingFolderName, isDirectory: true)
            .appendingPathComponent(session, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private static func extractNumberedToStaging(
        archive: Archive,
        entries: [Entry],
        onProgress: (@Sendable (Int, Int, String) -> Void)?
    ) throws -> (files: [URL], sessionDirectory: URL) {
        let root = try makeSessionRoot()
        var structured: [(album: Int, image: Int, ext: String, entry: Entry)] = []
        var seen = Set<String>()
        for entry in entries {
            guard let triple = GalleryHierarchyPlanner.parseHoneyBoxIndices(path: entry.path) else { continue }
            let key = "\(triple.album)_\(triple.image)"
            guard seen.insert(key).inserted else { continue }
            structured.append((triple.album, triple.image, triple.ext, entry))
        }
        structured.sort {
            if $0.album != $1.album { return $0.album < $1.album }
            return $0.image < $1.image
        }

        let total = structured.count
        var files: [URL] = []
        files.reserveCapacity(total)

        do {
            for (i, item) in structured.enumerated() {
                let slotDir = root.appendingPathComponent(String(format: "%06d", i), isDirectory: true)
                try FileManager.default.createDirectory(at: slotDir, withIntermediateDirectories: true)
                let destName = "\(item.album)_\(item.image).\(item.ext)"
                let dest = slotDir.appendingPathComponent(destName, isDirectory: false)
                _ = try archive.extract(item.entry, to: dest)
                files.append(dest)
                onProgress?(i + 1, total, destName)
            }
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }

        return (files, root)
    }

    /// Extract while preserving archive-relative paths under the session directory
    /// so hierarchical import can resolve files by `relativePath`.
    private static func extractHierarchicalToStaging(
        archive: Archive,
        entries: [Entry],
        onProgress: (@Sendable (Int, Int, String) -> Void)?
    ) throws -> (stagedFilesByRelativePath: [String: URL], sessionDirectory: URL) {
        let root = try makeSessionRoot()
        let total = entries.count
        var map: [String: URL] = [:]
        map.reserveCapacity(total)

        do {
            for (i, entry) in entries.enumerated() {
                let relative = entry.path.replacingOccurrences(of: "\\", with: "/")
                let dest = try ArchivePathRules.destinationURL(root: root, entryPath: relative)
                let parent = dest.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                _ = try archive.extract(entry, to: dest)
                map[relative] = dest
                onProgress?(i + 1, total, (relative as NSString).lastPathComponent)
            }
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }

        return (map, root)
    }

    // MARK: - Archive helpers

    private static func looksLikeHoneyBoxFullBackup(archive: Archive) -> Bool {
        var hasRootIndex = false
        var hasAuthorsContent = false
        for entry in archive {
            let parts = entry.path.split(separator: "/").map(String.init).filter { !$0.isEmpty }
            if parts.count == 1, parts[0].lowercased() == StoragePaths.indexFileName.lowercased() {
                hasRootIndex = true
            }
            if let first = parts.first?.lowercased(), first == StoragePaths.authorsFolderName.lowercased() {
                if parts.count >= 2 || entry.type == .directory {
                    hasAuthorsContent = true
                }
            }
        }
        return hasRootIndex && hasAuthorsContent
    }

    private static func allImageFileEntries(in archive: Archive) -> [Entry] {
        var out: [Entry] = []
        for entry in archive {
            guard entry.type == .file else { continue }
            guard ArchivePathRules.isSupportedImagePath(entry.path) else { continue }
            out.append(entry)
        }
        return out
    }
}
