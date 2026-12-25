import AppKit

/// The colours NullPlayer's own windows wear beside a Plexamp skin. A skin declares no palette, so
/// they are neutral until one is derived from what the skin draws (backlog).
enum PlexampSkinPalette {
    static let neutral = SkinnedSurfaceStyle(roles: SkinnedSurfaceRoles(
        background: NSColor(calibratedWhite: 0.1, alpha: 1), text: NSColor(calibratedWhite: 0.8, alpha: 1),
        currentText: .white, selectionBackground: NSColor(calibratedRed: 0.24, green: 0.38, blue: 0.62, alpha: 1),
        selectionText: .white, treeText: NSColor(calibratedWhite: 0.8, alpha: 1),
        treeSelection: NSColor(calibratedRed: 0.24, green: 0.38, blue: 0.62, alpha: 1)))
}
