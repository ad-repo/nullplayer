import XCTest
import ZIPFoundation
@testable import NullPlayer

/// B114 — a `desktopalpha="0"` layout has no per-pixel alpha, so what the skin paints is opaque and
/// what it does not paint is not there at all.
///
/// Reported 2026-09-04 on WMP11-BlueVU as *"missing backgrounds on the timer and track display"*.
/// The display is not missing a background — it never had one. The three bitmaps that cover that
/// area (`glass_bg_left_left.png`, `glass_bg_left_right.png`, `glass_bg_right.png`) are **alpha 0 in
/// every pixel**, deliberately, and `Glass.Left` paints a translucent sheen over them. With nothing
/// behind it the sheen composited over the window's own light backing; in Winamp it composites over
/// black, because `<layout id="normal" desktopalpha="0">` means no per-pixel alpha. Over the whole
/// reported area **9829 of 9831** changed pixels were *partially* transparent and only 2 were empty,
/// which is what makes this a composite against the wrong ground rather than a missing bitmap.
///
/// **It is a shape, not a fill.** The first fix filled the layout's rect black and let the
/// `sysregion` cut carve it, and it blacked out the gap between EPS High-End's speaker feet. That
/// skin declares its two speakers from the *same* artwork (`background="speaker"`) with
/// `desktopalpha="0"` on the left and `desktopalpha="1"` on the right — an author slip that is also
/// the control experiment, because the two are meant to look identical and do in Winamp. They can
/// only be identical if a pixel the skin left empty stays **outside the window** rather than going
/// black. So the rule is Win32's region: non-zero alpha is inside and opaque, alpha 0 is outside.
final class WinampModernB114Tests: XCTestCase {

    // MARK: - The report

    /// The defect in one assertion, and the reported shape is a *translucent* pixel rather than an
    /// empty one: WMP11-BlueVU's sheen over its deliberately empty spacers. It has to land on black
    /// and end up opaque, not on whatever is behind the window.
    func testATranslucentPixelBecomesOpaqueOverBlack() throws {
        let lit = try makeScene(layoutAttributes: #"desktopalpha="0""#, resources: Self.sheenBitmap,
                                markup: Self.sheenLayer, art: Self.sheenArt)
        let over = try XCTUnwrap(lit.pixel(x: 30, y: 20))
        XCTAssertEqual(Int(over.alpha), 255, "the painted pixel is part of an opaque window")
        XCTAssertEqual(Int(over.red), 180 * 112 / 255, accuracy: 3,
                       "180 at 112/255 over black, which is the sheen the skin drew")

        let unbacked = try makeScene(layoutAttributes: #"desktopalpha="1""#, resources: Self.sheenBitmap,
                                     markup: Self.sheenLayer, art: Self.sheenArt)
        let alone = try XCTUnwrap(unbacked.pixel(x: 30, y: 20))
        XCTAssertEqual(Int(alone.alpha), 112, "and with per-pixel alpha it is still just a sheen")
    }

    // MARK: - B155: a layout that says nothing

