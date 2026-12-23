import AppKit

/// The Classic column of `WindowManager`: main, EQ, playlist stacked (`ui-guide`), so a skin's art
/// that runs across all three stays whole.
extension WindowManager {
    /// An EQ opened while windows hang under the main window goes directly under it, and they move
    /// down by its height, as closing it slides them back up (`slideUpWindowsBelow`).
    func insertClassicEqualizerBelowMain(_ eqWindow: NSWindow, mainWindow: NSWindow) {
        let mainFrame = mainWindow.frame
        let size = eqWindow.frame.size
        shiftWindowsDocked(below: mainFrame, among: centerStackSubWindows.filter { $0 !== eqWindow }, by: -size.height)
        isSnappingWindow = true
        eqWindow.setFrame(NSRect(x: mainFrame.minX, y: mainFrame.minY - size.height, width: size.width, height: size.height),
                          display: true)
        isSnappingWindow = false
        postLayoutChangeNotification()
    }

    /// The column slot a detached Equalizer vacated (`slot`, its frame before the restore): the windows
    /// docked beneath it move up by its height. The Equalizer itself keeps the frame it was restored to.
    func closeClassicEqualizerSlot(_ slot: NSRect, equalizer: NSWindow) {
        shiftWindowsDocked(below: slot, among: centerStackSubWindows.filter { $0 !== equalizer }, by: slot.height)
        postLayoutChangeNotification()
    }
}
