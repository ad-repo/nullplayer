import CoreGraphics
import CoreText
import Foundation

/// The pointer's effect on one frame: the control under it and the one held down.
struct AIMPSkinInteraction: Equatable, Sendable {
    var hovered: AIMPSkinControl.ID?
    var pressed: AIMPSkinControl.ID?
}

/// Something on screen the pointer can work: a control's rect in skin pixels and what it does.
struct AIMPSkinTarget: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// An AIMP action (`acPlayerPlay`), carried out by the window or the player.
        case action(AIMPAction)
        /// Runs the skin's `OnClick` event handler with this control as `Sender`.
        case handler(String)
        /// Runs `down` when pressed, with the pointer's place in the control as `Arguments` `X` and
        /// `Y`, and `up` when released, wherever the pointer is then. GX-R60's and the Onkyos' REW and
        /// FF wind while held (the handlers switch a seek timer on and off); a click on SL-1200's
        /// record drops the needle at that groove.
        case hold(down: String, up: String?)
        /// Opens a menu: NullPlayer's like the one a key's `PopupMenu` names (`pmEqualizer`: the
        /// presets), else the player's.
        case menu(AIMPSkinPopup?)
        /// A playlist or library window's own maximize key: the window fills its screen, and back.
        case maximize
        /// Sets a counter's position: the step over the current one, wrapped by its `Module`.
        case counter(name: String, step: AIMPSkinStep)
        /// Shows or hides a layout item (Cassette-3D's VU meter panel).
        case toggle(item: String)
        /// Sets a provider to a fixed value, 0–1 (Vega's balance left/centre/right keys).
        case setValue(provider: AIMPSkinProvider, value: Double)
        /// Sets a tabbed group's page: the step over the current page, wrapped to its tab count.
        case page(group: String, step: AIMPSkinStep)
        /// A slider over a data provider (`prvVolume`), dragged along its long side.
        case slider(provider: AIMPSkinProvider?, vertical: Bool)
        /// A filmstrip knob over a data provider, turned by dragging.
        case knob(provider: AIMPSkinProvider?)
        /// A masked selector (`SliderMasked` over a tabbed group or a few-position counter): a
        /// press, and a drag, set it to the position its mask's grey reads under the pointer, of
        /// `positions` (AIMP 5.40: Sharp GF-777's function switch, Pioneer CT-F1000's TAPE, #944).
        case pick(Selection, positions: Int)
        /// A skin's own playlist: its rows in view, down from the top of the rect, positions in the
        /// rows the quick search leaves. A click selects a row, a double click plays it, the wheel
        /// scrolls.
        case playlist(AIMPSkinLayout.Rows)
        /// A list's quick search box ("Playlist", "MLTable", "MLGroupingTree"): a click types into it.
        /// `indent`: where its text starts, in from the box's left edge (`AIMPSkinLayout.Look.search`).
        case search(list: AIMPSkinList, indent: CGFloat)
        /// The library's group tree or table, in the skin's list colours: NullPlayer's library
        /// browser sits over it (`AIMPSkinLibraryHost`) and takes its clicks.
        case libraryArea(AIMPSkinControl.Library)
        /// The playlist's scroll bar: a press or drag puts the thumb (`thumb` px long) under the
        /// pointer, scrolling to that share of `maxTop`, the last row that can be at the top.
        case playlistScroll(maxTop: Int, thumb: CGFloat)
        /// An AIMP 3.0 scroll bar's arrow key: a click scrolls the playlist `rows` (-1 up, 1 down),
        /// no further than `maxTop`.
        case playlistStep(rows: Int, maxTop: Int)
        /// A playlist's tab in the skin's row of them, drawn from tab `scroll.top` on; `id`: the source's
        /// playlist it stands for, nil the queue's own, or the bare row beside the tabs. A double click opens
        /// it, the wheel scrolls the row.
        case playlistTab(id: String?, scroll: AIMPSkinTabScroll)
        /// A key that scrolls the playlist tabs (`PlaylistTabs.ScrollUp`, `ScrollDown`): a click moves
        /// the row `tabs` (-1 or 1).
        case playlistTabStep(tabs: Int, scroll: AIMPSkinTabScroll)
        /// A scroll view (`view`), over all it shows, which the wheel scrolls; or its scroll bar
        /// (`thumb` > 0), whose thumb a press or drag puts under the pointer. `maxTop` px of it can
        /// scroll out of sight.
        case viewScroll(view: String, maxTop: CGFloat, thumb: CGFloat)
        case seek
        /// No left press of its own: a press on it moves the window, as on the form's bare face. It
        /// is a target for its right-click (`rightClick`): a display's or panel's `PopupMenu`.
        case face

        /// What a masked selector sets.
        enum Selection: Equatable, Sendable {
            case page(group: String)
            case counter(name: String)
        }

        /// Moved by dragging: a knob, slider, selector or seek bar.
        var isDraggable: Bool {
            switch self {
            case .knob, .slider, .pick, .seek: return true
            default: return false
            }
        }

        /// A key: a press on it acts, so a label's click goes through to it (`pressed`). Sliders, knobs,
        /// lists, scroll bars and panels are not keys.
        var isKey: Bool {
            switch self {
            case .action, .handler, .hold, .menu, .maximize, .counter, .toggle, .setValue, .page, .playlistStep, .playlistTabStep: return true
            default: return false
            }
        }

        /// A press on it moves the window: a `face`, or a playlist's tab, which takes a double click.
        var movesWindow: Bool {
            switch self {
            case .face, .playlistTab: true
            default: false
            }
        }

        /// A key a press on may become a drag of the knob or slider under it, once the pointer moves.
        var passesDragsThrough: Bool {
            switch self {
            case .action, .menu, .maximize: return true
            default: return false
            }
        }
    }

    /// The control it is on, and its name: what a script's handler gets as `Sender`.
    let control: AIMPSkinControl.ID
    let name: String
    let kind: Kind
    let rect: CGRect
    /// The button's hit mask, at the rect's size: a click on a transparent pixel of it falls through
    /// (Pioneer CT-F1000 draws REW and FF as two halves of one rect).
    var mask: AIMPAlphaMask? = nil
    /// A button's picture as drawn: where it is see-through, a click goes to a key under it
    /// (Bento's logo, a 68-px About key whose left 39 px are clear over its OPT key).
    var pixels: AIMPAlphaMask? = nil
    /// Where it can be hit, when a scroll view shows only part of it.
    var visibleRect: CGRect? = nil
    /// What it repeats while held (`ActionOnHold`: PREV and NEXT wind, VOLUME − and + step).
    var holdAction: AIMPAction?
    /// The skin counter a long press sets, and to what (`ActionOnLongClick`).
    var longClick: LongClick?
    struct LongClick: Equatable, Sendable {
        let counter: String
        let value: Int
    }
    /// The skin handler a key runs when let go (`OnMouseUp`), whatever else it does.
    var releaseHandler: String?
    /// What a right-click does instead of the menu (`ContextMenu`): a knob back to its middle
    /// (the Akais' bass and treble to 60), the balance keys to centre, an action.
    var rightClick: Kind?
    /// What the wheel does over it, where that is not what a press does (Soot's play/pause steps
    /// its volume counter on the wheel and runs its handlers on a click).
    var wheel: Kind?
    /// A text (`TextDisplay`): a left press goes through it to a key under it (`pressed`).
    var isLabel = false

    init(control: AIMPSkinControl.ID, name: String, kind: Kind, rect: CGRect, mask: AIMPAlphaMask? = nil) {
        self.control = control
        self.name = name
        self.kind = kind
        self.rect = rect
        self.mask = mask
    }

    /// Whether `point` (skin pixels) hits this target: inside its rect, on a drawn pixel. A mask of
    /// another size than the rect is sampled as the picture is drawn stretched over it, so the clear
    /// part of a stretched control is not clickable.
    func hit(_ point: CGPoint) -> Bool {
        guard isInSight(at: point) else { return false }
        guard let mask, let (x, y) = maskPixel(at: point) else { return true }
        return mask.covers(x, y)
    }

    /// The grey of the mask pixel under `point`, nil where the mask is clear, the point is off
    /// the part in sight (a drag past the lever's end), or there is no mask (`AIMPAlphaMask.grey`).
    func maskGrey(at point: CGPoint) -> Double? {
        guard isInSight(at: point), let mask, let (x, y) = maskPixel(at: point) else { return nil }
        return mask.grey(x, y)
    }

    /// The mask pixel under `point`, the mask drawn stretched over the rect.
    private func maskPixel(at point: CGPoint) -> (Int, Int)? {
        guard let mask, mask.width > 0, mask.height > 0, rect.width > 0, rect.height > 0 else { return nil }
        let x = Int((point.x - rect.minX) * CGFloat(mask.width) / rect.width)
        let y = Int((point.y - rect.minY) * CGFloat(mask.height) / rect.height)
        return (min(x, mask.width - 1), min(y, mask.height - 1))
    }

    /// Whether `point` (skin pixels) is on the part of it in sight: inside its rect and any clip a
    /// scroll view or what holds it puts on it, whatever its picture draws there.
    func isInSight(at point: CGPoint) -> Bool { rect.contains(point) && visibleRect?.contains(point) ?? true }

    /// Of `targets` (topmost last), the one a click at `point` reaches: the topmost hit, unless its
    /// picture is clear there and another is under it; past each clear one to the first drawn
    /// there, else the one just under.
    static func topmost(_ targets: [AIMPSkinTarget], at point: CGPoint) -> AIMPSkinTarget? {
        // Never to a scroll view's own area, which takes the wheel but no clicks: a press on its bare
        // face moves the window; M5's switches and dots are clear in their middles.
        let hits = targets.filter { $0.hit(point) && !$0.isScrollArea }
        guard let top = hits.last else { return nil }
        guard top.isClear(at: point) else { return top }
        let under = hits.dropLast()
        return under.last(where: { !$0.isClear(at: point) }) ?? under.last ?? top
    }

    /// Of `targets`, the one a left press at `point` reaches: a key under a label rather than the
    /// label, even one with an `Action` of its own (AIMP 5.40: J.R Black on Black's View opens its key's
    /// menu, not the text's converter, and a click on Antares' track title changes the cassette).
    /// With no key there, the label; a clear one drawn over it does not count.
    static func pressed(_ targets: [AIMPSkinTarget], at point: CGPoint) -> AIMPSkinTarget? {
        let top = topmost(targets, at: point)
        guard let top, top.isLabel, let index = targets.lastIndex(of: top),
              let under = topmost(targets[..<index].filter { !$0.isLabel }, at: point), under.kind.isKey else {
            return top
        }
        return under
    }

    /// A scroll view's whole area (its wheel), not its bar. Read from a zero thumb, which a bar in a
    /// zero-height item gets too (its thumb is at most the track): such a bar takes no clicks, as it always
    /// did. A separate kind would let it take them, a change to what a zero-height bar does, so it stays.
    var isScrollArea: Bool { if case .viewScroll(_, _, let thumb) = kind { thumb == 0 } else { false } }

    /// Whether its picture is clear at `point`, a hit on it (`pixels`).
    func isClear(at point: CGPoint) -> Bool {
        guard let pixels, pixels.width == Int(rect.width), pixels.height == Int(rect.height) else { return false }
        return !pixels.covers(Int(point.x - rect.minX), Int(point.y - rect.minY))
    }
}

