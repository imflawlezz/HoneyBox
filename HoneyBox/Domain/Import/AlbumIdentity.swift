import Foundation

/// Stable album identifiers derived from import folder keys (dates / titles).
enum AlbumIdentity: Sendable {
    /// Sanitize a folder name into a filesystem-safe album id fragment.
    nonisolated static func stableAlbumId(folderKey: String) -> String {
        if let dateKey = AlbumDateParser.canonicalDateKey(from: folderKey) {
            return "album_\(dateKey)"
        }
        let sanitized = sanitize(folderKey)
        if sanitized.isEmpty {
            return "album_untitled"
        }
        return "album_\(sanitized)"
    }

    /// Canonical key used for matching incremental imports (prefer date form when available).
    nonisolated static func importFolderKey(from folderName: String) -> String {
        if let dateKey = AlbumDateParser.canonicalDateKey(from: folderName) {
            return dateKey
        }
        return folderName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    nonisolated static func sanitize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let scalars = trimmed.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        var out = String(scalars)
        while out.contains("--") {
            out = out.replacingOccurrences(of: "--", with: "-")
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: "-")).lowercased()
    }
}
