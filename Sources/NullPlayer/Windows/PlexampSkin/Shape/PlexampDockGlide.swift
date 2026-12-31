import AppKit

/// Slides the windows docked to a shape to where its edges have gone. By steps, not to set places: a window the player carries
/// along meanwhile still arrives.
@MainActor final class PlexampDockGlide {
    static let duration: TimeInterval = 0.28
    private var moves: [(window: NSWindow, dx: CGFloat, dy: CGFloat)] = []
    private var done: CGFloat = 0
    private var timer: Timer?
    private var arrived: () -> Void = {}

    func start(_ moves: [(window: NSWindow, dx: CGFloat, dy: CGFloat)], arrived: @escaping () -> Void) {
        finish()
        (self.moves, self.arrived, done) = (moves, arrived, 0)
        guard !moves.isEmpty, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return advance(to: 1) }
        // The window is fitted as this begins, which can take several frames' time: that holds it up, and isn't leapt over.
        var last = ProcessInfo.processInfo.systemUptime, time: TimeInterval = 0
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] running in
            // Released mid-glide: nothing is left to move, so the run loop must not keep it firing.
            guard let self else { return running.invalidate() }
            let now = ProcessInfo.processInfo.systemUptime
            time += min(now - last, 1.0 / 60)
            last = now
            MainActor.assumeIsolated { self.advance(to: time / Self.duration) }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// All the rest of the way at once: before anything else moves the windows.
    func finish() { if timer != nil { advance(to: 1) } }

    /// `time`: the share of its duration gone.
    func advance(to time: Double) {
        let share = 1 - CGFloat(pow(1 - min(1, max(0, time)), 3)), manager = WindowManager.shared, wasSnapping = manager.isSnappingWindow
        // Its own moves are no drag, and snap to nothing on the way.
        manager.isSnappingWindow = true
        for move in moves {
            let step = NSPoint(x: (move.dx * share).rounded() - (move.dx * done).rounded(), y: (move.dy * share).rounded() - (move.dy * done).rounded())
            guard step != .zero else { continue }
            move.window.setFrameOrigin(NSPoint(x: move.window.frame.minX + step.x, y: move.window.frame.minY + step.y))
        }
        manager.isSnappingWindow = wasSnapping
        done = share
        guard time >= 1 else { return }
        timer?.invalidate()
        timer = nil
        moves = []
        arrived()
    }
}
