import Foundation
import Darwin

/// A cache hit updates the LRU timestamp, so freshness must live separately.
/// Extended attributes follow the image through eviction without extra index files.
nonisolated struct PreviewValidation: Codable, Sendable {
    let etag: String?
    let expires: Date

    private static let attribute = "dev.imflawlezz.HoneyBox.preview"

    static func read(from file: URL) -> Self? {
        var bytes = Data(count: 4096)
        let count = bytes.withUnsafeMutableBytes {
            getxattr(file.path, attribute, $0.baseAddress, $0.count, 0, 0)
        }
        guard count > 0 else { return nil }
        return try? JSONDecoder().decode(Self.self, from: bytes.prefix(count))
    }

    func write(to file: URL) {
        guard let bytes = try? JSONEncoder().encode(self) else { return }
        _ = bytes.withUnsafeBytes {
            setxattr(file.path, Self.attribute, $0.baseAddress, $0.count, 0, 0)
        }
    }

    init(_ response: HTTPURLResponse, previous: String?) {
        etag = response.value(forHTTPHeaderField: "ETag") ?? (response.statusCode == 304 ? previous : nil)
        let directives = response.value(forHTTPHeaderField: "Cache-Control")?.lowercased()
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
        let maxAge = directives.first { $0.hasPrefix("max-age=") }.flatMap { TimeInterval($0.dropFirst(8)) }
        let seconds = directives.contains("no-cache") ? 0 : min(86400, max(0, maxAge ?? 86400))
        expires = Date().addingTimeInterval(seconds)
    }
}
