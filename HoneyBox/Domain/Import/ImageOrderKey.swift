import Foundation

/// Sort key for gallery images: prefers `{postId}_{index}` then pure numeric stems, then natural name order.
struct ImageOrderKey: Comparable, Hashable, Sendable {
    /// Primary group (e.g. post id). Missing groups sort after numbered posts as `Int.max`.
    var group: Int
    /// Sequence within the group.
    var sequence: Int
    /// Fallback natural-sort payload (lowercased stem + extension).
    var fallback: String

    nonisolated init(fileName: String) {
        let base = (fileName as NSString).lastPathComponent
        let stem = (base as NSString).deletingPathExtension
        let ext = (base as NSString).pathExtension.lowercased()
        self.fallback = stem.lowercased() + "." + ext

        if let post = Self.parsePostIdIndex(stem) {
            self.group = post.postId
            self.sequence = post.index
            return
        }
        if let n = Int(stem) {
            self.group = 0
            self.sequence = n
            return
        }
        // Leading zero-padded numbers mixed with text: take first integer run if the whole stem is numeric-ish.
        if let n = Self.firstInteger(in: stem), stem.allSatisfy({ $0.isNumber }) {
            self.group = 0
            self.sequence = n
            return
        }
        self.group = Int.max
        self.sequence = Int.max
    }

    nonisolated static func < (lhs: ImageOrderKey, rhs: ImageOrderKey) -> Bool {
        if lhs.group != rhs.group { return lhs.group < rhs.group }
        if lhs.sequence != rhs.sequence { return lhs.sequence < rhs.sequence }
        return NaturalSort.isAscending(lhs.fallback, rhs.fallback)
    }

    nonisolated static func sortedFileNames(_ names: [String]) -> [String] {
        names.sorted { ImageOrderKey(fileName: $0) < ImageOrderKey(fileName: $1) }
    }

    /// `9643874_001` → post 9643874, index 1
    private nonisolated static func parsePostIdIndex(_ stem: String) -> (postId: Int, index: Int)? {
        let parts = stem.split(separator: "_", omittingEmptySubsequences: false)
        guard parts.count >= 2,
              let postId = Int(parts[0]),
              let index = Int(parts[1]),
              postId >= 0,
              index >= 0
        else { return nil }
        // Require the second segment to be the index (allow extra trailing parts to be ignored for grouping).
        return (postId, index)
    }

    private nonisolated static func firstInteger(in text: String) -> Int? {
        var digits = ""
        for ch in text {
            if ch.isNumber {
                digits.append(ch)
            } else if !digits.isEmpty {
                break
            }
        }
        return digits.isEmpty ? nil : Int(digits)
    }
}
