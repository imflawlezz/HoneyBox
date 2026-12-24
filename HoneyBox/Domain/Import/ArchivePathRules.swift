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
}
