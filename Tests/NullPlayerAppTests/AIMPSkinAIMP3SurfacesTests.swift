import XCTest
@testable import NullPlayer

/// An AIMP 3.0 deck's own surfaces (ad-repo/nullplayer#851, Crysis 2 Nanosuite): its `MainDock`
/// following its docked playlist, its playlist key showing and hiding that playlist in the deck, and
/// an `EqFrame.xml` that no dock site names opening as a window of its own that stands for the
/// equalizer.
final class AIMPSkinAIMP3SurfacesTests: XCTestCase {
    func testTwoFrameMainDockReadsItsPlaylistSite() throws {
        let skin = try AIMPSkinTestFixtures.skin()
        guard case .item(let dock)? = skin.index.byName["MainDock"] else { return XCTFail("no MainDock") }
        XCTAssertEqual(dock.className, "LayoutTexture", "named as AIMP's conversion writes it; its State picks the frame")
        XCTAssertEqual(dock.bindings["State"]?.source, "PlaylistFrame")
        XCTAssertEqual(dock.bindings["State"]?.pin, "Visibility")
    }

    func testOneFrameMainDockKeepsItsOnlyFrame() throws {
        let skin = try AIMPSkinTestFixtures.skin(dockFrames: 1)
        guard case .item(let dock)? = skin.index.byName["MainDock"] else { return XCTFail("no MainDock") }
        XCTAssertNil(dock.bindings["State"])
        XCTAssertEqual(dock.className, "LayoutContainer")
    }

