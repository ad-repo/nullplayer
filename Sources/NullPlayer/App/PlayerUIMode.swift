import Foundation

/// The controller family a `PlayerUIMode` is rendered by. This is the explicit, non-binary
/// replacement for the old "modern vs. classic" boolean: a mode is not merely "modern or not",
/// it belongs to exactly one of four independently-implemented families.
///
/// - `classic`: the original Winamp 2.x-style `MainWindowController` family.
/// - `nullPlayerModern`: NullPlayer's own modern controllers (`Modern*WindowController`),
///   used by both `.modern` and `.metal` (they differ only in skin family, not controllers).
/// - `winampModern`: the Winamp 5.x `.wal` (Wasabi XML + MAKI) family. Distinct from the other
///   two — it is neither "classic" nor "NullPlayer modern". Callers must route controller,
///   geometry, and auxiliary-window decisions through this enum, never through a boolean that
///   would silently fold `winampModern` into one of the other families.
/// - `wmp`: the Windows Media Player `.wmz`/`.wms` family.
/// - `audion`: Panic Audion faces (folders of `index.json` + PNGs).
/// - `sonique`: Sonique 1.x skins (`.sgf`).
/// - `cube`: six ClassicPro `.wal` skins on the faces of one 3D cube (`Windows/Cube/`).
/// - `plexamp`: Plexamp skins (`.plexampskin`, `skin.json`), one resizable canvas (`Windows/PlexampSkin/`).
enum PlayerUIControllerFamily: CaseIterable {
    case classic
    case nullPlayerModern
    case winampModern
    case wmp
    case audion
    case sonique
    case aimp
    case cube
    case plexamp

    /// The traits a family declares. Every family's row is one case of `traits` below, so a new
    /// family is one row, and each trait's doc comment (on the property that reads it) says what it means.
    private struct Traits {
        let hostsForeignSkin: Bool
        let bringsOwnRuntime: Bool
        let isSingleCanvas: Bool
        let hasSkinOwnedWindows: Bool
        let offersMatchMainWindowWidth: Bool
        let runsWalEngine: Bool
        let sizesOwnMainWindow: Bool
        let placeTrace: PlaceTrace
        /// The Match Main Window Width setting applies to this family's native windows.
        var followsMatchWidthSetting: Bool = true
        /// Every docked window is clamped under the screen top, not only the ones carried above the dragged window.
        var clampsEveryDockedWindow: Bool = false
        /// The family's player has a Record key (AIMP's `acPlayerRadioCapture`).
        var hasRecordKey: Bool = false
        /// Its windows' content may inset their docking frame (`DockingInsetProviding`); no other family's does.
        var hasDockingInsets: Bool = false
        /// UI Size offers the steps below 50% and between 50% and 90% (`UIScaleLevel.levels(for:)`).
        var offersSmallUISizes: Bool = false
        /// The player is small pixel art, scaled freely and optionally smoothed (`drawsPixelArt`).
        var drawsPixelArt: Bool = false
    }

    private static let walPlaceTrace = PlaceTrace(flag: "WINAMP_MODERN_PLACE_TRACE", tag: "wal")
    private static let wmpPlaceTrace = PlaceTrace(flag: "WMP_PLACE_TRACE", tag: "wmp")
    private static let audionPlaceTrace = PlaceTrace(flag: "AUDION_PLACE_TRACE", tag: "audion")
    private static let soniquePlaceTrace = PlaceTrace(flag: "SONIQUE_PLACE_TRACE", tag: "sonique")
    private static let aimpPlaceTrace = PlaceTrace(flag: "AIMP_PLACE_TRACE", tag: "aimp")
    private static let plexampPlaceTrace = PlaceTrace(flag: "PLEXAMP_PLACE_TRACE", tag: "plexamp")

