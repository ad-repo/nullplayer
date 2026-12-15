import Carbon.HIToolbox
import XCTest
@testable import NullPlayer

/// The keys of the skin's own playlist (#853), as AIMP 5.40's playlist and NullPlayer's move its
/// selection: Up and Down a row, Page Up and Page Down a page, Home and End to the ends, Shift
/// extending from the anchor; the list scrolls the least that shows the row.
final class AIMPSkinPlaylistKeysTests: XCTestCase {
    private let all = Array(0..<24)

    func testUpAndDownMoveTheSelectionFromTheClickedRow() {
        var lists = AIMPSkinState.Lists()
        lists.select(1)
        lists.move(.by(1), shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [2])
        lists.move(.by(1), shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [3])
        XCTAssertEqual(lists.playlistTop, 1, "scrolled the least that shows row 3")
        lists.move(.by(-1), shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [2])
        XCTAssertEqual(lists.playlistTop, 1, "row 2 already shows")
        lists.move(.by(-5), shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [0], "held at the first row")
        XCTAssertEqual(lists.playlistTop, 0)
    }

    /// AIMP's Show Playing (`acPlaylistShowPlayable`): the playing row selected, scrolled into view
    /// the least, over the rows the quick search shows.
    func testRevealSelectsTheRowAndScrollsTheLeastThatShowsIt() {
        var lists = AIMPSkinState.Lists()
        lists.select(1)
        lists.reveal(10, shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [10])
        XCTAssertEqual(lists.playlistTop, 8, "row 10 at the bottom")
        lists.reveal(9, shown: all, visible: 3)
        XCTAssertEqual(lists.playlistTop, 8, "row 9 already shows")
        let searched = [2, 5, 7, 20]
        lists.reveal(3, shown: searched, visible: 2)
        XCTAssertEqual(lists.playlistSelection, [20], "the shown row's track")
        XCTAssertEqual(lists.playlistTop, 2, "positions in the shown rows")
    }

    func testShiftExtendsFromTheAnchorAndKeepsGoing() {
        var lists = AIMPSkinState.Lists()
        lists.select(3)
        lists.move(.by(1), extending: true, shown: all, visible: 3)
        lists.move(.by(1), extending: true, shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [3, 4, 5], "each press extends one row further")
        XCTAssertEqual(lists.playlistAnchor, 3)
        lists.move(.by(-3), extending: true, shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [2, 3], "back past the anchor")
        lists.move(.by(1), shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [3], "without Shift one row again")
    }

    func testHomeEndAndPagesScrollTheRowIntoView() {
        var lists = AIMPSkinState.Lists()
        lists.select(1)
        lists.move(.last, shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [23])
        XCTAssertEqual(lists.playlistTop, 21)
        lists.move(.first, shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [0])
        XCTAssertEqual(lists.playlistTop, 0)
        // As AIMP: from the first row, Page Down lands on row 4 with three whole rows in view.
        lists.move(.by(3), shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [3])
        XCTAssertEqual(lists.playlistTop, 1)
        lists.move(.by(-3), shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [0])
        XCTAssertEqual(lists.playlistTop, 0)
    }

    func testWithNothingSelectedAStepLandsOnTheTopRowInView() {
        var lists = AIMPSkinState.Lists()
        lists.playlistTop = 5
        lists.move(.by(3), shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [5])
        XCTAssertEqual(lists.playlistTop, 5)
    }

    func testAfterTheMenusSelectionAStepStartsFromItsEdge() {
        var lists = AIMPSkinState.Lists()
        lists.select(9)
        lists.playlistSelection = [4, 5, 6] // the menu's own selection: the focused row is not in it
        lists.move(.by(1), shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [7])
        lists.playlistSelection = [4, 5, 6]
        lists.move(.by(-1), shown: all, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [3])
    }

    func testTheKeysStayInsideTheQuickSearch() {
        var lists = AIMPSkinState.Lists()
        let shown = [2, 7, 9, 15]
        lists.select(7)
        lists.move(.by(1), shown: shown, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [9], "the next row the search shows")
        lists.move(.by(1), extending: true, shown: shown, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [9, 15], "no hidden row taken")
        lists.move(.last, shown: shown, visible: 3)
        XCTAssertEqual(lists.playlistSelection, [15])
        XCTAssertEqual(lists.playlistTop, 1, "positions along the shown rows")
        lists.move(.first, shown: [], visible: 3)
        XCTAssertEqual(lists.playlistSelection, [15], "an empty list moves nothing")
    }

