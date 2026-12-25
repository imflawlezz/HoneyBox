import Combine
import Foundation

/// Persists user-configured HoneyBase server addresses in priority order.
/// No personal hostnames are shipped as defaults — the user adds their own in Settings.
@MainActor
final class ServerURLStore: ObservableObject {
    static let candidateURLsKey = "honeybox.server.candidateURLs"
    static let manualOverrideKey = "honeybox.server.manualOverride"
    static let diskCacheLimitKey = "honeybox.cache.diskLimitBytes"

    nonisolated static let defaultDiskCacheLimitBytes: Int64 = 300 * 1024 * 1024

    static let diskCacheLimitChoices: [(label: String, bytes: Int64)] = [
        ("150 MB", 150 * 1024 * 1024),
        ("300 MB", 300 * 1024 * 1024),
        ("500 MB", 500 * 1024 * 1024),
        ("1 GB", 1024 * 1024 * 1024),
    ]

    @Published private(set) var candidateURLs: [String]
    @Published var diskCacheLimitBytes: Int64

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var addresses = defaults.stringArray(forKey: Self.candidateURLsKey) ?? []
        // Preserve the previous first choice when upgrading to a single list.
        if let preferred = defaults.string(forKey: Self.manualOverrideKey), !preferred.isEmpty {
            addresses.insert(preferred, at: 0)
            defaults.set(Self.cleaned(addresses), forKey: Self.candidateURLsKey)
            defaults.removeObject(forKey: Self.manualOverrideKey)
        }
        candidateURLs = Self.cleaned(addresses)
        let limit = defaults.object(forKey: Self.diskCacheLimitKey) as? Int64
        diskCacheLimitBytes = limit ?? Self.defaultDiskCacheLimitBytes
    }

    var needsServerSetup: Bool { candidateURLs.isEmpty }

    static func cleaned(_ urls: [String]) -> [String] {
        var seen = Set<String>()
        return urls.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    func setCandidateURLs(_ urls: [String]) {
        candidateURLs = Self.cleaned(urls)
        defaults.set(candidateURLs, forKey: Self.candidateURLsKey)
    }

    func setDiskCacheLimitBytes(_ bytes: Int64) {
        diskCacheLimitBytes = bytes
        defaults.set(bytes, forKey: Self.diskCacheLimitKey)
    }
}
