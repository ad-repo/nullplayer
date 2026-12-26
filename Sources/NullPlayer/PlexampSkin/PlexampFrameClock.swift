import Foundation

/// Where a frame's time goes, by phase (`PlexampFrameCostTests`). Off unless a test turns it on, so a
/// frame pays one branch a phase. A frame is drawn on the frame thread, so the totals are locked.
enum PlexampFrameClock {
    static var enabled = false
    private static let lock = NSLock()
    private static var sums: [String: Double] = [:]

    /// The time each phase took since `reset()`.
    static var totals: [String: Double] { lock.withLock { sums } }

    static func reset() { lock.withLock { sums = [:] }; enabled = true }

    @inline(__always)
    static func measure<T>(_ phase: String, _ body: () throws -> T) rethrows -> T {
        guard enabled else { return try body() }
        let start = CFAbsoluteTimeGetCurrent()
        defer { let spent = CFAbsoluteTimeGetCurrent() - start; lock.withLock { sums[phase, default: 0] += spent } }
        return try body()
    }
}