    private var traits: Traits {
        switch self {
        case .classic:
            return Traits(hostsForeignSkin: false, bringsOwnRuntime: false, isSingleCanvas: false,
                          hasSkinOwnedWindows: false, offersMatchMainWindowWidth: false, runsWalEngine: false,
                          sizesOwnMainWindow: false, placeTrace: Self.walPlaceTrace, drawsPixelArt: true)
        case .nullPlayerModern:
            return Traits(hostsForeignSkin: false, bringsOwnRuntime: false, isSingleCanvas: false,
                          hasSkinOwnedWindows: false, offersMatchMainWindowWidth: false, runsWalEngine: false,
                          sizesOwnMainWindow: false, placeTrace: Self.walPlaceTrace)
        case .winampModern:
            return Traits(hostsForeignSkin: true, bringsOwnRuntime: false, isSingleCanvas: false,
                          hasSkinOwnedWindows: true, offersMatchMainWindowWidth: true, runsWalEngine: true,
                          sizesOwnMainWindow: true, placeTrace: Self.walPlaceTrace)
        case .wmp:
            return Traits(hostsForeignSkin: true, bringsOwnRuntime: true, isSingleCanvas: false,
                          hasSkinOwnedWindows: true, offersMatchMainWindowWidth: true, runsWalEngine: false,
                          sizesOwnMainWindow: true, placeTrace: Self.wmpPlaceTrace)
        case .audion:
            return Traits(hostsForeignSkin: true, bringsOwnRuntime: true, isSingleCanvas: true,
                          hasSkinOwnedWindows: false, offersMatchMainWindowWidth: false, runsWalEngine: false,
                          sizesOwnMainWindow: false, placeTrace: Self.audionPlaceTrace, drawsPixelArt: true)
        case .sonique:
            return Traits(hostsForeignSkin: true, bringsOwnRuntime: true, isSingleCanvas: true,
                          hasSkinOwnedWindows: false, offersMatchMainWindowWidth: false, runsWalEngine: false,
                          sizesOwnMainWindow: false, placeTrace: Self.soniquePlaceTrace)
        case .aimp:
            return Traits(hostsForeignSkin: true, bringsOwnRuntime: true, isSingleCanvas: false,
                          hasSkinOwnedWindows: true, offersMatchMainWindowWidth: false, runsWalEngine: false,
                          sizesOwnMainWindow: true, placeTrace: Self.aimpPlaceTrace,
                          followsMatchWidthSetting: false, clampsEveryDockedWindow: true, hasRecordKey: true,
                          hasDockingInsets: true, offersSmallUISizes: true)
        // The cube runs the `.wal` engine, which keeps NullPlayer's classic windows as its fallback:
        // it brings no runtime of its own.
        case .cube:
            return Traits(hostsForeignSkin: true, bringsOwnRuntime: false, isSingleCanvas: true,
                          hasSkinOwnedWindows: false, offersMatchMainWindowWidth: false, runsWalEngine: true,
                          sizesOwnMainWindow: false, placeTrace: Self.walPlaceTrace, followsMatchWidthSetting: false)
        // One canvas the user sizes freely: the skin lays itself out for whatever size it is given.
        case .plexamp:
            return Traits(hostsForeignSkin: true, bringsOwnRuntime: true, isSingleCanvas: true,
                          hasSkinOwnedWindows: false, offersMatchMainWindowWidth: false, runsWalEngine: false,
                          sizesOwnMainWindow: true, placeTrace: Self.plexampPlaceTrace, followsMatchWidthSetting: false,
                          hasDockingInsets: true)
        }
    }

    /// Draws a third-party skin format (`.wal`, `.wmz`, an Audion face), so the skin owns the player
    /// and NullPlayer's own windows float free beside it rather than in Classic's centre stack: tiled
    /// on first show, reopened where they were left, recovered when off screen, never slid up or
    /// refit to a stack, and with none of NullPlayer's compact or inline-visualization alternatives.
    /// Its main window is the skin's own canvas, so its width is never a classic zoom.
    var hostsForeignSkin: Bool { traits.hostsForeignSkin }

    /// Brings its own player runtime, app-authored fallback included (`.wmz`, Audion, Sonique). Nothing built
    /// on the Classic/Original skin engines runs beside it: no default skin load, no Compact Mode or
    /// Compact Window, no Classic stack size floor. `.wal` hosts a Classic skin beneath its own, so it
    /// is not one.
    var bringsOwnRuntime: Bool { traits.bringsOwnRuntime }

    /// The Classic stack repairs (the self-heal and the one after a relaunch) run only over Classic, Cube and
    /// `.wal` windows: a skin-owned window's size is the skin's (W217, `docs/wmp-skin/wmp-backlog-archive.md`).
    var repairsClassicStack: Bool { self != .nullPlayerModern && !bringsOwnRuntime }

    /// The skin is one borderless canvas and nothing else (an Audion face, a Sonique skin): no
    /// windows of its own beside the player, and no column for NullPlayer's centre stack to hang off.
    /// `.wal`, `.wmz` and AIMP declare windows of their own, so they are not.
    var isSingleCanvas: Bool { traits.isSingleCanvas }

    /// One canvas drawn by a runtime of its own (Audion, Sonique, Plexamp): a NullPlayer window hidden
    /// detached beside it is shown where it was left, not placed beside the skin again. The cube is one
    /// canvas too, but on the `.wal` engine, so it places its windows as `.wal` does.
    var isOwnCanvas: Bool { isSingleCanvas && bringsOwnRuntime }

