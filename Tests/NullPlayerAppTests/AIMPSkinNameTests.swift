import Foundation
import XCTest
@testable import NullPlayer

/// What the engine reads from names alone: the control class, the form role, the commands and
/// actions by their AIMP names.
final class AIMPSkinNameTests: XCTestCase {
    // MARK: - Names

    func testControlClassByName() throws {
        func read(_ name: String?, link: String? = nil, _ props: String = "") throws -> AIMPControlClass {
            let attributes = [name.map { " class=\"\($0)\"" }, link.map { " link=\"\($0)\"" }].compactMap { $0 }.joined()
            let node = try AIMPTestProject.node("<control\(attributes)><properties>\(props)</properties></control>")
            return AIMPControlClass(node, bindings: AIMPSkinBindings(node, names: .init()), resources: [:], dialect: .modern)
        }
        XCTAssertEqual(try read("Button").key?.role, .button)
        XCTAssertEqual(try read("Switch").key?.isKey, true)
        XCTAssertEqual(try read("TextDisplayEx").key?.role, .textDisplay)
        XCTAssertEqual(try read("RunningLine").key?.showsText, true)
        XCTAssertEqual(try read("ScrollBarVertical").key?.role, .picture, "a scroll bar bound to no list is a picture")
        XCTAssertEqual(try read("Mystery").key?.role, .picture)
        XCTAssertEqual(try read(nil).key?.role, .picture)
        XCTAssertEqual(try read("Panel", #"<property name="Color" value="-1"/>"#).key?.fill, .argb(0xFFFF_FFFF))
        // A text display's, running line's and button's `CoverFrame` lies over it, as a panel's does
        // (row 143); 0 is none, its cover being a frame past the one it rests on.
        let covered = #"<property name="Skin" value="Line" CoverFrame="1"/>"#
        for name in ["TextDisplay", "RunningLine", "Button", "Panel"] {
            XCTAssertEqual(try read(name, covered).key?.coverFrame, 1, name)
        }
        XCTAssertNil(try read("RunningLine", #"<property name="Skin" value="Line" CoverFrame="0"/>"#).key?.coverFrame)
        XCTAssertNil(try read("Switch", covered).key?.coverFrame, "a switch's frames are its states")
        guard case .slider(let vertical) = try read("SliderVertical"), vertical.isVertical, !vertical.isSeek else { return XCTFail() }
        guard case .slider(let seek) = try read("SeekBar"), seek.isSeek, !seek.isVertical else { return XCTFail() }
        guard case .selector = try read("SliderMasked") else { return XCTFail("the filmstrip is not a plain slider") }
        guard case .gauge(let gauge) = try read("Gauge"), gauge.reaction == nil, gauge.look == .bar(.left) else { return XCTFail() }
        guard case .gauge(let needle) = try read("Gauge", #"<property name="Kind" value="gkSequence"/>"#), needle.look == .sequence else {
            return XCTFail("a gkSequence gauge is a filmstrip")
        }
        guard case .playlist = try read("Panel", link: "Playlist") else { return XCTFail("bound to the playlist, the playlist") }
        guard case .search(.playlist, nil, _, _) = try read(nil, link: "PlaylistSearch") else { return XCTFail() }
    }

    func testFormRoleByName() {
        XCTAssertEqual(AIMPFormRole("AIMPMainForm"), .main)
        XCTAssertEqual(AIMPFormRole("TA2066_PlaylistWindow"), .playlist)
        XCTAssertEqual(AIMPFormRole("PLWin"), .playlist)
        XCTAssertEqual(AIMPFormRole("RX80_MusicLibraryFrame"), .library)
        XCTAssertEqual(AIMPFormRole("EqualizerFrame"), .equalizer)
        XCTAssertEqual(AIMPFormRole("Menu"), .menu)
        XCTAssertEqual(AIMPFormRole("Win_1"), .other)
        XCTAssertTrue(AIMPFormRole("LyricsFrame").isNullPlayers)
        XCTAssertFalse(AIMPFormRole("EqualizerFrame").isNullPlayers)
    }


    // MARK: - Commands

    /// The action trace and the harness print commands in this form; the live-run baseline is keyed by it.
    func testCommandsPrintAsTheTraceReadsThem() throws {
        XCTAssertEqual(AIMPSkinCommand.action(.playerPlay).description, "acPlayerPlay")
        XCTAssertEqual(AIMPSkinCommand.seek(seconds: 0).description, "seek:0.0")
        XCTAssertEqual(AIMPSkinCommand.set(.equalizerBand(3), 0.25).description, "set:prvEqualizer:3:0.25")
        XCTAssertEqual(AIMPSkinCommand.set(.soundEffect(.reverb), 0.5).description, "set:prvReverb:0.5")
    }

    /// An action reads once from its AIMP name and prints back as that name; one NullPlayer lacks
    /// keeps the skin's spelling, and a source that is no action (a provider) is none.
    func testActionsReadByTheirAIMPNames() {
        XCTAssertEqual(AIMPAction("acPlayerPlay"), .playerPlay)
        XCTAssertEqual(AIMPAction("acFormsToggleTrayControlVisibility"), .mainMinimize, "Minimize to tray: Minimize All")
        XCTAssertEqual(AIMPAction("acMLAddFiles")?.name, "acMLAddFiles")
        XCTAssertEqual(AIMPAction("acPlayerSeekForward")?.title, "Seek forward")
        XCTAssertEqual(AIMPAction("acPlaylistRename"), .unknown("acPlaylistRename"))
        XCTAssertEqual(AIMPAction("acPlaylistRename")?.name, "acPlaylistRename")
        XCTAssertEqual(AIMPAction("acPlayerJumpToTime"), .playerJumpToTime)
        // An alias is its action, under that action's name.
        XCTAssertEqual(AIMPAction("acPlaylistNext"), .playerNextTrack)
        XCTAssertNil(AIMPAction("prvVolume"))
        for name in ["acPlayerShuffleMode", "acMainDSPManagerEQ", "acPlayableFileShowQTE", "acSearchAdvanced"] {
            XCTAssertEqual(AIMPAction(name)?.name, name)
            XCTAssertNotEqual(AIMPAction(name), .unknown(name))
        }
    }

    /// A knob's pins are the player's unless the skin declares the name: its own `prvSpeed` counter
    /// is read as its counter (`.counter`), and an undeclared one as the player's speed.
    @MainActor func testADeclaredKnobProviderIsTheSkinsOwnNotThePlayers() throws {
        let declared = try AIMPScriptFixtures.skin(
            schema: #"<providers><provider name="prvSpeed" class="LogicalOperatorCounter"><properties><property name="Module" value="3"/></properties></provider></providers>"#)
        XCTAssertEqual(AIMPSkinSource("prvSpeed", "Position", names: declared.index.names), .counter("prvSpeed"))
        let undeclared = try AIMPScriptFixtures.skin()
        XCTAssertEqual(AIMPSkinSource("prvSpeed", "Position", names: undeclared.index.names), .player(.levelPosition(.speed)))
    }

    /// The maintainer's assignments for controls NullPlayer had no function for
    /// (`docs/aimp/control-assignments.md`), read from the names: menus, keys on player pins, the
    /// WOW effect's knobs, the pins a display reads, and Jump to Time's typed time.
    @MainActor func testTheAssignedControlsReadByTheirNames() {
        XCTAssertEqual(AIMPSkinPopup("pmStopOptions"), .sleepTimer)
        XCTAssertEqual(AIMPSkinPopup("pmDisplay"), .visualization)
        XCTAssertEqual(AIMPSkinPopup("pmJump"), .jump)
        XCTAssertEqual(AIMPSkinPopup("pmPlaylistTabs"), .playlistTabs)
        XCTAssertNil(AIMPSkinPopup("pmQuickOptions"), "the player menu")
        XCTAssertEqual(AIMPSkinPopup("pmMLTable"), .unavailable, "the library browser's own")
        typealias Input = AIMPSkinControl.Input
        XCTAssertEqual(Input.playerKey("prvEqualizer", "Curve"), .action(.mainShowEqualizer))
        XCTAssertEqual(Input.playerKey("prvVisual", "ContextMenu"), .menu(.visualization))
        XCTAssertEqual(Input.playerKey("prvBookmarks", "ContextMenu"), .menu(.playlist))
        XCTAssertNil(Input.playerKey("prvVolume", "Position"))
        // AIMP reads a pin's name without regard to case.
        XCTAssertEqual(Input.playerKey("prvEqualizer", "curve"), .action(.mainShowEqualizer))
        XCTAssertEqual(Input.playerKey("prvVisual", "contextmenu"), .menu(.visualization))
        // A knob's Position is read in the units its setter takes, so reading it back changes nothing.
        XCTAssertEqual(AIMPSkinSource.PlayerPin("prvTrueBass", "Position"), .levelPosition(.trueBass))
        XCTAssertEqual(AIMPSkinSource.PlayerPin("prvSpeed", "Position"), .levelPosition(.speed))
        // Add folder appends; the new-playlist variant replaces.
        // Every AIMP folder key adds to the playlist but Open Folder in New Playlist, which replaces it.
        for adds in ["acMainOpenFolder", "acMainAddFolder", "acPlaylistAddFolder"] { XCTAssertEqual(AIMPAction(adds), .playlistAddFolder) }
        XCTAssertEqual(AIMPAction("acMainOpenFolderInNewPlaylist"), .mainOpenFolderInNewPlaylist)
        XCTAssertEqual(AIMPAction.mainOpenFolderInNewPlaylist.name, "acMainOpenFolderInNewPlaylist")
        XCTAssertEqual(AIMPAction("acPlaylistNew"), .playlistClear)
        XCTAssertEqual(AIMPSkinProvider("prvTrueBass"), .trueBass)
        XCTAssertEqual(AIMPSkinProvider("prvEnhancer"), .enhancer)
        // AIMP's four sound effects are NullPlayer's, read and set as the knob's level.
        for effect in SoundEffect.allCases {
            let name = "prv" + effect.title
            XCTAssertEqual(AIMPSkinProvider(name), .soundEffect(effect))
            XCTAssertEqual(AIMPSkinProvider.soundEffect(effect).description, name)
            XCTAssertEqual(AIMPSkinSource.PlayerPin(name, "Progress"), .level(.soundEffect(effect)))
            XCTAssertEqual(AIMPSkinSource.PlayerPin(name, "Position"), .levelPosition(.soundEffect(effect)))
        }
        XCTAssertEqual(AIMPSkinSource.PlayerPin("prvTrueBass", "Progress"), .level(.trueBass))
        XCTAssertEqual(AIMPSkinSource.PlayerPin("prvSpeed", "Progress"), .level(.speed))
        XCTAssertEqual(AIMPSkinFormat.seconds("1:23"), 83)
        XCTAssertEqual(AIMPSkinFormat.seconds("1:00:05"), 3_605)
        XCTAssertEqual(AIMPSkinFormat.seconds("90"), 90)
        XCTAssertNil(AIMPSkinFormat.seconds("1:x"))
        XCTAssertNil(AIMPSkinFormat.seconds("-5"))
    }
}
