import AppKit

/// The sizes a UI Size change asked for, before AppKit rounded them to whole points.
///
/// `WindowManager.applyDoubleSize` scales a window by the ratio of the new scale to the old. A free-scale
/// drag does that on every mouse move, and AppKit rounds each frame, up more often than down: scaled from
/// its frame each time, a window grew by tens of points over one drag. Scaled from the size recorded here
/// it returns to where it started.
struct UnroundedWindowSizes {
    private final class Entry {
        let exact, frame: NSSize
        init(exact: NSSize, frame: NSSize) { self.exact = exact; self.frame = frame }
    }

    private let entries = NSMapTable<NSWindow, Entry>.weakToStrongObjects()

    /// The size to scale `window` from: the one recorded, while the window still has the frame it
    /// resulted in, else its frame's (the user or a layout has resized it since).
    func size(of window: NSWindow) -> NSSize {
        guard let entry = entries.object(forKey: window), entry.frame == window.frame.size else {
            return window.frame.size
        }
        return entry.exact
    }

    /// Records that `window`, now resized, was asked to be `exact`.
    func record(_ exact: NSSize, for window: NSWindow) {
        entries.setObject(Entry(exact: exact, frame: window.frame.size), forKey: window)
    }
}