    /// The skin opens top-level windows of its own beside the player (`.wmz` views, `.wal`
    /// containers, AIMP forms), which its controller hands `WindowManager` through
    /// `SkinOwnedWindowsProviding`. A single-canvas family (`isSingleCanvas`) has none.
    var hasSkinOwnedWindows: Bool { traits.hasSkinOwnedWindows }

    /// Offers Match Main Window Width in the Windows menu. `.wal` and `.wmz` only. Classic and Original
    /// always match; the cube's window is its turning square; an AIMP deck (Denon-DR-F2-4K is 2682pt), an
    /// Audion face and a Sonique skin are arbitrary canvases whose width is no width for a window beside
    /// them. Audion and Sonique still follow a setting made in another family
    /// (`WindowManager.nativeWindowDefaultWidth`), as they did before AIMP.
    var offersMatchMainWindowWidth: Bool { traits.offersMatchMainWindowWidth }

    /// Whether the Match Main Window Width setting sizes this family's native windows beside its
    /// main window. Not the cube (its window is its turning square) nor AIMP (its deck is an arbitrary
    /// canvas); every other family follows it, as Classic always has.
    var followsMatchWidthSetting: Bool { traits.followsMatchWidthSetting }

    /// Every docked window is clamped under the screen top (`WindowManager.applySnapping`), not only
    /// those carried above the dragged one: AIMP windows' top margins differ.
    var clampsEveryDockedWindow: Bool { traits.clampsEveryDockedWindow }

    /// Has a Record key, so its player's context menu and the menu bar's Playback menu carry Recording.
    var hasRecordKey: Bool { traits.hasRecordKey }

    /// Its windows' content may inset the frame they dock by (`WindowManager.dockingInsets(of:)`): AIMP's, and
    /// a Plexamp skin's in a shape. A window of another family, left with such a content view during a switch, docks by its frame.
    var hasDockingInsets: Bool { traits.hasDockingInsets }

    /// UI Size goes down to 25% in steps of 10%. Only AIMP's: an AIMP deck can be larger than the
    /// screen (Denon-DR-F2-4K is 2682pt). Every other family keeps 50% and 90% as its only sizes below 100%.
    var offersSmallUISizes: Bool { traits.offersSmallUISizes }

    /// The player is small pixel art (classic skins, Audion faces): it scales freely between the UI
    /// Size levels (`WindowManager.setFreeUIScale`) and offers Smooth Pixel Art (`PixelArtSmoothing`).
    var drawsPixelArt: Bool { traits.drawsPixelArt }

    /// UI Size below 100% shrinks the skin's own windows and leaves NullPlayer's (playlist, library,
    /// visualizations) at 100%; above 100% it scales them all (`WindowManager.classicScaleMultiplier`). Not
    /// Classic and Original, whose windows line up with the player, nor the cube, whose window is UI Size's.
    var shrinksSkinOnly: Bool { hostsForeignSkin && self != .cube }

    /// NullPlayer's windows beside the player take their colours from its skin, and redraw as those arrive or change
    /// (`hostedSurfaceStyleDidChange`). Not the cube, whose faces' skins turn under them.
    var coloursNativeWindows: Bool { hostsForeignSkin && self != .cube }

    /// The scale of NullPlayer's own windows beside a player drawn at `playerScale`.
    func nativeWindowScale(playerScale: CGFloat) -> CGFloat {
        shrinksSkinOnly ? max(1, playerScale) : playerScale
    }

    /// Runs the `.wal` engine, so `WindowManager`'s skin-surface, palette and menu routing reach a
    /// `WinampModernMainWindowController` (`WindowManager.walEngineController`): the `.wal` mode's
    /// own, or the cube's front face.
    var runsWalEngine: Bool { traits.runsWalEngine }

    /// The skin enforces its own least main-window size (`.wal`'s `minimum_w`/`minimum_h`, `.wmz`'s
    /// `WMPResizeLimits`, an AIMP form's layout), so `WindowManager` never pins the window's
    /// `minSize` to its current size.
    var sizesOwnMainWindow: Bool { traits.sizesOwnMainWindow }

    /// The environment flag that logs where this family's windows are placed (`<flag>=1`), and the
    /// tag its own lines carry. Classic and Original have no flag of their own: their placements log
    /// under `.wal`'s, as they did before the families had one each.
    var placeTrace: PlaceTrace { traits.placeTrace }

    /// A family's placement log: its environment flag and the tag its lines carry.
    struct PlaceTrace {
        let flag: String
        let tag: String
        /// Whether the flag is set (`<flag>=1`), read once when the trace is made: each family's trace is
        /// a static, so the environment is not read on every placement.
        let isOn: Bool