    func testPlaylistKeyTogglesTheDocksSiteAndTheDeckDrawsThePlaylist() throws {
        let skin = try AIMPSkinTestFixtures.skin()
        guard case .control(let key)? = skin.index.byName["PlsBtn"] else { return XCTFail("no PlsBtn") }
        XCTAssertEqual(key.bindings["Action"]?.source, "PlaylistFrame")
        XCTAssertEqual(key.bindings["Action"]?.pin, "Visibility", "an item of the deck, not NullPlayer's playlist window")
        guard case .deck(let site, _) = AIMPSkinSurfaceSource(.playlist, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init())) else { return XCTFail("not the deck's") }
        XCTAssertEqual(site, "PlaylistFrame")
    }

    /// The deck gives up the playlist's room when its key hides it, and takes it back.
    func testDeckShrinksWhenItsPlaylistIsHidden() throws {
        let skin = try AIMPSkinTestFixtures.skin()
        let natural = try XCTUnwrap(skin.naturalSize(form: nil))
        XCTAssertEqual(natural.height, 24 + 30, "the deck's 20 + 4, then the playlist's 30")
        var state = AIMPSkinState()
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: state), natural)
        state.override(.visible, of: "PlaylistFrame", to: false, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: state), CGSize(width: natural.width, height: 24))
    }

    func testUndockedEqFrameIsAWindowThatStandsForTheEqualizer() throws {
        let skin = try AIMPSkinTestFixtures.skin()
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

    /// `TrayControl.xml` is the Mini Player, `TrayControlFlow.xml` the strip over it (Desktop Player, #1301); a skin
    /// without them, or whose layout takes no room, has none.
    func testTrayLayoutsAreTheMiniPlayerAndItsStrip() throws {
        func layout(_ size: String) -> String {
            #"<?xml version="1.0" ?><layout><item Class="TAIMPLayoutContainerItem" Name="Tray\#(size.count)" Align="client" MinSize="\#(size)"/></layout>"#
        }
        let skin = try AIMPSkinTestFixtures.skin(documents: ["TrayControl": layout("120,24"), "TrayControlFlow": layout("120,8")])
        XCTAssertEqual(skin.miniPlayer?.title, "Mini Player")
        XCTAssertEqual(skin.naturalSize(form: AIMPFormRole.miniPlayerForm), CGSize(width: 120, height: 24))
        let strip = try XCTUnwrap(skin.companions.first { $0.name == AIMPSkinAIMP3.miniPlayerStrip })
        XCTAssertEqual(strip.master, AIMPFormRole.miniPlayerForm)
        XCTAssertEqual(strip.declaredPlacement?.side, .above)

        XCTAssertNil(try AIMPSkinTestFixtures.skin().miniPlayer)
        let empty = try AIMPSkinTestFixtures.skin(documents: ["TrayControl": layout("0,0"), "TrayControlFlow": layout("120,8")])
        XCTAssertNil(empty.miniPlayer)
        XCTAssertFalse(empty.companions.contains { $0.name == AIMPSkinAIMP3.miniPlayerStrip }, "no strip without its Mini Player")
    }

    /// A tab row with no bar of its own is as tall as its tab, but on a row's picture as tall as that: AIMP 5.40 keeps
    /// Millenium v.2.0's at its picture's 30 px under a 31-px tab.
    func testATabRowOnAPictureKeepsThePicturesHeight() throws {
        func siteHeight(picture: Bool, align: String) throws -> CGFloat {
            let playlist = #"<?xml version="1.0" ?><layout><item Class="TAIMPLayoutTextureItem" Name="Row" Align="top"><item Class="TAIMPLayoutDockSiteItem" Name="TabCtrl" Align="\#(align)"/></item></layout>"#
            let skin = try AIMPSkinTestFixtures.skin(pictureSizes: ["TabCtrlTab": (20, 24)].merging(picture ? ["Row": (40, 11)] : [:]) { $1 },
                                                     documents: ["PlaylistFrame": playlist])
            guard case .item(let site)? = skin.index.byName["TabCtrl"] else { return -1 }
            return site.layout.sizeMinimal?.height ?? 0
        }
        XCTAssertEqual(try siteHeight(picture: true, align: "client"), 0, "the row's picture gives a client its height")
        XCTAssertEqual(try siteHeight(picture: true, align: "left"), 0, "so it does one docked left")
        XCTAssertGreaterThan(try siteHeight(picture: false, align: "client"), 0)
        XCTAssertEqual(try siteHeight(picture: true, align: "top"), 24, "docked top, the tab keeps the row's height")
    }

    func testDockedEqFrameStaysInTheDeck() throws {
        let skin = try AIMPSkinTestFixtures.skin(equalizerSite: true)
        XCTAssertTrue(skin.companions.isEmpty)
        guard case .none = AIMPSkinSurfaceSource(.equalizer, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init())) else { return XCTFail("NullPlayer's equalizer serves") }
    }

    /// An AIMP 4 skin's equalizer form with no band sliders does not stand for the equalizer: NullPlayer's serves.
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
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(try AIMPSkinTestFixtures.skin(fixedWidth: true), state: AIMPSkinState()), 40)
        XCTAssertNil(AIMPSkinRenderer.fixedWidth(try AIMPSkinTestFixtures.skin(), state: AIMPSkinState()))
    }

    /// An AIMP 3.0 layout locking only its width sizes by height alone (AIMP 5.40 grows Millenium AIO
    /// v1.0 from its bottom edge): the lock is the form's sizing, and it leaves the height free.
    func testAnAIMP3LayoutLockingItsWidthSizesByHeightAlone() throws {
        let sizing = try XCTUnwrap(AIMPSkinTestFixtures.skin(lockedWidth: true).index.sizing[""])
        XCTAssertTrue(sizing.locksWidth)
        XCTAssertFalse(sizing.locksHeight)
        XCTAssertNil(try AIMPSkinTestFixtures.skin().index.sizing[""])
    }

    /// AIMP's own keys bound as AIMP 5.40's conversion binds them: hm Touch's Opt. and copy keys,
    /// Ecoute 2's search, the playlist manager's menu. Its keys for what NullPlayer does not do (the
    /// sleep timer, AIMP's help, the utilities menu) are bound all the same, and stay enabled.
    func testAIMPsOwnKeysAreBoundAsItsConversionBindsThem() throws {
        let skin = try AIMPSkinTestFixtures.skin(objects: [("AIMPOptions", nil), ("FileCopy", nil), ("FindBtn", nil), ("PlsManBtn", nil),
                                           ("SleepBtn", nil), ("HelpBtn", nil), ("Utils", nil)])
        func control(_ name: String) throws -> AIMPSkinControl {
            guard case .control(let control)? = skin.index.byName[name] else { throw AIMPSkinTestFixtures.Missing(name: name) }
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
        let skin = try AIMPSkinTestFixtures.skin(objects: [("Rating1", "ClassRating")], objectSettings: "IndentBetweenDigits=-10\r\n")
        guard case .control(let rating)? = skin.index.byName["Rating1"] else { return XCTFail("no Rating1") }
        guard case .rating = rating.kind else { return XCTFail("a \(rating.kind), not a rating") }
        func look(_ mark: AIMPSkinPlayerSnapshot.Mark) throws -> AIMPSkinLayout.Look? {
            var host = AIMPSkinHostState()
            host.player.mark = mark
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: .init()))
            let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 40, height: 50)))
            return layoutControl(named: "Rating1", in: tree.root)?.look
        }
        guard case .rating(3, indent: -10)? = try look(.stars(3)) else { return XCTFail("a 3-star track not drawn as 3 stars 10 px over each other") }
        guard case .rating(0, _)? = try look(.unrated) else { return XCTFail("an unrated file not drawn as empty stars") }
        XCTAssertNil(try look(.unavailable), "a stream has no rating to show")
    }

    /// A `ClassLevelGauge` is a level meter on the channel its `Source` names, in its `Style`, eased at
    /// its reaction speeds, as AIMP 5.40's conversions make it (Gentator v1.0's `Gauge`s on
    /// `prvVisual.LevelL`/`LevelR`, `Kind` 3, 15 up, 5 down); read as a key before, it never moved.
    func testALevelGaugeIsAMeterOnItsChannelInItsStyle() throws {
        let skin = try AIMPSkinTestFixtures.skin(objects: [("Left", "ClassLevelGauge"), ("Right", "ClassLevelGauge")],
                                                 objectSettings: "ReactionSpeedLevelUp=15\r\nReactionSpeedLevelDown=5\r\n",
                                                 pictureSettings: "[Left]\r\nSource=0\r\nStyle=3\r\n[Right]\r\nSource=1\r\nStyle=1\r\n")
        for (name, pin, look) in [("Left", "LevelL", AIMPControlClass.Gauge.Look.sequence), ("Right", "LevelR", .bar(.right))] {
            guard case .control(let control)? = skin.index.byName[name] else { return XCTFail("no \(name)") }
            guard case .gauge(let gauge) = control.kind, let reaction = gauge.reaction else { return XCTFail("\(name) a \(control.kind), not an eased gauge") }
            XCTAssertEqual(gauge.look, look, name)
            XCTAssertEqual(reaction.up, 15)
            XCTAssertEqual(reaction.down, 5)
            XCTAssertEqual(control.bindings["DisplayValue"]?.source, "prvVisual")
            XCTAssertEqual(control.bindings["DisplayValue"]?.pin, pin)
        }
    }

    /// The Mini Player's level meters, `TrayLC` and `TrayRC`, take `ClassLevelGauge`'s keys (A simple
    /// series' upright pair, `Style=2`, 100 up and down); with no `Source`, the channel their name says.
    func testTheMiniPlayersLevelMetersTakeTheLevelGaugesKeys() throws {
        let skin = try AIMPSkinTestFixtures.skin(objects: [("TrayLC", nil), ("TrayRC", nil)],
                                                 pictureSettings: "[TrayLC]\r\nSource=0\r\nStyle=2\r\nReactionSpeedLevelUp=100\r\nReactionSpeedLevelDown=100\r\n")
        guard case .control(let left)? = skin.index.byName["TrayLC"], case .gauge(let leftGauge) = left.kind,
              case .control(let right)? = skin.index.byName["TrayRC"], case .gauge(let rightGauge) = right.kind else {
            return XCTFail("the Mini Player's meters are not gauges")
        }
        XCTAssertEqual(leftGauge.look, .bar(.bottom))
        XCTAssertEqual(leftGauge.reaction?.up, 100)
        XCTAssertEqual(left.bindings["DisplayValue"]?.pin, "LevelL")
        XCTAssertEqual(rightGauge.look, .bar(.left), "no Style: gkHorizontal")
        XCTAssertNil(rightGauge.reaction)
        XCTAssertEqual(right.bindings["DisplayValue"]?.pin, "LevelR")
    }

    /// A `ClassLevelGauge` with no reaction speeds (or a zero one) shows its value as it is: no eased reaction.
    func testALevelGaugeWithoutReactionSpeedsHasNoReaction() throws {
        let skin = try AIMPSkinTestFixtures.skin(objects: [("Meter", "ClassLevelGauge")],
                                                 objectSettings: "ReactionSpeedLevelUp=15\r\nReactionSpeedLevelDown=0\r\n",
                                                 pictureSettings: "[Meter]\r\nSource=0\r\n")
        guard case .control(let control)? = skin.index.byName["Meter"] else { return XCTFail("no Meter") }
        guard case .gauge(let gauge) = control.kind else { return XCTFail("Meter a \(control.kind), not a gauge") }
        XCTAssertNil(gauge.reaction)
    }

    /// A bar gauge is lit as far as its value, not snapped between its two frames (Quiant's and 220V
    /// AIO's meters lit wholly or not at all before); a filmstrip still picks a frame.
    func testABarGaugeIsLitAsFarAsItsLevel() throws {
        let skin = try AIMPSkinTestFixtures.skin(objects: [("Bar", "ClassLevelGauge"), ("Needle", "ClassLevelGauge")],
                                                 pictureSettings: "[Bar]\r\nStyle=2\r\n[Needle]\r\nStyle=3\r\n")
        var host = AIMPSkinHostState()
        host.feedback.levelL = 0.4
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: .init()))
        let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 40, height: 50)))
        guard case .bar(let fraction, .bottom)? = layoutControl(named: "Bar", in: tree.root)?.look else { return XCTFail("not an upright bar") }
        XCTAssertEqual(fraction, 0.58, accuracy: 0.001, "AIMP's level, 0.4 of 145, out of 100")
        guard case .frame? = layoutControl(named: "Needle", in: tree.root)?.look else { return XCTFail("a filmstrip picks a frame") }
    }

    /// Where each bar is lit from: AIMP 5.40 lights A simple series' `gkHorizontal` meter from its left
    /// and its `gkHorizontalI` from its right, and 220V AIO's `gkVertical` pair from the bottom.
    func testABarIsLitFromItsKindsEdge() {
        let rect = CGRect(x: 10, y: 20, width: 100, height: 40)
        XCTAssertEqual(AIMPSkinPainter.barRect(in: rect, fraction: 0.25, edge: .left), CGRect(x: 10, y: 20, width: 25, height: 40))
        XCTAssertEqual(AIMPSkinPainter.barRect(in: rect, fraction: 0.25, edge: .right), CGRect(x: 85, y: 20, width: 25, height: 40))
        XCTAssertEqual(AIMPSkinPainter.barRect(in: rect, fraction: 0.25, edge: .bottom), CGRect(x: 10, y: 50, width: 100, height: 10))
        for (kind, look) in [(nil, AIMPControlClass.Gauge.Look.bar(.left)), ("gkHorizontal", .bar(.left)), ("0", .bar(.left)),
                             ("gkHorizontalI", .bar(.right)), ("1", .bar(.right)), ("gkVertical", .bar(.bottom)), ("2", .bar(.bottom)),
                             ("gkSequence", .sequence), ("3", .sequence)] {
            XCTAssertEqual(AIMPControlClass.Gauge.Look(kind: kind), look, kind ?? "no Kind")
        }
    }

    /// AIMP's own `Spectrum` is a spectrum, read as `ClassSpectrum` is (ABP Black AIO's, drawn as a
    /// key before, so only its hanging clone showed); its bars are `<name>Peaks` where the skin has
    /// that picture, else `Color`; `Orientation=1` hangs them without flipping the picture (AIMP 5.40).
    func testAIMPsOwnSpectrumDrawsItsPeaksPictureAndHangsWithoutFlipping() throws {
        let skin = try AIMPSkinTestFixtures.skin(objects: [("Spectrum", nil), ("Bars", "ClassSpectrum")],
                                 objectSettings: "Peaks=27\r\nColor=255\r\nOrientation=1\r\n", pictures: ["SpectrumPeaks"])
        func spectrum(_ name: String) throws -> (AIMPSkinControl, AIMPControlClass.Spectrum) {
            guard case .control(let control)? = skin.index.byName[name] else { throw AIMPSkinTestFixtures.Missing(name: name) }
            guard case .spectrum(let spectrum) = control.kind else { throw AIMPSkinTestFixtures.Missing(name: "\(name)'s spectrum, not \(control.kind)") }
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
    /// the bars keep the control's `Color`, as they do with no such picture.
    func testPeaksPictureWithNoFrameKeepsTheColour() throws {
        let skin = try AIMPSkinTestFixtures.skin(objects: [("Spectrum", nil)], objectSettings: "Peaks=27\r\nColor=255\r\n",
                                 pictures: ["SpectrumPeaks"], pictureSettings: "[SpectrumPeaks]\r\nSkinFrames=9\r\n")
        guard case .control(let control)? = skin.index.byName["Spectrum"], case .spectrum(let spectrum) = control.kind else {
            throw AIMPSkinTestFixtures.Missing(name: "Spectrum")
        }
        XCTAssertEqual(spectrum.peakColumns, "SpectrumPeaks")
        XCTAssertEqual(spectrum.color, .argb(AIMPSkinColor.argb(delphi: 255)), "the picture draws nothing: its `Color`")
    }

    /// An AIMP 3.0 skin's `[Playlist]` `SelActHdr` is the playing and selected row's title font, carried
    /// over to the list as its other rows' are (ad-repo/nullplayer#1057).
    func testAnAIMP3PlaylistKeepsItsPlayingAndSelectedRowsFont() throws {
        let skin = try AIMPSkinTestFixtures.skin(pictureSettings: "[Playlist]\r\nNrmHdr=Tahoma,16777215,13,0\r\nSelActHdr=Tahoma,255,15,0\r\nSelAct=Tahoma,255,11,0\r\n")
        let style = try XCTUnwrap(skin.index.byName.values.lazy.compactMap { item -> AIMPSkinControl.Playlist? in
            guard case .control(let control) = item, case .playlist(let style) = control.kind else { return nil }
            return style
        }.first, "no playlist")
        XCTAssertEqual(style.look(.playingSelected, .inactive).font?.height, 15)
        XCTAssertEqual(style.look(.playingSelected, .inactive).font?.color, AIMPSkinFont(flat: "Tahoma,255,15,0")?.color)
        XCTAssertEqual(style.look(.playingSelected, .inactive).detailFont?.height, 11)
        XCTAssertEqual(style.look(.normal, .inactive).font?.height, 13)
    }

    /// `[Playlist]`'s `FocusColor` is the focused row's dotted rectangle, a Delphi colour: Aero Style's
    /// (128, 128, 255); 0 is black, as AIMP 5.40 draws Polymeric Sunrise's (ad-repo/nullplayer#1042).
    func testAnAIMP3PlaylistsFocusColorIsItsFocusRectangle() throws {
        func focusRect(_ value: String) throws -> AIMPSkinColor? {
            let skin = try AIMPSkinTestFixtures.skin(pictureSettings: "[Playlist]\r\nNrmHdr=Tahoma,16777215,13,0\r\nFocusColor=\(value)\r\n")
            return try XCTUnwrap(skin.index.byName.values.lazy.compactMap { item -> AIMPSkinControl.Playlist? in
                guard case .control(let control) = item, case .playlist(let style) = control.kind else { return nil }
                return style
            }.first, "no playlist").focusRect
        }
        XCTAssertEqual(try focusRect("16744576"), .argb(0xFF80_80FF))
        XCTAssertEqual(try focusRect("0"), .argb(0xFF00_0000))
    }
}
