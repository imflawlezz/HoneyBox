import Foundation

/// Parses release dates from album / folder names such as `2026-12-21`, `26.12.21`, `2025_04_01`.
enum AlbumDateParser: Sendable {
    private nonisolated static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return cal
    }()

    private nonisolated static let yyyySep = try! NSRegularExpression(
        pattern: #"^(\d{4})[\-._\s](\d{1,2})[\-._\s](\d{1,2})$"#
    )
    private nonisolated static let yySep = try! NSRegularExpression(
        pattern: #"^(\d{2})[\-._\s](\d{1,2})[\-._\s](\d{1,2})$"#
    )
    private nonisolated static let yyyymmdd = try! NSRegularExpression(
        pattern: #"^(\d{4})(\d{2})(\d{2})$"#
    )

    /// Canonical ISO date string (`YYYY-MM-DD`) when the folder name encodes a date.
    nonisolated static func canonicalDateKey(from folderName: String) -> String? {
        guard let parts = parseYMD(from: folderName) else { return nil }
        return String(format: "%04d-%02d-%02d", parts.year, parts.month, parts.day)
    }

    nonisolated static func releaseDate(from folderName: String) -> Date? {
        guard let parts = parseYMD(from: folderName) else { return nil }
        var comps = DateComponents()
        comps.year = parts.year
        comps.month = parts.month
        comps.day = parts.day
        return calendar.date(from: comps)
    }

    /// Human-facing title: keep a clean `YYYY-MM-DD` when parseable, otherwise the trimmed folder name.
    nonisolated static func displayTitle(from folderName: String) -> String {
        if let key = canonicalDateKey(from: folderName) {
            return key
        }
        return folderName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func looksLikeDateFolder(_ name: String) -> Bool {
        canonicalDateKey(from: name) != nil
    }

    private nonisolated static func parseYMD(from raw: String) -> (year: Int, month: Int, day: Int)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let ns = trimmed as NSString
        let range = NSRange(location: 0, length: ns.length)

        if let m = yyyySep.firstMatch(in: trimmed, range: range), m.numberOfRanges == 4,
           let y = int(ns, m, 1), let mo = int(ns, m, 2), let d = int(ns, m, 3),
           isValid(year: y, month: mo, day: d) {
            return (y, mo, d)
        }
        if let m = yySep.firstMatch(in: trimmed, range: range), m.numberOfRanges == 4,
           let yy = int(ns, m, 1), let mo = int(ns, m, 2), let d = int(ns, m, 3) {
            let y = yy >= 70 ? 1900 + yy : 2000 + yy
            if isValid(year: y, month: mo, day: d) {
                return (y, mo, d)
            }
        }
        if let m = yyyymmdd.firstMatch(in: trimmed, range: range), m.numberOfRanges == 4,
           let y = int(ns, m, 1), let mo = int(ns, m, 2), let d = int(ns, m, 3),
           isValid(year: y, month: mo, day: d) {
            return (y, mo, d)
        }
        return nil
    }

    private nonisolated static func int(_ ns: NSString, _ match: NSTextCheckingResult, _ idx: Int) -> Int? {
        let r = match.range(at: idx)
        guard r.location != NSNotFound else { return nil }
        return Int(ns.substring(with: r))
    }

    private nonisolated static func isValid(year: Int, month: Int, day: Int) -> Bool {
        guard (1970...2100).contains(year), (1...12).contains(month), (1...31).contains(day) else {
            return false
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        return calendar.date(from: comps) != nil
    }
}
