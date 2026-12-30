import AppKit

/// Windowshade mode: the Classic main window, equalizer and playlist rolled up into their 14px strips
/// (`SkinElements.Windowshade`). `classicFullHeights` holds the ones that are, with the height each goes
/// back to.
extension WindowManager {
    func isRolledUp(_ kind: ClassicShadeWindow) -> Bool {
        runningControllerFamily == .classic && classicFullHeights[kind] != nil
    }

    /// Whether a strip is on screen, which makes the stack too short to set a side window's height.
    var hasRolledUpWindow: Bool {
        ClassicShadeWindow.allCases.contains { visibleStrip($0) != nil }
    }

    /// The height of the lower strip of those on screen under the main window, nil with none.
    var stackedStripHeight: CGFloat? {
        [.equalizer, .playlist].compactMap { visibleStrip($0)?.frame.height }.min()
    }

    private func visibleStrip(_ kind: ClassicShadeWindow) -> NSWindow? {
        guard isRolledUp(kind), let window = classicShadeController(kind)?.window, window.isVisible else { return nil }
        return window
    }

    /// `full`, a window's height at `scale`, or its strip's while it is rolled up.
    func shadedHeight(_ kind: ClassicShadeWindow, full: CGFloat, scale: CGFloat? = nil) -> CGFloat {
        guard isRolledUp(kind) else { return full }
        // The playlist is drawn at the main window's zoom, whose edges may have been dragged.
        if kind == .playlist, scale == nil { return SkinElements.Windowshade.height * playlistChromeScale }
        return Self.classicShadeHeight(scale: scale ?? classicScaleMultiplier)
    }

    /// `shadedHeight` where the window is given a new size, which it goes back to when it is rolled down.
    func shadedHeight(_ kind: ClassicShadeWindow, newFull full: CGFloat, scale: CGFloat) -> CGFloat {
        if isRolledUp(kind) { classicFullHeights[kind] = full / scale }
        return shadedHeight(kind, full: full, scale: scale)
    }

    /// The main window's height as if it were not rolled up; nil while it is not.
    var shadedMainFullHeight: CGFloat? {
        isRolledUp(.main) ? classicFullHeights[.main].map { $0 * classicScaleMultiplier } : nil
    }

    static func classicShadeHeight(scale: CGFloat) -> CGFloat {
        SkinElements.Windowshade.height * Skin.scaleFactor * scale
    }

    private func classicShadeController(_ kind: ClassicShadeWindow) -> ClassicShadeController? {
        switch kind {
        case .main: mainWindowController as? ClassicShadeController
        case .equalizer: equalizerWindowController as? ClassicShadeController
        case .playlist: playlistWindowController as? ClassicShadeController
        }
    }

    /// Rolls `kind`'s window up or down with its title bar held where it is; the windows docked under it follow.
    func setRolledUp(_ rolledUp: Bool, _ kind: ClassicShadeWindow) {
        guard runningControllerFamily == .classic, rolledUp != isRolledUp(kind),
              let controller = classicShadeController(kind), let window = controller.window else { return }
        // Where each window docked below is now: a docked child may be moved along by AppKit, so afterwards its
        // place is the one it had plus the height gained, whoever moved it.
        let below = Self.windowsDocked(below: window.frame, among: snapTargetWindows().filter { $0 !== window },
                                       threshold: dockThreshold).map { (window: $0, y: $0.frame.minY) }
        let bottom = window.frame.minY
        let scale = classicScaleMultiplier
        var frame = window.frame
        let height: CGFloat
        if rolledUp {
            classicFullHeights[kind] = frame.height / scale
            // From the window itself: its edges may have been dragged to a size of its own.
            let zoom = kind == .playlist ? playlistChromeScale : frame.width / SkinElements.Windowshade.width
            height = SkinElements.Windowshade.height * zoom
        } else {
            height = (classicFullHeights.removeValue(forKey: kind) ?? 0) * scale
        }
        frame.origin.y = frame.maxY - height
        frame.size.height = height

        controller.syncShade()
        withProgrammaticWindowFrameChange { window.setFrame(frame, display: true) }
        moveSnapTargets(below.map { (window: $0.window, dx: 0, dy: $0.y + window.frame.minY - bottom - $0.window.frame.minY) })
        updateDockedChildWindows()
        postLayoutChangeNotification()
    }

    /// The state a session was saved in, before its windows' frames, which were saved rolled up, are restored.
    func restoreRolledUpWindows(_ heights: [String: Double]?) {
        guard runningControllerFamily == .classic else { return }
        classicFullHeights = Dictionary(uniqueKeysWithValues: (heights ?? [:]).compactMap { name, height in
            ClassicShadeWindow(rawValue: name).map { ($0, CGFloat(height)) }
        })
        ClassicShadeWindow.allCases.forEach { classicShadeController($0)?.syncShade() }
    }

    var rolledUpWindowsForSaving: [String: Double]? {
        guard runningControllerFamily == .classic, !classicFullHeights.isEmpty else { return nil }
        return Dictionary(uniqueKeysWithValues: classicFullHeights.map { ($0.key.rawValue, Double($0.value)) })
    }
}
