import Compression
import XCTest
@testable import NullPlayer

/// An AIMP 3.0 deck's own surfaces (ad-repo/nullplayer#851, Crysis 2 Nanosuite): its `MainDock`
/// following its docked playlist, its playlist key showing and hiding that playlist in the deck, and
/// an `EqFrame.xml` that no dock site names opening as a window of its own that stands for the
/// equalizer.
final class AIMPSkinAIMP3SurfacesTests: XCTestCase {
    func testTwoFrameMainDockReadsItsPlaylistSite() throws {
        let skin = try Self.skin()
        guard case .item(let dock)? = skin.index.byName["MainDock"] else { return XCTFail("no MainDock") }
        XCTAssertEqual(dock.className, "LayoutTexture", "named as AIMP's conversion writes it; its State picks the frame")
        XCTAssertEqual(dock.bindings["State"]?.source, "PlaylistFrame")
        XCTAssertEqual(dock.bindings["State"]?.pin, "Visibility")
    }

    func testOneFrameMainDockKeepsItsOnlyFrame() throws {
        let skin = try Self.skin(dockFrames: 1)
        guard case .item(let dock)? = skin.index.byName["MainDock"] else { return XCTFail("no MainDock") }
        XCTAssertNil(dock.bindings["State"])
        XCTAssertEqual(dock.className, "LayoutContainer")
    }

