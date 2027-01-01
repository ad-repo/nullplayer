import Foundation

/// Numbers, sizes and lengths as AIMP 5.40 takes and writes them, for its scripts, layout, templates,
/// playlist and displays.
enum AIMPSkinFormat {
    /// A skin's number as a whole one, toward zero as Delphi's `Trunc` takes it: an index, a loop
    /// bound, a position, a character code. A number no `Int` holds (`1e300`, or a text such as
    /// `'inf'` or `'nan'` read as a number) stops at the nearest end, and NaN reads 0, where a bare
    /// `Int(_:)` would bring the app down on a skin's arithmetic.
    static func integer(_ number: Double) -> Int {
        guard !number.isNaN else { return 0 }
        let whole = number.rounded(.towardZero)
        if whole >= Double(Int.max) { return .max }
        if whole <= Double(Int.min) { return .min }
        return Int(whole)
    }

    /// A timer's or animator's interval in seconds as AIMP keeps it: both run on Windows timers, which
    /// fire on 15.6 ms ticks, so an interval waits for the next tick at or after it (Revox's 18 ms
    /// reels turn every 31 ms), and skins are tuned so. An animator asks for at least a millisecond.
    static func tickedInterval(_ milliseconds: Double) -> Double {
        (milliseconds / 15.625).rounded(.up) * 15.625 / 1_000
    }

    /// A size in bytes: two decimals in the largest unit under it ("344.61 KB", "5.05 MB"), and whole
    /// bytes below a kilobyte ("0 B" for an empty playlist).
    static func size(_ bytes: Double) -> String {
        guard bytes >= 1024 else { return "\(integer(max(0, bytes))) B" }
        let units = ["KB", "MB", "GB", "TB"]
        var value = bytes / 1024, unit = 0
        while value >= 1024, unit < units.count - 1 { value /= 1024; unit += 1 }
        return String(format: "%.2f %@", value, units[unit])
    }

    /// Fields joined by `separator`, each two digits or more (`00`, `07`, `125`), the first left
    /// unpadded when `padFirst` is false. Written whole, not by `%02d`, which would cut a count past
    /// `Int32`; the separator is the skin's text, joined and never a format string.
    static func joined(_ fields: [Int], separator: String = ":", padFirst: Bool = true) -> String {
        fields.enumerated().map { at, field in
            (at == 0 && !padFirst ? "" : (0..<10).contains(field) ? "0" : "") + String(field)
        }.joined(separator: separator)
    }

    /// `[-]m:ss`, the minutes uncapped.
    static func minutes(_ seconds: Int) -> String {
        sign(seconds) + joined([abs(seconds / 60), abs(seconds % 60)], padFirst: false)
    }

    /// The minus of a time counted down (`TrackPositionRemaining`), else nothing.
    static func sign(_ seconds: Int) -> String { seconds < 0 ? "-" : "" }

    /// A typed time, `m:ss`, `h:mm:ss` or plain seconds, as seconds; nil for anything else.
    static func seconds(_ text: String) -> TimeInterval? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part), value >= 0, value.isFinite else { return nil }
            total = total * 60 + value
        }
        return total
    }

    /// `h:mm:ss`, the hours uncapped.
    static func hours(_ seconds: Int) -> String {
        joined([seconds / 3_600, seconds / 60 % 60, seconds % 60], padFirst: false)
    }

    /// `dd:hh:mm:ss`, every field two digits or more, the days uncapped: a playlist's length as AIMP
    /// 5.40's read-out writes it (`00:00:01:00` for a minute, `01:03:05:05` past a day).
    static func days(_ seconds: Int) -> String { joined(dayFields(seconds)) }

    /// `d:hh:mm:ss` from a day, `h:mm:ss` from an hour, else `m:ss`: a playlist group's length, as
    /// AIMP 5.40's header writes it (`1:03:05:05`, `2:05:00`, `1:00`).
    static func length(_ seconds: Int) -> String {
        if seconds >= 86_400 { return joined(dayFields(seconds), padFirst: false) }
        if seconds >= 3_600 { return hours(seconds) }
        return minutes(seconds)
    }

    /// Days, then the clock within the day.
    private static func dayFields(_ seconds: Int) -> [Int] {
        [seconds / 86_400, seconds / 3_600 % 24, seconds / 60 % 60, seconds % 60]
    }
}
