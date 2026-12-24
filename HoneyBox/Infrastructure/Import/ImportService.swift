import Foundation

private struct ImportParsedFile: Hashable, Sendable {
    var albumNum: Int
    var imageNum: Int
    var url: URL
    var ext: String
}

final class ImportProgressReporter: @unchecked Sendable {
    private let onProgress: (@MainActor (ImportProgressPhase, Int, Int, String) -> Void)?
    private let copyTotal: Int
    private var copyDone = 0
    private var thumbTotal = 0
    private var thumbDone = 0

    init(copyTotal: Int, onProgress: (@MainActor (ImportProgressPhase, Int, Int, String) -> Void)?) {
        let c = max(1, copyTotal)
        self.copyTotal = c
        self.onProgress = onProgress
    }

    func copyStep(_ message: String) async {
        copyDone = min(copyDone + 1, copyTotal)
        await report(.copying, copyDone, copyTotal, message)
    }

    func addPlannedThumbnails(_ count: Int) async {
        guard count > 0 else { return }
        thumbTotal += count
        await report(.thumbnails, thumbDone, max(1, thumbTotal), "Generating thumbnails…")
    }

    func thumbBatchCompleted(_ batchSize: Int) async {
        guard batchSize > 0 else { return }
        thumbDone = min(thumbDone + batchSize, max(thumbTotal, 1))
        await report(.thumbnails, thumbDone, max(1, thumbTotal), "Generating thumbnails…")
    }

    func finish(_ message: String) async {
        if thumbTotal > 0 {
            thumbDone = thumbTotal
            await report(.thumbnails, thumbDone, max(1, thumbTotal), message)
        } else {
            copyDone = copyTotal
            await report(.copying, copyDone, copyTotal, message)
        }
    }

    private func report(_ phase: ImportProgressPhase, _ done: Int, _ total: Int, _ msg: String) async {
        if let onProgress { await MainActor.run { onProgress(phase, done, total, msg) } }
    }
}

final class ImportService: Sendable, LibraryImporting {
    private let storage: StorageService
    private let index: IndexService
    private let images: ImageLoader

    init(storage: StorageService, index: IndexService, images: ImageLoader) {
        self.storage = storage
        self.index = index
        self.images = images
    }

    private static let fileNameRegex = try! NSRegularExpression(
        pattern: #"^(\d+)_(\d+)\.(jpg|jpeg|png|webp|gif)$"#,
        options: [.caseInsensitive]
    )

    private func metaEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private func transferIntoLibrary(from source: URL, to destination: URL) throws {
        if ImportSecurityStaging.isStagedFile(source) {
            try storage.moveItem(from: source, to: destination)
        } else {
            try storage.copyItem(from: source, to: destination)
        }
    }

    // MARK: - Numbered / loose file import

    func importFiles(
        authorId: String,
        fileURLs: [URL],
        onProgress: (@MainActor (ImportProgressPhase, Int, Int, String) -> Void)? = nil
    ) async throws -> ImportReport {
        var report = ImportReport(
            importedImages: 0,
            skippedInvalidNames: 0,
            skippedDuplicates: 0,
            albumsTouched: [],
            messages: []
        )

        var parsed: [ImportParsedFile] = []
        var loose: [URL] = []
        for url in fileURLs {
            let name = url.lastPathComponent
            guard let match = Self.fileNameRegex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
                  match.numberOfRanges == 4,
                  let r1 = Range(match.range(at: 1), in: name),
                  let r2 = Range(match.range(at: 2), in: name),
                  let r3 = Range(match.range(at: 3), in: name),
                  let albumNum = Int(name[r1]),
                  let imageNum = Int(name[r2])
            else {
                let ext = url.pathExtension.lowercased()
                let norm = ext == "jpeg" ? "jpg" : ext
                if ArchivePathRules.allowedImageExtensions.contains(norm)
                    || ArchivePathRules.allowedImageExtensions.contains(ext)
                {
                    loose.append(url)
                } else {
                    report.skippedInvalidNames += 1
                }
                continue
            }
            let ext = String(name[r3]).lowercased()
            parsed.append(ImportParsedFile(albumNum: albumNum, imageNum: imageNum, url: url, ext: ext))
        }

        let workUnits = parsed.count + loose.count
        let progress: ImportProgressReporter? = onProgress.map { cb in
            ImportProgressReporter(copyTotal: workUnits, onProgress: cb)
        }

        let grouped = Dictionary(grouping: parsed, by: \.albumNum)
        for (albumNum, items) in grouped.sorted(by: { $0.key < $1.key }) {
            let albumId = "album_\(albumNum)"
            let sorted = items.sorted { $0.imageNum < $1.imageNum }
            try await importAlbumGroup(
                authorId: authorId,
                albumId: albumId,
                albumNumber: albumNum,
                items: sorted,
                report: &report,
                progress: progress
            )
        }

        if !loose.isEmpty {
            let (albumId, displayTitle, order) = await nextLooseAlbumId(authorId: authorId)
            try await ensureAlbumMeta(
                authorId: authorId,
                albumId: albumId,
                order: order,
                displayTitle: displayTitle,
                releaseDate: nil,
                importFolderKey: nil
            )
            let looseReport = try await appendLooseImagesInternal(
                authorId: authorId,
                albumId: albumId,
                items: loose.map { LooseImportItem(url: $0, originKey: $0.lastPathComponent) },
                progress: progress
            )
            report.importedImages += looseReport.importedImages
            report.skippedDuplicates += looseReport.skippedDuplicates
            report.skippedInvalidNames += looseReport.skippedInvalidNames
            report.albumsTouched.formUnion(looseReport.albumsTouched)
            report.messages.append("Imported \(looseReport.importedImages) ungrouped photos into “\(displayTitle)”.")
        }

        await progress?.finish("Done")
        return report
    }

