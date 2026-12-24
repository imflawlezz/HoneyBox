import Foundation

/// Shared rules for recognizing image entries and ignoring archive / Finder junk.
enum ArchivePathRules: Sendable {
    nonisolated static let allowedImageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "gif"]

    /// Returns `true` for `__MACOSX`, `.DS_Store`, AppleDouble (`._*`), and other hidden junk.
    nonisolated static func isJunkPath(_ path: String) -> Bool {
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        let parts = normalized.split(separator: "/").map(String.init)
        for part in parts {
            if part == "__MACOSX" || part == "__macosx" { return true }
            if part == ".DS_Store" || part.lowercased() == ".ds_store" { return true }
            if part.hasPrefix("._") { return true }
            if part != ".." && part.hasPrefix(".") { return true }
        }
        return false
    }

    nonisolated static func normalizedExtension(of path: String) -> String? {
        let ext = (path as NSString).pathExtension.lowercased()
        guard !ext.isEmpty else { return nil }
        let norm = ext == "jpeg" ? "jpg" : ext
        guard allowedImageExtensions.contains(norm) || allowedImageExtensions.contains(ext) else { return nil }
        return norm
    }

    nonisolated static func isSupportedImagePath(_ path: String) -> Bool {
        guard !isJunkPath(path) else { return false }
        return normalizedExtension(of: path) != nil
    }

    /// Split a zip-relative path into directory components + filename, skipping empty segments.
    nonisolated static func pathComponents(of path: String) -> (directories: [String], fileName: String)? {
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        let parts = normalized.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        guard let fileName = parts.last else { return nil }
        return (Array(parts.dropLast()), fileName)
    }

    /// Reject absolute paths and `..` segments (zip-slip).
    nonisolated static func isUnsafeArchivePath(_ path: String) -> Bool {
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        if normalized.hasPrefix("/") { return true }
        if normalized.contains(":") { return true }
        let parts = normalized.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        return parts.contains("..")
    }

    /// Resolve `entryPath` under `root`, throwing if it would escape the root.
    nonisolated static func destinationURL(root: URL, entryPath: String) throws -> URL {
        guard !isUnsafeArchivePath(entryPath) else {
            throw ArchivePathError.pathEscapesRoot(entryPath)
        }
        let normalized = entryPath.replacingOccurrences(of: "\\", with: "/")
        let dest = root.appendingPathComponent(normalized, isDirectory: false).standardizedFileURL
        let rootPath = root.standardizedFileURL.path
        let destPath = dest.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard destPath == rootPath || destPath.hasPrefix(prefix) else {
            throw ArchivePathError.pathEscapesRoot(entryPath)
        }
        return dest
    }
}

enum ArchivePathError: Error, LocalizedError {
    case pathEscapesRoot(String)

    var errorDescription: String? {
        switch self {
        case .pathEscapesRoot(let path):
            "Archive entry path is not allowed: \(path)"
        }
    }
}