/// The menus a skin's keys pop up (`PopupMenu`, a list's right-click) that NullPlayer has one like,
/// read once from AIMP's names; a name it has none for opens the player menu.
enum AIMPSkinPopup: Sendable, Equatable {
    /// The playlist's own (`pmPlaylistMain`, `pmMisc`), adding files (`pmAdd`), taking them out
    /// (`pmDelete`), sorting (`pmSorting`).
    case playlist, add, remove, sort
    /// The playlists the tabs show (`pmPlaylistList`), the open one checked: AIMP 5.40's way to those
    /// out of view. The playlist's own menu where there are none.
    case playlistList
    /// A right-click on the tabs (`pmPlaylistTabs`): the playlist's own menu, those playlists first in it.
    case playlistTabs
    /// The EQ presets.
    case equalizer
    /// The library window's own menu (`pmMLMisc`, `pmMLMainMenu`): adding to the library and
    /// rescanning it. Its tree's, table's, grouping presets' and removing menus have no stand-in:
    /// NullPlayer's library browser, over the lists, has its own.
    case library
    /// One the skin builds itself, by name (`AIMPSkinCustomMenu`): AIMP Modern's menu bar.
    case custom(String)
    /// Managing playlists (`pmManagePlaylist`): loading one, saving this one.
    case managePlaylist
    /// What the maintainer assigned AIMP's menus NullPlayer had none for
    /// (`docs/aimp/control-assignments.md`): stopping after a track (`pmStopOptions`) is the sleep
    /// timer; the utilities (`pmUtilities`) are the tag editor and Finder; the open variants
    /// (`pmOpenVariants`) add files, a folder or a playlist.
    case sleepTimer, utilities, openVariants
    /// The visualization display's menu: `pmDisplay`, the `PopupMenu` of a skin's `VisualDisplay`
    /// and level meters (4X, -Flo-4K, Kenwood KX-800), which AIMP 5.40 opens as its visualization
    /// menu, and `prvVisual.ContextMenu`. The display's modes, then NullPlayer's Visualizations menu
    /// (`AIMPSkinMainWindowController.visualizationMenu`). Not offered on a spectrum or level meter
    /// (`AIMPSkinControl.rightClick`).
    case visualization
    /// Jumping to a track (`pmJump`): the window's quick search, as `acSearchQuick`.
    case jump
    /// One of AIMP's library menus NullPlayer has nothing like (the library table's views and
    /// grouping, removing from it): NullPlayer's library browser over the lists has its own, so the
    /// key is dimmed and opens nothing (`AIMPSkinLayout.unavailable`), not the player menu in its
    /// place (WMP12 SB's toolbar, where five keys opened that one menu).
    case unavailable

