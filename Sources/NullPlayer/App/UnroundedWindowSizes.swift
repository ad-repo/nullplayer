import AppKit

/// The size each window had before a run of UI Size changes, which they all scale from.
///
/// `WindowManager.applyDoubleSize` scales a window by the ratio of the new scale to the old. A free-scale
/// drag does that on every mouse move, and AppKit rounds each frame to whole points, up more often than
/// down: scaled from its frame each time, a window grew by tens of points over one drag. Scaled from the
/// size recorded here it returns to exactly where it started.
struct UnroundedWindowSizes {
    private final class Entry {
        let base: NSSize, scale: CGFloat
        /// The frame size the last change left the window with.
        var result: NSSize
        init(base: NSSize, scale: CGFloat, result: NSSize) {
            (self.base, self.scale, self.result) = (base, scale, result)
        }
    }

    private let entries = NSMapTable<NSWindow, Entry>.weakToStrongObjects()

    /// The size `window`, drawn at `previousScale`, has at `scale`. Call `didResize` once it is applied.
    func size(of window: NSWindow, from previousScale: CGFloat, to scale: CGFloat) -> NSSize {
        let entry: Entry
        // Resized since by the user or a layout: its frame is the size to scale from now.
        if let known = entries.object(forKey: window), known.result == window.frame.size {
            entry = known
        } else {
            entry = Entry(base: window.frame.size, scale: previousScale, result: window.frame.size)
            entries.setObject(entry, forKey: window)
        }
        let ratio = scale / entry.scale
        return NSSize(width: entry.base.width * ratio, height: entry.base.height * ratio)
    }

    /// `window` now has the frame the last `size(of:from:to:)` led to.
    func didResize(_ window: NSWindow) {
        entries.object(forKey: window)?.result = window.frame.size
    }
}
