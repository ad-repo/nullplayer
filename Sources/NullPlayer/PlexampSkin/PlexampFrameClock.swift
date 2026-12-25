import Foundation

/// Where a frame's time goes, by phase (`PlexampFrameCostTests`). Off unless a test turns it on, so a
/// frame pays one branch a phase.
enum PlexampFrameClock {
    static var enabled = false
    private(set) static var totals: [String: Double] = [:]

    static func reset() { totals = [:]; enabled = true }

    @inline(__always)
    static func measure<T>(_ phase: String, _ body: () throws -> T) rethrows -> T {
        guard enabled else { return try body() }
        let start = CFAbsoluteTimeGetCurrent()
        defer { totals[phase, default: 0] += CFAbsoluteTimeGetCurrent() - start }
        return try body()
    }
}