    func testWhichKeysArePlaylistKeys() {
        let move = { (key: Int, flags: NSEvent.ModifierFlags, selected: Bool) in
            AIMPSkinMainView.playlistMove(keyCode: key, modifiers: flags, selected: selected, visible: 4)
        }
        XCTAssertEqual(move(kVK_DownArrow, [], true), .by(1))
        XCTAssertEqual(move(kVK_UpArrow, .shift, true), .by(-1), "Shift extends")
        XCTAssertNil(move(kVK_DownArrow, [], false), "with nothing selected the arrows stay the volume")
        XCTAssertEqual(move(kVK_PageDown, [], false), .by(4))
        XCTAssertEqual(move(kVK_PageUp, [], true), .by(-4))
        XCTAssertEqual(move(kVK_Home, [], false), .first)
        XCTAssertEqual(move(kVK_End, .shift, true), .last)
        XCTAssertNil(move(kVK_DownArrow, .command, true), "⌘-arrows are the visualization keys")
        XCTAssertNil(move(kVK_End, .option, true))
        XCTAssertNil(move(kVK_LeftArrow, [], true), "Left and Right stay seek")
    }

    /// AIMP 5.40's default hotkeys the skin's windows take: only those NullPlayer's main-window keys
    /// leave free, so `v` and the plain arrows stay NullPlayer's.
    func testAIMPsHotkeysTakeOnlyTheKeysNullPlayerLeavesFree() {
        let hotkey = { (key: Int, flags: NSEvent.ModifierFlags) in AIMPSkinMainView.hotkey(keyCode: key, modifiers: flags) }
        XCTAssertEqual(hotkey(kVK_F1, []), .playerPrevTrack)
        XCTAssertEqual(hotkey(kVK_F2, []), .playerNextTrack)
        XCTAssertEqual(hotkey(kVK_F3, []), .searchQuick)
        XCTAssertEqual(hotkey(kVK_ANSI_F, .command), .searchQuick, "AIMP's Ctrl+F")
        XCTAssertEqual(hotkey(kVK_DownArrow, .command), .visualNext)
        XCTAssertEqual(hotkey(kVK_UpArrow, [.command, .shift]), .visualPrev)
        XCTAssertNil(hotkey(kVK_RightArrow, .command), "the display's modes have no styles")
        XCTAssertNil(hotkey(kVK_DownArrow, []), "the plain arrows stay the volume")
        XCTAssertNil(hotkey(kVK_ANSI_V, []), "v stays stop, not AIMP's mute")
        XCTAssertNil(hotkey(kVK_ANSI_F, []))
        XCTAssertNil(hotkey(kVK_F1, .option))
        // A key's tooltip names the AIMP hotkey that does its action here.
        for (key, flags, label) in [(kVK_F1, NSEvent.ModifierFlags(), "F1"), (kVK_F2, [], "F2"), (kVK_F3, [], "F3"),
                                    (kVK_DownArrow, .command, "⌘↓"), (kVK_UpArrow, .command, "⌘↑")] {
            XCTAssertEqual(hotkey(key, flags).flatMap { AIMPAction.keys[$0] }, label)
        }
    }

    /// A key's tooltip: the table's words where NullPlayer sets them, AIMP 5.40's where it does not
    /// (an alias keeps them under the name the skin wrote), a switch's state, and the key.
    func testTooltipWordsComeFromTheTableThenAIMPAndSwitchesShowTheirState() {
        XCTAssertEqual(AIMPAction.tooltip(named: "acMainExit")?.text(on: false), "Exit", "the table's words win")
        XCTAssertEqual(AIMPAction.tooltip(named: "acMainAddFiles")?.text(on: false), "Add Files", "an alias, AIMP's words")
        XCTAssertEqual(AIMPAction.tooltip(named: "acPlayerPrevTrack")?.text(on: false), "Previous track (F1)")
        XCTAssertEqual(AIMPAction.tooltip(named: "acPlayerShuffle")?.text(on: true), "Shuffle [On] (S)")
        XCTAssertNil(AIMPAction.tooltip(named: "acMainShowPlaylist"), "AIMP shows none for an acMainShow… key")
    }
}
