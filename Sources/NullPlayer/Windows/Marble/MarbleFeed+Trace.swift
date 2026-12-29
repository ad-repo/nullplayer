import AppKit

#if DEBUG
extension MarbleFeed {
    /// `MARBLE_FEED_TRACE=1`: every two seconds, how many new pictures a second each window gave, and the main thread's
    /// share. A folder in its place gets each window's newest picture too.
    private static let traceTarget = ProcessInfo.processInfo.environment["MARBLE_FEED_TRACE"]

    func trace(spent: TimeInterval) {
        guard let target = Self.traceTarget else { return }
        traceSpent += spent
        let elapsed = ProcessInfo.processInfo.systemUptime - traceStart
        guard elapsed >= 2 else { return }
        let rates = sources.enumerated().map { index, source in
            "\(index) \(source.window?.title ?? "gone") \(Int((Double(source.changes) / elapsed).rounded()))"
        }
        NSLog("Marble feed: main %.1f%%, a second: %@", traceSpent / elapsed * 100, rates.joined(separator: " | "))
        if target.hasPrefix("/") {
            for (index, source) in sources.enumerated() {
                guard let picture = source.window?.contentView?.shownPicture(maxSide: Self.maxSide) else { continue }
                try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "\(target)/\(index).png"))
            }
        }
        sources.forEach { $0.changes = 0 }
        traceStart = ProcessInfo.processInfo.systemUptime
        traceSpent = 0
    }
}
#endif
