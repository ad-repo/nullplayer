import AppKit

/// The Lyrics window's visibility and show/toggle. Its controller is `WindowManager.lyricsWindowController`
/// and its center-stack entries live in `CenterStackWindows.swift`.
extension WindowManager {
    var isLyricsVisible: Bool { isCenterStackWindowVisible(.lyrics) }

    func showLyrics(at restoredFrame: NSRect? = nil) {
        showAuxiliaryWindow(.lyrics, hosted: .lyrics, controller: \.lyricsWindowController, make: LyricsWindowController.init,
                            classicMinSize: LyricsWindowController.minSize, defaultSize: LyricsWindowController.defaultSize,
                            restoredFrame: restoredFrame)
    }

    func toggleLyrics() { toggleAuxiliaryWindow(.lyrics, controller: lyricsWindowController) { showLyrics() } }
}
