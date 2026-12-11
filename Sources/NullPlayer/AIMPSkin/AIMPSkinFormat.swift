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

    /// `m:ss`, the minutes uncapped: written whole, as `%d` would cut a count past `Int32` to its
    /// low bits.
    static func minutes(_ seconds: Int) -> String { "\(seconds / 60):" + String(format: "%02d", seconds % 60) }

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
    static func hours(_ seconds: Int) -> String { "\(seconds / 3_600):" + String(format: "%02d:%02d", seconds / 60 % 60, seconds % 60) }

    /// `h:mm:ss` from an hour, else `m:ss`.
    static func length(_ seconds: Int) -> String { seconds >= 3_600 ? hours(seconds) : minutes(seconds) }
}
