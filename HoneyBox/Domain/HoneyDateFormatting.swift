import Foundation

enum HoneyDateFormatting {
    /// Formats `YYYY-MM-DD` into a localized medium date like `Jun 1, 2026`.
    nonisolated static func displayDate(fromISODate iso: String?) -> String? {
        guard let iso else { return nil }
        let trimmed = iso.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed.split(separator: "-")
        guard parts.count >= 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2].prefix(2))
        else { return trimmed }

        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.calendar = Calendar(identifier: .gregorian)

        guard let date = components.date else { return trimmed }
        var style = Date.FormatStyle()
            .year()
            .month(.abbreviated)
            .day()
        // App UI is English-only; pin locale so formatting is stable across devices/tests.
        style.locale = Locale(identifier: "en_US_POSIX")
        return date.formatted(style)
    }

    /// True when the album title is just the raw ISO date (or equal to the release date).
    nonisolated static func titleIsRedundantDate(_ title: String, releaseDate: String?) -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return true }
        if let releaseDate,
           t == releaseDate.trimmingCharacters(in: .whitespacesAndNewlines) {
            return true
        }
        // Matches YYYY-MM-DD
        if t.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
            return true
        }
        return false
    }
}
