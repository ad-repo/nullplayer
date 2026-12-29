import AppKit
import XCTest
@testable import NullPlayer

/// Layout and interaction rules measured in AIMP 5.40 that four skins broke: an AIMP 3.0 container
/// that clips its children, a control and its children composited together, a docked form's
/// `InitialVisible`, a key drawn only while pressed, and a dock site whose form is hidden.
final class AIMPSkinLayoutDefectsTests: XCTestCase {
    // MARK: - AIMP 3.0: `ClipChildrens`

    /// A container saying `ClipChildrens="1"` keeps the controls `[Parents]` puts in it within it
    /// (`AIMPSkinControl.confined`); one that does not lets them outlive it.
    func testAnAIMP3ContainerThatClipsItsChildrenConfinesItsControls() {
        let slider = AIMPSkinAIMP3.Object(name: "AIMPSlider1", item: "Container2", anchors: [0, 1, 0, 0], margins: [17, 370, 227, -195],
                                          size: CGSize(width: 9, height: 68), z: 0, kind: .object("aimpslider1"), font: nil,
                                          textAlign: nil, orientation: 0)
        var shape = AIMPSkinAIMP3.Shape(frame: { _ in nil }, images: [:], objects: [slider], playlist: [:])
        func item(clips: String?) -> AIMPSkinAIMP3.Shaped {
            var attributes = ["Class": "TAIMPLayoutContainerItem", "Name": "Container2", "Align": "client"]
            attributes["ClipChildrens"] = clips
            return shape.item(AIMPSkinAIMP3.Layout(AIMPNode.element("item", attributes)))
        }
        XCTAssertEqual(item(clips: "1").controls.map(\.confined), [true])
        XCTAssertEqual(item(clips: "0").controls.map(\.confined), [false])
        XCTAssertEqual(item(clips: nil).controls.map(\.confined), [false])
    }

