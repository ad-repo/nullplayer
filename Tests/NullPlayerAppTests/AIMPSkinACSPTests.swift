import CoreGraphics
import Foundation
import XCTest
@testable import NullPlayer

/// AIMP 2's `.acs` (`ACSP`) from synthetic packages: the container in both versions, its Windows
/// bitmaps, and `main.ini` read into the form (`reference/format.md` § *AIMP 2*).
final class AIMPSkinACSPTests: XCTestCase {
    // MARK: - The container

    func testVersion3NamesItselfInMainINI() throws {
        let ini = Self.ini("[FILE]\nSkinName=Red Lights\nAuthor=Tarik\n")
        let archive = try AIMPSkinArchive.read(Self.package(version: 3, entries: [("main.ini", ini), ("PlayBtn.bmp", Data([1, 2]))]))

        XCTAssertEqual(archive.format, .acsp)
        XCTAssertEqual(archive.name, "Red Lights")
        XCTAssertEqual(archive.author, "Tarik")
        XCTAssertEqual(try archive.entry("playbtn.bmp").map { try archive.payload($0) }, Data([1, 2]))
        XCTAssertNotNil(archive.mainINI, "main.ini and no AIMPMainForm.xml")
    }

    func testVersion2HasFixedNamesAndItsHeaderCredits() throws {
        let archive = try AIMPSkinArchive.read(Self.package(version: 2, name: "Big Bento", author: "Pro.Grammer",
                                                            entries: [("PLAYBTN_skin.bmp", Data([7])), ("main.ini", Self.ini(""))]))

        XCTAssertEqual(archive.name, "Big Bento")
        XCTAssertEqual(archive.author, "Pro.Grammer")
        XCTAssertEqual(try archive.entry("PLAYBTN_skin.bmp").map { try archive.payload($0) }, Data([7]))
    }

    func testBlankHeaderNameKeepsMainINICredits() throws {
        let archive = try AIMPSkinArchive.read(Self.package(version: 2, name: "   ", author: "Jane",
                                                            entries: [("main.ini", Self.ini("[FILE]\nSkinName=Red\nAuthor=Tarik\n"))]))

        XCTAssertEqual(archive.name, "Red")
        XCTAssertEqual(archive.author, "Tarik")
    }

    func testOtherVersionsAndShortBodiesAreRefused() throws {
        var unknown = Self.package(version: 3, entries: [])
        unknown[4] = 0x20
        XCTAssertThrowsError(try AIMPSkinArchive.read(unknown)) { XCTAssertEqual(($0 as? AIMPSkinFinding)?.code, .unsupportedFormat) }

        // An entry declaring more bytes than the body holds.
        let truncated = Self.package(version: 3, entries: [("a.bmp", Data([1]))], declaredSizes: ["a.bmp": 50])
        XCTAssertThrowsError(try AIMPSkinArchive.read(truncated)) { XCTAssertEqual(($0 as? AIMPSkinFinding)?.code, .entryOutOfBounds) }
    }

    // MARK: - Bitmaps

    func testMagentaIsClearAndRowsRunBottomUp() throws {
        // Two rows of 24-bit pixels, bottom row first: red, magenta / blue, green.
        let image = try Self.picture(AIMPTestProject.bitmap(width: 2, height: 2, bits: 24,
                                                  rows: [[0, 0, 255, 255, 0, 255, 0, 0], [255, 0, 0, 0, 255, 0, 0, 0]]))
        XCTAssertEqual(image.width, 2)
        XCTAssertEqual(image.frameCount, 1)
        let pixels = try XCTUnwrap(Self.bgra(image))
        XCTAssertEqual(Array(pixels[0..<8]), [255, 0, 0, 255, 0, 255, 0, 255], "top row: blue, green")
        XCTAssertEqual(Array(pixels[8..<16]), [0, 0, 255, 255, 0, 0, 0, 0], "bottom row: red, then the key colour clear")
    }

    func testThirtyTwoBitAlphaIsKeptOnlyWhereItVaries() throws {
        let varying = try Self.picture(AIMPTestProject.bitmap(width: 2, height: 1, bits: 32, rows: [[200, 100, 50, 128, 10, 20, 30, 255]]))
        XCTAssertEqual(try XCTUnwrap(Self.bgra(varying)), [100, 50, 25, 128, 10, 20, 30, 255], "straight alpha, premultiplied")

        let unused = try Self.picture(AIMPTestProject.bitmap(width: 2, height: 1, bits: 32, rows: [[200, 100, 50, 0, 10, 20, 30, 0]]))
        XCTAssertEqual(try XCTUnwrap(Self.bgra(unused)), [200, 100, 50, 255, 10, 20, 30, 255], "all-zero alpha: opaque")
    }

    func testPalettesAndAnOverstatedPixelOffset() throws {
        // 8-bit: index 1 of a two-colour palette.
        var paletted = AIMPTestProject.bitmap(width: 1, height: 1, bits: 8, rows: [[1, 0, 0, 0]], palette: [[0, 0, 0], [10, 20, 30]])
        XCTAssertEqual(try XCTUnwrap(Self.bgra(try Self.picture(paletted))), [10, 20, 30, 255])

        // A pixel offset 1,024 bytes past the pixels, which end the file.
        paletted = AIMPTestProject.bitmap(width: 1, height: 1, bits: 24, rows: [[1, 2, 3, 0]])
        let offset = UInt32(paletted.count - 4 + 1_024)
        paletted.replaceSubrange(10..<14, with: withUnsafeBytes(of: offset.littleEndian) { Data($0) })
        XCTAssertEqual(try XCTUnwrap(Self.bgra(try Self.picture(paletted))), [1, 2, 3, 255])
    }

