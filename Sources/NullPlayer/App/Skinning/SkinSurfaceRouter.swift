import AppKit

/// A window of NullPlayer's that a loaded skin may draw its own copy of. These are the surfaces every
/// family is asked about through one route; the visualization windows stay on their families' own
/// routes.
enum SkinSurface: CaseIterable {
    case playlist
    case library
    case equalizer
    case video
}

/// Answers show, toggle and visibility for the surfaces the loaded skin draws itself, so the View
/// menu, a restored session and the skin's own button reach the same thing. NullPlayer's window is
/// the fallback for every surface `drawsSurface` answers false for.
///
/// One conformer per family, picked by `WindowManager.skinSurfaceRouter`'s switch on the family:
/// `.wal`'s `WinampModernSurfaceCoordinator`, `.wmz`'s `WMPSkinSurfaceRouter`, Sonique's controller
/// (its navigator drawer is its equaliser) and AIMP's (the skin's own playlist and library forms).
protocol SkinSurfaceRouter {
    /// Whether the skin draws this surface itself, so NullPlayer must not open its own window for it.
    func drawsSurface(_ surface: SkinSurface) -> Bool
    /// Whether the skin's copy of a surface it draws is on screen.
    func isShowingSurface(_ surface: SkinSurface) -> Bool
    /// Whether a toggle of a surface the skin draws can put it away. False where the skin's own
    /// button only ever opens it (a `.wmz` view): the View menu then shows the item checked and
    /// inert while it is on screen, as there is nothing for it to do.
    func toggleClosesSurface(_ surface: SkinSurface) -> Bool
    /// Shows a surface the skin draws. `toggle` false is a show (a menu restore, the launch restore,
    /// a mode rebuild); `restoredFrame` is the saved frame for a skin-owned *window*, and a router
    /// whose surface has no window of its own ignores it.
    func revealSurface(_ surface: SkinSurface, toggle: Bool, restoredFrame: NSRect?)
    /// Holds the opening of NullPlayer's window for `surface` until the skin has said whether it draws
    /// that surface itself; false when there is nothing to wait for and the caller opens now.
    func deferUntilSkinLoads(_ surface: SkinSurface, _ open: @escaping () -> Void) -> Bool
}

extension SkinSurfaceRouter {
    func toggleClosesSurface(_ surface: SkinSurface) -> Bool { true }
    func deferUntilSkinLoads(_ surface: SkinSurface, _ open: @escaping () -> Void) -> Bool { false }
}

/// A router whose skin draws a library browser the Plex browser's tabs and History also set: the
/// browse mode lives in the skin's browser, so `WindowManager.plexBrowserBrowseMode` goes through it.
/// Only the routers that draw one conform; `libraryBrowseMode` is nil while the skin draws none.
protocol SkinLibraryBrowseProviding: AnyObject {
    var libraryBrowseMode: Int? { get set }
}

/// Opens of NullPlayer's own windows that a skin brings about, not the user: those held while it loaded
/// (`deferUntilSkinLoads`), and those a switch to a skin that draws no such window carries over.
@MainActor
enum SkinSurfaceOpens {
    /// Opens them, and leaves the keyboard on the player where it was there: each open takes it, so the
    /// last window opened swallowed the player's keys.
    static func perform(_ opens: [() -> Void], beside player: NSWindow?) {
        let playerHasKeyboard = NSApp.keyWindow == nil || NSApp.keyWindow === player
        opens.forEach { $0() }
        if !opens.isEmpty, playerHasKeyboard, player?.isVisible == true { player?.makeKey() }
    }
}