    static let unavailableNames: Set<String> = [
        "pmMLTable", "pmMLTableViews", "pmMLDelete", "pmMLGroupingPresets", "pmMLGroupingTree",
    ]

    init?(_ name: String) {
        if Self.unavailableNames.contains(name) { self = .unavailable; return }
        switch name {
        case "pmManagePlaylist": self = .managePlaylist
        case "pmPlaylistList": self = .playlistList
        case "pmPlaylistTabs": self = .playlistTabs
        // NullPlayer has one queue: AIMP's new playlist and bookmarks menus are its menu.
        case "pmPlaylistMain", "pmMisc", "pmNewPlaylist", "pmPlayingFileBookmarks":
            self = .playlist
        case "pmStopOptions": self = .sleepTimer
        case "pmUtilities": self = .utilities
        case "pmOpenVariants": self = .openVariants
        case "pmDisplay": self = .visualization
        case "pmJump": self = .jump
        case "pmAdd": self = .add
        case "pmDelete": self = .remove
        case "pmSorting", "pmSort": self = .sort
        case "pmEqualizer", "pmEQPresets", "pmEQMenu", "pm_EQMenu": self = .equalizer
        case "pmMLMisc", "pmMLMainMenu": self = .library
        default: return nil
        }
    }
}

/// The lists a skin's windows draw from NullPlayer's: the playlist, and the library's table and
/// group tree. The raw value is the name a skin binds to (`Source="MLTable"`).
enum AIMPSkinList: String, Sendable {
    case playlist = "Playlist"
    case libraryTable = "MLTable"
    case libraryTree = "MLGroupingTree"
}
