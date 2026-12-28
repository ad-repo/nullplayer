import AppKit

/// Where the Dock is, for the marbles to run into.
///
/// Nothing public tells. A screen's `visibleFrame` leaves out a Dock that hides itself, and Accessibility, which
/// follows the slide exactly, needs the user's permission. So two things are put together: the window server's
/// Dock rectangle for the edge and extent, whose thickness stays 0 for a Dock that hides itself even while it is
/// out; and the Dock's window, which is on screen from the moment it starts to slide in until it is fully away.
/// Without the symbols the marbles just pass behind the Dock.
final class DockShape {
    /// `CoreDockGetRect` is the same with a cache that misses this app's own icon joining the Dock.
    private static let readRect: (() -> CGRect?)? = {
        typealias Connection = @convention(c) () -> Int32
        typealias Read = @convention(c) (Int32, UnsafeMutablePointer<CGRect>, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
        let all = UnsafeMutableRawPointer(bitPattern: -2)
        guard let connection = dlsym(all, "CGSMainConnectionID"), let read = dlsym(all, "SLSGetDockRectWithOrientation") else { return nil }
        let id = unsafeBitCast(connection, to: Connection.self)()
        return {
            var rect = CGRect.zero, reason: Int32 = 0, orientation: Int32 = 0
            return unsafeBitCast(read, to: Read.self)(id, &rect, &reason, &orientation) == 0 ? rect : nil
        }
    }()

    private var window: CGWindowID?
    private var rect: CGRect?
    private var wasOut = false
    private var asked = 0

    /// The Dock in screen coordinates; flat against its edge while it hides. Call it once a frame: the rectangle
    /// takes a millisecond to get, so it is asked for as the Dock comes out and twice a second.
    func poll() -> CGRect? {
        let isOut = isOut
        if asked % 30 == 0 || isOut != wasOut { rect = Self.readRect?() }
        asked += 1
        wasOut = isOut
        guard var rect, rect.width > 0 || rect.height > 0, let main = NSScreen.screens.first?.frame else { return nil }
        rect.origin.y = main.maxY - rect.maxY
        // The screen the Dock is on decides which edge a vertical Dock grows from, not the primary one.
        let screen = NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).intersects(rect) }?.frame ?? main
        return MarbleGeometry.dockFrame(rect, thickness: isOut ? Self.thickness : 0, in: screen)
    }

    /// From the screen's edge to the Dock's far side: 86.5 points for icons of 62, measured.
    /// ponytail: a Dock too full for its icon size draws them smaller than this.
    private static var thickness: CGFloat {
        let size = CFPreferencesCopyAppValue("tilesize" as CFString, "com.apple.dock" as CFString) as? Double ?? 48
        return size * 1.4
    }

    /// Asks about the one window: listing them all takes milliseconds, and this is polled.
    private var isOut: Bool {
        if let window, let info = Self.describe(window) { return info[kCGWindowIsOnscreen as String] as? Bool ?? false }
        let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        let all = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
        let found = all.first {
            $0[kCGWindowOwnerPID as String] as? Int32 == dock
                && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.dockWindow))
        }
        window = found?[kCGWindowNumber as String] as? CGWindowID
        return found?[kCGWindowIsOnscreen as String] as? Bool ?? false
    }

    private static func describe(_ window: CGWindowID) -> [String: Any]? {
        var id = UnsafeRawPointer(bitPattern: UInt(window))
        guard let ids = CFArrayCreate(nil, &id, 1, nil) else { return nil }
        return (CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]])?.first
    }
}
