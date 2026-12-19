import CoreGraphics
import XCTest
@testable import NullPlayer

/// Where the keyboard is, as AIMP 5.40 shows it in the playlist (ad-repo/nullplayer#1042): a selected
/// row wears its `…Focused` look while the list has the keyboard and its `…Inactive` one otherwise;
/// a dotted rectangle in `FocusRectColor` marks the focused row; each new track becomes the one row
/// selected and focused.
final class AIMPSkinPlaylistFocusTests: XCTestCase {
    private func playlist(_ xml: String, delphi: Bool = false) throws -> AIMPSkinControl.Playlist {
        let resources = try AIMPTestProject.node("<property name=\"Resources\">\(xml)</property>")
        return AIMPSkinControl.Playlist(["Resources": resources], resources: [:],
                                        dialect: .init(delphiColors: delphi, classicPlaylist: false, sizesBySkinState: true, listKeepsRoom: true))
    }

    /// CYBERWAVE's rows: a selected row's fill and fonts by focus; a playing row that is not selected
    /// keeps `Playing` whatever has the keyboard.
    @MainActor func testASelectedRowWearsItsFocusedOrInactiveLook() throws {
        let style = try playlist("""
          <property name="ItemBackgroundColors">
            <property name="Playing" value="-1607758935"/>
            <property name="PlayingSelected" value="-14114852"/>
            <property name="PlayingSelectedFocused" value="-3064865"/>
            <property name="PlayingSelectedInactive" value="1714129833"/>
            <property name="Selected" value="-5921371"/>
            <property name="SelectedFocused" value="-530291612"/>
            <property name="SelectedInactive" value="-1264212571"/>
          </property>
          <property name="ItemLine1Fonts">
            <property name="Normal" value="Tahoma,16777215,13,0"/>
            <property name="PlayingSelected" value="Tahoma,255,13,0"/>
            <property name="PlayingSelectedFocused" value="Tahoma,65280,14,0"/>
            <property name="PlayingSelectedInactive" value="Tahoma,16711680,12,0"/>
          </property>
          <property name="ItemLine2Fonts">
            <property name="SelectedInactive" value="Tahoma,255,9,0"/>
          </property>
        """)
        XCTAssertEqual(style.fill(.playingSelected, .focused), .argb(UInt32(bitPattern: -3064865)), "pink (209, 59, 223)")
        XCTAssertEqual(style.fill(.playingSelected, .inactive), .argb(1714129833))
        XCTAssertEqual(style.fill(.selected, .focused), .argb(UInt32(bitPattern: -530291612)))
        XCTAssertEqual(style.fill(.selected, .inactive), .argb(UInt32(bitPattern: -1264212571)))
        XCTAssertEqual(style.fill(.playing, .focused), .argb(UInt32(bitPattern: -1607758935)))
        XCTAssertEqual(style.fill(.playing, .inactive), .argb(UInt32(bitPattern: -1607758935)))
        XCTAssertEqual(style.font(.playingSelected, .focused)?.height, 14)
        XCTAssertEqual(style.font(.playingSelected, .inactive)?.height, 12)
        XCTAssertEqual(style.detailFont(.selected, .inactive)?.height, 9)
    }

    /// A state the skin gives no look by focus keeps its own plain one, not its normal row's: `.acs3`
    /// skins (4X) declare none.
    @MainActor func testAStateWithNoLookByFocusKeepsItsPlainOne() throws {
        let style = try playlist("""
          <property name="ItemLine1Font" value="Tahoma,16119285,13,0"/>
          <property name="ItemLine1FontSelectedPlaying" value="Tahoma,2002925,13,0"/>
          <property name="ItemHighlightColorSelectedPlaying" value="-937550306"/>
        """, delphi: true)
        for focus in AIMPSkinControl.Playlist.Focus.allCases {
            XCTAssertEqual(style.fill(.playingSelected, focus), style.fills[.playingSelected])
            XCTAssertEqual(style.font(.playingSelected, focus)?.color, AIMPSkinFont(flat: "Tahoma,2002925,13,0")?.color, "4X's orange")
        }
    }

