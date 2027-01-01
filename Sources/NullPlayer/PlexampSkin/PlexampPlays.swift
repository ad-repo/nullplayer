import Foundation

/// How often and when an entry was last played, as its source says (language.md § *Inputs*: `item.plays`, `item.lastPlayed`).
struct PlexampPlays: Equatable {
    var count = 0
    var last: Date?

    /// The fields an entry's record has of it. A program reads the days since, by the calendar; a text the words.
    func fields(now: Date = Date()) -> [String: PlexampValue] {
        let calendar = Calendar.current
        let days = last.flatMap { calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: calendar.startOfDay(for: now)).day }
        return ["plays": .int(count), "lastPlayed": .int(days.map { max(0, $0) } ?? -1),
                "lastPlayed.words": .string(last.map { Self.words(since: now.timeIntervalSince($0)) } ?? "")]
    }

    /// As Plexamp 5.1.0-beta.6 words it: 48 days are "2 months ago" and 330 "a year ago".
    static func words(since seconds: TimeInterval) -> String {
        let minutes = (seconds / 60).rounded(), hours = (seconds / 3600).rounded(), days = (seconds / 86400).rounded()
        func some(_ n: Double, _ unit: String) -> String { "\(Int(n)) \(unit)s ago" }
        switch true {
        case seconds < 45: return "a few seconds ago"
        case minutes < 2: return "a minute ago"
        case minutes < 45: return some(minutes, "minute")
        case hours < 2: return "an hour ago"
        case hours < 22: return some(hours, "hour")
        case days < 2: return "a day ago"
        case days < 26: return some(days, "day")
        case days < 46: return "a month ago"
        case days < 320: return some((days / 30.437).rounded(), "month")
        case days < 548: return "a year ago"
        default: return some((days / 365.25).rounded(), "year")
        }
    }
}
