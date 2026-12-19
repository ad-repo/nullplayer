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
                                        dialect: .init(delphiColors: delphi))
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
        XCTAssertEqual(style.look(.playingSelected, .focused).fill, .argb(UInt32(bitPattern: -3064865)), "pink (209, 59, 223)")
        XCTAssertEqual(style.look(.playingSelected, .inactive).fill, .argb(1714129833))
        XCTAssertEqual(style.look(.selected, .focused).fill, .argb(UInt32(bitPattern: -530291612)))
        XCTAssertEqual(style.look(.selected, .inactive).fill, .argb(UInt32(bitPattern: -1264212571)))
        XCTAssertEqual(style.look(.playing, .focused).fill, .argb(UInt32(bitPattern: -1607758935)))
        XCTAssertEqual(style.look(.playing, .inactive).fill, .argb(UInt32(bitPattern: -1607758935)))
        XCTAssertEqual(style.look(.playingSelected, .focused).font?.height, 14)
        XCTAssertEqual(style.look(.playingSelected, .inactive).font?.height, 12)
        XCTAssertEqual(style.look(.selected, .inactive).detailFont?.height, 9)
    }

    /// A state the skin gives no look by focus keeps its own plain one, not its normal row's: `.acs3`
    /// skins (4X) declare none.
    @MainActor func testAStateWithNoLookByFocusKeepsItsPlainOne() throws {
        let style = try playlist("""
          <property name="ItemLine1Font" value="Tahoma,16119285,13,0"/>
          <property name="ItemLine1FontSelectedPlaying" value="Tahoma,2002925,13,0"/>
          <property name="ItemHighlightColorSelectedPlaying" value="-937550306"/>
        """, delphi: true)
        let plain = try XCTUnwrap(style.look(.playingSelected, .inactive).fill, "its ItemHighlightColorSelectedPlaying")
        for focus in AIMPSkinControl.Playlist.Focus.allCases {
            XCTAssertEqual(style.look(.playingSelected, focus).fill, plain)
            XCTAssertEqual(style.look(.playingSelected, focus).font?.color, AIMPSkinFont(flat: "Tahoma,2002925,13,0")?.color, "4X's orange")
        }
    }

    /// A frame lights the selected row in its `…Focused` fill while the list has the keyboard
    /// (its window the key one) and its `…Inactive` one otherwise, and draws the
    /// dotted rectangle round the focused row, wherever the keyboard is.
    @MainActor func testAFrameLightsTheSelectedRowByWhereTheKeyboardIs() throws {
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="200,200"/></properties>
              <controls><control class="Playlist" name="List" link="Playlist"><properties>
                <property name="PlaceInfo" margins="0,0,0,0" Size="200,200"/>
                <property name="Resources">
                  <property name="BackgroundColor" value="-16777216"/>
                  <property name="ItemBackgroundColors">
                    <property name="SelectedFocused" value="-65536"/>
                    <property name="SelectedInactive" value="-16776961"/>
                  </property>
                  <property name="FocusRectColor" value="-16711936"/>
                </property>
              </properties></control></controls>
            </item></items></layout>
            """)]))
        var player = AIMPSkinPlayerSnapshot.probe
        player.playlist = .init(rows: (1...5).map { .init(title: "Track \($0)", seconds: 120) })
        player.playlistIndex = -1
        var state = AIMPSkinState()
        state.lists.select(1)
        func colours(keyboard: Bool) throws -> (red: Int, blue: Int, green: [Int]) {
            let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 200), host: AIMPSkinHostState(player: player),
                                                             state: state, windowIsKey: keyboard))
            // The frame's own bytes, in its own colour space: the skin's ARGB as drawn.
            let image = frame.image, width = image.width, height = image.height
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                  space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            var red = 0, blue = 0, green = Set<Int>()
            for y in 0..<height {
                for x in 0..<width {
                    let at = (y * width + x) * 4
                    switch (bytes[at], bytes[at + 1], bytes[at + 2]) {
                    case (255, 0, 0): red += 1
                    case (0, 0, 255): blue += 1
                    case (0, 255, 0): green.insert(y)
                    default: break
                    }
                }
            }
            return (red, blue, green.sorted())
        }
        let keyboard = try colours(keyboard: true), elsewhere = try colours(keyboard: false)
        XCTAssertGreaterThan(keyboard.red, 0, "SelectedFocused")
        XCTAssertEqual(keyboard.blue, 0)
        XCTAssertGreaterThan(elsewhere.blue, 0, "SelectedInactive")
        XCTAssertEqual(elsewhere.red, 0)
        XCTAssertFalse(keyboard.green.isEmpty, "the focus rectangle")
        XCTAssertEqual(keyboard.green, elsewhere.green, "drawn wherever the keyboard is")
        let rows = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 200), host: AIMPSkinHostState(player: player),
                                                        state: state)?.targets.lazy.compactMap { target -> CGRect? in
            if case .playlist = target.kind { target.rect } else { nil }
        }.first)
        let band = keyboard.green.max()! - keyboard.green.min()! + 1
        XCTAssertGreaterThan(keyboard.green.min()!, Int(rows.minY), "not round the first row: round row 2, the focused one")
        XCTAssertLessThan(band, Int(rows.height) / 2, "one row's height, not the list's")
    }

    /// The playlist has the keyboard while its window is the key one, unless its quick search is
    /// typed into (AIMP 5.40 then lights a selected row `…Inactive`).
    func testThePlaylistHasTheKeyboardInTheKeyWindowUnlessItsSearchIsTypedInto() {
        var lists = AIMPSkinState.Lists()
        XCTAssertTrue(lists.playlistHasKeyboard(windowIsKey: true))
        XCTAssertFalse(lists.playlistHasKeyboard(windowIsKey: false))
        lists.searchEditing = .playlist
        XCTAssertFalse(lists.playlistHasKeyboard(windowIsKey: true))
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
        runtime.notePlaylistViewport(.rows(10))
        XCTAssertEqual(runtime.state.lists.playlistSelection, [3])
        XCTAssertEqual(runtime.state.lists.playlistFocus, 3)
    }

    func testANewTrackTakesTheSelectionAndFocusFromAClickedRow() throws {
        var (runtime, player) = try runtime(playing: 0)
        runtime.notePlaylistViewport(.rows(10))
        runtime.state.lists.select(5)
        player.play(1)
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [1], "AIMP moved 4X's selection from the clicked row to the new track")
        XCTAssertEqual(runtime.state.lists.playlistFocus, 1)
    }

    /// Another change of the player leaves the selection alone: only a new track moves it.
    func testTheSelectionStaysUntilTheTrackChanges() throws {
        var (runtime, player) = try runtime(playing: 0)
        runtime.notePlaylistViewport(.rows(10))
        runtime.state.lists.select(5)
        runtime.state.lists.select(7, toggling: true)
        player.volume = 0.3
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [5, 7])
        XCTAssertEqual(runtime.state.lists.playlistFocus, 7)
    }

    /// The playing row removed: the next entry loads at the same index (`AudioEngine.removeTrack(at:)`),
    /// a new track. Its size filling in is not.
    func testThePlayingRowRemovedSelectsTheTrackLoadedInItsPlace() throws {
        var (runtime, player) = try runtime(playing: 0)
        runtime.notePlaylistViewport(.rows(10))
        runtime.state.lists.select(5)
        player.fileSize = 4096
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [5], "only its size filled in")
        player.playlist.rows.remove(at: 0)
        player.playingEntry = AIMPSkinPlayerSnapshot.entry(1)
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [0])
        XCTAssertEqual(runtime.state.lists.playlistFocus, 0)
    }

    /// The same track at another index is not a new track: a row removed above it (ad-repo's
    /// review of #1062). AIMP 5.40 leaves the playing row unselected, so a second Delete cannot
    /// remove it (4X All-in-One, track 4 playing, row 2 deleted twice).
    func testTheSameTrackShiftedToAnotherIndexIsNotSelected() throws {
        var (runtime, player) = try runtime(playing: 5)
        runtime.notePlaylistViewport(.rows(10))
        runtime.state.lists.select(nil)
        player.playlist.rows.remove(at: 2)
        player.playlistIndex = 4
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [], "the playing track, now at index 4, is not selected")
    }

    /// Entries that share a file are each a track: a cue sheet's, or one file queued twice. Next
    /// from row 9 to row 10 of an unchanged playlist follows, and scrolls row 10 into ten rows.
    func testEntriesSharingAFileAreEachANewTrack() throws {
        var (runtime, player) = try runtime(playing: 9)
        player.fileName = "album"; player.fileType = "FLAC"
        runtime.update(player: player)
        runtime.notePlaylistViewport(.rows(10))
        XCTAssertEqual(runtime.state.lists.playlistSelection, [9])
        player.play(10)
        player.fileName = "album"; player.fileType = "FLAC"
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [10])
        XCTAssertEqual(runtime.state.lists.playlistTop, 1)
    }

    /// An entry replaced where it stands (a stream's address refreshed, its tags read again, a
    /// placeholder resolved) keeps its identity (`AIMPSkinAudioEngineHost.entries`), so the playing track is the same:
    /// its retitled row is a new build of the playlist, in the same order, which chooses no row (as
    /// any rebuild that is more than sizes filled in), and the playing row is not selected for it.
    func testAnEntryReplacedInPlaceIsNotANewTrack() throws {
        var (runtime, player) = try runtime(playing: 3)
        runtime.notePlaylistViewport(.rows(10))
        runtime.state.lists.select(7)
        player.playlist.rows[3].title = "Track 4, its tags read again"
        player.playlist.generation += 1
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [], "not the playing row: not a new track")
    }

    /// A new playlist of the same length, playing its first row as the old one did: its entries
    /// are new (`AIMPSkinAudioEngineHost.entries`), so its playing row is a new track, selected and scrolled to
    /// (ad-repo's review of #1062).
    func testANewPlaylistOfTheSameLengthPlayingTheSameRowIsANewTrack() throws {
        var (runtime, player) = try runtime(playing: 0)
        runtime.notePlaylistViewport(.rows(10))
        runtime.state.lists.playlistTop = 5
        player.playlist = .init(rows: (1...40).map { .init(title: "Other \($0)", seconds: 90) },
                                generation: player.playlist.generation + 1, order: player.playlist.order + 1)
        player.playingEntry = UUID()
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [0])
        XCTAssertEqual(runtime.state.lists.playlistTop, 0)
    }

    /// Next while casting: the engine moves its index first and publishes the track once the cast
    /// device takes it. The moved index alone is not a new track; the track that follows is.
    func testACastsNextIsANewTrackOnceItsTrackLands() throws {
        var (runtime, player) = try runtime(playing: 3)
        runtime.notePlaylistViewport(.rows(10))
        runtime.state.lists.select(7)
        player.playlistIndex = 4
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [7], "the index moved, the track not yet")
        player.playingEntry = AIMPSkinPlayerSnapshot.entry(4)
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [4])
    }

    /// Each entry's identity across a rebuild (`AIMPSkinAudioEngineHost.entries`).
    func testAnEntryKeepsItsIdentityOnlyWhenReplacedWhereItStands() {
        let files = (0..<4).map { URL(fileURLWithPath: "/music/\($0).mp3") }, other = (0..<4).map { URL(fileURLWithPath: "/other/\($0).mp3") }
        let ids = (0..<4).map { _ in UUID() }, fresh = (0..<4).map { _ in UUID() }, identities = (0..<4).map { _ in UUID() }
        let before = (0..<4).map { AIMPSkinAudioEngineHost.PlaylistEntry(id: ids[$0], url: files[$0], identity: identities[$0]) }
        func after(_ tracks: [(UUID, URL)], _ old: [AIMPSkinAudioEngineHost.PlaylistEntry] = before) -> [UUID] {
            AIMPSkinAudioEngineHost.entries(tracks.map { (id: $0.0, url: $0.1) }, after: old).map(\.identity)
        }
        XCTAssertEqual(after([(ids[0], files[0]), (fresh[1], other[1]), (ids[2], files[2]), (ids[3], files[3])]), identities,
                       "row 1 replaced where it stands, its address refreshed")
        XCTAssertEqual(after((0..<4).map { (fresh[$0], files[$0]) }), identities, "every row's tags read again: the same files")
        XCTAssertEqual(after((0..<4).map { (fresh[$0], other[$0]) }), fresh, "a new playlist of the same length")
        XCTAssertEqual(after([(ids[0], files[0]), (ids[2], files[2]), (ids[3], files[3]), (fresh[0], other[0])]),
                       [identities[0], identities[2], identities[3], fresh[0]], "row 1 removed and one added: the rest keep theirs")
        XCTAssertEqual(after([(ids[1], files[1]), (ids[0], files[0]), (ids[2], files[2]), (ids[3], files[3])]),
                       [identities[1], identities[0], identities[2], identities[3]], "two swapped")
        XCTAssertEqual(after([(ids[0], files[0]), (fresh[0], files[1]), (ids[1], files[1]), (ids[2], files[2])]),
                       [identities[0], fresh[0], identities[1], identities[2]], "the same file queued again above its entry, which stays")
        XCTAssertEqual(after([(fresh[0], files[0])], [before[0]]), [identities[0]], "a one-row playlist's tags read again")
        XCTAssertEqual(after([(fresh[0], other[0])], [before[0]]), [fresh[0]], "a one-row playlist's address refreshed reads as a new one")
    }

    /// A playing row the quick search hides is not selected.
    func testAHiddenPlayingRowIsNotSelected() throws {
        var (runtime, player) = try runtime(playing: 0)
        runtime.notePlaylistViewport(.rows(10))
        runtime.state.lists.setSearch(.playlist, "Track 2", shown: runtime.host.playlistIndices(matching: "Track 2"))
        runtime.state.lists.select(1)
        player.play(2)
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [1], "track 3 is hidden by the search")
    }
}