    // MARK: - The form

    func testVersion3ObjectsPlaceAndActAsAIMP3Reads() throws {
        let ini = Self.ini("""
        [FILE]
        SkinName=Test
        [Parents]
        PlayBtn=MAIN
        CloseBtn=MAIN
        EQBtn=MAIN
        time=MAIN
        Infobar=MAIN
        Gone=TCCTRL
        [PlayBtn]
        Align=0
        Bounds=2,3,12,13
        ParentBounds=0,0,40,24
        SkinFrames=4
        [CloseBtn]
        Align=1
        Bounds=28,0,38,10
        ParentBounds=0,0,40,24
        [EQBtn]
        Align=0
        Bounds=14,3,24,13
        ParentBounds=0,0,40,24
        [time]
        Align=0
        Bounds=0,14,26,24
        ParentBounds=0,0,40,24
        Digits=2
        [Infobar]
        Align=2
        Bounds=26,14,40,24
        ParentBounds=0,0,40,24
        """)
        let layout = Data("<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>\n".utf8)
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
            ("main.ini", ini), ("MainLayout.xml", layout),
            ("MainClient.bmp", Self.solid(width: 40, height: 20)), ("BottomDock.bmp", Self.solid(width: 40, height: 8)),
            ("PlayBtn.bmp", Self.solid(width: 40, height: 10)), ("CloseBtn.bmp", Self.solid(width: 20, height: 10)),
            ("EQBtn.bmp", Self.solid(width: 10, height: 10)), ("time.bmp", Self.solid(width: 169, height: 10)),
            ("MainEquaFrame.bmp", Self.solid(width: 30, height: 30)),
        ]))

        let controls = Self.controls(skin)
        XCTAssertEqual(Set(controls.keys), ["PlayBtn", "CloseBtn", "EQBtn", "time", "Infobar"], "the tray's objects are AIMP's window")
        let play = try XCTUnwrap(controls["PlayBtn"]?.placement)
        XCTAssertEqual(play.anchors, [1, 1, 0, 0])
        XCTAssertEqual(play.margins, [2, 3, 0, 0])
        XCTAssertEqual(play.size, CGSize(width: 10, height: 10))
        XCTAssertEqual(controls["CloseBtn"]?.placement?.anchors, [0, 1, 1, 0], "Align 1 keeps the right edge")
        XCTAssertEqual(controls["CloseBtn"]?.placement?.margins, [0, 0, 2, 0])
        XCTAssertEqual(controls["time"]?.className, "TimeDisplay")
        XCTAssertEqual(controls["EQBtn"]?.bindings["Action"]?.source, "EquaForm",
                       "the equalizer is a window of its own")
        XCTAssertEqual(controls["Infobar"]?.bindings["Action"]?.source, "acPlayableFileShowFileInfoAtCursor",
                       "a click on the running line opens File Info")

        XCTAssertEqual(skin.images["playbtn.img"]?.frameCount, 4)
        XCTAssertEqual(skin.images["closebtn.img"]?.frameCount, 2, "as many states as fit its width")
        XCTAssertEqual(skin.images["time.img"]?.frameCount, 13, "a digit strip")
        XCTAssertEqual(skin.images["bottomdock.img"]?.height, 4, "the docked state of two")
        XCTAssertEqual(skin.naturalSize(form: nil), CGSize(width: 40, height: 24), "MainClient over BottomDock's state")
        let equalizer = try XCTUnwrap(skin.companions.first)
        XCTAssertEqual(equalizer.name, "EquaForm")
        XCTAssertEqual(equalizer.placement, .right)
        XCTAssertFalse(equalizer.initiallyVisible)
    }

    /// An arrow that declares `SkinFrames=1` but has no `Bounds` is no placed object, yet its declared
    /// single state stands: the four-state default is for an arrow that declares none.
    func testVersion3ArrowThatDeclaresOneStateKeepsIt() throws {
        let ini = Self.ini("""
        [FILE]
        SkinName=Test
        [PlaylistScroll_up]
        SkinFrames=1
        [PlaylistScroll_down]
        """)
        let layout = Data("<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>\n".utf8)
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
            ("main.ini", ini), ("MainLayout.xml", layout),
            ("MainClient.bmp", Self.solid(width: 40, height: 20)), ("PlaylistScroll_up.bmp", Self.solid(width: 8, height: 8)),
            ("PlaylistScroll_down.bmp", Self.solid(width: 8, height: 8)),
        ]))
        XCTAssertEqual(skin.images["playlistscroll_up.img"]?.frameCount, 1, "declared: one state, not the default four")
        XCTAssertEqual(skin.images["playlistscroll_down.img"]?.frameCount, 4, "undeclared: the four-state default")
    }

    /// A play-state strip that leaves columns over is still cut by its box: Eternity's 152-px
    /// `PlayerMode` in a 50-px box shows one of STOPPED, PLAYING, PAUSED in AIMP 5.40 (#936).
    /// Another object's strip that does not fit its box stays one picture, and so does a status
    /// strip narrower than its box.
    func testVersion3StatusStripLeavingColumnsOverIsCutByItsBox() throws {
        let ini = Self.ini("""
        [Parents]
        PlayerMode=MAIN
        EQBtn=MAIN
        [PlayerMode]
        Bounds=2,2,12,9
        ParentBounds=0,0,40,24
        [EQBtn]
        Bounds=14,2,24,9
        ParentBounds=0,0,40,24
        """)
        let layout = Data("<item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>".utf8)
        func load(statusStrip: Int) throws -> AIMPSkin {
            try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
                ("main.ini", ini), ("MainLayout.xml", layout), ("MainClient.bmp", Self.solid(width: 40, height: 24)),
                ("PlayerMode.bmp", Self.solid(width: statusStrip, height: 7)), ("EQBtn.bmp", Self.solid(width: 32, height: 7)),
                ("MainEquaFrame.bmp", Self.solid(width: 30, height: 30)),
            ]))
        }
        let skin = try load(statusStrip: 32)
        let status = try XCTUnwrap(skin.images["playermode.img"])
        XCTAssertEqual(status.frameCount, 3, "stopped, playing, paused; two columns over")
        XCTAssertEqual(status.frameSize, CGSize(width: 10, height: 7))
        XCTAssertEqual(skin.images["eqbtn.img"]?.frameCount, 1)
        XCTAssertEqual(try load(statusStrip: 6).images["playermode.img"]?.frameCount, 1, "narrower than its box")
    }

    /// `[QuickSearch]`'s `Color` (Delphi) fills the box: AIMP 3.0 draws Windows 7's "Quick search"
    /// on flat (235, 243, 250), over the "Поиск…" in the window's picture. With none, no fill.
    func testVersion3QuickSearchIsFilledWithItsColor() throws {
        func search(_ color: String, picture: Bool = false) throws -> AIMPControlClass? {
            let ini = Self.ini("""
            [FILE]
            SkinName=Test
            [Parents]
            QuickSearch=MAIN
            [QuickSearch]
            Align=0
            Bounds=2,3,38,13
            ParentBounds=0,0,40,24
            Font=Segoe UI,7171437,15,1
            \(color)
            """)
            let layout = Data("<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>\n".utf8)
            var entries = [("main.ini", ini), ("MainLayout.xml", layout), ("MainClient.bmp", Self.solid(width: 40, height: 20))]
            if picture { entries.append(("QuickSearch.bmp", Self.solid(width: 36, height: 10))) }
            let skin = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: entries))
            return Self.controls(skin)["QuickSearch"]?.kind
        }
        guard case .search(.playlist, _, _, let color)? = try search("Color=16446443") else { return XCTFail("a search box") }
        XCTAssertEqual(color, .argb(0xFFEB_F3FA))
        guard case .search(.playlist, _, _, let none)? = try search("") else { return XCTFail("a search box") }
        XCTAssertNil(none)
        // A box with a picture of its own AIMP leaves unfilled (Aero Style, WMP Series).
        guard case .search(.playlist, _, _, let pictured)? = try search("Color=16446443", picture: true) else { return XCTFail("a search box") }
        XCTAssertNil(pictured)
        // `Color=-1` is no colour: AIMP leaves Eres Blue v2's box unfilled.
        guard case .search(.playlist, _, _, let clear)? = try search("Color=-1") else { return XCTFail("a search box") }
        XCTAssertNil(clear)
    }

    func testVersion2ListBodyIsSwitchBKUnlessItIsASystemColour() throws {
        func playlist(_ widths: String) throws -> [String: String] {
            let text = "[SKIN_OBJS]\nPLAYBTN=0,0,10,10\n[SKIN_WIDTHS]\n" + widths
            let archive = try AIMPSkinArchive.read(Self.package(version: 2, entries: [("main.ini", Self.ini(text))]))
            return AIMPSkinAIMP2(documents: AIMPSkinDocuments(archive), ini: INIFile(text), images: [:]).settings().playlist
        }
        let withBody = try playlist("switch_Nrm=1\nswitch_SBK=2\nswitch_BK=-1\n")
        XCTAssertEqual(withBody["BK"], "2", "a system-colour Switch_BK gives the body to Switch_SBK")
        XCTAssertEqual(withBody["SBK"], "2")
        XCTAssertEqual(withBody["Nrm"], "1")
        XCTAssertNil(withBody["Act"])

        XCTAssertEqual(try playlist("switch_BK=-1\n")["BK"], "-1", "no Switch_SBK: Switch_BK as before")

        // Azenis 2 (#1170): a real `Switch_BK` is the body, `Switch_SBK` only the selected row.
        let azenis = try playlist("switch_BK=2959912\nswitch_SBK=15694080\n")
        XCTAssertEqual(azenis["BK"], "2959912", "the list's body is Switch_BK")
        XCTAssertEqual(azenis["SBK"], "15694080")
        XCTAssertEqual(try playlist("switch_BK=0\nswitch_SBK=4037118\n")["BK"], "0", "black is a colour")
    }

    func testVersion2ReadsItsOwnSectionsAndSpelling() throws {
        let ini = Self.ini("""
        [SKIN_OBJS]
        PLAYBTN=0,0,10,10
        Volumebar=10,0,30,5
        AIMPSlider1=0,0,4,20
        TrayPlay=0,0,5,5
        [PARENTS]
        PLAYBTN=Main
        Volumebar=Main
        [TC_PARENTS]
        TrayPlay=TCCTRL
        [SKIN_WIDTHS]
        PLAYBTN_align=0
        Volumebar_align=2
        Volumebar_HORIZONTAL=1
        """)
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 2, name: "V2", author: "", entries: [
            ("main.ini", ini), ("MainClient_skin.bmp", Self.solid(width: 40, height: 20)),
            ("PLAYBTN_skin.bmp", Self.solid(width: 30, height: 10)), ("Volumebar_skin.bmp", Self.solid(width: 20, height: 5)),
            ("Volumebar_sel.bmp", Self.solid(width: 20, height: 5)), ("Volumebar_thumb.bmp", Self.solid(width: 4, height: 5)),
            ("Client_skin.bmp", Self.solid(width: 30, height: 30)), ("AIMPSlider9_skin.bmp", Self.solid(width: 4, height: 20)),
        ]))

        let controls = Self.controls(skin)
        XCTAssertEqual(controls["PLAYBTN"]?.bindings["Action"]?.source, "acPlayerPlay", "names match in any case")
        XCTAssertEqual(controls["Volumebar"]?.className, "Slider")
        XCTAssertEqual(controls["Volumebar"]?.placement?.anchors, [1, 1, 1, 0], "Align 2 stretches")
        XCTAssertEqual(skin.images["volumebar.img"]?.frameCount, 2, "the lit track is its second frame")
        XCTAssertNil(controls["TrayPlay"])
        XCTAssertEqual(controls["AIMPSlider1"]?.bindings["Action"]?.pin, "Band1",
                       "an equalizer band with no parent")
        XCTAssertNotNil(skin.images["aimpslider1.img"], "the bands share the ninth's picture")
        XCTAssertEqual(skin.companions.map(\.name), ["EquaForm"], "version 2's equalizer is `Client`")
        XCTAssertNotNil(Self.controls(skin).values.first { if case .playlist = $0.kind { true } else { false } }, "the playlist docks under the player")
    }

    /// The tray control is the Mini Player (`TrayCtrl`, `[TC_PARENTS]` empty) and the strip over it
    /// (`TrayInfo`, `INFO`), bound as AIMP 5.40's conversion of Azenis 2 binds them (#1170).
    func testVersion2TrayControlIsTheMiniPlayer() throws {
        let ini = Self.ini("""
        [SKIN_OBJS]
        PLAYBTN=0,0,10,10
        trayplay=0,0,10,10
        trayroll=10,0,20,10
        trayvol=20,0,40,5
        traytime=0,10,20,15
        traysot=0,0,10,10
        traykbps=10,0,25,5
        trayseek=0,10,40,15
        [PARENTS]
        PLAYBTN=Main
        [TC_PARENTS]
        trayplay=
        trayroll=
        trayvol=
        traytime=
        traysot=INFO
        traykbps=INFO
        trayseek=INFO
        """)
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 2, name: "V2", author: "", entries: [
            ("main.ini", ini), ("MainClient_skin.bmp", Self.solid(width: 40, height: 20)),
            ("PLAYBTN_skin.bmp", Self.solid(width: 30, height: 10)),
            ("TrayCtrl_skin.bmp", Self.solid(width: 40, height: 20)), ("TrayInfo_skin.bmp", Self.solid(width: 40, height: 16)),
            ("trayplay_skin.bmp", Self.solid(width: 40, height: 10)), ("trayroll_skin.bmp", Self.solid(width: 40, height: 10)),
            ("traysot_skin.bmp", Self.solid(width: 30, height: 10)),
        ]))

        let mini = try XCTUnwrap(skin.miniPlayer, "the tray control is the Mini Player")
        XCTAssertNil(mini.master)
        XCTAssertFalse(mini.initiallyVisible)
        XCTAssertTrue(skin.isMiniPlayerChild(AIMPSkinAIMP3.miniPlayerStrip), "the strip shows with it")
        let info = try XCTUnwrap(skin.companions.first { $0.name == AIMPSkinAIMP3.miniPlayerStrip })
        XCTAssertTrue(info.initiallyVisible, "shown with the Mini Player, not held back as a hidden form")
        XCTAssertEqual(info.declaredPlacement?.side, .above)
        XCTAssertEqual(info.declaredPlacement?.offset, -2, "2 px over the Mini Player")

        let controls = Self.controls(skin)
        XCTAssertEqual(controls["trayplay"]?.bindings["Action"]?.source, "acPlayerPlay")
        XCTAssertEqual(controls["trayroll"]?.bindings["Action"]?.source, AIMPFormRole.miniPlayerForm)
        XCTAssertEqual(controls["trayroll"]?.bindings["Action"]?.pin, "RestoreFromTray")
        XCTAssertEqual(controls["trayvol"]?.bindings["Action"]?.source, "prvVolume")
        XCTAssertEqual(controls["traytime"]?.bindings["DisplayValue"]?.pin, "TrackPosition")
        XCTAssertEqual(controls["traysot"]?.bindings["State"]?.pin, "StayOnTop")
        XCTAssertEqual(controls["traykbps"]?.bindings["DisplayValue"]?.pin, "Bitrate")
        XCTAssertEqual(controls["trayseek"]?.className, "SeekBar")
    }

    /// Version 3's `[Parents]` `TCCTRL` and `TCINFO` are the Mini Player and its strip too, as AIMP 5.40's
    /// conversions of EuphoriaLux v1.0 and Millenium v1.0 write them (#1170).
    func testVersion3TrayPanelsAreTheMiniPlayer() throws {
        let ini = Self.ini("""
        [Parents]
        PlayBtn=MAIN
        trayplay=TCCTRL
        traysot=TCINFO
        [PlayBtn]
        Bounds=0,0,10,10
        [trayplay]
        Bounds=0,0,10,10
        [traysot]
        Bounds=0,10,10,20
        """)
        let layout = Data("<item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>".utf8)
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
            ("main.ini", ini), ("MainLayout.xml", layout), ("MainClient.bmp", Self.solid(width: 40, height: 20)),
            ("PlayBtn.bmp", Self.solid(width: 30, height: 10)), ("TrayCtrl.bmp", Self.solid(width: 40, height: 20)),
            ("TrayInfo.bmp", Self.solid(width: 40, height: 16)),
        ]))
        XCTAssertNotNil(skin.miniPlayer)
        XCTAssertTrue(skin.isMiniPlayerChild(AIMPSkinAIMP3.miniPlayerStrip))
        let controls = Self.controls(skin)
        XCTAssertEqual(controls["trayplay"]?.bindings["Action"]?.source, "acPlayerPlay", "a TCCTRL object is the Mini Player's")
        XCTAssertEqual(controls["traysot"]?.bindings["State"]?.pin, "StayOnTop", "a TCINFO object is the strip's")
    }

    /// Aorn AIO v1.0 (#1169) parents the detached playlist's title bar keys to the player and the bottom
    /// panel, where AIMP 5.40 shows neither, and its rows' star strip holds four states.
    func testVersion3PlaylistPartsStayOffThePanelsAndTheRatingIsCut() throws {
        let ini = Self.ini("""
        [Parents]
        CloseBtn=MAIN
        PlsClose=MAIN
        AddBtn=BTM
        PlsMenu=BTM
        PlaylistScroll=BTM
        [CloseBtn]
        Bounds=0,0,10,10
        [PlsClose]
        Bounds=10,0,20,10
        [AddBtn]
        Bounds=0,0,10,10
        [PlsMenu]
        Bounds=10,0,20,10
        [PlaylistScroll]
        Bounds=20,0,32,10
        SkinFrames=4
        """)
        let key = Self.solid(width: 40, height: 10)
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
            ("main.ini", ini), ("MainLayout.xml", Data("<item Align=\"top\" Level=\"0\" Control=\"PlaylistFrame\"/><item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>".utf8)),
            ("PlaylistLayout.xml", Data("<item Align=\"bottom\" Level=\"0\" Control=\"BottomPanel\"/><item Align=\"client\" Level=\"0\" Control=\"Container\"/>".utf8)),
            ("MainClient.bmp", Self.solid(width: 40, height: 20)), ("BottomPanel.bmp", Self.solid(width: 40, height: 20)),
            ("CloseBtn.bmp", key), ("PlsClose.bmp", key), ("AddBtn.bmp", key), ("PlsMenu.bmp", key),
            ("PlaylistRating.bmp", Self.solid(width: 48, height: 12)), ("PlaylistScroll.bmp", Self.solid(width: 32, height: 10)),
        ]))
        let controls = Self.controls(skin)
        XCTAssertNotNil(controls["CloseBtn"])
        XCTAssertNotNil(controls["AddBtn"])
        XCTAssertNil(controls["PlsClose"])
        XCTAssertNil(controls["PlsMenu"])
        XCTAssertEqual(skin.images["playlistrating.img"]?.frameSize, CGSize(width: 12, height: 12), "one star of four")
        XCTAssertEqual(skin.images["playlistscroll.img"]?.frameSize.width, 8, "the list's bar is still cut by its `SkinFrames`")
    }

    /// Aorn AIO v1.0's tab row (#1169), which AIMP 5.40's conversion writes as `TabsOffset` 8,0,0,0,
    /// `TextOffsetsActive` 6,0,6,0 and a centred caption; version 2 keeps the keys in `[SKIN_WIDTHS]`.
    func testTheTabRowTakesItsOffsetsAndCentresItsCaption() throws {
        let keys = "Offset=8\nActiveTabMargineOffset=4\nActiveTabTextOffset=-2\nCustomTabMargineOffset=6\nCustomTabTextOffset=2\n"
        for (version, text) in [(3, "[TabCtrl]\nActiveTab=Verdana,255,13,2\n\(keys)"),
                                (2, "[SKIN_OBJS]\n[SKIN_FONTS]\nactivetab=Verdana,255,13,2\ncustomtab=Arial,255,12,0\n[SKIN_WIDTHS]\n\(keys)")] {
            let suffix = version == 2 ? "_skin" : ""
            let skin = try AIMPSkinLoader.load(data: Self.package(version: UInt8(version), entries: [
                ("main.ini", Self.ini(text)), ("MainLayout.xml", Data("<item Align=\"top\" Level=\"0\" Control=\"PlaylistFrame\"/>".utf8)),
                ("PlaylistLayout.xml", Data("<item Align=\"top\" Level=\"0\" Control=\"TabCtrl\"/>".utf8)),
                ("MainClient\(suffix).bmp", Self.solid(width: 40, height: 20)),
                ("ActiveTab\(suffix).bmp", Self.solid(width: 30, height: 10)),
            ]))
            let tab = try XCTUnwrap(Self.controls(skin)["PlaylistTab"], "version \(version)")
            XCTAssertEqual(tab.placement?.margins, [8, 0, 0, 0])
            guard case .playlistTabs(let tabs) = tab.kind else { return XCTFail("version \(version): not a tab row") }
            XCTAssertEqual(tabs.alignment, .center)
            XCTAssertEqual(tabs.offsets, AIMPSkinImage.Margins("6,-2,6,0"))
            XCTAssertEqual(tabs.activeFont.name, "Verdana")
            XCTAssertEqual(tabs.idleOffsets, AIMPSkinImage.Margins("8,2,8,0"))
            XCTAssertEqual(tabs.idleFont?.name, version == 2 ? "Arial" : nil)
        }
    }

    /// The keys that scroll the tabs (#1298), as AIMP 5.40 draws them on 14 skins: both at the row's right end,
    /// or with `ScrollBtnPlacement` 1 one at each end (Millenium v1.0), four states a picture.
    func testTheTabRowHasItsScrollKeys() throws {
        func controls(_ keys: String, version: UInt8 = 3, next: Bool = true) throws -> (controls: [String: AIMPSkinControl], skin: AIMPSkin) {
            let suffix = version == 2 ? "_skin" : ""
            let skin = try AIMPSkinLoader.load(data: Self.package(version: version, entries: [
                ("main.ini", Self.ini(version == 2 ? "[SKIN_OBJS]\n[SKIN_WIDTHS]\n\(keys)" : "[TabCtrl]\n\(keys)")),
                ("MainLayout.xml", Data("<item Align=\"top\" Level=\"0\" Control=\"PlaylistFrame\"/>".utf8)),
                ("PlaylistLayout.xml", Data("<item Align=\"top\" Level=\"0\" Control=\"TabCtrl\"/>".utf8)),
                ("MainClient\(suffix).bmp", Self.solid(width: 200, height: 20)), ("TabCtrl\(suffix).bmp", Self.solid(width: 200, height: 22)),
                ("ActiveTab\(suffix).bmp", Self.solid(width: 30, height: 22)), ("TCP\(suffix).bmp", Self.solid(width: 44, height: 22)),
            ] + (next ? [("TCN\(suffix).bmp", Self.solid(width: 80, height: 22))] : [])))
            return (Self.controls(skin), skin)
        }
        for version in [3, 2] as [UInt8] {
            let (right, skin) = try controls("Offset=10\nScrollBtnPlacement=0\n", version: version)
            XCTAssertEqual(right["TCP"]?.bindings["Action"]?.source, "PlaylistTab")
            XCTAssertEqual(right["TCP"]?.bindings["Action"]?.pin, "ScrollUp")
            XCTAssertEqual(right["TCN"]?.bindings["Action"]?.pin, "ScrollDown")
            XCTAssertEqual(right["TCN"]?.placement?.margins, [0, 0, 0, 0])
            XCTAssertEqual(right["TCP"]?.placement?.margins, [0, 0, 20, 0], "beside the other, a state of its picture wide")
            XCTAssertEqual(right["PlaylistTab"]?.placement?.margins, [10, 0, 31, 0], "the tabs stop short of them")
            XCTAssertEqual(skin.images["tcn.img"]?.frameCount, 4)
            XCTAssertEqual(try XCTUnwrap(right["TCN"]).tabScroll(index: skin.index)?.turnsOff, true, "dim while every tab is in view")
        }
        let ends = try controls("Offset=10\nScrollBtnPlacement=1\n").controls
        XCTAssertEqual(ends["TCP"]?.placement?.anchors, [1, 1, 0, 0])
        XCTAssertEqual(ends["TCN"]?.placement?.anchors, [0, 1, 1, 0])
        XCTAssertEqual(ends["PlaylistTab"]?.placement?.margins, [21, 0, 20, 0], "the tabs start past the left one")
        let without = try controls("Offset=10\n", next: false).controls
        XCTAssertNil(without["TCP"])
        XCTAssertEqual(without["PlaylistTab"]?.placement?.margins, [10, 0, 0, 0])
    }

    /// Breeze v1.2.1's tray meters (#1297): the unlit bar over the lit one in a picture twice the box's height.
    func testATrayLevelMeterIsItsUnlitStateUnderItsLitOne() throws {
        let unlit: [UInt8] = [200, 0, 0, 0], lit: [UInt8] = [0, 200, 0, 0]
        let meter = AIMPTestProject.bitmap(width: 1, height: 2, bits: 24, rows: [lit, unlit])
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
            ("main.ini", Self.ini("[Parents]\nTrayLC=TCCTRL\n[TrayLC]\nBounds=0,0,1,1\n")),
            ("MainLayout.xml", Data("<item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>".utf8)),
            ("MainClient.bmp", Self.solid(width: 40, height: 20)), ("TrayCtrl.bmp", Self.solid(width: 40, height: 20)), ("TrayLC.bmp", meter),
        ]))
        let image = try XCTUnwrap(skin.images["traylc.img"])
        XCTAssertEqual(image.frameCount, 2)
        XCTAssertEqual(image.frameSize, CGSize(width: 1, height: 1))
        XCTAssertEqual(Self.bgra(image).map { Array($0.prefix(3)) }, [200, 0, 0], "the unlit bar is the first")
    }

    /// A band with no picture of its own takes the ninth's parts, but keeps those it ships.
    func testAnEqualizerBandKeepsThePartsItShips() throws {
        let ini = Self.ini("[SKIN_OBJS]\nAIMPSlider3=0,0,4,20\n[PARENTS]\n")
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 2, name: "V2", author: "", entries: [
            ("main.ini", ini), ("MainClient_skin.bmp", Self.solid(width: 40, height: 20)),
            ("AIMPSlider9_skin.bmp", Self.solid(width: 4, height: 20)), ("AIMPSlider9_thumb_skin.bmp", Self.solid(width: 4, height: 2)),
            ("AIMPSlider3_thumb_skin.bmp", Self.solid(width: 4, height: 6)),
        ]))
        XCTAssertEqual(skin.images["aimpslider3.img"]?.height, 20, "the ninth's body")
        XCTAssertEqual(skin.images["aimpslider3_thumb.img"]?.height, 6, "its own thumb")
        XCTAssertEqual(skin.images["aimpslider4_thumb.img"]?.height, 2, "a band with nothing takes the ninth's thumb")
    }

    /// `[File] FormMinW`/`FormMinH` hold the main window, not the equalizer window beside it; a
    /// panel's `TLC` and `TRC` read in any case; a filmstrip wider than one frame may be is cut
    /// into its frames before its frames are measured.
    func testVersion3MainWindowSettingsAndWideStrips() throws {
        let ini = Self.ini("""
        [File]
        FormMinW=200
        FormMinH=150
        [Parents]
        PlayBtn=MAIN
        [PlayBtn]
        Bounds=0,0,5000,2
        SkinFrames=4
        [MainClient]
        tlc=10,0,15,0
        trc=25,0,30,0
        """)
        let layout = Data("<item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>".utf8)
        let wide = AIMPSkinPolicy.imageSide + 3_616
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
            ("main.ini", ini), ("MainLayout.xml", layout), ("MainClient.bmp", Self.solid(width: 40, height: 20)),
            ("PlayBtn.bmp", Self.solid(width: wide, height: 2)), ("MainEquaFrame.bmp", Self.solid(width: 30, height: 30)),
        ]))
        XCTAssertEqual(skin.naturalSize(form: nil), CGSize(width: 200, height: 150), "the main window's least size")
        XCTAssertEqual(skin.naturalSize(form: "EquaForm"), CGSize(width: 30, height: 30), "the equalizer at what it holds")
        XCTAssertNotNil(skin.images["mainclient.img"]?.stretchColumns, "`tlc` and `trc` as `TLC` and `TRC`")
        XCTAssertEqual(skin.images["playbtn.img"]?.frameCount, 4)

        let strip = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
            ("main.ini", ini), ("MainLayout.xml", layout), ("MainClient.bmp", Self.solid(width: 40, height: 20)),
            ("Strip.bmp", Self.solid(width: wide, height: 1)),
        ]))
        XCTAssertNil(strip.images["strip.img"], "one frame that wide is left out")
        XCTAssertTrue(strip.findings.contains { $0.code == .imageTooLarge })
    }

    func testVersion3TakesItsLayoutFromItsFilesAndSaysWhyNot() throws {
        let ini = Self.ini("[Parents]\nPlayBtn=MAIN\n[PlayBtn]\nBounds=0,0,10,10\n")
        let entries = [("main.ini", ini), ("MainClient.bmp", Self.solid(width: 40, height: 20))]
        XCTAssertThrowsError(try AIMPSkinLoader.load(data: Self.package(version: 3, entries: entries)),
                             "a version 3 skin is never given version 2's fixed layout") {
            XCTAssertEqual(($0 as? AIMPSkinFinding)?.code, .noMainForm)
        }
        let malformed = entries + [("MainLayout.xml", Data("<item Align=\"top\"".utf8))]
        XCTAssertThrowsError(try AIMPSkinLoader.load(data: Self.package(version: 3, entries: malformed))) {
            XCTAssertEqual(($0 as? AIMPSkinFinding)?.code, .xmlMalformed, "the parse failure, not a missing form")
        }
    }

    func testMainINIReadsAsDelphiDoes() {
        let ini = INIFile("key=before\n[FILE]\n SkinName =Micro Aimp \n[TextLabel2]\nTemplate= / %S\n[file]\nAuthor=Me\n", repeatedSections: .continued)
        XCTAssertEqual(ini["file", "skinname"], "Micro Aimp", "sections and keys in any case; the value's end trimmed")
        XCTAssertEqual(ini["TextLabel2", "Template"], " / %S", "the spaces a value starts with are kept")
        XCTAssertEqual(ini["FILE", "Author"], "Me", "a repeated header carries on its section")
        XCTAssertEqual(ini["", "key"], "before")
        XCTAssertEqual(ini.sections.map(\.name), ["", "FILE", "TextLabel2"])
    }

    // MARK: - Fixtures

    /// An `ACSP` package: the header, then the zlib body of inline entries.
    static func package(version: UInt8, name: String = "", author: String = "", entries: [(String, Data)],
                                declaredSizes: [String: Int] = [:]) -> Data {
        var header = Data("ACSP".utf8) + [version]
        header += padded(name, to: 32) + padded(author, to: 35)
        header += AIMPTestProject.u32(entries.count)
        var body = Data()
        for (entryName, data) in entries {
            body += version == 2 ? padded(entryName, to: 32) : Data([UInt8(entryName.utf8.count)]) + Data(entryName.utf8)
            body += AIMPTestProject.u32(declaredSizes[entryName] ?? data.count) + data
        }
        // `NSData`'s zlib is raw DEFLATE: the package's 2-byte zlib header goes before it.
        let deflated = (try? (body as NSData).compressed(using: .zlib)) as Data? ?? Data()
        return header + [0x78, 0x9C] + deflated
    }

    private static func padded(_ text: String, to length: Int) -> Data {
        Data(text.utf8.prefix(length)) + Data(repeating: 0, count: max(0, length - text.utf8.count))
    }

    /// `main.ini` as AIMP 2 writes it: UTF-16 with a byte-order mark.
    static func ini(_ text: String) -> Data { text.data(using: .utf16)! }

    /// A grey 24-bit bitmap.
    private static func solid(width: Int, height: Int) -> Data {
        let row = [UInt8](repeating: 0x80, count: (width * 3 + 3) / 4 * 4)
        return AIMPTestProject.bitmap(width: width, height: height, bits: 24, rows: Array(repeating: row, count: height))
    }

    /// A bitmap as the loader reads one, its pixels decoded when asked for.
    private static func picture(_ data: Data) throws -> AIMPSkinImage {
        try AIMPSkinImage(bitmap: data, name: "test.bmp", layout: .init(), budget: AIMPSkinPixelBudget(), source: { data })
    }

    private static func bgra(_ image: AIMPSkinImage) -> [UInt8]? {
        guard let data = image.frame(0)?.dataProvider?.data else { return nil }
        return [UInt8](data as Data)
    }
    /// AIMP 2.61 sizes its windows by height alone: Hameleon All-In-One grows down into its playlist
    /// and never widens.
    func testAIMP2WindowsKeepTheirWidth() throws {
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
            ("main.ini", Self.ini("[File]\nFormDisableResizing=0\n[Parents]\nPlayBtn=MAIN\n[PlayBtn]\nBounds=0,0,10,10\n")),
            ("MainLayout.xml", Data("<item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>".utf8)),
            ("MainClient.bmp", Self.solid(width: 40, height: 20)), ("PlayBtn.bmp", Self.solid(width: 10, height: 10)),
        ]))
        XCTAssertTrue(skin.index.dialect.windowWidthFixed)
        XCTAssertNotNil(skin.index.sizing[""], "it sizes from its edges")
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(skin, state: AIMPSkinState()), skin.naturalSize(form: nil)?.width)
    }

    /// A version 3 skin sizes unless `FormDisableResizing` is 1, so one that leaves the key out sizes too (Black Lineage 3).
    func testVersion3WindowsSizeUnlessTheSkinSaysNot() throws {
        for (key, sizes) in [("", true), ("FormDisableResizing=0\n", true), ("FormDisableResizing=1\n", false)] {
            let skin = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
                ("main.ini", Self.ini("[File]\n\(key)[Parents]\nPlayBtn=MAIN\n[PlayBtn]\nBounds=0,0,10,10\n")),
                ("MainLayout.xml", Data("<item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>".utf8)),
                ("MainClient.bmp", Self.solid(width: 40, height: 20)), ("PlayBtn.bmp", Self.solid(width: 10, height: 10)),
            ]))
            XCTAssertEqual(skin.index.sizing[""]?.edge, sizes ? 4 : nil, key)
        }
    }

    /// Version 2 has no `FormDisableResizing`, and AIMP 5.40 sizes its deck by height (Azenis 2, #1170).
    func testVersion2WindowsSizeByHeight() throws {
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 2, entries: [
            ("main.ini", Self.ini("[SKIN_OBJS]\nPLAYBTN=0,0,10,10\n[PARENTS]\nPLAYBTN=Main\n")),
            ("MainClient_skin.bmp", Self.solid(width: 40, height: 20)), ("PLAYBTN_skin.bmp", Self.solid(width: 10, height: 10)),
            ("MainEquaFrame.bmp", Self.solid(width: 30, height: 30)),
        ]))
        XCTAssertEqual(skin.index.sizing[""]?.edge, 4, "it sizes from its bottom edge")
        XCTAssertTrue(skin.index.dialect.windowWidthFixed, "by height alone")
        XCTAssertTrue(skin.index.companions.contains("EquaForm"), "the equalizer window is there")
        XCTAssertNil(skin.index.sizing["EquaForm"], "and does not size")
    }

    /// A docked `BottomDock` keeps its own width past `MainClient`'s (Hameleon's 348 px under a 338-px
    /// player), and an AIMP 2 playlist opens at 54 px, which AIMP 3.0 and AIMP 5 skins do not take.
    func testAIMP2DockKeepsItsWidthAndPlaylistTakesItsMinimum() throws {
        let skin = try AIMPSkinLoader.load(data: Self.package(version: 3, entries: [
            ("main.ini", Self.ini("[File]\nFormDisableResizing=0\n[Parents]\nPlayBtn=MAIN\n[PlayBtn]\nBounds=0,0,10,10\n")),
            ("MainLayout.xml", Data("<item Align=\"top\" Level=\"0\" Control=\"MainFrame\"/>".utf8)),
            ("MainClient.bmp", Self.solid(width: 40, height: 20)), ("BottomDock.bmp", Self.solid(width: 60, height: 8)),
            ("PlayBtn.bmp", Self.solid(width: 10, height: 10)),
        ]))
        XCTAssertEqual(skin.images["bottomdock.img"]?.width, 60, "the dock is not cut to MainClient's width")
        XCTAssertEqual(skin.images["bottomdock.img"]?.height, 4, "the docked state of two")
        XCTAssertEqual(skin.index.dialect.playlistMinimum, 54)
        XCTAssertNil(AIMPSkinDialect.modern.playlistMinimum)
    }

    /// Every control of the skin's windows, by name, the first of a name.
    static func controls(_ skin: AIMPSkin) -> [String: AIMPSkinControl] {
        var found: [String: AIMPSkinControl] = [:]
        func walk(_ item: AIMPSkinItem) {
            for control in item.controls { if let name = control.name, found[name] == nil { found[name] = control } }
            item.items.forEach(walk)
        }
        for form in [nil] + skin.companions.map(\.name) { skin.index.form(form).map(walk) }
        return found
    }
}

private extension AIMPNode {
    /// A `Bindings` property's first link to `pin`.
    func link(_ pin: String) -> AIMPNode? { children("link").first { $0["TargetPin"] == pin } }

}
