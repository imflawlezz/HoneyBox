import Foundation

/// Natural / numeric-aware string ordering (`img2` before `img10`, `001` before `002`).
enum NaturalSort: Sendable {
    nonisolated static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        lhs.compare(rhs, options: [.numeric, .caseInsensitive, .diacriticInsensitive])
    }

    nonisolated static func isAscending(_ lhs: String, _ rhs: String) -> Bool {
        compare(lhs, rhs) == .orderedAscending
    }

    nonisolated static func sorted<S: Sequence>(_ values: S) -> [String] where S.Element == String {
        values.sorted(by: isAscending)
    }
}
