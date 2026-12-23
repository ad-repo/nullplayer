import AppKit

/// The windows that open beside the player and span the windows under it: the Library on its right,
/// Visualizations on its left. Both are placed and follow UI Size by the same rules.
extension WindowManager {
    enum SideWindowEdge { case left, right }

    private func dockedSideFrame(for window: NSWindow, width: CGFloat, edge: SideWindowEdge) -> NSRect? {
        edge == .left ? leftDockedSideFrame(for: window, width: width) : rightDockedSideFrame(for: window, width: width)
    }

    /// Whether a side window has the height of the windows under the player, which can be below its
    /// minimum: in Classic and Original, when there are any. Beside a skin's player it has its own (W237).
    private var sideWindowsSpanStack: Bool {
        !runningControllerFamily.hostsForeignSkin && centerStackHasMultipleWindows
    }

    /// Gives a side window that is about to be shown its frame. Priority: explicit restored frame (launch /
    /// mode-rebuild) → remembered session frame (reopen after hide/close) → default beside the stack
    /// (first-ever open).
    func placeSideWindow(_ window: NSWindow, edge: SideWindowEdge, isNew: Bool, restored: NSRect?,
                         remembered: NSRect?, rememberedDocked: Bool) {
        MainActor.assumeIsolated { hostedBorderLayout?.updateMinimum(of: window) }
        var takesStackHeight = sideWindowsSpanStack
        if let frame = restored, frame != .zero {
            window.setFrame(frame, display: true)
            let isDocked = edge == .left ? sideFrameIsLeftDockedToCurrentStack(frame) : sideFrameIsRightDockedToCurrentStack(frame)
            takesStackHeight = takesStackHeight && isDocked
        } else if let frame = remembered, frame != .zero {
            if rememberedDocked, let dockedFrame = dockedSideFrame(for: window, width: frame.width, edge: edge) {
                // The Library alone keeps a remembered height beside a skin's player.
                window.setFrame(edge == .left ? dockedFrame : Self.dockedLibraryReopenFrame(
                    reDerived: dockedFrame,
                    remembered: frame,
                    preservingRememberedHeight: runningControllerFamily.hostsForeignSkin
                ), display: true)
            } else {
                window.setFrame(frame, display: true)
                takesStackHeight = false
            }
        } else {
            // A new window has its width at 100%; one that exists has followed UI Size while closed.
            let width = window.frame.width * (isNew ? classicScaleMultiplier : 1)
            if let newFrame = dockedSideFrame(for: window, width: width, edge: edge) {
                window.setFrame(newFrame, display: true)
            }
        }
        // A frame saved at another UI Size, or the default one, can be too small for this one.
        var frame = window.frame
        frame.size.width = max(frame.width, window.minSize.width)
        if !takesStackHeight { frame.size.height = max(frame.height, window.minSize.height) }
        guard frame.size != window.frame.size else { return }
        // Growing keeps the top edge, and the edge that faces the player.
        frame.origin.y = window.frame.maxY - frame.height
        if edge == .left { frame.origin.x = window.frame.maxX - frame.width }
        window.setFrame(frame, display: true)
    }

    /// The size a side window takes for a UI Size change, given the one it `scaled` to. `stackHeight` is
    /// the height of the player and the windows under it, nil with none under it.
    func sideWindowSize(_ window: NSWindow, scaled: NSSize, stackHeight: CGFloat?) -> NSSize {
        let width = max(window.minSize.width, scaled.width)
        if window.isVisible, !runningControllerFamily.hostsForeignSkin, let stackHeight {
            return NSSize(width: width, height: stackHeight)
        }
        // A closed one that docks to a stack takes its height when it opens.
        return NSSize(width: width, height: max(window.minSize.height, min(scaled.height, sideWindowHeightLimit)))
    }

    /// The tallest a UI Size change makes a side window: what the screen has room for beside the player.
    var sideWindowHeightLimit: CGFloat {
        guard let player = mainWindowController?.window else { return .greatestFiniteMagnitude }
        return clampToScreen(sideWindowHeight: .greatestFiniteMagnitude, mainFrame: dockingFrame(of: player))
    }

    /// `minimum`, no taller than the player's screen has room for with a skin's border around it.
    func minimumFittingScreen(_ minimum: NSSize, addedHeight: CGFloat) -> NSSize {
        guard let screen = mainWindowController?.window?.screen ?? NSScreen.main else { return minimum }
        return NSSize(width: minimum.width, height: min(minimum.height, screen.visibleFrame.height - addedHeight))
    }
}