        init(flag: String, tag: String) {
            self.flag = flag
            self.tag = tag
            isOn = ProcessInfo.processInfo.environment[flag] == "1"
        }
    }
}

enum PlayerUIMode: String, CaseIterable {
    case classic
    case modern
    case metal
    case winampModern
    case wmp
    case audion
    case sonique
    case aimp
    case cube
    case plexamp

    static let userDefaultsKey = "uiMode"
    private static let legacyModernEnabledKey = "modernUIEnabled"

    var displayName: String {
        switch self {
        case .classic: return "Classic"
        case .modern: return ModernSkinFamily.modern.displayName
        case .metal: return ModernSkinFamily.metal.displayName
        case .winampModern: return "Modern"
        case .wmp: return "Media Player"
        case .audion: return "Audion Faces"
        case .sonique: return "Sonique"
        case .aimp: return "AIMP"
        case .cube: return "cPro-Cube"
        case .plexamp: return "Plexamp 5"
        }
    }

    /// The controller family that renders this mode. The single source of truth for
    /// classic vs. NullPlayer-modern vs. Winamp-modern vs. WMP routing.
    var controllerFamily: PlayerUIControllerFamily {
        switch self {
        case .classic: return .classic
        case .modern, .metal: return .nullPlayerModern
        case .winampModern: return .winampModern
        case .wmp: return .wmp
        case .audion: return .audion
        case .sonique: return .sonique
        case .aimp: return .aimp
        case .cube: return .cube
        case .plexamp: return .plexamp
        }
    }

    /// Whether this build offers the mode at all; a mode it does not is never stored or entered.
    var isAvailable: Bool {
        switch controllerFamily {
        case .wmp: return AppCapabilities.supports(.wmpSkinMode)
        case .audion: return AppCapabilities.supports(.audionFaceMode)
        case .sonique: return AppCapabilities.supports(.soniqueSkinMode)
        case .aimp: return AppCapabilities.supports(.aimpSkinMode)
        case .cube: return AppCapabilities.supports(.cubeMode)
        case .plexamp: return AppCapabilities.supports(.plexampSkinMode)
        case .classic, .nullPlayerModern, .winampModern: return true
        }
    }

    /// Whether this mode uses NullPlayer's own modern controllers (`Modern*WindowController`).
    ///
    /// This is intentionally narrow: it is true **only** for the `nullPlayerModern` family, NOT
    /// for `winampModern` or `wmp`. Each of those is a separate family that selects its own
    /// window controllers, so folding them in here would pick the wrong window family. Callers
    /// that need multi-way behavior must switch on `controllerFamily`.
    var usesModernControllers: Bool {
        controllerFamily == .nullPlayerModern
    }

    /// Whether this mode uses the 21-band EQ layout.
    ///
    /// A policy of its own, not the controller family: each family takes the layout its EQ
    /// controls need. `winampModern` deliberately uses the **classic 10-band** layout (cPro-Bento
    /// embeds a classic-10 EQ) even though it is a "modern" skin system; `sonique` uses the 21
    /// bands so each of its drawer's 20 sliders drives a band of its own.
    var usesModernEQLayout: Bool {
        switch self {
        // The cube's faces are ClassicPro skins, which embed a classic 10-band EQ.
        case .classic, .winampModern, .wmp, .audion, .aimp, .cube, .plexamp: return false
        case .modern, .metal, .sonique: return true
        }
    }

    var modernSkinFamily: ModernSkinFamily? {
        switch self {
        case .classic, .winampModern, .wmp, .audion, .sonique, .aimp, .cube, .plexamp: return nil
        case .modern: return .modern
        case .metal: return .metal
        }
    }

    static func stored(
        in defaults: UserDefaults = .standard,
        forcedMode: PlayerUIMode? = AppPersistence.forcedUIMode
    ) -> PlayerUIMode {
        if let forcedMode {
            return forcedMode
        }
        if let rawValue = defaults.string(forKey: userDefaultsKey),
           let mode = PlayerUIMode(rawValue: rawValue) {
            return mode
        }
        return defaults.bool(forKey: legacyModernEnabledKey) ? .modern : .classic
    }

    func persist(
        in defaults: UserDefaults = .standard,
        forcedMode: PlayerUIMode? = AppPersistence.forcedUIMode
    ) {
        guard forcedMode == nil else { return }
        defaults.set(rawValue, forKey: Self.userDefaultsKey)
        defaults.set(usesModernControllers, forKey: Self.legacyModernEnabledKey)
    }

    static func allowsAssignment(
        _ requestedMode: PlayerUIMode,
        forcedMode: PlayerUIMode? = AppPersistence.forcedUIMode
    ) -> Bool {
        forcedMode == nil || forcedMode == requestedMode
    }
}