    func testPlaylistKeyTogglesTheDocksSiteAndTheDeckDrawsThePlaylist() throws {
        let skin = try Self.skin()
        guard case .control(let key)? = skin.index.byName["PlsBtn"] else { return XCTFail("no PlsBtn") }
        XCTAssertEqual(key.bindings["Action"]?.source, "PlaylistFrame")
        XCTAssertEqual(key.bindings["Action"]?.pin, "Visibility", "an item of the deck, not NullPlayer's playlist window")
        guard case .deck(let site) = AIMPSkinSurfaceSource(.playlist, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init())) else { return XCTFail("not the deck's") }
        XCTAssertEqual(site, "PlaylistFrame")
    }

    /// The deck gives up the playlist's room when its key hides it, and takes it back.
    func testDeckShrinksWhenItsPlaylistIsHidden() throws {
        let skin = try Self.skin()
        let natural = try XCTUnwrap(skin.naturalSize(form: nil))
        XCTAssertEqual(natural.height, 24 + 30, "the deck's 20 + 4, then the playlist's 30")
        var state = AIMPSkinState()
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: state), natural)
        state.override(.visible, of: "PlaylistFrame", to: false, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: state), CGSize(width: natural.width, height: 24))
    }

    func testUndockedEqFrameIsAWindowThatStandsForTheEqualizer() throws {
        let skin = try Self.skin()
        let equalizer = try XCTUnwrap(skin.companions.first { $0.name == "EqualizerFrame" })
        XCTAssertTrue(equalizer.standsForEqualizer)
        XCTAssertFalse(equalizer.initiallyVisible)
        XCTAssertEqual(equalizer.declaredPlacement, .init(side: .right, margins: .init(left: 14, top: 11, right: 14, bottom: 0)), "`[EquaForm] Extends` 14,11,14,0")
        XCTAssertEqual(AIMPSkinSurfaceSource(.equalizer, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init())).forms.map(\.name), ["EqualizerFrame"])
        guard case .control(let key)? = skin.index.byName["EQBtn"] else { return XCTFail("no EQBtn") }
        XCTAssertEqual(key.bindings["Action"]?.source, "EqualizerFrame")
        XCTAssertEqual(key.bindings["Action"]?.pin, "Visible")
        XCTAssertNotNil(skin.index.form("EqualizerFrame"), "its own form, read from EqFrame.xml")
    }

    func testDockedEqFrameStaysInTheDeck() throws {
        let skin = try Self.skin(equalizerSite: true)
        XCTAssertTrue(skin.companions.isEmpty)
        guard case .none = AIMPSkinSurfaceSource(.equalizer, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init())) else { return XCTFail("NullPlayer's equalizer serves") }
    }

    /// An AIMP 4 skin's equalizer form is its keys' to show: NullPlayer's equalizer serves beside it.
    func testMarkupEqualizerFormDoesNotStandForTheEqualizer() throws {
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item></items></layout>"#
        let eq = #"<layout><items><item name="Bands"><properties><property name="Size" value="80,30"/></properties></item></items></layout>"#
        let schema = #"<schema><forms><form name="EqualizerFrame" master="AIMPMainForm"><properties><property name="InitialVisible" value="False"/></properties></form></forms></schema>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("EqualizerFrame.xml", eq)]))
        XCTAssertFalse(skin.companions.isEmpty)
        guard case .none = AIMPSkinSurfaceSource(.equalizer, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init())) else { return XCTFail("unchanged: NullPlayer's equalizer") }
    }

    /// A dock-only playlist form (no window of its own) is the skin's only while docked: undocked, its
    /// site's playlist key opens NullPlayer's playlist window, not a stand-in the router writes over.
    func testUndockedDockOnlyPlaylistFormLeavesNullPlayersWindow() throws {
        func playlistSkin(initiallyDocked: String) throws -> AIMPSkin {
            let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item><item class="LayoutDockSite" name="PlaylistSite"><properties><property name="ControlName" value="PlaylistFrame"/>\#(initiallyDocked)</properties></item></items></layout>"#
            let list = #"<layout><items><item name="Lists"/></items><controls><control name="List" link="Playlist"/></controls></layout>"#
            let schema = #"<schema><forms/></schema>"#  // dock-only: the site names it, the schema does not
            return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("PlaylistFrame.xml", list)]))
        }
        let undocked = try playlistSkin(initiallyDocked: #"<property name="InitialDocked" value="False"/>"#)
        XCTAssertEqual(undocked.companions(.playlist).map(\.ownWindow), [false])
        guard case .none = AIMPSkinSurfaceSource(.playlist, flow: AIMPSkinDataflow(skin: undocked, host: .init(), state: .init())) else {
            return XCTFail("undocked: NullPlayer's playlist window serves")
        }
        let docked = try playlistSkin(initiallyDocked: "")
        XCTAssertEqual(AIMPSkinSurfaceSource(.playlist, flow: AIMPSkinDataflow(skin: docked, host: .init(), state: .init())).forms.map(\.name), ["PlaylistFrame"])
    }

    /// An AIMP 3.0 deck that says `AllowResizeByWidth` False holds the window to its width, as AIMP
    /// 5.40 keeps Aurorae's at 396 px; one that does not leaves it free (AIMP Win7 widens).
    func testAnAIMP3DeckThatKeepsItsWidthHoldsTheWindow() throws {
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(try Self.skin(fixedWidth: true), state: AIMPSkinState()), 40)
        XCTAssertNil(AIMPSkinRenderer.fixedWidth(try Self.skin(), state: AIMPSkinState()))
    }

    /// An AIMP 3.0 layout locking only its width sizes by height alone (AIMP 5.40 grows Millenium AIO
    /// v1.0 from its bottom edge): the lock is the form's sizing, and it leaves the height free.
    func testAnAIMP3LayoutLockingItsWidthSizesByHeightAlone() throws {
        let sizing = try XCTUnwrap(Self.skin(lockedWidth: true).index.sizing[""])
        XCTAssertTrue(sizing.locksWidth)
        XCTAssertFalse(sizing.locksHeight)
        XCTAssertNil(try Self.skin().index.sizing[""])
    }

    /// AIMP's own keys bound as AIMP 5.40's conversion binds them: hm Touch's Opt. and copy keys,
    /// Ecoute 2's search, the playlist manager's menu. Its keys for what NullPlayer does not do (the
    /// sleep timer, AIMP's help, the utilities menu) are bound all the same, and come out dimmed.
    func testAIMPsOwnKeysAreBoundAsItsConversionBindsThem() throws {
        let skin = try Self.skin(objects: [("AIMPOptions", nil), ("FileCopy", nil), ("FindBtn", nil), ("PlsManBtn", nil),
                                           ("SleepBtn", nil), ("HelpBtn", nil), ("Utils", nil)])
        func control(_ name: String) throws -> AIMPSkinControl {
            guard case .control(let control)? = skin.index.byName[name] else { throw Missing(name: name) }
            return control
        }
        XCTAssertEqual(try control("AIMPOptions").bindings["Action"]?.source, "acOptions")
        XCTAssertEqual(try control("FileCopy").bindings["Action"]?.source, "acPlayableFileCopyFileToClipboard")
        XCTAssertEqual(try control("FindBtn").bindings["Action"]?.source, "acSearchAdvanced")
        if case .menu(.managePlaylist?)? = try control("PlsManBtn").input.press {} else { XCTFail("PlsManBtn opens no playlist manager") }
        XCTAssertEqual(try control("SleepBtn").bindings["Action"]?.source, "acOptionShutdown")
        XCTAssertEqual(try control("HelpBtn").bindings["Action"]?.source, "acHelp")
        // The sleep timer, About and the utilities menu: what the maintainer assigned the three
        // (`docs/aimp/control-assignments.md`).
        for name in ["AIMPOptions", "FileCopy", "FindBtn", "PlsManBtn", "SleepBtn", "HelpBtn", "Utils"] {
            XCTAssertFalse(AIMPSkinLayout.unavailable(try control(name), index: skin.index), name)
        }
    }

    /// A `ClassRating` object is the playing track's rating, as AIMP 5.40's conversion makes it: five
    /// stars of its picture, not the picture stretched over its strip (hm Touch's 60x12 `Rating1`),
    /// shown while the playing file can carry a rating, rated or not, as AIMP shows its unrated sample;
    /// its `IndentBetweenDigits` spaces the stars (MESS v1.1's -10).
    func testARatingObjectIsTheTracksRating() throws {
        let skin = try Self.skin(objects: [("Rating1", "ClassRating")], objectSettings: "IndentBetweenDigits=-10\r\n")
        guard case .control(let rating)? = skin.index.byName["Rating1"] else { return XCTFail("no Rating1") }
        guard case .rating = rating.kind else { return XCTFail("a \(rating.kind), not a rating") }
        func look(_ mark: AIMPSkinPlayerSnapshot.Mark) throws -> AIMPSkinLayout.Look? {
            var host = AIMPSkinHostState()
            host.player.mark = mark
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: .init()))
            let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 40, height: 50)))
            func find(_ item: AIMPSkinLayout.Item) -> AIMPSkinLayout.Control? {
                item.controls.first { $0.control.name == "Rating1" } ?? item.items.lazy.compactMap(find).first
            }
            return find(tree.root)?.look
        }
        guard case .rating(3, indent: -10)? = try look(.stars(3)) else { return XCTFail("a 3-star track not drawn as 3 stars 10 px over each other") }
        guard case .rating(0, _)? = try look(.unrated) else { return XCTFail("an unrated file not drawn as empty stars") }
        XCTAssertNil(try look(.unavailable), "a stream has no rating to show")
    }

    /// AIMP's own `Spectrum` is a spectrum, read as `ClassSpectrum` is (ABP Black AIO's, drawn as a
    /// key before, so only its hanging clone showed); its bars are `<name>Peaks` where the skin has
    /// that picture, else `Color`; `Orientation=1` hangs them without flipping the picture (AIMP 5.40).
    func testAIMPsOwnSpectrumDrawsItsPeaksPictureAndHangsWithoutFlipping() throws {
        let skin = try Self.skin(objects: [("Spectrum", nil), ("Bars", "ClassSpectrum")],
                                 objectSettings: "Peaks=27\r\nColor=255\r\nOrientation=1\r\n", pictures: ["SpectrumPeaks"])
        func spectrum(_ name: String) throws -> (AIMPSkinControl, AIMPControlClass.Spectrum) {
            guard case .control(let control)? = skin.index.byName[name] else { throw Missing(name: name) }
            guard case .spectrum(let spectrum) = control.kind else { throw Missing(name: "\(name)'s spectrum, not \(control.kind)") }
            return (control, spectrum)
        }
        let (own, lit) = try spectrum("Spectrum")
        XCTAssertEqual(lit.columns, 27)
        XCTAssertEqual(lit.peakColumns, "SpectrumPeaks")
        XCTAssertNil(lit.color, "the picture, not `Color`")
        XCTAssertTrue(lit.hangs)
        XCTAssertFalse(own.flipY, "the bars hang; the picture stays as stored")
        let (_, plain) = try spectrum("Bars")
        XCTAssertNil(plain.peakColumns)
        XCTAssertEqual(plain.color, .argb(AIMPSkinColor.argb(delphi: 255)), "no `BarsPeaks`: `Color`")
    }

    /// A `<name>Peaks` picture with `SkinFrames` 9 is 8 px wide: no frame has a width to light with, so
    /// the bars keep the control's `Color`, as they do with no such picture (CodeRabbit review).
    func testPeaksPictureWithNoFrameKeepsTheColour() throws {
        let skin = try Self.skin(objects: [("Spectrum", nil)], objectSettings: "Peaks=27\r\nColor=255\r\n",
                                 pictures: ["SpectrumPeaks"], pictureSettings: "[SpectrumPeaks]\r\nSkinFrames=9\r\n")
        guard case .control(let control)? = skin.index.byName["Spectrum"], case .spectrum(let spectrum) = control.kind else {
            throw Missing(name: "Spectrum")
        }
        XCTAssertEqual(spectrum.peakColumns, "SpectrumPeaks")
        XCTAssertEqual(spectrum.color, .argb(AIMPSkinColor.argb(delphi: 255)), "the picture draws nothing: its `Color`")
    }

    /// An AIMP 3.0 skin's `[Playlist]` `SelActHdr` is the playing and selected row's title font, carried
    /// over to the list as its other rows' are (ad-repo/nullplayer#1057).
    func testAnAIMP3PlaylistKeepsItsPlayingAndSelectedRowsFont() throws {
        let skin = try Self.skin(pictureSettings: "[Playlist]\r\nNrmHdr=Tahoma,16777215,13,0\r\nSelActHdr=Tahoma,255,15,0\r\nSelAct=Tahoma,255,11,0\r\n")
        let style = try XCTUnwrap(skin.index.byName.values.lazy.compactMap { item -> AIMPSkinControl.Playlist? in
            guard case .control(let control) = item, case .playlist(let style) = control.kind else { return nil }
            return style
        }.first, "no playlist")
        XCTAssertEqual(style.fonts[.playingSelected]?.height, 15)
        XCTAssertEqual(style.fonts[.playingSelected]?.color, AIMPSkinFont(flat: "Tahoma,255,15,0")?.color)
        XCTAssertEqual(style.detailFonts[.playingSelected]?.height, 11)
        XCTAssertEqual(style.fonts[.normal]?.height, 13)
    }

    /// `[Playlist]`'s `FocusColor` is the focused row's dotted rectangle, a Delphi colour: Aero Style's
    /// (128, 128, 255); 0 is black, as AIMP 5.40 draws Polymeric Sunrise's (ad-repo/nullplayer#1042).
    func testAnAIMP3PlaylistsFocusColorIsItsFocusRectangle() throws {
        func focusRect(_ value: String) throws -> AIMPSkinColor? {
            let skin = try Self.skin(pictureSettings: "[Playlist]\r\nNrmHdr=Tahoma,16777215,13,0\r\nFocusColor=\(value)\r\n")
            return try XCTUnwrap(skin.index.byName.values.lazy.compactMap { item -> AIMPSkinControl.Playlist? in
                guard case .control(let control) = item, case .playlist(let style) = control.kind else { return nil }
                return style
            }.first, "no playlist").focusRect
        }
        XCTAssertEqual(try focusRect("16744576"), .argb(0xFF80_80FF))
        XCTAssertEqual(try focusRect("0"), .argb(0xFF00_0000))
    }

    private struct Missing: Error { let name: String }

    // MARK: - A synthetic AIMP 3.0 skin

    /// A Crysis-like deck: `Main` (a client picture over a `MainDock` of `dockFrames` frames) above a
    /// `PlaylistFrame` dock site; a playlist key and an equalizer key in the client; `EqFrame.xml`
    /// docked in an `EqualizerFrame` site when `equalizerSite`, else floating; `Main` says
    /// `AllowResizeByWidth` False when `fixedWidth`; `objects` more 8x8 objects in the client, each
    /// of its `[CustomObjects]` class, if any, and `objectSettings` more lines in each one's section;
    /// `pictures` more 8x8 pictures by name, each section `pictureSettings` (CRLF lines) names;
    /// `lockedWidth`: the layout says `AllowResizeByWidth` "0" and the form sizes by its edges.
    private static func skin(dockFrames: Int = 2, equalizerSite: Bool = false, fixedWidth: Bool = false, lockedWidth: Bool = false,
                             objects: [(name: String, custom: String?)] = [], objectSettings: String = "",
                             pictures: [String] = [], pictureSettings: String = "") throws -> AIMPSkin {
        let main = """
        <?xml version="1.0" ?>
        <layout\(lockedWidth ? #" AllowResizeByWidth="0""# : "")>
        <item Class="TAIMPLayoutContainerItem" Name="Main" AlignLevel="1"\(fixedWidth ? #" AllowResizeByWidth="0""# : "")>
        <item Class="TAIMPLayoutTextureItem" Name="MainClient" AlignLevel="1" MinSize="40,20"/>
        <item Class="TAIMPLayoutTextureItem" Name="MainDock" Align="bottom" MinSize="40,4"/>
        </item>
        <item Class="TAIMPLayoutDockSiteItem" Name="PlaylistFrame" Align="client"/>
        \(equalizerSite ? #"<item Class="TAIMPLayoutDockSiteItem" Name="EqualizerFrame" Align="bottom"/>"# : "")
        </layout>
        """
        // Its list in a `Container` dock site, as AIMP 3.0 frames hold it.
        let playlist = #"<?xml version="1.0" ?><layout><item Class="TAIMPLayoutContainerItem" Name="PlsBody" Align="client" MinSize="40,30"><item Class="TAIMPLayoutDockSiteItem" Name="Container" Align="client"/></item></layout>"#
        let equalizer = #"<?xml version="1.0" ?><layout><item Class="TAIMPLayoutContainerItem" Name="EQ" Align="client" MinSize="30,20" AllowResizeByWidth="0" AllowResizeByHeight="0"/></layout>"#
        let ini = """
        [FILE]\r\nSkinName=Test Deck\r\n\
        [MainDock]\r\nSkinFrames=\(dockFrames)\r\nSkinLayout=1\r\n\
        [EquaForm]\r\nExtends=14,11,14,0\r\n\
        \(lockedWidth ? "[MainFrame]\r\nSizingHitTestAreaWidth=4\r\n" : "")\
        [Parents]\r\nPlsBtn=MainClient\r\nEQBtn=MainClient\r\n\(objects.map { "\($0.name)=MainClient\r\n" }.joined())\
        [CustomObjects]\r\n\(objects.compactMap { o in o.custom.map { "\(o.name)=\($0)\r\n" } }.joined())\
        \(objects.map { "[\($0.name)]\r\nPlaceAnchors=1,1,0,0\r\nPlaceMargins=2,10,0,0\r\nPlaceWidth=8\r\nPlaceHeight=8\r\n\(objectSettings)" }.joined())\
        [PlsBtn]\r\nPlaceAnchors=1,1,0,0\r\nPlaceMargins=2,2,0,0\r\nPlaceWidth=8\r\nPlaceHeight=8\r\n\
        [EQBtn]\r\nPlaceAnchors=1,1,0,0\r\nPlaceMargins=20,2,0,0\r\nPlaceWidth=8\r\nPlaceHeight=8\r\n\
        \(pictureSettings)
        """
        var entries: [String: Data] = [
            "main.ini": Data([0xFF, 0xFE]) + Data(ini.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }),
            "MainFrame.xml": Data(main.utf8), "PlaylistFrame.xml": Data(playlist.utf8), "EqFrame.xml": Data(equalizer.utf8),
            "MainClient.bmp": bitmap(width: 40, height: 20), "MainDock.bmp": bitmap(width: 40, height: 4 * dockFrames),
            "PlsBtn.bmp": bitmap(width: 8, height: 8), "EQBtn.bmp": bitmap(width: 8, height: 8),
            "EQ.bmp": bitmap(width: 30, height: 20), "PlsBody.bmp": bitmap(width: 40, height: 30),
        ]
        for name in objects.map(\.name) + pictures { entries[name + ".bmp"] = bitmap(width: 8, height: 8) }
        var file = Array("ACS3".utf8) + [1] + scrambled(Array("3SCA".utf8), at: 5)
        file += scrambled(zlib(toc(entries)), at: file.count)
        return try AIMPSkinLoader.load(data: Data(file))
    }

    /// A grey 24-bit Windows bitmap.
    private static func bitmap(width: Int, height: Int) -> Data {
        func u32(_ v: Int) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * $0)) & 0xFF) } }
        let row = [UInt8](repeating: 0x80, count: width * 3) + [UInt8](repeating: 0, count: (4 - width * 3 % 4) % 4)
        let pixels = (0..<height).flatMap { _ in row }
        return Data(Array("BM".utf8) + u32(54 + pixels.count) + u32(0) + u32(54)
            + u32(40) + u32(width) + u32(height) + [1, 0, 24, 0] + u32(0) + u32(pixels.count)
            + u32(0) + u32(0) + u32(0) + u32(0) + pixels)
    }

    private static let key: [UInt8] = [0x45, 0x24, 0x9A, 0xD9]
    private static func u32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * $0)) & 0xFF) } }
    private static func scrambled(_ bytes: [UInt8], at: Int) -> [UInt8] { bytes.enumerated().map { $1 ^ key[($0 + at) % 4] } }
    private static func toc(_ entries: [String: Data]) -> Data {
        func utf16LE(_ text: String) -> [UInt8] {
            let units = Array(text.utf16)
            return [UInt8(units.count & 0xFF), UInt8(units.count >> 8)] + units.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }
        }
        var table = u32(entries.count), blob = Data()
        for (name, bytes) in entries.sorted(by: { $0.key < $1.key }) {
            table += utf16LE(name) + u32(blob.count) + u32(bytes.count)
            blob += bytes
        }
        return Data(table) + blob
    }
    private static func zlib(_ data: Data) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: data.count + 1_024)
        let count = data.withUnsafeBytes { source in
            compression_encode_buffer(&out, out.count, source.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
        }
        return [0x78, 0x9C] + out.prefix(count)
    }
}