    /// AIMP Win7 v2.2 at its 596x522: the left panel's equalizer sliders, placed below its 246-px
    /// cover panel, do not show over the transport bar, as AIMP 5.40 opens it; at 900x700 the
    /// panel has grown over them and they do.
    func testWin7KeepsItsEqualizerInsideItsCoverPanel() throws {
        let skin = try AIMPCorpusSkin.load("AIMP Win7 v2.2.acs3")
        let natural = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        XCTAssertEqual(natural, CGSize(width: 596, height: 522))
        let small = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: natural, host: AIMPSkinHostState(), state: AIMPSkinState()))
        XCTAssertFalse(small.targets.contains { $0.name.hasPrefix("AIMPSlider") }, "no band is shown, nor takes a click")
        let large = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 900, height: 700), host: AIMPSkinHostState(),
                                                         state: AIMPSkinState()))
        XCTAssertTrue(large.targets.contains { $0.name == "AIMPSlider1" })
    }

    // MARK: - AIMP 4 and 5

    /// A control past its item's edge draws only within the item, as a window inside it: here a
    /// 60-px panel in a 40-px item leaves the 20 px past it bare. Unless the item's `ClipChildren`
    /// is False: then it draws whole (Liada's separator lines and Unity 2016's title in AIMP 5.40).
    @MainActor func testAControlDrawsOnlyWithinItsItemUnlessItsItemSaysClipChildrenFalse() throws {
        func frame(clipChildren: String?) throws -> AIMPSkinFrame {
            let clip = clipChildren.map { #"<property name="ClipChildren" value="\#($0)"/>"# } ?? ""
            let skin = try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="100,40"/></properties>
              <items><item class="LayoutContainer" name="Narrow">
                <properties><property name="Alignment" value="laLeft"/><property name="SizeMinimal" value="40,40"/><property name="SizeMaximal" value="40,40"/>\(clip)</properties>
                <controls><control class="Panel" name="Wide"><properties><property name="PlaceInfo" margins="0,0,0,0" Size="60,40"/>
                  <property name="Skin" value="Wide.Skin"/></properties></control></controls>
              </item></items>
            </item></items></layout>
            """, files: [("Wide.Skin.img", AIMPTestProject.picture(60, 40))])
            return try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 40), host: AIMPSkinHostState(),
                                                        state: AIMPSkinState()))
        }
        for clipChildren in [nil, "True"] {
            let clipped = try frame(clipChildren: clipChildren)
            XCTAssertEqual(Self.alpha(clipped.image, x: 30, y: 20), 255, "inside the item")
            XCTAssertEqual(Self.alpha(clipped.image, x: 50, y: 20), 0, "past it, ClipChildren \(clipChildren ?? "unsaid")")
        }
        XCTAssertEqual(Self.alpha(try frame(clipChildren: "False").image, x: 50, y: 20), 255, "past it, ClipChildren False")
    }

    /// A blended control and the controls it holds draw together, then go over what is under them:
    /// Telos's backdrop is a dim mask added to the window holding its picture multiplied into it.
    /// Over grey 100, a grey-64 mask (`bmAddition`) holding grey 128 multiplied in (`bmMultiply`)
    /// adds about 32; the mask added to the window, then the picture multiplied into both, left
    /// about 82.
    @MainActor func testABlendedControlComposesWithWhatItHolds() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="20,20"/><property name="Color" value="4284769380"/></properties>
          <controls><control class="Panel" name="Mask"><properties><property name="BlendingMode" value="bmAddition"/>
            <property name="PlaceInfo" margins="0,0,0,0" Size="20,20"/><property name="Skin" value="Mask.Skin"/></properties>
            <controls><control class="Panel" name="Picture"><properties><property name="BlendingMode" value="bmMultiply"/>
              <property name="PlaceInfo" margins="0,0,0,0" Size="20,20"/><property name="Skin" value="Picture.Skin"/></properties></control></controls>
          </control></controls>
        </item></items></layout>
        """, files: [("Mask.Skin.img", Self.solid(20, 20, grey: 64)), ("Picture.Skin.img", Self.solid(20, 20, grey: 128))])
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 20, height: 20), host: AIMPSkinHostState(),
                                                         state: AIMPSkinState()))
        let red = try XCTUnwrap(Self.red(frame.image, x: 10, y: 10))
        XCTAssertGreaterThan(red, 115, "the window lit by the dim picture, not darkened by it")
        XCTAssertLessThan(red, 160)
    }

    /// A form docked in the deck starts shown or hidden as `Schema.xml` says, though NullPlayer has
    /// a window of its own for it: Telos's lyrics column (`InitialVisible` False) stays closed, and
    /// its 523x340 player opens without it, as AIMP 5.40 opens it.
    func testADockedFormStartsAsItsSchemaSays() throws {
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="Alignment" value="laClient"/></properties><items>
          <item class="LayoutDockSite" name="LyrDock"><properties><property name="Alignment" value="laLeft"/><property name="SizeMinimal" value="80,80"/>
            <property name="ControlName" value="LyricsForm"/></properties></item>
          <item class="LayoutContainer" name="Deck"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="100,80"/></properties></item>
        </items></item></items></layout>
        """
        let lyrics = #"<layout><items><item name="Words"><properties><property name="Size" value="80,80"/></properties></item></items></layout>"#
        func skin(_ initialVisible: String) throws -> AIMPSkin {
            let schema = """
            <schema><forms><form name="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form>
              <form name="LyricsForm" master="AIMPMainForm"><properties><property name="InitialVisible" value="\(initialVisible)"/></properties></form></forms></schema>
            """
            return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("LyricsForm.xml", lyrics)]))
        }
        let closed = try skin("False")
        XCTAssertEqual(closed.companions.first { $0.name == "LyricsForm" }?.initiallyVisible, false)
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(closed)?.width, 100)
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(try skin("True"))?.width, 180)
    }

    /// Telos opens at AIMP 5.40's 523x340, its lyrics column closed.
    func testTelosOpensWithoutItsLyricsColumn() throws {
        let skin = try AIMPCorpusSkin.load("Telos.acs4")
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin), CGSize(width: 523, height: 340))
    }

    /// A key whose resting picture is empty still takes a click where no key is under it: FLAT
    /// DARK's "Got It!" and transport keys, drawn only while pressed, answer it in AIMP 5.40.
    @MainActor func testAKeyDrawnOnlyWhilePressedTakesAClickWithNothingUnderIt() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,40"/></properties>
          <controls><control class="Button" name="GotIt"><properties><property name="Bindings"><link Source="acPlayerPlay" TargetPin="Action"/></property>
            <property name="PlaceInfo" margins="10,10,0,0" Size="80,20"/><property name="Skin" value="GotIt.Skin"/></properties></control></controls>
        </item></items></layout>
        """, files: [("GotIt.Skin.img", Self.pressedOnly())])
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 40), host: AIMPSkinHostState(),
                                                         state: AIMPSkinState()))
        XCTAssertEqual(frame.target(at: CGPoint(x: 50, y: 20))?.name, "GotIt")
    }

    /// FLAT DARK's "Got It!" dismisses its first-use card.
    func testFlatDarksGotItTakesTheClick() throws {
        let skin = try AIMPCorpusSkin.load("FLAT DARK v2.1.2.acs4")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
        engine.loaded()
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: AIMPSkinHostState(player: .probe), state: engine.state))
        let gotIt = try XCTUnwrap(frame.targets.first { $0.name == "wnd_main_c_client_tg_01_c_02_p_02_btn01" })
        XCTAssertEqual(frame.target(at: CGPoint(x: gotIt.rect.midX, y: gotIt.rect.midY))?.name, gotIt.name)
    }

    /// A key on an AIMP action that draws nothing, even pressed, lets clicks through to the keys
    /// under it: RealPlayer 10's 192-px A-B key lies over its Play, Stop, Prev, Next, Rew and FF
    /// keys, its fourth frame the row greyed out. NullPlayer read that frame as the key's hit mask
    /// and gave it every click; AIMP 5.40 steps tracks with Next and Prev. RealPlayer 11, 12 and 15
    /// have the same key.
    func testARealPlayersTransportKeysTakeTheClickUnderItsABKey() throws {
        for name in ["RealPlayer10.acs4", "RealPlayer11.acs4", "RealPlayer12.acs4", "RealPlayer15.acs4"] {
            let skin = try AIMPCorpusSkin.load(name)
            let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
            let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size))
            for key in ["PrevBtn", "NextBtn", "StopBtn"] {
                let target = try XCTUnwrap(frame.targets.first { $0.name == key }, "\(name) \(key)")
                XCTAssertEqual(frame.target(at: CGPoint(x: target.rect.midX, y: target.rect.midY))?.name, key, "\(name) \(key)")
            }
        }
    }

    /// Where no key is under it, a press on such an A-B key moves the window, as AIMP 5.40 does in
    /// the gap between RealPlayer 11's Next and seek-back keys; Astra-205's switch, drawn the same
    /// but run by its script, still takes it (AIMP 5.40 stops).
    func testAnABKeyDrawnOnlyDisabledTakesNoClickInItsGaps() throws {
        let realPlayer = try AIMPCorpusSkin.load("RealPlayer11.acs4")
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(realPlayer, size: try XCTUnwrap(AIMPSkinRenderer.naturalSize(realPlayer))))
        XCTAssertNil(frame.target(at: CGPoint(x: 163, y: 433)))
        let astra = try AIMPCorpusSkin.load("Astra-205.acs4")
        let deck = try XCTUnwrap(AIMPSkinRenderer.frame(astra, size: try XCTUnwrap(AIMPSkinRenderer.naturalSize(astra))))
        XCTAssertEqual(deck.target(at: CGPoint(x: 157, y: 402))?.name, "B2")
    }

    /// Only the four-frame key drawn in its fourth frame alone is no key: one in runs of states,
    /// its off run blank and its lit run drawn (MMD3's shuffle and repeat lamps), keeps its click.
    @MainActor func testOnlyAFourFrameKeyDrawnOnlyDisabledTakesNoClick() throws {
        func key(_ name: String, x: Int) -> String {
            """
            <control class="Button" name="\(name)"><properties><property name="Bindings"><link Source="acPlayerRepeatPartAB" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="\(x),10,0,0" Size="30,20"/><property name="Skin" value="\(name).Skin"/></properties></control>
            """
        }
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,40"/></properties>
          <controls>\(key("AB", x: 10))\(key("Lamp", x: 60))</controls>
        </item></items></layout>
        """, files: [("AB.Skin.img", Self.frames(4, drawn: [3])), ("Lamp.Skin.img", Self.frames(8, drawn: [4, 5, 6, 7]))])
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 40), host: AIMPSkinHostState(),
                                                         state: AIMPSkinState()))
        XCTAssertNil(frame.target(at: CGPoint(x: 25, y: 20)))
        XCTAssertEqual(frame.target(at: CGPoint(x: 75, y: 20))?.name, "Lamp")
    }

    /// A key whose pressed frame is drawn keeps its last frame as its hit mask (Akai CS-F33's RESET
    /// and tray keys, Equinox's power key, on `acMainExit`), as does one on no AIMP action (Союз-110's
    /// reel keys, hit on a disc).
    func testAKeyDrawnPressedKeepsItsLastFrameAsItsMask() throws {
        for (name, key) in [("Akai CS-F33.acs4", "Btn_Reset"), ("Akai CS-F33.acs4", "Btn_Tray"), ("Equinox.acs4", "Btn_Power")] {
            let skin = try AIMPCorpusSkin.load(name)
            let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
            let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size))
            let target = try XCTUnwrap(frame.targets.first { $0.name == key }, "\(name) \(key)")
            // The mask is the picture's last frame, pixel for pixel.
            guard case .control(let control)? = skin.index.byName[key] else { return XCTFail("\(name) \(key)") }
            let picture = try XCTUnwrap(skin.image(control.picture), "\(name) \(key)")
            let last = try XCTUnwrap(AIMPAlphaMask(try XCTUnwrap(picture.untintedFrame(picture.frameCount - 1))), "\(name) \(key)")
            XCTAssertEqual(target.mask, last, "\(name) \(key)")
        }
    }

    // MARK: - Dock sites

    /// A sizable window gives back its dock site's room when the docked form is hidden, and takes it
    /// again when it shows: AIMP 5.40 sizes Bliss Compact Dark's 450x647 window to 450x247 with its
    /// docked playlist closed.
    @MainActor func testHidingADockedFormGivesBackItsRoom() throws {
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="Alignment" value="laClient"/>
          <property name="SizeMinimal" value="200,20"/></properties><items>
          <item class="LayoutContainer" name="Caption"><properties><property name="SizeMinimal" value="0,80"/></properties></item>
          <item class="LayoutDockSite" name="Site"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="200,100"/>
            <property name="ControlName" value="PlaylistFrame"/></properties></item>
        </items></item></items></layout>
        """
        let schema = """
        <schema><forms><form name="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form>
          <form name="PlaylistFrame" master="AIMPMainForm"/></forms></schema>
        """
        let playlist = #"<form name="PlaylistFrame"><control name="List" class="Playlist" link="Playlist"/></form>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema),
                                                                       ("PlaylistFrame.xml", playlist)]))
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 200, height: 180))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 200, height: 180))
        runtime.setVisible("PlaylistFrame", false)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 200, height: 80), "the site's 100 px given back")
        runtime.setVisible("PlaylistFrame", true)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 200, height: 180), "and taken again")
    }

    // MARK: - A window with nothing left to take its height

    /// AIMP 5.40 sizes RealPlayer 10's window to 700x118, its caption over its transport bar, when
    /// its playlist key hides `LCon`; NullPlayer kept the height, a see-through hole above the bar.
    /// RealPlayer 11, 12 and 15 the same: 686x114, 664x93 and 700x102.
    func testRealPlayersCollapseWithTheirPlaylistsHidden() throws {
        for (name, height) in [("RealPlayer10.acs4", 118.0), ("RealPlayer11.acs4", 114), ("RealPlayer12.acs4", 93), ("RealPlayer15.acs4", 102)] {
            let skin = try AIMPCorpusSkin.load(name)
            XCTAssertNil(AIMPSkinRenderer.collapsedHeight(skin, state: AIMPSkinState()), name)
            var hidden = AIMPSkinState()
            hidden.script["LCon"].visible = false
            XCTAssertEqual(AIMPSkinRenderer.collapsedHeight(skin, state: hidden), height, name)
            // Its cover and equalizer column hidden as well, the same.
            hidden.script["Container4"].visible = false
            XCTAssertEqual(AIMPSkinRenderer.collapsedHeight(skin, state: hidden), height, name)
            var cover = AIMPSkinState()
            cover.script["Container4"].visible = false
            XCTAssertNil(AIMPSkinRenderer.collapsedHeight(skin, state: cover), "\(name): the playlist still takes the height")
        }
    }

    /// AIMP 5.40 sizes EuphoriaLux2's deck by height while its playlist is docked in it (380x406,
    /// dragged to 466), and holds it at 380x195, taking no height drag, once its playlist key hides it.
    func testEuphoriaLuxIsHeldWithItsPlaylistHidden() throws {
        let skin = try AIMPCorpusSkin.load("EuphoriaLux2.acs4")
        XCTAssertNil(AIMPSkinRenderer.collapsedHeight(skin, state: AIMPSkinState()))
        var hidden = AIMPSkinState()
        hidden.script["PlaylistFrame"].visible = false
        XCTAssertEqual(AIMPSkinRenderer.collapsedHeight(skin, state: hidden), 195)
    }

    /// Windows `Schema.xml` opens beside the deck, at the heights AIMP 5.40 opens them: as tall as the
    /// deck less the placement's margins (MMD3 Rainbow's colour themes, Kantaris-Teyp's speakers,
    /// CD-BOX's playlist, vinyl's instruments, bbm-aio's playlist control), or at their own height for
    /// a client capped by `SizeMaximal` (Kvadro's options, Sambakati's equalizer) and for an AIMP 3.0
    /// skin's equalizer (Siveria, Sprout, slim).
    func testWindowsBesideTheDeckOpenAsAIMPOpensThem() throws {
        let table: [(name: String, form: String, height: CGFloat)] = [
            ("MMD3_Rainbow.acs3", "ColorThemesFrame", 194), ("Kantaris-Teyp.acs5", "Hop_Left", 423),
            ("CD-BOX v1.0 [H].acs4", "PlaylistFrame", 503), ("vinyl.acs4", "instruments_window", 542),
            ("bbm-aio.acs3", "PlaylistControl", 522), ("Kvadro Light.acs3", "Options", 175),
            ("Sambakati.acs3", "EqualizerFrame", 231), ("Siveria.acs3", "EqualizerFrame", 176),
            ("Sprout black.acs3", "EqualizerFrame", 120), ("slim.acs3", "EqualizerFrame", 101),
        ]
        // Every skin loads before any is checked: one not installed skips the whole test, not the rest.
        let skins = try table.map { try AIMPCorpusSkin.load($0.name) }
        for (entry, skin) in zip(table, skins) {
            XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin, form: entry.form)?.height, entry.height, "\(entry.name) \(entry.form)")
        }
    }

    /// An AIMP 3.0 layout that locks only its width (`<layout AllowResizeByWidth="0">`) sizes by
    /// height alone: AIMP 5.40 grows Millenium AIO v1.0 from its bottom edge, not its right.
    func testAnAIMP3LayoutLockingItsWidthSizesByHeightAlone() throws {
        let sizing = try XCTUnwrap(AIMPCorpusSkin.load("Millenium AIO v1.0.acs3").index.sizing[""])
        XCTAssertTrue(sizing.locksWidth)
        XCTAssertFalse(sizing.locksHeight)
    }

    /// A window the user sizes, its client hidden, is held to the height of what is left and takes
    /// no height drag; shown again, it goes back to the height the user gave it (AIMP 5.40: 700x630
    /// → 700x118 → 700x630). Its width stays the user's, and the size kept for the next load is the
    /// user's, not the held one.
    @MainActor func testHidingTheOnlyClientHoldsTheWindowToWhatIsLeft() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items>
          <item class="LayoutContainer" name="Caption"><properties><property name="SizeMinimal" value="200,30"/></properties></item>
          <item class="LayoutItem" name=""><properties><property name="Alignment" value="laClient"/></properties><items>
            <item class="LayoutContainer" name="Panel"><properties><property name="Alignment" value="laBottom"/><property name="SizeMinimal" value="200,50"/></properties></item>
            <item class="LayoutContainer" name="Body"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="200,100"/></properties></item>
          </items></item>
        </items></layout>
        """, schema: #"<forms><form name="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms>"#)
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 200, height: 180))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        view.sizing.canvas = CGSize(width: 260, height: 300)
        let bounds = CGRect(x: 0, y: 0, width: 260, height: 300)
        XCTAssertEqual(view.sizing.edges(at: CGPoint(x: 100, y: 299), visible: bounds, in: bounds, scale: 1)?.bottom, true)

        runtime.setVisible("Body", false)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 260, height: 80), "the caption over the panel")
        XCTAssertFalse(view.sizing.sizesHeight)
        let held = CGRect(x: 0, y: 0, width: 260, height: 80)
        XCTAssertNil(view.sizing.edges(at: CGPoint(x: 100, y: 79), visible: held, in: held, scale: 1), "no height drag")
        XCTAssertEqual(view.sizing.edges(at: CGPoint(x: 259, y: 40), visible: held, in: held, scale: 1)?.right, true, "the width still sizes")
        XCTAssertEqual(view.sizing.clamped(CGSize(width: 260, height: 500)).height, 80)
        XCTAssertEqual(view.sizing.kept(view.sizing.canvas), CGSize(width: 260, height: 300))

        runtime.setVisible("Body", true)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 260, height: 300), "the user's height back")
        XCTAssertTrue(view.sizing.sizesHeight)
        XCTAssertEqual(view.sizing.kept(view.sizing.canvas), view.sizing.canvas)
    }

    /// A frame that lands out of date (the skin's scripts moved its layout while it drew) but was
    /// drawn at the window's size now takes its crop: kept at the crop of the size before, the
    /// shorter frame was stretched over the taller window for a frame or two (Analogue's page turn).
    /// One drawn at a size since replaced does not take its crop.
    @MainActor func testALateFrameAtTheWindowsSizeTakesItsCrop() throws {
        let skin = try Self.heldSkin()
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 260, height: 300))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        view.sizing.canvas = CGSize(width: 260, height: 300)
        view.invalidateContent()
        view.renderNow()
        XCTAssertEqual(view.displaySize, CGSize(width: 260, height: 300))

        func lateFrame(at size: CGSize) throws -> AIMPSkinFrameScheduler.RenderOutput {
            let input = AIMPSkinFrameScheduler.RenderInput(skin: skin, size: size, form: nil, host: runtime.host(drawnBy: view, clock: 0),
                                                           state: runtime.state, interaction: view.interaction, measures: true,
                                                           generation: view.generation)
            let output = AIMPSkinFrameScheduler.draw(input)
            XCTAssertTrue(output.measured)
            view.invalidateContent()
            return output
        }
        // Held: the window has its short size before any frame of it shows.
        view.sizing.canvas = CGSize(width: 260, height: 80)
        view.show(try lateFrame(at: CGSize(width: 260, height: 80)), clock: 0)
        XCTAssertEqual(view.displaySize, CGSize(width: 260, height: 80), "drawn at the window's size: its crop")
        let shown = view.drawnFrame?.image
        view.show(try lateFrame(at: CGSize(width: 260, height: 300)), clock: 0)
        XCTAssertEqual(view.displaySize, CGSize(width: 260, height: 80), "drawn at a size since replaced: not")
        XCTAssertTrue(view.drawnFrame?.image === shown, "nor shown: its top 80 rows are another layout")
    }

    /// A client whose own `Visibility` binding decides it is not hidden by its `AutoHide` threshold:
    /// AIMP 5.40 shows A4 Negative's compact player under 800 px (460, 751, 830 measured), where
    /// NullPlayer left the deck's player blank. The full player still takes over from 1000.
    func testA4NegativesCompactPlayerShowsBelowItsThreshold() throws {
        let skin = try AIMPCorpusSkin.load("A4 Negative.acs4")
        // Drawn twice, as the window draws: bindings read what `AutoHide` hid from the next frame on.
        func frame(_ width: CGFloat) throws -> AIMPSkinFrame {
            let size = CGSize(width: width, height: 670)
            let first = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: AIMPSkinHostState(), state: AIMPSkinState()))
            var state = AIMPSkinState()
            state.script.autoHidden = first.autoHidden
            return try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: AIMPSkinHostState(), state: state))
        }
        for width in [460.0, 751, 830] {
            let shown = try frame(width)
            XCTAssertFalse(shown.autoHidden.contains("liPlaybackControl"), "\(width)")
            XCTAssertNotNil(shown.namedRects["liPlaybackControl"], "\(width): laid out")
            XCTAssertNil(shown.namedRects["liPlaybackControlFull"], "\(width)")
        }
        let wide = try frame(1100)
        XCTAssertNil(wide.namedRects["liPlaybackControl"], "the full player takes over from 1000")
        XCTAssertNotNil(wide.namedRects["liPlaybackControlFull"])
    }

    /// A window settled at a size, and a view showing a skin the user sizes, drawn there.
    @MainActor private static func settledView(at size: CGSize) throws -> (AIMPSkinMainView, AIMPSkinRuntime) {
        let view = AIMPSkinMainView(frame: CGRect(origin: .zero, size: size))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try heldSkin(), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        view.sizing.canvas = size
        view.invalidateContent()
        view.renderNow()
        XCTAssertEqual(view.settledCanvas, size)
        return (view, runtime)
    }

    /// A measured frame drawn at `size` for `view`, landing after the content moved on.
    @MainActor private static func lateFrame(at size: CGSize, for view: AIMPSkinMainView, _ runtime: AIMPSkinRuntime,
                                             revealed: Bool = true) -> AIMPSkinFrameScheduler.RenderOutput {
        let output = AIMPSkinFrameScheduler.draw(.init(skin: runtime.skin, size: size, form: nil, host: runtime.host(drawnBy: view, clock: 0),
                                                       state: runtime.state, interaction: view.interaction, measures: true,
                                                       presentation: revealed ? .settle : .dragStep, generation: view.generation))
        view.invalidateContent()
        return output
    }

    /// Outside a drag, a frame that lands out of date at a size other than the window's, bigger or
    /// smaller, is dropped whole: shown, it was cropped to the window's size (growing: its right and
    /// bottom cut off) or scaled up over it (shrinking: stretched).
    @MainActor func testAFrameAtAnotherSizeThanTheWindowsIsDropped() throws {
        let (view, runtime) = try Self.settledView(at: CGSize(width: 260, height: 300))
        let shown = view.drawnFrame?.image, rects = view.hoverRects
        for size in [CGSize(width: 320, height: 360), CGSize(width: 220, height: 200)] {
            view.show(Self.lateFrame(at: size, for: view, runtime), clock: 0)
            XCTAssertTrue(view.drawnFrame?.image === shown, "\(size): not shown")
            XCTAssertEqual(view.hoverRects, rects, "\(size): its feedback not taken")
            XCTAssertEqual(view.displaySize, CGSize(width: 260, height: 300))
            XCTAssertEqual(view.settledCanvas, CGSize(width: 260, height: 300))
        }
    }

    /// A sizing drag's step is drawn in place: the window takes the pointer's size before the next
    /// event, and a frame still on its way from before, of a size the pointer has left, is dropped as
    /// it lands, during the drag and after the release.
    @MainActor func testADragsStepsShowAtThePointersSizeAndStragglersAreDropped() throws {
        let (view, runtime) = try Self.settledView(at: CGSize(width: 260, height: 300))
        view.scheduler.timing = .window
        view.sizing.drag = (.zero, view.sizing.canvas, true, true)
        let straggler = Self.lateFrame(at: CGSize(width: 280, height: 320), for: view, runtime, revealed: false)
        view.sizing.canvas = CGSize(width: 300, height: 340)
        view.invalidateContent()
        view.renderNow(inPlace: true)
        XCTAssertEqual(view.displaySize, CGSize(width: 300, height: 340), "the pointer's size, drawn before returning")
        let step = view.drawnFrame?.image
        view.show(straggler, clock: 0)
        XCTAssertEqual(view.displaySize, CGSize(width: 300, height: 340), "a straggler does not pull it back")
        XCTAssertTrue(view.drawnFrame?.image === step)

        let late = Self.lateFrame(at: CGSize(width: 290, height: 330), for: view, runtime, revealed: false)
        view.scheduler.timing = .probe(clock: nil)
        view.endResize()
        XCTAssertNil(view.sizing.drag)
        XCTAssertEqual(view.displaySize, CGSize(width: 300, height: 340), "the release's frame")
        let final = view.drawnFrame?.image
        view.show(late, clock: 0)
        XCTAssertEqual(view.displaySize, CGSize(width: 300, height: 340))
        XCTAssertTrue(view.drawnFrame?.image === final)
    }

    /// A caption over a client, sizable, for the hold tests: `Body` is its client, `Panel` a bar.
    @MainActor private static func heldSkin() throws -> AIMPSkin {
        try AIMPScriptFixtures.skin(form: """
        <layout><items>
          <item class="LayoutContainer" name="Caption"><properties><property name="SizeMinimal" value="200,30"/></properties></item>
          <item class="LayoutItem" name=""><properties><property name="Alignment" value="laClient"/></properties><items>
            <item class="LayoutContainer" name="Panel"><properties><property name="Alignment" value="laBottom"/><property name="SizeMinimal" value="200,50"/></properties></item>
            <item class="LayoutContainer" name="Body"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="200,100"/></properties></item>
          </items></item>
        </items></layout>
        """, schema: #"<forms><form name="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms>"#)
    }

    /// An item shown or hidden outside a window the user sizes (another window's, or one a script
    /// blinks elsewhere) is not measured there: each measure holds the window's frames.
    @MainActor func testAShowOutsideASizableFormIsNotMeasured() throws {
        let skin = try Self.heldSkin()
        var sizing = AIMPSkinSizing()
        sizing.load(skin, form: nil)
        var state = AIMPSkinState()
        XCTAssertNotNil(sizing.refit(skin, form: nil, state: state, pages: false, shown: true), "the first is measured")
        XCTAssertNil(sizing.refit(skin, form: nil, state: state, pages: false, shown: true), "nothing of its own moved")
        state.script["Elsewhere"].visible = false
        XCTAssertNil(sizing.refit(skin, form: nil, state: state, pages: false, shown: true), "another window's item")
        state.script["Panel"].visible = false
        XCTAssertNotNil(sizing.refit(skin, form: nil, state: state, pages: false, shown: true), "its own bar")
        XCTAssertNotNil(sizing.refit(skin, form: nil, state: state, pages: true, shown: false), "a page turn always is")
    }

    /// Held, maximized, and let go while maximized: restored, the window goes back to the user's
    /// height, not to the held one it was maximized from.
    @MainActor func testAHoldLetGoWhileMaximizedRestoresTheUsersHeight() throws {
        var sizing = AIMPSkinSizing()
        sizing.load(try Self.heldSkin(), form: nil)
        sizing.canvas = CGSize(width: 260, height: 300)
        XCTAssertTrue(sizing.apply(.collapse(80)))
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        _ = sizing.toggleMaximized(screen: screen, scale: 1, from: .zero)
        XCTAssertEqual(sizing.canvas, CGSize(width: 1000, height: 80), "maximized, still held")
        XCTAssertEqual(sizing.kept(sizing.unmaximized ?? sizing.canvas), CGSize(width: 260, height: 300))
        XCTAssertTrue(sizing.apply(.collapse(nil)))
        XCTAssertEqual(sizing.canvas, CGSize(width: 1000, height: 800), "let go while maximized, it fills the screen")
        _ = sizing.toggleMaximized(screen: screen, scale: 1, from: .zero)
        XCTAssertEqual(sizing.canvas, CGSize(width: 260, height: 300))
    }

    /// Maximized, then held, then restored: the window keeps its hold, and the height kept and
    /// given back when it is let go is the one it had before it was maximized, not the screen's.
    @MainActor func testAWindowMaximizedThenHeldGoesBackToItsOwnHeight() throws {
        var sizing = AIMPSkinSizing()
        sizing.load(try Self.heldSkin(), form: nil)
        sizing.canvas = CGSize(width: 260, height: 300)
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        _ = sizing.toggleMaximized(screen: screen, scale: 1, from: .zero)
        XCTAssertTrue(sizing.apply(.collapse(80)))
        XCTAssertEqual(sizing.canvas, CGSize(width: 1000, height: 80))
        _ = sizing.toggleMaximized(screen: screen, scale: 1, from: .zero)
        XCTAssertEqual(sizing.canvas, CGSize(width: 260, height: 80), "restored, still held")
        XCTAssertEqual(sizing.kept(sizing.canvas), CGSize(width: 260, height: 300), "kept: its own height")
        XCTAssertTrue(sizing.apply(.collapse(nil)))
        XCTAssertEqual(sizing.canvas, CGSize(width: 260, height: 300))
    }

    /// A hold let go while the user drags the right edge: the drag keeps the height given back, not
    /// the held one it started at (which the next load would have kept).
    @MainActor func testAHoldLetGoMidDragKeepsTheHeightGivenBack() throws {
        var sizing = AIMPSkinSizing()
        sizing.load(try Self.heldSkin(), form: nil)
        sizing.canvas = CGSize(width: 260, height: 300)
        XCTAssertTrue(sizing.apply(.collapse(80)))
        sizing.drag = (NSPoint(x: 259, y: 40), sizing.canvas, true, false)
        XCTAssertTrue(sizing.apply(.collapse(nil)))
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 299, y: 40), scale: 1), CGSize(width: 300, height: 300))
    }

    /// A hold that starts in a page turn hiding a panel goes back to the height the turn left, as the
    /// window would without the hold; one let go in a turn showing a panel adds the panel's height.
    @MainActor func testAHoldStartedOrLetGoInATurnFollowsTheTurn() throws {
        var sizing = AIMPSkinSizing()
        sizing.load(try Self.heldSkin(), form: nil)
        sizing.canvas = CGSize(width: 260, height: 300)
        // A 30-px panel hidden as the hold starts (least 180 → 150).
        XCTAssertTrue(sizing.apply(.pages(natural: CGSize(width: 200, height: 150), shownWidth: 0, startWidth: nil, fixedWidth: nil, collapsed: 80)))
        XCTAssertEqual(sizing.canvas.height, 80)
        XCTAssertTrue(sizing.apply(.collapse(nil)))
        XCTAssertEqual(sizing.canvas.height, 270, "300 less the panel")
        // Held again, then let go as the panel shows (least 150 → 180).
        XCTAssertTrue(sizing.apply(.collapse(80)))
        XCTAssertTrue(sizing.apply(.pages(natural: CGSize(width: 200, height: 180), shownWidth: 0, startWidth: nil, fixedWidth: nil, collapsed: nil)))
        XCTAssertEqual(sizing.canvas.height, 300, "270 and the panel")
    }

    /// A page turn while held that grows the form's least height (a panel shown down the window,
    /// Kantaris-Teyp's) grows the height it goes back to as well; one that also lets the hold go
    /// (Bliss Compact Dark's docked playlist, `testHidingADockedFormGivesBackItsRoom`) does not.
    @MainActor func testATurnWhileHeldGrowsTheHeightToGoBackTo() throws {
        var sizing = AIMPSkinSizing()
        sizing.load(try Self.heldSkin(), form: nil)
        sizing.canvas = CGSize(width: 260, height: 300)
        XCTAssertTrue(sizing.apply(.collapse(80)))
        XCTAssertTrue(sizing.apply(.pages(natural: CGSize(width: 200, height: 230), shownWidth: 0, startWidth: nil, fixedWidth: nil, collapsed: 80)))
        XCTAssertEqual(sizing.canvas.height, 80, "still held")
        XCTAssertTrue(sizing.apply(.collapse(nil)))
        XCTAssertEqual(sizing.canvas, CGSize(width: 260, height: 350), "300 and the 50-px panel")
    }

    /// A hold that lands while the user drags the right edge holds the drag too.
    @MainActor func testAHoldLandingMidDragHoldsTheDrag() throws {
        var sizing = AIMPSkinSizing()
        sizing.load(try Self.heldSkin(), form: nil)
        sizing.canvas = CGSize(width: 260, height: 300)
        sizing.drag = (NSPoint(x: 259, y: 150), sizing.canvas, true, false)
        XCTAssertTrue(sizing.apply(.collapse(80)))
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 299, y: 150), scale: 1), CGSize(width: 300, height: 80))
    }

    /// RealPlayer 10's PLAYLIST key, clicked in its window: the window goes to 700x118 and back.
    @MainActor func testRealPlayer10sPlaylistKeyShrinksItsWindow() throws {
        let skin = try AIMPCorpusSkin.load("RealPlayer10.acs4")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let view = AIMPSkinMainView(frame: CGRect(origin: .zero, size: size))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        runtime.start()
        let start = view.sizing.canvas
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: start, host: AIMPSkinHostState(player: .probe), state: runtime.state))
        let key = try XCTUnwrap(frame.targets.first { $0.name == "Button37" })
        view.activate(key, at: .zero)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: start.width, height: 118))
        view.activate(key, at: .zero)
        XCTAssertEqual(view.sizing.canvas, start)
    }

    /// A4's playlist key hides its docked playlist: the deck keeps its width and gives back the
    /// playlist's height (AIMP 5.40: 428x516 → 428x234), and each of its skin-settings layouts
    /// (`Theme_Style`) widens it to what that layout needs. NullPlayer took its pages' 69-px width
    /// as the least, held the deck to 276x212, the key cut off, and no layout widened it again.
    @MainActor func testA4sPlaylistKeyAndLayoutsKeepTheDeckWideEnough() throws {
        let skin = try AIMPCorpusSkin.load("A4.acs5")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let view = AIMPSkinMainView(frame: CGRect(origin: .zero, size: size))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        runtime.start()
        let start = view.sizing.canvas
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: start, host: AIMPSkinHostState(player: .probe), state: runtime.state))
        let key = try XCTUnwrap(frame.targets.first { $0.name == "ButtonPlaylistHide2" })
        view.activate(key, at: .zero)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: start.width, height: 234))
        view.activate(key, at: .zero)
        XCTAssertEqual(view.sizing.canvas, start)
        for style in [1, 2, 3] {
            runtime.setCounter("Theme_Style", to: style)
            let least = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin, state: runtime.state))
            XCTAssertGreaterThanOrEqual(view.sizing.canvas.width, least.width, "layout \(style)")
        }
    }

    /// A part `AutoHide` hides when the window is small takes no room in its least size, and a part
    /// bound to show while it is hidden takes its room only when the least size is below its
    /// threshold. AIMP 5.40: A4 (full player hidden below 762 px, its compact one shown) opens at
    /// 428x516, where NullPlayer held it to 788; Bliss Dark SMod (caption switcher hidden below
    /// 908) and Green meadow drag no smaller than 920x565 and 911x555, each 1 px of it the splitter
    /// between their split view's library and playlist. Without it Bliss's caption was 907 wide, its
    /// switcher hidden, and its first re-measure switched it to the 42-px taller classic caption.
    func testAnAutoHidePartAndASplitterSetTheLeastSize() throws {
        for (name, size) in [("Bliss Dark SMod.acs4", CGSize(width: 920, height: 565)),
                             ("Green meadow v1.0.5.acs4", CGSize(width: 911, height: 555))] {
            XCTAssertEqual(AIMPSkinRenderer.naturalSize(try AIMPCorpusSkin.load(name)), size, name)
        }
    }

    /// A4's least size is AIMP's 428x516. NullPlayer holds it 2 px shorter (514), an open AIMP sizing
    /// defect: the expected failure turns into a failure once that is fixed, so the test is updated then.
    func testA4AutoHidePartSetsTheLeastSizeToAIMPsHeight() throws {
        let a4 = try AIMPCorpusSkin.load("A4.acs5")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(a4))
        // The size NullPlayer holds now, outside the expected failure: a regression to any other size fails here.
        XCTAssertEqual(size.width, 428, "width")
        XCTAssertEqual(size.height, 514, "height NullPlayer holds")
        XCTExpectFailure("A4 opens 2 px shorter than AIMP's 428x516 (open AIMP sizing defect)") {
            XCTAssertEqual(size, CGSize(width: 428, height: 516))
        }
    }

    /// A client with an `AutoHideParentSizeThreshold` in a vertical (`ldVertical`) parent is judged by
    /// the parent's height, as `autoHides` judges it when it lays the parent out: a 100x400 window keeps
    /// it shown at threshold 200, a 400x100 one hides it.
    @MainActor func testAVerticalClientsAutoHideIsJudgedByTheHeight() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="LayoutDirection" value="ldVertical"/><property name="Texture" value="Main"/></properties>
          <items>
            <item class="LayoutContainer" name="Side"><properties><property name="Alignment" value="laClient"/>
              <property name="AutoHide" value="True"/><property name="AutoHideParentSizeThreshold" value="200"/>
              <property name="Texture" value="Side"/></properties></item>
          </items>
        </item></items></layout>
        """, files: [("Main.img", AIMPTestProject.picture(100, 100)), ("Side.img", AIMPTestProject.picture(100, 100))])
        guard case .item(let side)? = skin.index.byName["Side"] else { return XCTFail("no Side item") }
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        XCTAssertFalse(AIMPSkinLayout(flow: flow, leastWindow: CGSize(width: 100, height: 400)).hiddenAtLeastWindow(side),
                       "400 px tall: no threshold")
        XCTAssertTrue(AIMPSkinLayout(flow: flow, leastWindow: CGSize(width: 400, height: 100)).hiddenAtLeastWindow(side),
                      "100 px tall: hidden")
    }

    /// A form with nothing to take its height as it starts is not held: a stack of bars down from
    /// the top, a bar hidden.
    @MainActor func testAFormWithNoClientAtItsStartIsNotHeld() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items>
          <item class="LayoutContainer" name="Top"><properties><property name="SizeMinimal" value="200,30"/></properties></item>
          <item class="LayoutContainer" name="Bar"><properties><property name="Alignment" value="laBottom"/><property name="SizeMinimal" value="200,50"/></properties></item>
        </items></layout>
        """)
        var hidden = AIMPSkinState()
        hidden.script["Bar"].visible = false
        XCTAssertNil(AIMPSkinRenderer.collapsedHeight(skin, state: hidden))
    }

    /// A client shown with a part its `AutoHide` hid still takes the height: nothing is held (held,
    /// the window would keep the part hidden). Arc's equalizer page, its client `Eq2` bound to its
    /// `AutoHide` part `Eq3`'s `Visibility`. A client a script hid is held, as before.
    @MainActor func testAClientHiddenWithAnAutoHidePartTakesTheHeight() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items>
          <item class="LayoutContainer" name="Caption"><properties><property name="SizeMinimal" value="200,80"/></properties><items>
            <item class="LayoutContainer" name="Extra"><properties><property name="Alignment" value="laRight"/><property name="SizeMinimal" value="40,30"/>
              <property name="AutoHide" value="True"/><property name="AutoHideParentSizeThreshold" value="475"/></properties></item>
          </items></item>
          <item class="LayoutContainer" name="Body"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="160,100"/>
            <property name="Bindings"><link Source="Extra" SourcePin="Visibility" TargetPin="Visibility"/></property></properties></item>
        </items></layout>
        """, schema: #"<forms><form name="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms>"#)
        var autoHidden = AIMPSkinState()
        autoHidden.script.autoHidden = ["Extra"]
        XCTAssertNil(AIMPSkinRenderer.collapsedHeight(skin, state: autoHidden))
        var hidden = AIMPSkinState()
        hidden.script["Body"].visible = false
        XCTAssertEqual(AIMPSkinRenderer.collapsedHeight(skin, state: hidden), 80)
    }

    /// A client shown because a part's `AutoHide` hid it (bound to `NOT` its `Visibility`) takes the
    /// height: a key hiding the form's other client holds nothing while it shows.
    @MainActor func testAClientShownByAnAutoHidePartTakesTheHeight() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items>
          <item class="LayoutContainer" name="Caption"><properties><property name="SizeMinimal" value="200,80"/></properties><items>
            <item class="LayoutContainer" name="Extra"><properties><property name="Alignment" value="laRight"/><property name="SizeMinimal" value="40,30"/>
              <property name="AutoHide" value="True"/><property name="AutoHideParentSizeThreshold" value="475"/></properties></item>
          </items></item>
          <item class="LayoutContainer" name="MainClient"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="160,100"/></properties></item>
          <item class="LayoutContainer" name="Body"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="160,100"/>
            <property name="Bindings"><link Expression=" NOT Value" Source="Extra" SourcePin="Visibility" TargetPin="Visibility"/></property></properties></item>
        </items></layout>
        """, schema: #"<forms><form name="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms>"#)
        var state = AIMPSkinState()
        state.script["MainClient"].visible = false
        XCTAssertEqual(AIMPSkinRenderer.collapsedHeight(skin, state: state), 80, "Extra shown: Body hidden, nothing takes the height")
        state.script.autoHidden = ["Extra"]
        XCTAssertNil(AIMPSkinRenderer.collapsedHeight(skin, state: state), "Extra hidden by its AutoHide: Body takes the height")
    }

    /// Arc and G.O.A.T. relaunched on their equalizer page (`CenterGroup`, kept by `AIMPSkinStore`)
    /// open at full height, as AIMP 5.40 opens them (790x480, 630x496; #1130): its `Eq3`, hidden by
    /// its `AutoHide` after the first frame, held both at 75 px.
    @MainActor func testAnEqualizerPageRestoredAtLaunchOpensAtFullHeight() throws {
        for (name, size) in [("Arc_1.3.acs4", CGSize(width: 790, height: 480)), ("G.O.A.T..acs4", CGSize(width: 630, height: 496))] {
            let skin = try AIMPCorpusSkin.load(name)
            let records = AIMPSkinStore(defaults: scopedDefaults()).skin(name)
            records.setPages(["CenterGroup": "Equalizer"])
            let view = AIMPSkinMainView(frame: CGRect(origin: .zero, size: try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))))
            view.scheduler.timing = .probe(clock: nil)
            let runtime = AIMPSkinRuntime(skin: skin, player: .probe, records: records)
            runtime.scripts.timing = .inline
            view.runtime = runtime
            runtime.start()
            XCTAssertEqual(runtime.flow.activePage("CenterGroup"), 2, name)
            XCTAssertEqual(view.sizing.canvas, size, name)
            runtime.stop()
        }
    }

    /// A side panel left beside a hidden client still takes the height: nothing is held.
    @MainActor func testASidePanelLeftTakesTheHeight() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items>
          <item class="LayoutContainer" name="Side"><properties><property name="Alignment" value="laLeft"/><property name="SizeMinimal" value="60,100"/></properties></item>
          <item class="LayoutContainer" name="Body"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="100,100"/></properties></item>
        </items></layout>
        """)
        var hidden = AIMPSkinState()
        hidden.script["Body"].visible = false
        XCTAssertNil(AIMPSkinRenderer.collapsedHeight(skin, state: hidden))
    }

    // MARK: - Helpers

    /// A `width`×`height` `ACLIMG32` picture, opaque, every channel `grey`.
    private static func solid(_ width: Int, _ height: Int, grey: UInt8) -> Data {
        var pixels = Data(count: width * height * 4)
        for i in 0..<(width * height) { pixels[i * 4] = grey; pixels[i * 4 + 1] = grey; pixels[i * 4 + 2] = grey; pixels[i * 4 + 3] = 255 }
        return AIMPTestProject.aclImage(width: width, height: height, pixels: pixels)
    }

    /// `count` opaque-or-clear 1x1 frames side by side, `drawn` the opaque ones.
    private static func frames(_ count: Int, drawn: Set<Int>) -> Data {
        var pixels = Data(count: 4 * count)
        for i in drawn { pixels[4 * i + 1] = 119; pixels[4 * i + 2] = 255; pixels[4 * i + 3] = 255 }
        var data = Data("ACLIMG32".utf8) + Data(count: 8)
        data += Data("bits".utf8) + AIMPTestProject.u32(12 + pixels.count)
        data += AIMPTestProject.u32(0) + AIMPTestProject.u32(count) + AIMPTestProject.u32(1) + pixels
        data += Data("layt".utf8) + AIMPTestProject.u32(5) + Data([0]) + AIMPTestProject.u32(count)
        return data
    }

    /// FLAT DARK's translucent key: four 1x1 frames side by side, only the pressed one (the third) drawn.
    private static func pressedOnly() -> Data {
        var pixels = Data(count: 16)
        pixels[8 + 1] = 119; pixels[8 + 2] = 255; pixels[8 + 3] = 128
        var data = Data("ACLIMG32".utf8) + Data(count: 8)
        data += Data("bits".utf8) + AIMPTestProject.u32(12 + pixels.count)
        data += AIMPTestProject.u32(0) + AIMPTestProject.u32(4) + AIMPTestProject.u32(1) + pixels
        data += Data("layt".utf8) + AIMPTestProject.u32(5) + Data([0]) + AIMPTestProject.u32(4)
        return data
    }

    // MARK: - A hit mask is never drawn

    /// K-2's ПОИСК knob: two keys, one picture a state and a hit mask each (a white half-disc).
    /// Under the pointer AIMP 5.40 draws the knob as at rest; the mask showed as its hot frame.
    func testAKeysHitMaskIsNotItsHotFrame() throws {
        let skin = try AIMPCorpusSkin.load("K-2 v1.15.acs5")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let rest = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size))
        let knob = CGPoint(x: 300, y: 1110)
        let key = try XCTUnwrap(rest.target(at: knob)?.control)
        let hovered = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, interaction: AIMPSkinInteraction(hovered: key)))
        for x in stride(from: 250, through: 390, by: 20) {
            XCTAssertEqual(AIMPTestProject.pixel(hovered.image, x: x, y: 1110), AIMPTestProject.pixel(rest.image, x: x, y: 1110), "x \(x)")
        }
    }

    /// Electronica-302's ГРОМКОСТЬ knob: its mute key's mask, a black fan, showed under the pointer.
    func testAKnobsMuteKeyMaskIsNotItsHotFrame() throws {
        let skin = try AIMPCorpusSkin.load("Electronica-302 v2.22.acs5")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let rest = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size))
        let key = try XCTUnwrap(rest.targets.last { $0.name == "MuteBtn" }?.control)
        let hovered = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, interaction: AIMPSkinInteraction(hovered: key)))
        for x in stride(from: 85, through: 160, by: 15) {
            XCTAssertEqual(AIMPTestProject.pixel(hovered.image, x: x, y: 575), AIMPTestProject.pixel(rest.image, x: x, y: 575), "x \(x)")
        }
    }

    private static func alpha(_ image: CGImage, x: Int, y: Int) -> UInt8? { AIMPTestProject.pixel(image, x: x, y: y)?[3] }
    private static func red(_ image: CGImage, x: Int, y: Int) -> UInt8? { AIMPTestProject.pixel(image, x: x, y: y)?[0] }
}