    /// `FocusRectColor` is ARGB in every format, `.acs3` too: 4X's -1208546 is orange; 0 (CYBERWAVE)
    /// and DS v1.1's 48383, with no alpha, are clear, and AIMP 5.40 draws neither.
    @MainActor func testTheFocusRectangleTakesFocusRectColorAsARGB() throws {
        XCTAssertEqual(try playlist(#"<property name="FocusRectColor" value="-1208546"/>"#, delphi: true).focusRect, .argb(0xFFED_8F1E))
        XCTAssertEqual(try playlist(#"<property name="FocusRectColor" value="48383"/>"#, delphi: true).focusRect, .argb(0x0000_BCFF))
        XCTAssertEqual(try playlist(#"<property name="FocusRectColor" value="0"/>"#, delphi: true).focusRect, .argb(0))
        XCTAssertEqual(try playlist(#"<property name="FocusRectColor" value="0"/>"#).focusRect, .argb(0))
        XCTAssertNil(try playlist("").focusRect)
    }

    /// The rectangle lies on the rect's outermost pixels, every other one lit from its top left
    /// corner, as AIMP 5.40 draws 4X's.
    func testTheDotsLieOnTheEdgeEveryOtherPixelFromTheTopLeft() throws {
        let width = 8, height = 5
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        AIMPSkinCanvas(context: context, clock: 0).dots(around: CGRect(x: 0, y: 0, width: width, height: height), argb: 0xFFFF_0000)
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let rows = (0..<height).map { y in String((0..<width).map { x in bytes[(y * width + x) * 4 + 3] > 0 ? "#" : "." }) }
        XCTAssertEqual(rows, ["#.#.#.#.",
                              ".......#",
                              "#.......",
                              ".......#",
                              "#.#.#.#."])
    }
}

/// Each new track becomes the one row selected and focused, over a row clicked meanwhile, and the
/// playing row is at launch: AIMP 5.40 on 4X and CYBERWAVE (2026-12-18).
@MainActor
final class AIMPSkinPlaylistFocusFollowTests: XCTestCase {
    private func runtime(playing index: Int) throws -> (AIMPSkinRuntime, AIMPSkinPlayerSnapshot) {
        var player = AIMPSkinPlayerSnapshot.probe
        player.playlist = .init(rows: (1...40).map { .init(title: "Track \($0)", seconds: 120) })
        player.play(index)
        return (AIMPSkinRuntime(skin: try AIMPSkinScriptTests.skin(scripts: [:]), player: player), player)
    }

    func testThePlayingRowIsSelectedAndFocusedAtLoad() throws {
        let (runtime, _) = try runtime(playing: 3)
        runtime.notePlaylistRows(10)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [3])
        XCTAssertEqual(runtime.state.lists.playlistFocus, 3)
    }

    func testANewTrackTakesTheSelectionAndFocusFromAClickedRow() throws {
        var (runtime, player) = try runtime(playing: 0)
        runtime.notePlaylistRows(10)
        runtime.state.lists.select(5)
        player.play(1)
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [1], "AIMP moved 4X's selection from the clicked row to the new track")
        XCTAssertEqual(runtime.state.lists.playlistFocus, 1)
    }

    /// Another change of the player leaves the selection alone: only a new track moves it.
    func testTheSelectionStaysUntilTheTrackChanges() throws {
        var (runtime, player) = try runtime(playing: 0)
        runtime.notePlaylistRows(10)
        runtime.state.lists.select(5, extending: false)
        runtime.state.lists.select(7, toggling: true)
        player.volume = 0.3
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [5, 7])
        XCTAssertEqual(runtime.state.lists.playlistFocus, 7)
    }

    /// A new track at the same index is a new track: the playing row removed, the next one loaded
    /// in its place (`AudioEngine.removeTrack(at:)`); its size filling in is not.
    func testANewFileAtTheSameIndexTakesTheSelection() throws {
        var (runtime, player) = try runtime(playing: 0)
        player.fileName = "a"; player.fileType = "MP3"
        runtime.update(player: player)
        runtime.notePlaylistRows(10)
        runtime.state.lists.select(5)
        player.fileSize = 4096
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [5], "only its size filled in")
        player.fileName = "b"
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [0])
        XCTAssertEqual(runtime.state.lists.playlistFocus, 0)
        runtime.state.lists.select(5)
        player.fileType = "FLAC"
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [0], "the same name of another type is another file")
    }

    /// The same track at another index is not a new track: a row removed above it (ad-repo's
    /// review of #1062). AIMP 5.40 leaves the playing row unselected, so a second Delete cannot
    /// remove it (4X All-in-One, track 4 playing, row 2 deleted twice).
    func testTheSameTrackShiftedToAnotherIndexIsNotSelected() throws {
        var (runtime, player) = try runtime(playing: 5)
        runtime.notePlaylistRows(10)
        runtime.state.lists.select(nil)
        player.playlist.rows.remove(at: 2)
        player.playlistIndex = 4
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [], "the playing track, now at index 4, is not selected")
    }

    /// A stream has no file to compare: its index changing is a new track.
    func testAStreamsNewIndexIsANewTrack() throws {
        var (runtime, player) = try runtime(playing: 0)
        player.isStream = true; player.fileName = ""; player.fileDirectory = ""; player.fileType = ""
        runtime.update(player: player)
        runtime.notePlaylistRows(10)
        runtime.state.lists.select(5)
        player.playlistIndex = 1
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [1])
    }

    /// A playing row the quick search hides is not selected.
    func testAHiddenPlayingRowIsNotSelected() throws {
        var (runtime, player) = try runtime(playing: 0)
        runtime.notePlaylistRows(10)
        runtime.state.lists.setSearch(.playlist, "Track 2", shown: runtime.host.playlistIndices(matching: "Track 2"))
        runtime.state.lists.select(1)
        player.play(2)
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [1], "track 3 is hidden by the search")
    }
}

extension AIMPSkinPlayerSnapshot {
    /// Plays the probe playlist's row `index`, a file of its own.
    mutating func play(_ index: Int) {
        playlistIndex = index
        fileName = "Track \(index + 1)"
        fileType = "MP3"
    }
}
