import Foundation

/// Infers Author → Album → Images hierarchy from archive-relative image paths.
enum GalleryHierarchyPlanner: Sendable {
    private nonisolated static let flatNumberedRegex = try! NSRegularExpression(
        pattern: #"^(\d+)_(\d+)\.(jpg|jpeg|png|webp|gif)$"#,
        options: [.caseInsensitive]
    )

    /// Returns `true` when every image path conforms to HoneyBox numbered layout
    /// (`album_image.ext` or `albumDir/imageNum.ext`).
    nonisolated static func isUniformHoneyBoxNumberedLayout(paths: [String]) -> Bool {
        guard !paths.isEmpty else { return false }
        for path in paths {
            guard parseHoneyBoxIndices(path: path) != nil else { return false }
        }
        return true
    }

    nonisolated static func parseHoneyBoxIndices(path: String) -> (album: Int, image: Int, ext: String)? {
        guard let parts = ArchivePathRules.pathComponents(of: path) else { return nil }
        let base = parts.fileName
        let ns = base as NSString
        let len = ns.length
        if let match = flatNumberedRegex.firstMatch(in: base, range: NSRange(location: 0, length: len)),
           match.numberOfRanges == 4,
           let r1 = Range(match.range(at: 1), in: base),
           let r2 = Range(match.range(at: 2), in: base),
           let r3 = Range(match.range(at: 3), in: base),
           let album = Int(base[r1]),
           let image = Int(base[r2])
        {
            return (album, image, String(base[r3]).lowercased())
        }

        guard parts.directories.count >= 1,
              let album = Int(parts.directories[parts.directories.count - 1])
        else { return nil }

        let stem = (base as NSString).deletingPathExtension
        guard let image = Int(stem) else { return nil }
        let ext = (base as NSString).pathExtension.lowercased()
        let norm = ext == "jpeg" ? "jpg" : ext
        guard ArchivePathRules.allowedImageExtensions.contains(norm)
                || ArchivePathRules.allowedImageExtensions.contains(ext)
        else { return nil }
        return (album, image, norm)
    }

    /// Build a hierarchical manifest from image paths (junk already filtered by caller).
    nonisolated static func plan(paths: [String], packageBaseName: String) -> GalleryImportManifest {
        let normalized = paths
            .filter(ArchivePathRules.isSupportedImagePath)
            .map { $0.replacingOccurrences(of: "\\", with: "/") }

        let buckets = bucketByAuthorAndAlbum(normalized)

        var authors: [GalleryAuthorPlan] = []
        for key in buckets.keys.sorted(by: authorKeySort) {
            let albumMap = buckets[key] ?? [:]
            var albums: [GalleryAlbumPlan] = []
            for folder in albumMap.keys.sorted(by: albumFolderSort) {
                let rawImages = albumMap[folder] ?? []
                let ordered = rawImages.sorted {
                    ImageOrderKey(fileName: $0.fileName) < ImageOrderKey(fileName: $1.fileName)
                }
                albums.append(
                    GalleryAlbumPlan(
                        folderName: folder,
                        importFolderKey: AlbumIdentity.importFolderKey(from: folder),
                        displayTitle: AlbumDateParser.displayTitle(from: folder),
                        releaseDate: AlbumDateParser.releaseDate(from: folder),
                        images: ordered
                    )
                )
            }
            let suggested: String?
            switch key {
            case .unresolved:
                suggested = nil
            case .named(let name):
                suggested = name
            }
            authors.append(GalleryAuthorPlan(suggestedName: suggested, albums: albums))
        }

        if authors.isEmpty {
            let title = packageBaseName.isEmpty ? "Imported" : packageBaseName
            authors = [
                GalleryAuthorPlan(
                    suggestedName: nil,
                    albums: [
                        GalleryAlbumPlan(
                            folderName: title,
                            importFolderKey: AlbumIdentity.importFolderKey(from: title),
                            displayTitle: AlbumDateParser.displayTitle(from: title),
                            releaseDate: AlbumDateParser.releaseDate(from: title),
                            images: []
                        )
                    ]
                )
            ]
        }

        return GalleryImportManifest(
            authors: authors,
            packageBaseName: packageBaseName,
            totalImageCount: normalized.count
        )
    }

    // MARK: - Internals

    private enum AuthorBucketKey: Hashable {
        case unresolved
        case named(String)
    }

    private nonisolated static func bucketByAuthorAndAlbum(
        _ paths: [String]
    ) -> [AuthorBucketKey: [String: [GallerySourceImage]]] {
        var result: [AuthorBucketKey: [String: [GallerySourceImage]]] = [:]

        let topLevelNames = Set(paths.compactMap { path -> String? in
            ArchivePathRules.pathComponents(of: path)?.directories.first
        })
        let topLevelsAreDates = !topLevelNames.isEmpty
            && topLevelNames.allSatisfy(AlbumDateParser.looksLikeDateFolder)

        let maxDepth = paths.compactMap { ArchivePathRules.pathComponents(of: $0)?.directories.count }.max() ?? 0

        for path in paths {
            guard let parts = ArchivePathRules.pathComponents(of: path) else { continue }
            let image = GallerySourceImage(relativePath: path, fileName: parts.fileName)
            let dirs = parts.directories

            let authorKey: AuthorBucketKey
            let albumFolder: String

            if dirs.isEmpty {
                // Flat images at archive root → one synthetic album.
                authorKey = .unresolved
                albumFolder = "Imported"
            } else if dirs.count == 1 || topLevelsAreDates || maxDepth <= 1 {
                // `Album/file` (including date folders at root).
                authorKey = .unresolved
                albumFolder = dirs[0]
            } else {
                // `Author/…/Album/file` — author is the first component, album is the file's parent.
                authorKey = .named(dirs[0])
                albumFolder = dirs[dirs.count - 1]
            }

            result[authorKey, default: [:]][albumFolder, default: []].append(image)
        }

        return result
    }

    private nonisolated static func authorKeySort(_ lhs: AuthorBucketKey, _ rhs: AuthorBucketKey) -> Bool {
        switch (lhs, rhs) {
        case (.unresolved, .unresolved): return false
        case (.unresolved, _): return true
        case (_, .unresolved): return false
        case (.named(let a), .named(let b)): return NaturalSort.isAscending(a, b)
        }
    }

    /// Albums: newest date first, else natural name ascending.
    private nonisolated static func albumFolderSort(_ lhs: String, _ rhs: String) -> Bool {
        let ld = AlbumDateParser.releaseDate(from: lhs)
        let rd = AlbumDateParser.releaseDate(from: rhs)
        switch (ld, rd) {
        case let (l?, r?):
            if l != r { return l > r }
            return NaturalSort.isAscending(lhs, rhs)
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            return NaturalSort.isAscending(lhs, rhs)
        }
    }
}
