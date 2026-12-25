import Combine
import Foundation

/// Persists user-configured HoneyBase candidate URLs and optional manual override.
/// No personal hostnames are shipped as defaults — the user adds their own in Settings.
@MainActor
final class ServerURLStore: ObservableObject {
    static let candidateURLsKey = "honeybox.server.candidateURLs"
    static let manualOverrideKey = "honeybox.server.manualOverride"
    static let diskCacheLimitKey = "honeybox.cache.diskLimitBytes"

    static let placeholderHints: [String] = [
        "http://server.local:8420",
        "http://192.168.1.10:8420",
        "https://server.tailnet.ts.net",
        "http://100.x.y.z:8420",
    ]

    nonisolated static let defaultDiskCacheLimitBytes: Int64 = 300 * 1024 * 1024

    static let diskCacheLimitChoices: [(label: String, bytes: Int64)] = [
        ("150 MB", 150 * 1024 * 1024),
        ("300 MB", 300 * 1024 * 1024),
        ("500 MB", 500 * 1024 * 1024),
        ("1 GB", 1024 * 1024 * 1024),
    ]

    @Published private(set) var candidateURLs: [String]
    @Published var manualOverrideURL: String?
    @Published var diskCacheLimitBytes: Int64

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let stored = defaults.stringArray(forKey: Self.candidateURLsKey) {
            candidateURLs = stored
        } else {
            candidateURLs = []
        }
        let override = defaults.string(forKey: Self.manualOverrideKey)
        manualOverrideURL = (override?.isEmpty == false) ? override : nil
        let limit = defaults.object(forKey: Self.diskCacheLimitKey) as? Int64
        diskCacheLimitBytes = limit ?? Self.defaultDiskCacheLimitBytes
    }

    var needsServerSetup: Bool {
        candidateURLs.isEmpty && (manualOverrideURL == nil || manualOverrideURL?.isEmpty == true)
    }

    func setCandidateURLs(_ urls: [String]) {
        let cleaned = urls
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        candidateURLs = cleaned
        defaults.set(cleaned, forKey: Self.candidateURLsKey)
    }

    func setManualOverride(_ url: String?) {
        let cleaned = url?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cleaned, !cleaned.isEmpty {
            manualOverrideURL = cleaned
            defaults.set(cleaned, forKey: Self.manualOverrideKey)
        } else {
            manualOverrideURL = nil
            defaults.removeObject(forKey: Self.manualOverrideKey)
        }
    }

    func setDiskCacheLimitBytes(_ bytes: Int64) {
        diskCacheLimitBytes = bytes
        defaults.set(bytes, forKey: Self.diskCacheLimitKey)
    }

    /// Priority-ordered probe list: manual override first (if set), then configured candidates.
    func probeURLStrings() -> [String] {
        var result: [String] = []
        if let manualOverrideURL, !manualOverrideURL.isEmpty {
            result.append(manualOverrideURL)
        }
        for url in candidateURLs where !result.contains(url) {
            result.append(url)
        }
        return result
    }
}
