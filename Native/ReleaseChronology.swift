import Foundation

enum ReleaseChronology {
    static func sorted(_ entries: [Entry]) -> [Entry] {
        let instant = ISO8601DateFormatter()
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(secondsFromGMT: 0)
        day.dateFormat = "yyyy-MM-dd"
        var cache: [String: Date] = [:]
        func timestamp(_ raw: String) -> Date {
            if let date = cache[raw] { return date }
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let date = precise.date(from: value) ?? instant.date(from: value)
                ?? (value.count == 10 ? day.date(from: value) : nil) ?? .distantPast
            cache[raw] = date
            return date
        }
        let dated = entries.map { entry in
            (entry, entry.releases.map { timestamp($0.date) }.max() ?? Date.distantPast)
        }
        return dated.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            let order = lhs.0.name.localizedCaseInsensitiveCompare(rhs.0.name)
            return order == .orderedSame ? lhs.0.id < rhs.0.id : order == .orderedAscending
        }.map { $0.0 }
    }
}