    /// A layout that declares no `desktopalpha` is a region too. The flag is Wasabi's opt in to
    /// desktop alpha, and the corpus uses it that way: meridian's round, soft-shadowed player says
    /// `desktopalpha="1"` while its rectangular shade strip says nothing, and every notifier that
    /// ships a `desktopalpha` layout keeps `normal` as the fallback for a desktop without alpha.
    func testALayoutThatSaysNothingIsARegion() throws {
        let scene = try makeScene(layoutAttributes: "", resources: Self.sheenBitmap,
                                  markup: Self.sheenLayer, art: Self.sheenArt)
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 255)
    }

    /// `alphabackground` is the other opt in. Ujola Cat's cat declares it and no `desktopalpha`, and
    /// the skin's own Winamp screenshot shows that window's soft edges over the desktop wallpaper
    /// with no black halo. Reading it as a region put black fringes round 14 skins' drop shadows.
    func testAnAlphaBackgroundLayoutKeepsPerPixelAlpha() throws {
        let scene = try makeScene(layoutAttributes: #"alphabackground="sheen""#,
                                  resources: Self.sheenBitmap,
                                  markup: Self.sheenLayer, art: Self.sheenArt)
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 112)
    }

    /// A declared flag outranks `alphabackground`: Diablo IV Skills' video window says
    /// `desktopalpha="0"` and means it.
    func testADeclaredZeroOutranksAnAlphaBackground() throws {
        let scene = try makeScene(layoutAttributes: #"desktopalpha="0" alphabackground="sheen""#,
                                  resources: Self.sheenBitmap,
                                  markup: Self.sheenLayer, art: Self.sheenArt)
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 255)
    }

    /// The EPS High-End case, which is what makes this a region rather than a fill: a pixel the skin
    /// never painted stays **out** of the window. Filling the layout's rect black blacked out the gap
    /// between that skin's speaker feet, and its other speaker — same artwork, `desktopalpha="1"` —
    /// is the control that says the two must match.
    func testAnUnpaintedPixelStaysOutsideTheWindow() throws {
        let scene = try makeScene(
            layoutAttributes: #"desktopalpha="0""#,
            resources: Self.sheenBitmap,
            markup: #"<layer id="sheen" x="0" y="0" w="60" h="40" image="sheen" alpha="112"/>"#,
            art: Self.sheenArt
        )
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 255,
                       "the half the skin painted is opaque")
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 90, y: 20)).alpha), 0,
                       "and the half it did not is not there at all")
    }

    /// B286, cPro__Mecha: a `sysregion="0"` overlay in a region layout tints the window and never
    /// extends it. Its watermark hung into the clear resize strip and came out an opaque smudge.
    func testASysregionZeroOverlayPaintsOnlyInsideTheWindow() throws {
        let overlay = #"<layer id="wm" x="0" y="0" w="120" h="40" image="sheen" alpha="112" sysregion="0"/>"#
        let body = #"<layer id="body" x="0" y="0" w="60" h="40" image="sheen"/>"#
        let region = try makeScene(layoutAttributes: "", resources: Self.sheenBitmap,
                                   markup: body + overlay, art: Self.sheenArt)
        XCTAssertEqual(Int(try XCTUnwrap(region.pixel(x: 30, y: 20)).alpha), 255, "over the body it is window")
        XCTAssertEqual(Int(try XCTUnwrap(region.pixel(x: 90, y: 20)).alpha), 0, "past it, it is not")

        let perPixel = try makeScene(layoutAttributes: #"desktopalpha="1""#, resources: Self.sheenBitmap,
                                     markup: body + overlay, art: Self.sheenArt)
        XCTAssertEqual(Int(try XCTUnwrap(perPixel.pixel(x: 90, y: 20)).alpha), 112,
                       "with per-pixel alpha there is no region to stay inside")
    }

    // MARK: - The guards

    /// A layout that says nothing is a region, not a rectangle: a pixel it never painted stays out
    /// of the window. Most of the corpus is this case and none of it may grow a rectangle.
    func testALayoutThatDeclaresNoDesktopAlphaStaysTransparent() throws {
        let scene = try makeScene(layoutAttributes: "")
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 0)
    }

    /// `desktopalpha="1"` is the *opt in* to per-pixel alpha, so it is emphatically not a backing.
    func testADesktopAlphaOneLayoutStaysTransparent() throws {
        let scene = try makeScene(layoutAttributes: #"desktopalpha="1""#)
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 0)
    }

    /// A `sysregion` cut still takes the window away, backing and all — the shape the skin declares
    /// and the shape its alpha implies are the same region, and the cut lands on the finished
    /// picture either way.
    func testASysregionCutStillTakesThePaintedWindowAway() throws {
        let scene = try makeScene(
            layoutAttributes: #"desktopalpha="0""#,
            resources: Self.sheenBitmap + #"<bitmap id="bite" file="bite.png"/>"#,
            markup: Self.sheenLayer
                + #"<layer id="bite" x="0" y="0" w="60" h="40" image="bite" sysregion="-2"/>"#,
            art: Self.sheenArt.merging(["bite.png": Self.solidPNG(red: 255, green: 255, blue: 255)]) { a, _ in a }
        )
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 0,
                       "the region took this half of the window away")
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 90, y: 20)).alpha), 255,
                       "and the half it kept is opaque")
    }

    /// #982: a later fill puts back what a `-1` took (S7Reflex's player over its drawer), never a
    /// `-2` — XENERGY1's player art squared off the frame's corner cuts with dark triangles.
    func testALaterFillRestoresAMinusOneCutButNeverAMinusTwo() throws {
        func alpha(cut: Int) throws -> Int {
            let scene = try makeScene(
                layoutAttributes: #"desktopalpha="0""#,
                resources: Self.sheenBitmap + #"<bitmap id="bite" file="bite.png"/><bitmap id="art" file="art.png"/>"#,
                markup: Self.sheenLayer + """
                <group id="frame" x="0" y="0" w="120" h="40">
                  <layer id="bite" x="0" y="0" w="60" h="40" image="bite" sysregion="\(cut)"/>
                </group>
                <group id="player" x="0" y="0" w="120" h="40" sysregion="1">
                  <layer id="art" x="0" y="0" w="120" h="40" image="art" sysregion="1"/>
                </group>
                """,
                art: Self.sheenArt.merging(["bite.png": Self.solidPNG(red: 255, green: 255, blue: 255),
                                            "art.png": Self.solidPNG(red: 40, green: 40, blue: 60)]) { a, _ in a }
            )
            return Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha)
        }
        XCTAssertEqual(try alpha(cut: -1), 255, "the player puts back what the drawer took")
        XCTAssertEqual(try alpha(cut: -2), 0, "the window's outline stays cut")
    }

    /// #982, XENERGY1's drawer shadow: a `sysregion="1"` group with no artwork of its own puts back
    /// what it holds — here a wholly clear layer, so nothing — not its box.
    func testAGroupRestoresWhatItHoldsNotItsBox() throws {
        let scene = try makeScene(
            layoutAttributes: #"desktopalpha="0""#,
            resources: Self.sheenBitmap + #"<bitmap id="bite" file="bite.png"/><bitmap id="clear" file="clear.png"/>"#,
            markup: Self.sheenLayer + """
            <layer id="bite" x="0" y="0" w="60" h="40" image="bite" sysregion="-1"/>
            <group id="shadow" x="0" y="0" w="120" h="40" sysregion="1">
              <layer id="clear" x="0" y="0" w="120" h="40" image="clear"/>
            </group>
            """,
            art: Self.sheenArt.merging(["bite.png": Self.solidPNG(red: 255, green: 255, blue: 255),
                                        "clear.png": Self.solidPNG(red: 0, green: 0, blue: 0, alpha: 0)]) { a, _ in a }
        )
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 0)
    }

    /// #982: a painted layer that also holds children is still its own shape, so a group that holds
    /// it puts it back. Leaves only, it was dropped and its area stayed cut by the `-1` beside it.
    func testAGroupRestoresAPaintedLayerThatHoldsChildren() throws {
        let scene = try makeScene(
            layoutAttributes: #"desktopalpha="0""#,
            resources: Self.sheenBitmap + #"<bitmap id="bite" file="bite.png"/><bitmap id="art" file="art.png"/><bitmap id="dot" file="dot.png"/>"#,
            markup: Self.sheenLayer + """
            <layer id="bite" x="0" y="0" w="60" h="40" image="bite" sysregion="-1"/>
            <group id="player" x="0" y="0" w="120" h="40" sysregion="1">
              <layer id="art" x="0" y="0" w="60" h="40" image="art">
                <layer id="dot" x="0" y="0" w="2" h="2" image="dot"/>
              </layer>
            </group>
            """,
            art: Self.sheenArt.merging(["bite.png": Self.solidPNG(red: 255, green: 255, blue: 255),
                                        "art.png": Self.solidPNG(red: 40, green: 40, blue: 60),
                                        "dot.png": Self.solidPNG(red: 200, green: 200, blue: 200)]) { a, _ in a }
        )
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 255,
                       "the player's painted art is window, not only the dot it holds")
    }

    /// #982: a script can set `tile` on a silhouette without moving it, which changes how it cuts (a
    /// tiled one takes the bitmap fallback, not the binary shape). The cut is cached, so the cache
    /// must see the attribute, or the frame keeps the hole a fresh build would not make.
    func testAScriptSettingTileOnACutRebuildsTheRegion() throws {
        let scene = try makeScene(
            layoutAttributes: #"desktopalpha="0""#,
            resources: Self.sheenBitmap + #"<bitmap id="bite" file="bite.png"/>"#,
            markup: Self.sheenLayer
                + #"<layer id="bite" x="0" y="0" w="60" h="40" image="bite" sysregion="-2"/>"#,
            art: Self.sheenArt.merging(["bite.png": Self.solidPNG(red: 255, green: 255, blue: 255, alpha: 95)]) { a, _ in a }
        )
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 0, "a flat alpha 95 silhouette cuts whole")
        let bite = try XCTUnwrap(scene.graph.objects(xmlID: "bite").first)
        XCTAssertTrue(bite.setAttribute("tile", value: "1"))
        XCTAssertNotEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).alpha), 0,
                          "tiled, it takes the bitmap fallback and keeps the pixels a fresh build keeps")
    }

    /// A cut with nothing positive beside it never takes most of the window: Winampple's holders
    /// stretch an opaque 1x1 over their whole client at `sysregion="-2"`, and its author saw a
    /// library there, not the desktop.
    func testACutAloneNeverTakesMostOfTheWindow() throws {
        let scene = try makeScene(
            layoutAttributes: #"desktopalpha="0""#,
            resources: Self.sheenBitmap + #"<bitmap id="bite" file="bite.png"/>"#,
            markup: Self.sheenLayer
                + #"<layer id="bite" x="0" y="0" w="100" h="40" image="bite" sysregion="-2"/>"#,
            art: Self.sheenArt.merging(["bite.png": Self.solidPNG(red: 255, green: 255, blue: 255)]) { a, _ in a }
        )
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 10)).alpha), 255, "the window stays whole")
    }

    /// A layer that plays itself is hit where it is now; one a script steps is hit on any frame.
    /// Celica Amp's `glasscover` lifts once and ends nearly clear, and as a union of its frames it
    /// covered eight controls for good. multipass's seek fill (`autoplay="0"`) still needs the union.
    func testAFinishedOneShotAnimationIsHitOnItsLastFrame() throws {
        func hit(_ play: String) throws -> String? {
            let scene = try makeScene(
                layoutAttributes: "", resources: #"<bitmap id="lift" file="lift.png"/>"#,
                markup: #"<animatedlayer id="glass" x="0" y="0" w="8" h="8" image="lift" frame="1" \#(play)/>"#,
                art: ["lift.png": Self.liftPNG()])
            return scene.renderer.object(at: CGPoint(x: 4, y: 4))?.xmlID
        }
        XCTAssertNil(try hit(#"autoplay="1" autoreplay="0""#), "the lifted glass takes no click")
        XCTAssertEqual(try hit(#"autoplay="0""#), "glass", "a stepped strip is hit on any frame")
    }

    /// A wholly clear layer a script hooks a press on takes its rect: an empty region is no region.
    /// Official Trapt's volume and seek are such surfaces, shaped by a `Map` the script reads.
    func testAClearLayerAScriptHooksIsAMousetrap() throws {
        let scene = try makeScene(
            layoutAttributes: "", resources: #"<bitmap id="clear" file="lift.png" y="8" h="8"/>"#,
            markup: #"<layer id="trap" x="0" y="0" image="clear"/>"#, art: ["lift.png": Self.liftPNG()])
        XCTAssertNil(scene.renderer.object(at: CGPoint(x: 4, y: 4)), "unhooked, it is see-through")
        scene.renderer.pressBindingProvider = { object, _ in object.xmlID == "trap" }
        XCTAssertEqual(scene.renderer.object(at: CGPoint(x: 4, y: 4))?.xmlID, "trap")
    }

    /// Only for a button its script hooks: Ebonitefix's clear `vis` layer opens a menu on a right-click
    /// over the cover whose double-click opens the track's folder.
    func testAClearMousetrapIsClaimedOnlyByTheButtonItHooks() throws {
        let scene = try makeScene(
            layoutAttributes: "", resources: #"<bitmap id="clear" file="lift.png" y="8" h="8"/>"#,
            markup: #"<layer id="trap" x="0" y="0" image="clear"/>"#, art: ["lift.png": Self.liftPNG()])
        scene.renderer.pressBindingProvider = { object, button in object.xmlID == "trap" && button != .left }
        let point = CGPoint(x: 4, y: 4)
        XCTAssertNil(scene.renderer.object(at: point, button: .left), "a left press falls through")
        XCTAssertEqual(scene.renderer.object(at: point, button: .right)?.xmlID, "trap")
    }

    /// A hooked layer under Layer FX takes its rect: the warp moves its pixels off its bitmap.
    /// Official 28 Days Later's volume knob is a dot that `fx_onGetPixelR` turns around the dial.
    func testAHookedLayerUnderLayerFXIsItsRect() throws {
        let scene = try makeScene(
            layoutAttributes: "", resources: #"<bitmap id="half" file="lift.png"/>"#,
            markup: #"<layer id="knob" x="0" y="0" image="half"/>"#, art: ["lift.png": Self.liftPNG()])
        let clear = CGPoint(x: 4, y: 12)
        scene.renderer.pressBindingProvider = { object, _ in object.xmlID == "knob" }
        XCTAssertNil(scene.renderer.object(at: clear), "without FX, its clear half is see-through")
        scene.renderer.layerFXEnabledProvider = { $0.xmlID == "knob" }
        XCTAssertEqual(scene.renderer.object(at: clear)?.xmlID, "knob")
    }

    /// B268, Clock V2.76: a layout whose top-level objects are all positive `sysregion` is composed
    /// from those marks, so art beside them is outside the window; a hidden (`alpha="0"`) mark adds
    /// nothing. One unmarked top-level object keeps the rectangle.
    func testAWholeWindowOfMarksIsComposedFromThem() throws {
        let resources = #"<bitmap id="red" file="red.png"/><bitmap id="blue" file="blue.png"/>"#
        let art = ["red.png": Self.solidPNG(red: 255, green: 0, blue: 0),
                   "blue.png": Self.solidPNG(red: 0, green: 0, blue: 255)]
        let marks = """
        <group id="case" x="0" y="0" w="120" h="40" sysregion="1">
          <layer id="body" x="0" y="0" w="8" h="8" image="red" sysregion="1"/>
          <layer id="wedge" x="16" y="0" w="8" h="8" image="blue" ghost="1"/>
        </group>
        <group id="calendar" x="0" y="0" w="120" h="40" sysregion="1" alpha="0">
          <layer id="cal" x="16" y="0" w="8" h="8" image="red" sysregion="1"/>
        </group>
        """
        let composed = try makeScene(layoutAttributes: #"desktopalpha="1""#, resources: resources,
                                     markup: marks, art: art)
        XCTAssertEqual(try XCTUnwrap(composed.pixel(x: 4, y: 35)).alpha, 255, "the case is window")
        XCTAssertEqual(try XCTUnwrap(composed.pixel(x: 20, y: 35)).alpha, 0, "the wedge beside it is not")

        let decorated = try makeScene(layoutAttributes: #"desktopalpha="1""#, resources: resources,
                                      markup: marks + #"<layer id="plain" x="40" y="0" image="red"/>"#, art: art)
        XCTAssertEqual(try XCTUnwrap(decorated.pixel(x: 20, y: 35)).alpha, 255, "marks that decorate trim nothing")
    }

    /// B338, Midnight Club 2's shade: the layout's own painted backing is a mark too, so the display
    /// it draws under a transparent frame is window, and is not cut away with the controls on it.
    func testAComposedWindowKeepsItsLayoutBacking() throws {
        let scene = try makeScene(layoutAttributes: #"desktopalpha="1" alphabackground="blue""#,
                                  resources: #"<bitmap id="red" file="red.png"/><bitmap id="blue" file="blue.png"/>"#,
                                  markup: #"<layer id="body" x="0" y="0" w="8" h="8" image="red" sysregion="1"/>"#,
                                  art: ["red.png": Self.solidPNG(red: 255, green: 0, blue: 0),
                                        "blue.png": Self.solidPNG(red: 0, green: 0, blue: 255)])
        let display = try XCTUnwrap(scene.pixel(x: 60, y: 20))
        XCTAssertEqual([display.blue, display.alpha], [255, 255], "the backing shows and stays in the window")
    }

    /// A plain `<edit>` is an opaque native window on `wasabi.list.background`, so Clock V2.76's
    /// comment field, which its box art leaves blank, can be seen and clicked.
    func testAPlainEditPaintsTheListBackground() throws {
        let scene = try makeScene(layoutAttributes: "",
                                  resources: #"<color id="wasabi.list.background" value="0,0,255"/>"#,
                                  markup: #"<edit id="field" x="0" y="0" w="20" h="40"/>"#)
        let field = try XCTUnwrap(scene.pixel(x: 10, y: 20))
        XCTAssertEqual([field.red, field.green, field.blue, field.alpha], [0, 0, 255, 255])
        XCTAssertEqual(try XCTUnwrap(scene.pixel(x: 60, y: 20)).alpha, 0, "only the field's own box")
    }

    /// `<AlbumArt>` fits its cover with the aspect kept, centred, unless `stretched="1"`. Winampple's
    /// small art is a 111×310 box whose 96px middle band is the only part its group shows.
    func testAlbumArtKeepsItsAspectUnlessStretched() {
        let box = CGRect(x: 0, y: -107, width: 111, height: 310)
        let fitted = WasabiSceneRenderer.albumArtRect(of: CGSize(width: 110, height: 96), in: box, stretched: false)
        XCTAssertEqual(fitted.width, 111, accuracy: 0.01)
        XCTAssertEqual(fitted.height, 96.87, accuracy: 0.01)
        XCTAssertEqual(fitted.midY, box.midY, accuracy: 0.01, "centred, so the group's 0…96 band shows all of it")
        XCTAssertEqual(WasabiSceneRenderer.albumArtRect(of: CGSize(width: 110, height: 96), in: box, stretched: true), box)
    }

    /// `center_image="1"` draws the face at its own size in the middle of its box, and only the drawn
    /// pixels take a click. Winampple's 40x40 logo on a 434px button was stretched into a smear.
    func testACenteredImageIsDrawnAndHitAtItsOwnSize() throws {
        let scene = try makeScene(
            layoutAttributes: #"desktopalpha="1""#, resources: #"<bitmap id="face" file="face.png"/>"#,
            markup: #"<button id="logo" x="0" y="0" w="32" h="8" image="face" center_image="1"/>"#,
            art: ["face.png": Self.solidPNG(red: 255, green: 0, blue: 0)])
        // `pixel` counts rows up from the bottom of the 40px canvas: row 35 is the face's middle row.
        XCTAssertEqual(try XCTUnwrap(scene.pixel(x: 4, y: 35)).alpha, 0, "the margin stays clear")
        XCTAssertEqual(try XCTUnwrap(scene.pixel(x: 16, y: 35)).red, 255, "the face sits mid-box")
        XCTAssertNil(scene.renderer.object(at: CGPoint(x: 4, y: 4)))
        XCTAssertEqual(scene.renderer.object(at: CGPoint(x: 16, y: 4))?.xmlID, "logo")
    }

    /// LCDx's "plus" player is a frame that states `default_w` and no `w`; it is that wide, not 0.
    func testAnObjectWithOnlyADefaultWidthIsThatWide() throws {
        let scene = try makeScene(
            layoutAttributes: #"desktopalpha="1""#, resources: #"<bitmap id="face" file="face.png"/>"#,
            markup: #"""
            <group id="frame" x="0" y="0" h="8" default_w="16">
              <layer id="body" x="0" y="0" w="0" h="0" relatw="1" relath="1" image="face"/>
            </group>
            """#,
            art: ["face.png": Self.solidPNG(red: 255, green: 0, blue: 0)])
        XCTAssertEqual(try XCTUnwrap(scene.pixel(x: 8, y: 35)).red, 255, "the body spans default_w")
        XCTAssertEqual(try XCTUnwrap(scene.pixel(x: 20, y: 35)).alpha, 0, "and stops there")
    }

    /// The buffer the opaque path renders through is snapped to the caller's device grid, so the
    /// picture that comes back is the same one an ordinary draw produces — pixel for pixel, at 2x.
    func testTheOpaquePathIsPixelExactAtRetinaScale() throws {
        let scene = try makeScene(layoutAttributes: #"desktopalpha="0""#, resources: Self.sheenBitmap,
                                  markup: Self.sheenLayer, art: Self.sheenArt)
        let plain = try makeScene(layoutAttributes: #"desktopalpha="1""#, resources: Self.sheenBitmap,
                                  markup: Self.sheenLayer, art: Self.sheenArt)
        let opaque = try XCTUnwrap(scene.pixel(x: 30, y: 20, scale: 2))
        let reference = try XCTUnwrap(plain.pixel(x: 30, y: 20, scale: 2))
        XCTAssertEqual(Int(opaque.alpha), 255)
        XCTAssertEqual(Int(opaque.red), Int(reference.red), accuracy: 1,
                       "the colours are untouched — only the alpha channel is promoted")
    }

    // MARK: - B151: a standard frame's box is window

    /// WMP11-BlueVU's VU Meters: a `Wasabi:StandardFrame` whose groupdef carries `sysregion="1"`, and
    /// a face 2px short of its client area on every side. The ring between them is inside the window
    /// and draws black — even though the layout declares no `desktopalpha` at all.
    func testTheRingInsideAStandardFrameIsBackedBlack() throws {
        let scene = try makeScene(layoutAttributes: "", resources: Self.frameResources,
                                  markup: Self.frameMarkup, art: Self.frameArt)
        let ring = try XCTUnwrap(scene.pixel(x: 1, y: 20))
        XCTAssertEqual(Int(ring.alpha), 255, "the ring is window")
        XCTAssertEqual(Int(ring.red), 0, "and nothing painted it, so it is black")
        let face = try XCTUnwrap(scene.pixel(x: 60, y: 20))
        XCTAssertEqual(Int(face.red), 180, accuracy: 1, "the face itself is untouched")
    }

    /// `desktopalpha="1"` opts in to per-pixel alpha, so the ring stays out of the window.
    func testADesktopAlphaOneStandardFrameKeepsItsRingTransparent() throws {
        let scene = try makeScene(layoutAttributes: #"desktopalpha="1""#, resources: Self.frameResources,
                                  markup: Self.frameMarkup, art: Self.frameArt)
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 1, y: 20)).alpha), 0)
    }

    /// Only a standard frame is its box. A plain `sysregion="1"` group is usually a drawer or a
    /// silhouette's wrapper — S7Reflex and Lobe grew black slabs across the desktop when every
    /// such group was backed.
    func testAPlainSysregionGroupIsNotBacked() throws {
        let scene = try makeScene(
            layoutAttributes: "", resources: Self.sheenBitmap,
            markup: #"<group id="drawer" x="0" y="0" w="120" h="40" sysregion="1"/>"#
                + #"<layer id="face" x="2" y="2" w="116" h="36" image="sheen"/>"#,
            art: Self.sheenArt)
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 1, y: 20)).alpha), 0)
    }

    /// A `<rect>` is a box by construction, so `sysregion="1"` on one says the same thing a standard
    /// frame does. Prakrit's whole player body is `<rect id="bckg" sysregion="1" w="200" h="250"/>`,
    /// colourless and unfilled, and without the backing every panel on it was desktop.
    func testASysregionRectIsBackedBlack() throws {
        let scene = try makeScene(
            layoutAttributes: "", resources: Self.sheenBitmap,
            markup: #"<rect id="bckg" x="0" y="0" w="120" h="40" sysregion="1"/>"#
                + #"<layer id="face" x="20" y="10" w="40" h="20" image="sheen"/>"#,
            art: Self.sheenArt)
        let body = try XCTUnwrap(scene.pixel(x: 80, y: 20))
        XCTAssertEqual(Int(body.alpha), 255, "the rect's box is window")
        XCTAssertEqual(Int(body.red), 0, "and nothing painted it, so it is black")
        XCTAssertEqual(Int(try XCTUnwrap(scene.pixel(x: 30, y: 20)).red), 180, accuracy: 1,
                       "the face drawn on it is untouched")
    }

    /// A layout's own size parses as an object's geometry does, whitespace and all: wTunes' player
    /// is `w=" 300"`, and unparsed it fell back to the classic 275 and lost its right edge.
    func testAPaddedLayoutSizeStillParses() throws {
        let scene = try makeScene(layoutAttributes: "", size: #"w=" 300" h=" 100 ""#)
        XCTAssertEqual(scene.renderer.canvasSize, CGSize(width: 300, height: 100))
    }

    /// Winamp's own standard frame paints `wasabi.frame.basetexture`, so a skin that wraps a window
    /// in one and gives the layout no `background=` still has a backing: machina's help window drew
    /// its dark-on-transparent help art on the bare desktop without it.
    func testAStandardFrameInABackgroundlessLayoutIsBackedByTheFrameTexture() throws {
        let scene = try makeScene(
            layoutAttributes: "",
            resources: Self.frameResources + #"<bitmap id="wasabi.frame.basetexture" file="sheen.png"/>"#,
            markup: #"<Wasabi:StandardFrame:NoStatus id="frame" x="0" y="0" w="0" h="0" relatw="1" relath="1"/>"#,
            art: Self.sheenArt)
        let backing = try XCTUnwrap(scene.pixel(x: 60, y: 20))
        XCTAssertEqual(Int(backing.alpha), 255)
        XCTAssertEqual(Int(backing.red), 180, accuracy: 1)
    }

    /// B276 — the same frame placed as `<group id="wasabi.standardframe.*">`, iCandy-2's Component form.
    func testAStandardFrameGroupInABackgroundlessLayoutIsBackedByTheFrameTexture() throws {
        let scene = try makeScene(
            layoutAttributes: "",
            resources: Self.frameResources + #"<bitmap id="wasabi.frame.basetexture" file="sheen.png"/>"#,
            markup: #"<group id="wasabi.standardframe.nostatusbar" x="0" y="0" w="0" h="0" relatw="1" relath="1"/>"#,
            art: Self.sheenArt)
        let backing = try XCTUnwrap(scene.pixel(x: 60, y: 20))
        XCTAssertEqual(Int(backing.alpha), 255)
        XCTAssertEqual(Int(backing.red), 180, accuracy: 1)
    }

    /// Winamp's stock button sizes itself to its label; machina's help `switch` states only a width
    /// and drew 0 tall.
    func testALabelledWasabiButtonWithNoHeightStillDraws() throws {
        let scene = try makeScene(layoutAttributes: "",
                                  markup: #"<Wasabi:Button id="switch" text="switch" x="10" y="5" w="60"/>"#)
        XCTAssertGreaterThan(Int(try XCTUnwrap(scene.pixel(x: 10, y: 15)).alpha), 0,
                             "the button's left border is drawn below its top edge")
    }

    /// A playlist window's `<LayoutStatus>` holds the playlist's command bar — JRS's playlist had
    /// no other way to add or remove a track — unless the skin draws its own buttons beside it.
    func testAPlaylistStatusSlotGetsTheCommandBarUnlessTheSkinHasItsOwn() throws {
        let playlist = #"component="guid:{45F3F7C1-A6F3-4ee6-A15E-125E92FC3F8D}""#
        let status = #"<LayoutStatus id="status" x="0" y="-15" relaty="1" w="0" relatw="1" h="15"/>"#
        let bare = try makeScene(layoutAttributes: "", containerAttributes: playlist, markup: status)
        XCTAssertEqual(bare.children(ofID: "status").compactMap { $0.attributes["action"] },
                       ["PE_Add", "PE_Rem", "PE_Sel", "PE_Misc", "PE_List"])

        let ownButtons = try makeScene(
            layoutAttributes: "", containerAttributes: playlist,
            markup: status + #"<button id="add" action="PE_Add" x="0" y="0" w="10" h="10"/>"#)
        XCTAssertTrue(ownButtons.children(ofID: "status").isEmpty)

        // B257 — the bar ends at 114 px, so it clears Moon Groove's `PE_Info` text beside it.
        let bar = WasabiStandardFrames.playlistCommandBar(location: WalSourceLocation(path: "/x.xml"))
        let last = try XCTUnwrap(bar.last?.attributes)
        XCTAssertEqual(Int(last["x"] ?? "")! + Int(last["w"] ?? "")!, 114)

        let notAPlaylist = try makeScene(layoutAttributes: "", markup: status)
        XCTAssertTrue(notAPlaylist.children(ofID: "status").isEmpty)
    }

    /// B324 — Bubble_Tea_-_Updated's `Pledit` declares no `component=`; it hosts the playlist, and
    /// nothing else, in its content. That is a playlist window too, so its status slot gets the bar.
    func testAContainerThatHostsOnlyThePlaylistGetsTheCommandBarToo() throws {
        let status = #"<LayoutStatus id="status" x="0" y="-15" relaty="1" w="0" relatw="1" h="15"/>"#
        let playlist = #"<component id="pl" param="guid:pl" x="0" y="0" w="100" h="40"/>"#
        let hosted = try makeScene(layoutAttributes: "", markup: playlist + status)
        XCTAssertEqual(hosted.children(ofID: "status").compactMap { $0.attributes["action"] },
                       ["PE_Add", "PE_Rem", "PE_Sel", "PE_Misc", "PE_List"])

        let library = #"<component id="ml" param="guid:ml" x="0" y="0" w="100" h="40"/>"#
        let shared = try makeScene(layoutAttributes: "", markup: playlist + library + status)
        XCTAssertTrue(shared.children(ofID: "status").isEmpty, "a window that holds more than the playlist")
    }

    /// Deimos's `cover.maki` (57 corpus skins) asks for `cover.jpg`, `folder.jpg`… beside the playing
    /// file, with the folder's first seven characters dropped. That names the cover; nothing opens it.
    func testACoverBesideThePlayingFileIsRecognisedByItsFolder() {
        let host = Host()
        host.trackPath = "/Users/someone/Music/Album/01.mp3"
        XCTAssertTrue(host.isTrackFolderImage("someone/Music/Album/cover.jpg"))
        XCTAssertTrue(host.isTrackFolderImage(#"someone\Music\Album\FOLDER.JPG"#), "Windows separators, any case")
        XCTAssertFalse(host.isTrackFolderImage("someone/Music/Other/cover.jpg"), "another folder")
        XCTAssertFalse(host.isTrackFolderImage("cover.jpg"), "no folder at all")
        XCTAssertFalse(host.isTrackFolderImage("someone/Music/Album/notes.txt"), "not an image")
        XCTAssertTrue(host.isTrackFolderImage("file:///Users/someone/Music/Album/front.png"), "file: URL")
    }

    /// A stream is a folder too: Plex, Jellyfin, Emby and Subsonic tracks reach a script as a URL,
    /// and a script may keep the scheme, chop it, or chop into the host name.
    func testACoverBesideAStreamIsRecognisedWhateverTheScriptCut() {
        let plex = "https://nas3:32400/library/parts/123/1700000/file.flac"
        let subsonic = "http://nas3:4533/rest/stream.mp3"
        for (track, request) in [(plex, "https://nas3:32400/library/parts/123/1700000/cover.jpg"),
                                 (plex, "/nas3:32400/library/parts/123/1700000/folder.jpg"),
                                 (subsonic, "as3:4533/rest/cover.jpg"),
                                 (subsonic, "http:/nas3:4533/rest/cover.jpg")] {
            XCTAssertTrue(WinampModernTrackFolderImage.names(request, trackPath: track), request)
        }
        XCTAssertFalse(WinampModernTrackFolderImage.names("nas3:32400/library/parts/999/cover.jpg",
                                                         trackPath: plex), "another item's folder")
    }

    /// `SC:Cover` asks for the media file itself — `Map.loadMap(PlEdit.getFileName(i))` — which
    /// Winamp answered with the file's embedded art. A playlist row may still carry the stream's token.
    func testThePlayingFileItselfNamesItsCover() {
        let plex = "https://nas3:32400/library/parts/123/1700000/file.flac"
        XCTAssertTrue(WinampModernTrackFolderImage.names(plex + "?X-Plex-Token=abc", trackPath: plex))
        XCTAssertTrue(WinampModernTrackFolderImage.names("/Users/someone/Music/Album/01.mp3",
                                                        trackPath: "/Users/someone/Music/Album/01.mp3"))
        XCTAssertFalse(WinampModernTrackFolderImage.names("/Users/someone/Music/Album/02.mp3",
                                                         trackPath: "/Users/someone/Music/Album/01.mp3"),
                       "another file is not an image in this folder")
        XCTAssertFalse(WinampModernTrackFolderImage.names("", trackPath: ""), "nothing playing")
    }

    /// …and a layer wearing that path draws the host's album art, which is how Mac OS X Panther's
    /// Cover Art window shows the cover instead of "No cover found".
    func testALayerNamingACoverBesideThePlayingFileDrawsTheHostArtwork() throws {
        let host = Host()
        host.trackPath = "/Users/someone/Music/Album/01.mp3"
        let png = Self.solidPNG(red: 30, green: 200, blue: 90)
        host.albumArtwork = CGImageSourceCreateWithData(png as CFData, nil)
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        let scene = try makeScene(
            layoutAttributes: "",
            markup: #"<layer id="cover" x="0" y="0" w="120" h="40" image="someone/Music/Album/cover.jpg"/>"#,
            host: host)
        let pixel = try XCTUnwrap(scene.pixel(x: 60, y: 20))
        XCTAssertEqual(Int(pixel.green), 200, accuracy: 1)
    }

    // MARK: - Fixture

    /// B151's shape: a skin-defined standard frame that paints nothing, and a face inset 2px.
    private static let frameResources = sheenBitmap + """
        <groupdef id="frame" xuitag="Wasabi:StandardFrame:NoStatus" sysregion="1"/>
        """
    private static let frameMarkup = #"<Wasabi:StandardFrame:NoStatus id="frame" x="0" y="0" w="0" h="0" relatw="1" relath="1"/>"#
        + #"<layer id="face" x="2" y="2" w="116" h="36" image="sheen"/>"#
    private static let frameArt = sheenArt

    /// WMP11-BlueVU's shape: a translucent sheen laid over the whole window and nothing beneath it.
    private static let sheenBitmap = #"<bitmap id="sheen" file="sheen.png"/>"#
    private static let sheenLayer = #"<layer id="sheen" x="0" y="0" w="120" h="40" image="sheen" alpha="112"/>"#
    private static let sheenArt = ["sheen.png": solidPNG(red: 180, green: 180, blue: 180)]

    private struct Scene {
        let renderer: WasabiSceneRenderer
        let graph: WasabiObjectGraph

        func children(ofID id: String) -> [WasabiObject] {
            var found: [WasabiObject] = []
            func walk(_ object: WasabiObject) {
                if object.xmlID == id { found = object.children }
                object.children.forEach(walk)
            }
            graph.roots.forEach(walk)
            return found
        }

        func pixel(x: Int, y: Int, scale: Int = 1) -> (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8)? {
            let width = Int(renderer.canvasSize.width) * scale
            let height = Int(renderer.canvasSize.height) * scale
            guard x >= 0, x * scale < width, y >= 0, y * scale < height else { return nil }
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let context = pixels.withUnsafeMutableBytes { bytes in
                CGContext(data: bytes.baseAddress, width: width, height: height,
                          bitsPerComponent: 8, bytesPerRow: width * 4,
                          space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            }
            guard let context else { return nil }
            context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            renderer.invalidateSceneCache()
            let saved = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            renderer.draw(in: context)
            NSGraphicsContext.current = saved
            // The buffer is bottom-up and the renderer draws the scene top-down, so a scene row is
            // read from the far end.
            let offset = ((height - 1 - y * scale) * width + x * scale) * 4
            return (pixels[offset], pixels[offset + 1], pixels[offset + 2], pixels[offset + 3])
        }
    }

    private func makeScene(layoutAttributes: String,
                           size: String = #"w="120" h="40""#,
                           containerAttributes: String = "",
                           resources: String = "",
                           markup: String = "",
                           art: [String: Data] = [:],
                           host: Host = Host()) throws -> Scene {
        var files: [String: Data] = art
        files["skin.xml"] = Data("""
        <WasabiXML>
          <elements>\(resources)</elements>
          <container id="Main" \(containerAttributes)>
            <layout id="normal" \(size) \(layoutAttributes)>
        \(markup)
            </layout>
          </container>
        </WasabiXML>
        """.utf8)

        let loaded = try WinampModernSkinLoader(engineStore: nil).load(from: try makeArchive(files: files))
        addTeardownBlock { loaded.teardown() }
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: host, clock: { 0 })
        addTeardownBlock { renderer.teardown() }
        return Scene(renderer: renderer, graph: loaded.runtime.graph)
    }

    private func makeArchive(files: [String: Data]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WinampModernB114Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("B114-\(UUID().uuidString).wal")
        let archive = try Archive(url: url, accessMode: .create)
        for (name, payload) in files.sorted(by: { $0.key < $1.key }) {
            try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(payload.count),
                                 compressionMethod: .none) { position, size in
                let start = Int(position)
                guard start < payload.count else { return Data() }
                return payload.subdata(in: start..<min(payload.count, start + size))
            }
        }
        return url
    }

    /// Two 8x8 frames down an 8x16 sheet: the first opaque white, the second clear.
    private static func liftPNG() -> Data {
        let representation = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 16,
                                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                              isPlanar: false, colorSpaceName: .deviceRGB,
                                              bytesPerRow: 32, bitsPerPixel: 32)!
        for y in 0..<16 {
            var components = y < 8 ? [255, 255, 255, 255] : [0, 0, 0, 0]
            for x in 0..<8 { representation.setPixel(&components, atX: x, y: y) }
        }
        return representation.representation(using: .png, properties: [:])!
    }

    private static func solidPNG(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) -> Data {
        let representation = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8,
                                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                              isPlanar: false, colorSpaceName: .deviceRGB,
                                              bytesPerRow: 32, bitsPerPixel: 32)!
        var components = [Int(red), Int(green), Int(blue), Int(alpha)]
        for y in 0..<8 {
            for x in 0..<8 {
                representation.setPixel(&components, atX: x, y: y)
            }
        }
        return representation.representation(using: .png, properties: [:])!
    }

    private final class Host: WinampModernHost {
        var playbackState: PlaybackState = .stopped
        var currentTime: TimeInterval = 0
        var duration: TimeInterval = 200
        var volume: Double = 0.5
        var balance: Double = 0
        var shuffleEnabled = false
        var repeatEnabled = false
        var trackTitle = ""
        var trackInfo = ""
        var spectrumLevels: [Float] = []
        var trackPath = ""
        var albumArtwork: CGImage?

        func play() {}
        func pause() {}
        func stop() {}
        func previous() {}
        func next() {}
        func seek(to seconds: TimeInterval) {}
        func openFiles() {}
        func beginVisualizationConsumption() {}
        func endVisualizationConsumption() {}
    }
}