    func importNewGallery(
        authorId: String,
        displayTitle: String,
        fileURLs: [URL],
        onProgress: (@MainActor (ImportProgressPhase, Int, Int, String) -> Void)? = nil
    ) async throws -> ImportReport {
        let title = displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw ImportGalleryError.emptyTitle }
        guard !fileURLs.isEmpty else { throw ImportGalleryError.noImages }

        let snap = await index.snapshot()
        let existingOrders = (snap.albumsByAuthor[authorId] ?? []).map(\.order)
        let nextOrder = (existingOrders.max() ?? 0) + 1
        let albumId = "import_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(6))"

        let progress: ImportProgressReporter? = onProgress.map {
            ImportProgressReporter(copyTotal: fileURLs.count, onProgress: $0)
        }
        try await ensureAlbumMeta(
            authorId: authorId,
            albumId: albumId,
            order: nextOrder,
            displayTitle: title,
            releaseDate: AlbumDateParser.releaseDate(from: title),
            importFolderKey: AlbumIdentity.importFolderKey(from: title)
        )
        var report = try await appendLooseImagesInternal(
            authorId: authorId,
            albumId: albumId,
            items: fileURLs.map { LooseImportItem(url: $0, originKey: $0.lastPathComponent) },
            progress: progress
        )
        report.messages = ["Created “\(title)” with \(report.importedImages) image(s)."]
        await progress?.finish("Done")
        return report
    }

    func appendLooseImages(authorId: String, albumId: String, fileURLs: [URL]) async throws -> ImportReport {
        try await appendLooseImagesInternal(
            authorId: authorId,
            albumId: albumId,
            items: fileURLs.map { LooseImportItem(url: $0, originKey: $0.lastPathComponent) },
            progress: nil
        )
    }

    // MARK: - Hierarchical zip / folder import

    func importHierarchical(
        staged: StagedGalleryImport,
        authorIds: [String],
        onProgress: (@MainActor (ImportProgressPhase, Int, Int, String) -> Void)? = nil
    ) async throws -> ImportReport {
        precondition(
            authorIds.count == staged.manifest.authors.count,
            "authorIds must align with manifest.authors"
        )
        let totalImages = max(1, staged.manifest.totalImageCount)
        let progress = ImportProgressReporter(copyTotal: totalImages, onProgress: onProgress)
        var report = ImportReport(
            importedImages: 0,
            skippedInvalidNames: 0,
            skippedDuplicates: 0,
            albumsTouched: [],
            messages: []
        )

        for (authorPlan, authorId) in zip(staged.manifest.authors, authorIds) {
            for albumPlan in authorPlan.albums {
                let albumId = try await resolveOrCreateAlbum(
                    authorId: authorId,
                    plan: albumPlan
                )
                var items: [LooseImportItem] = []
                items.reserveCapacity(albumPlan.images.count)
                for source in albumPlan.images {
                    let key = source.relativePath.replacingOccurrences(of: "\\", with: "/")
                    guard let url = staged.stagedFilesByRelativePath[source.relativePath]
                            ?? staged.stagedFilesByRelativePath[key]
                    else {
                        report.skippedInvalidNames += 1
                        report.messages.append("Missing staged file: \(source.fileName)")
                        continue
                    }
                    items.append(LooseImportItem(url: url, originKey: source.relativePath))
                }
                let albumReport = try await appendLooseImagesInternal(
                    authorId: authorId,
                    albumId: albumId,
                    items: items,
                    progress: progress,
                    preferredOrder: true
                )
                report.importedImages += albumReport.importedImages
                report.skippedDuplicates += albumReport.skippedDuplicates
                report.skippedInvalidNames += albumReport.skippedInvalidNames
                report.albumsTouched.formUnion(albumReport.albumsTouched)
                if albumReport.importedImages > 0 {
                    report.messages.append(
                        "“\(albumPlan.displayTitle)”: +\(albumReport.importedImages) image(s)"
                            + (albumReport.skippedDuplicates > 0
                               ? " (\(albumReport.skippedDuplicates) already present)"
                               : "")
                    )
                } else if albumReport.skippedDuplicates > 0 {
                    report.messages.append(
                        "“\(albumPlan.displayTitle)”: skipped \(albumReport.skippedDuplicates) duplicate(s)"
                    )
                }
            }
        }

        if report.messages.isEmpty {
            report.messages.append(
                "Imported \(report.importedImages) image(s) across \(report.albumsTouched.count) album(s)."
            )
        }
        await progress.finish("Done")
        return report
    }

    /// Find an existing album by stable id / import folder key / title, or create one.
    private func resolveOrCreateAlbum(authorId: String, plan: GalleryAlbumPlan) async throws -> String {
        let snap = await index.snapshot()
        let existing = snap.albumsByAuthor[authorId] ?? []
        let stableId = plan.stableAlbumId

        if existing.contains(where: { $0.id == stableId }) {
            try await ensureAlbumMeta(
                authorId: authorId,
                albumId: stableId,
                order: orderForAlbum(plan: plan, existing: existing, albumId: stableId),
                displayTitle: plan.displayTitle,
                releaseDate: plan.releaseDate,
                importFolderKey: plan.importFolderKey
            )
            return stableId
        }

        // Match prior imports that used a different id but same folder key / title.
        for album in existing {
            guard let meta = try? await index.loadAlbumMeta(authorId: authorId, albumId: album.id) else { continue }
            if let key = meta.importFolderKey, key == plan.importFolderKey {
                return album.id
            }
            // Title match only when the existing album has no import key yet (legacy albums).
            if meta.importFolderKey == nil,
               album.displayTitle.caseInsensitiveCompare(plan.displayTitle) == .orderedSame
            {
                try await index.setAlbumImportMetadata(
                    authorId: authorId,
                    albumId: album.id,
                    releaseDate: plan.releaseDate,
                    importFolderKey: plan.importFolderKey
                )
                return album.id
            }
        }

        let nextOrder = orderForNewAlbum(plan: plan, existing: existing)
        try await ensureAlbumMeta(
            authorId: authorId,
            albumId: stableId,
            order: nextOrder,
            displayTitle: plan.displayTitle,
            releaseDate: plan.releaseDate,
            importFolderKey: plan.importFolderKey
        )
        return stableId
    }

    private func orderForAlbum(plan: GalleryAlbumPlan, existing: [AlbumSummaryDTO], albumId: String) -> Int {
        if let found = existing.first(where: { $0.id == albumId }) {
            return found.order
        }
        return orderForNewAlbum(plan: plan, existing: existing)
    }

    /// Prefer chronological order from release date when available (newer = higher order).
    private func orderForNewAlbum(plan: GalleryAlbumPlan, existing: [AlbumSummaryDTO]) -> Int {
        if let date = plan.releaseDate {
            // Encode YYYYMMDD as order so date albums sort naturally by `order`.
            let cal = Calendar(identifier: .gregorian)
            let y = cal.component(.year, from: date)
            let m = cal.component(.month, from: date)
            let d = cal.component(.day, from: date)
            return y * 10_000 + m * 100 + d
        }
        return (existing.map(\.order).max() ?? 0) + 1
    }

    // MARK: - Shared album writers

    private func nextLooseAlbumId(authorId: String) async -> (albumId: String, displayTitle: String, order: Int) {
        let snap = await index.snapshot()
        let existingOrders = (snap.albumsByAuthor[authorId] ?? []).map(\.order)
        let nextOrder = (existingOrders.max() ?? 0) + 1
        let ts = Int(Date().timeIntervalSince1970)
        return ("import_\(ts)", "Imported", nextOrder)
    }

    private func ensureAlbumMeta(
        authorId: String,
        albumId: String,
        order: Int,
        displayTitle: String,
        releaseDate: Date?,
        importFolderKey: String?
    ) async throws {
        let metaURL = StoragePaths.albumMetaURL(root: storage.rootURL, authorId: authorId, albumId: albumId)
        if let data = storage.readDataIfPresent(at: metaURL) {
            var meta = try JSONDecoder.iso8601.decode(AlbumMetaFile.self, from: data)
            var changed = false
            if meta.importFolderKey == nil, let importFolderKey {
                meta.importFolderKey = importFolderKey
                changed = true
            }
            if meta.releaseDate == nil, let releaseDate {
                meta.releaseDate = releaseDate
                changed = true
            }
            if meta.schemaVersion < PersistenceSchema.currentAlbumMetaVersion {
                meta.schemaVersion = PersistenceSchema.currentAlbumMetaVersion
                changed = true
            }
            if changed {
                meta.updatedAt = Date()
                try storage.atomicWrite(try metaEncoder().encode(meta), to: metaURL)
                try await index.updateAlbumSummaryFromMeta(authorId: authorId, albumId: albumId)
            }
            return
        }

        let now = Date()
        let meta = AlbumMetaFile(
            schemaVersion: PersistenceSchema.currentAlbumMetaVersion,
            id: albumId,
            order: order,
            displayTitle: displayTitle,
            createdAt: now,
            updatedAt: now,
            lastOpenedAt: nil,
            images: [],
            releaseDate: releaseDate,
            importFolderKey: importFolderKey,
            importOrigins: [:]
        )
        try storage.atomicWrite(try metaEncoder().encode(meta), to: metaURL)

        let summary = AlbumSummaryDTO(
            id: albumId,
            displayTitle: meta.displayTitle,
            order: meta.order,
            imageCount: 0,
            coverThumbnailFileName: nil,
            createdAt: meta.createdAt,
            updatedAt: meta.updatedAt,
            lastOpenedAt: meta.lastOpenedAt,
            coverAspectRatio: nil
        )
        try await index.addOrUpdateAlbumSummary(summary, authorId: authorId)
        try await index.touchRecentlyAdded(authorId: authorId, albumId: albumId)
    }

    private struct LooseImportItem: Sendable {
        var url: URL
        var originKey: String
    }

    private func appendLooseImagesInternal(
        authorId: String,
        albumId: String,
        items: [LooseImportItem],
        progress: ImportProgressReporter?,
        preferredOrder: Bool = false
    ) async throws -> ImportReport {
        var report = ImportReport(
            importedImages: 0,
            skippedInvalidNames: 0,
            skippedDuplicates: 0,
            albumsTouched: [albumId],
            messages: []
        )
        let imagesDir = StoragePaths.imagesDirectory(root: storage.rootURL, authorId: authorId, albumId: albumId)
        let thumbsDir = StoragePaths.thumbnailsDirectory(root: storage.rootURL, authorId: authorId, albumId: albumId)
        try storage.createDirectory(at: imagesDir)
        try storage.createDirectory(at: thumbsDir)

        let metaURL = StoragePaths.albumMetaURL(root: storage.rootURL, authorId: authorId, albumId: albumId)
        let data = try storage.readData(at: metaURL)
        var meta = try JSONDecoder.iso8601.decode(AlbumMetaFile.self, from: data)
        var slot = meta.images.map { Self.indexFromFileName($0) }.max() ?? 0
        var thumbJobs: [(source: URL, dest: URL)] = []
        let knownOrigins = Set(meta.importOrigins.values)

        for item in items {
            let needsScope = !ImportSecurityStaging.isStagedFile(item.url)
            let started = needsScope && item.url.startAccessingSecurityScopedResource()
            defer { if started { item.url.stopAccessingSecurityScopedResource() } }

            var ext = item.url.pathExtension.lowercased()
            if ext == "jpeg" { ext = "jpg" }
            guard ArchivePathRules.allowedImageExtensions.contains(ext) else {
                report.skippedInvalidNames += 1
                await progress?.copyStep("Skipped invalid type")
                continue
            }

            if knownOrigins.contains(item.originKey)
                || meta.importOrigins.values.contains(item.originKey)
            {
                report.skippedDuplicates += 1
                await progress?.copyStep("Skipped duplicate")
                continue
            }

            // Also skip when basename+size already matches an existing origin basename.
            let basename = item.url.lastPathComponent
            let srcSize = storage.fileSize(at: item.url) ?? -1
            if srcSize >= 0,
               meta.importOrigins.contains(where: { _, origin in
                   (origin as NSString).lastPathComponent == basename
               })
            {
                // Confirm via size against any library file that claimed this basename.
                var isDup = false
                for (destName, origin) in meta.importOrigins
                where (origin as NSString).lastPathComponent == basename {
                    let existing = imagesDir.appendingPathComponent(destName, isDirectory: false)
                    if storage.fileExists(at: existing), storage.fileSize(at: existing) == srcSize {
                        isDup = true
                        break
                    }
                }
                if isDup {
                    report.skippedDuplicates += 1
                    await progress?.copyStep("Skipped duplicate")
                    continue
                }
            }

            slot += 1
            let destName = String(format: "img_%04d.\(ext)", slot)
            let destURL = imagesDir.appendingPathComponent(destName, isDirectory: false)
            let thumbName = AlbumCoverNaming.thumbnailFileName(forImageFileName: destName)
            let thumbURL = thumbsDir.appendingPathComponent(thumbName, isDirectory: false)

            try transferIntoLibrary(from: item.url, to: destURL)
            thumbJobs.append((source: destURL, dest: thumbURL))
            if !meta.images.contains(destName) {
                meta.images.append(destName)
            }
            meta.importOrigins[destName] = item.originKey
            report.importedImages += 1
            await progress?.copyStep("Copied \(basename)")
        }

        if preferredOrder, !meta.images.isEmpty {
            // Re-order library files by the origin basename's ImageOrderKey when we have origins.
            meta.images.sort { a, b in
                let oa = meta.importOrigins[a].map { ($0 as NSString).lastPathComponent } ?? a
                let ob = meta.importOrigins[b].map { ($0 as NSString).lastPathComponent } ?? b
                return ImageOrderKey(fileName: oa) < ImageOrderKey(fileName: ob)
            }
        }

        await progress?.addPlannedThumbnails(thumbJobs.count)
        try await generateThumbnails(thumbJobs, maxConcurrent: 8, progress: progress)

        meta.schemaVersion = max(meta.schemaVersion, PersistenceSchema.currentAlbumMetaVersion)
        meta.updatedAt = Date()
        try storage.atomicWrite(try metaEncoder().encode(meta), to: metaURL)

        let coverThumb = AlbumCoverNaming.coverThumbnailFileName(fromOrderedImages: meta.images)
        let summary = AlbumSummaryDTO(
            id: meta.id,
            displayTitle: meta.displayTitle,
            order: meta.order,
            imageCount: meta.images.count,
            coverThumbnailFileName: coverThumb,
            createdAt: meta.createdAt,
            updatedAt: meta.updatedAt,
            lastOpenedAt: meta.lastOpenedAt,
            coverAspectRatio: nil
        )
        try await index.addOrUpdateAlbumSummary(summary, authorId: authorId)
        try await index.updateAlbumSummaryFromMeta(authorId: authorId, albumId: albumId)
        try await index.touchRecentlyAdded(authorId: authorId, albumId: albumId)
        return report
    }

    private func importAlbumGroup(
        authorId: String,
        albumId: String,
        albumNumber: Int,
        items: [ImportParsedFile],
        report: inout ImportReport,
        progress: ImportProgressReporter?
    ) async throws {
        let imagesDir = StoragePaths.imagesDirectory(root: storage.rootURL, authorId: authorId, albumId: albumId)
        let thumbsDir = StoragePaths.thumbnailsDirectory(root: storage.rootURL, authorId: authorId, albumId: albumId)
        try storage.createDirectory(at: imagesDir)
        try storage.createDirectory(at: thumbsDir)

        let metaURL = StoragePaths.albumMetaURL(root: storage.rootURL, authorId: authorId, albumId: albumId)
        let now = Date()
        var meta: AlbumMetaFile
        if let data = storage.readDataIfPresent(at: metaURL) {
            meta = try JSONDecoder.iso8601.decode(AlbumMetaFile.self, from: data)
        } else {
            meta = AlbumMetaFile(
                schemaVersion: PersistenceSchema.currentAlbumMetaVersion,
                id: albumId,
                order: albumNumber,
                displayTitle: "#\(albumNumber)",
                createdAt: now,
                updatedAt: now,
                lastOpenedAt: nil,
                images: [],
                releaseDate: nil,
                importFolderKey: "numbered_\(albumNumber)",
                importOrigins: [:]
            )
        }

        var slot = meta.images.map { Self.indexFromFileName($0) }.max() ?? 0
        var thumbJobs: [(source: URL, dest: URL)] = []

        for item in items {
            let needsScope = !ImportSecurityStaging.isStagedFile(item.url)
            let started = needsScope && item.url.startAccessingSecurityScopedResource()
            defer { if started { item.url.stopAccessingSecurityScopedResource() } }

            let originKey = "\(item.albumNum)_\(item.imageNum).\(item.ext)"
            if meta.importOrigins.values.contains(originKey) {
                report.skippedDuplicates += 1
                await progress?.copyStep("Skipped duplicate")
                continue
            }

            slot += 1
            let destName = String(format: "img_%04d.\(item.ext)", slot)
            let destURL = imagesDir.appendingPathComponent(destName, isDirectory: false)
            let thumbName = AlbumCoverNaming.thumbnailFileName(forImageFileName: destName)
            let thumbURL = thumbsDir.appendingPathComponent(thumbName, isDirectory: false)

            let srcSize = storage.fileSize(at: item.url) ?? -1
            if storage.fileExists(at: destURL), storage.fileSize(at: destURL) == srcSize, srcSize >= 0 {
                report.skippedDuplicates += 1
                await progress?.copyStep("Skipped duplicate")
                continue
            }

            try transferIntoLibrary(from: item.url, to: destURL)
            thumbJobs.append((source: destURL, dest: thumbURL))

            if !meta.images.contains(destName) {
                meta.images.append(destName)
            }
            meta.importOrigins[destName] = originKey
            report.importedImages += 1
            await progress?.copyStep("Album \(albumNumber): \(destName)")
        }

        await progress?.addPlannedThumbnails(thumbJobs.count)
        try await generateThumbnails(thumbJobs, maxConcurrent: 8, progress: progress)

        meta.schemaVersion = max(meta.schemaVersion, PersistenceSchema.currentAlbumMetaVersion)
        meta.updatedAt = Date()
        try storage.atomicWrite(try metaEncoder().encode(meta), to: metaURL)

        let coverThumb = AlbumCoverNaming.coverThumbnailFileName(fromOrderedImages: meta.images)
        let summary = AlbumSummaryDTO(
            id: meta.id,
            displayTitle: meta.displayTitle,
            order: albumNumber,
            imageCount: meta.images.count,
            coverThumbnailFileName: coverThumb,
            createdAt: meta.createdAt,
            updatedAt: meta.updatedAt,
            lastOpenedAt: meta.lastOpenedAt,
            coverAspectRatio: nil
        )

        try await index.addOrUpdateAlbumSummary(summary, authorId: authorId)
        try await index.updateAlbumSummaryFromMeta(authorId: authorId, albumId: albumId)
        try await index.touchRecentlyAdded(authorId: authorId, albumId: albumId)
        report.albumsTouched.insert(albumId)
    }

    private func generateThumbnails(
        _ jobs: [(source: URL, dest: URL)],
        maxConcurrent: Int,
        progress: ImportProgressReporter?
    ) async throws {
        guard !jobs.isEmpty else { return }
        let limit = max(1, maxConcurrent)
        var idx = 0
        while idx < jobs.count {
            let batch = Array(jobs[idx..<min(jobs.count, idx + limit)])
            try await withThrowingTaskGroup(of: Void.self) { group in
                for job in batch {
                    group.addTask {
                        try self.images.generateThumbnailJPEG(
                            fromImageAt: job.source,
                            to: job.dest,
                            maxPixel: 1024,
                            quality: 0.88
                        )
                    }
                }
                try await group.waitForAll()
            }
            await progress?.thumbBatchCompleted(batch.count)
            idx += batch.count
        }
    }

    private static func indexFromFileName(_ name: String) -> Int {
        let base = (name as NSString).deletingPathExtension
        guard base.hasPrefix("img_"), let n = Int(base.dropFirst(4)) else { return 0 }
        return n
    }
}

private extension JSONDecoder {
    static var iso8601: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
