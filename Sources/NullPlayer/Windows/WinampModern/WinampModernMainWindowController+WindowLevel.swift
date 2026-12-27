import AppKit

extension WinampModernMainWindowController {
    /// Put a skin window on its level as it is about to be shown. ClassicPro's playlist search
    /// results open over the player from an `ontop="1"` layout; left at the normal level they came
    /// up behind a player that is Always On Top, and fell behind any other as soon as it was clicked
    /// (#1265). A notifier keeps the level it was made with.
    func applyLevel(to container: AuxiliaryContainer) {
        guard !container.isNotifier else { return }
        container.window.level = Self.windowLevel(layout: container.view.renderer.layout,
                                                  alwaysOnTop: WindowManager.shared.isAlwaysOnTop)
    }

    /// One above Always On Top's level for an `ontop="1"` layout, so raising the player never covers it.
    static func windowLevel(layout: WasabiObject, alwaysOnTop: Bool) -> NSWindow.Level {
        if layout.attributes["ontop"] == "1" { return .init(rawValue: NSWindow.Level.floating.rawValue + 1) }
        return alwaysOnTop ? .floating : .normal
    }
}
