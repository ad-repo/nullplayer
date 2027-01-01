import XCTest
import ZIPFoundation
@testable import NullPlayer

/// Phase 10 — fidelity fixes driven by running MMD3 (`mmd3.wal`), a colour-themed skin whose whole UI
/// is script-built: sliding drawers, rotary knobs, and 83 colour themes. Each test here corresponds to
/// a defect that was visible on screen or fatal at run time.
final class WinampModernPhase10Tests: XCTestCase {

    // MARK: - Colour themes

    /// `<gammagroup value="r,g,b">` carries three amounts, and `gray` and `boost` are modes. Only a
    /// group that asks for nothing at all is a no-op: a boost lifts the picture with amounts of 0 too.
    func testGammaGroupParsesAmountsAndModes() {
        XCTAssertTrue(WasabiGammaTransform(value: "0,0,0", gray: nil, boost: nil).isIdentity)
        XCTAssertTrue(WasabiGammaTransform(value: "0,0,0", gray: "0", boost: "0").isIdentity)
        XCTAssertFalse(WasabiGammaTransform(value: "0,0,0", gray: nil, boost: "1").isIdentity)

        let tinted = WasabiGammaTransform(value: "4096, -4096,2048", gray: nil, boost: nil)
        XCTAssertEqual([tinted.red, tinted.green, tinted.blue], [4096, -4096, 2048])

        // MMD3 ships both gray="1" and gray="2", and boost="1" and boost="2".
        XCTAssertEqual(WasabiGammaTransform(value: "0,0,0", gray: "1", boost: nil).gray, .brightest)
        XCTAssertEqual(WasabiGammaTransform(value: "0,0,0", gray: "2", boost: nil).gray, .mean)
        XCTAssertEqual(WasabiGammaTransform(value: "0,0,0", gray: "0", boost: nil).gray, .none)
        XCTAssertTrue(WasabiGammaTransform(value: "0,0,0", gray: nil, boost: "2").boosts)
    }

    /// The arithmetic as Winamp 5.9.2 does it: gray, then boost, then the amount, in whole numbers.
    func testGammaArithmeticMatchesWinamp() {
        func color(_ rgb: [Int], _ value: String, gray: String? = nil, boost: String? = nil) -> [Int] {
            let out = WasabiGammaTransform(value: value, gray: gray, boost: boost)
                .apply(red: rgb[0], green: rgb[1], blue: rgb[2])
            return [out.red, out.green, out.blue]
        }
        XCTAssertEqual(color([100, 200, 0], "2048,2048,2048"), [150, 255, 0], "scaled, clamped, and black stays black")
        XCTAssertEqual(color([200, 100, 50], "0,0,0", gray: "1"), [200, 200, 200], "gray 1 is the brightest channel")
        XCTAssertEqual(color([200, 100, 50], "0,0,0", gray: "2"), [116, 116, 116], "gray 2 is the mean")
        XCTAssertEqual(color([0, 100, 255], "0,0,0", boost: "1"), [128, 178, 255], "a boost lifts without an amount")

        // Minima's display panel: a black bitmap its own screenshot shows at (0,19,77) (B404).
        let panel = WasabiGammaTransform(value: "-4096,-3470,-1600", gray: nil, boost: "1")
        let opaque = panel.apply(red: 0, green: 0, blue: 0, alpha: 255)
        XCTAssertEqual([opaque.red, opaque.green, opaque.blue], [0, 19, 77])
        // The channels are premultiplied, so a soft edge takes its share of the lift.
        let soft = panel.apply(red: 0, green: 0, blue: 0, alpha: 51)
        XCTAssertEqual([soft.red, soft.green, soft.blue], [0, 3, 15])
    }

    /// A positive amount takes a translucent pixel's channels above its alpha, which adds light. Winamp
    /// 5.9.2 draws (200,120,40) at alpha 64 over black as (98,33,0) under this group, so no ceiling there.
    func testPositiveAmountOvershootsATranslucentPixelAsWinampDoes() throws {
        let group = WasabiGammaTransform(value: "4000,510,-4000", gray: nil, boost: nil)
        let out = group.apply(red: 50, green: 30, blue: 10, alpha: 64)
        XCTAssertEqual([out.red, out.green, out.blue], [98, 33, 0])

        // The whole-image pass, which takes its own route for a group without a mode, and the
        // pixel-by-pixel one a boost needs.
        let pixels: [UInt8] = [50, 30, 10, 64, 0, 0, 0, 0, 200, 120, 40, 255]
        XCTAssertEqual(try themedBytes(pixels, group), [98, 33, 0, 64, 0, 0, 0, 0, 255, 134, 0, 255])
        let boosted = WasabiGammaTransform(value: "0,0,0", gray: nil, boost: "1")
        XCTAssertEqual(try themedBytes(pixels, boosted), [56, 46, 36, 64, 0, 0, 0, 0, 227, 187, 147, 255])
    }

    private func themedBytes(_ rgba: [UInt8], _ group: WasabiGammaTransform) throws -> [UInt8] {
        let provider = try XCTUnwrap(CGDataProvider(data: Data(rgba) as CFData))
        let image = try XCTUnwrap(CGImage(
            width: rgba.count / 4, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rgba.count,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let data = try XCTUnwrap(group.apply(to: image).dataProvider?.data) as Data
        return Array(data.prefix(rgba.count))
    }

    /// Winamp draws a PNG's stored colours whatever its `gAMA` and `cHRM` chunks say. ImageIO reads each of
    /// these, tagged gamma 0.40, as a space of its own, and a draw then shifts them: 200,120,40 to 195,109,25.
    func testAPNGsColourTagIsIgnored() throws {
        let tagged = [
            "rgb": "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAABGdBTUEAAJxAIA3kywAAACBjSFJNAAB6JgAAgIQAAPoAAACA6AAAdTAAAOpgAAA6mAAAF3CculE8AAAAD0lEQVR4nGM4UaHBYPMfAAkmAqQcvaNQAAAAAElFTkSuQmCC",
            "palette": "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAMAAADD/I+4AAAABGdBTUEAAJxAIA3kywAAACBjSFJNAAB6JgAAgIQAAPoAAACA6AAAdTAAAOpgAAA6mAAAF3CculE8AAAABlBMVEXIeCgAPP+qCZ+7AAAAC0lEQVR4nGNgYAQAAAQAAr96P0oAAAAASUVORK5CYII=",
            "gray": "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAAAAADRSSBWAAAABGdBTUEAAJxAIA3kywAAACBjSFJNAAB6JgAAgIQAAPoAAACA6AAAdTAAAOpgAAA6mAAAF3CculE8AAAAC0lEQVR4nGPQOAEAARsA8aIJ/wAAAAAASUVORK5CYII=",
        ]
        let stored: [String: [UInt8]] = ["rgb": [200, 120, 40, 255, 0, 60, 255, 255],
                                         "palette": [200, 120, 40, 255, 0, 60, 255, 255],
                                         "gray": [40, 40, 40, 255, 200, 200, 200, 255]]
        for (kind, base64) in tagged {
            let image = try XCTUnwrap(WasabiResourceCache.decodedImage(from: try XCTUnwrap(Data(base64Encoded: base64))))
            let context = try XCTUnwrap(CGContext(
                data: nil, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 8,
                space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 2, height: 1))
            let bytes = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: 8)
            XCTAssertEqual(Array(UnsafeBufferPointer(start: bytes, count: 8)), stored[kind], kind)
        }
    }

    /// The probe says why the list bitmap did not answer, each reason in its own words.
    func testPaletteReportTellsWhyTheListBitmapDidNotAnswer() throws {
        func line(_ resources: String) throws -> String {
            let loaded = try WinampModernSkinLoader().load(from: try makeArchive(xml: """
            <WasabiXML><elements>\(resources)</elements>
            <container id="Main"><layout id="normal" w="16" h="16"/></container></WasabiXML>
            """))
            defer { loaded.teardown() }
            let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: RenderHost())
            defer { renderer.teardown() }
            return try XCTUnwrap(renderer.paletteResolutionReport().first { $0.contains("studio.list.background:") })
        }
        XCTAssertTrue(try line("").hasSuffix("undeclared"))
        XCTAssertTrue(try line(#"<bitmap id="studio.list.background" file="missing.png"/>"#).contains("no readable image"))
        XCTAssertTrue(try line(#"<bitmap id="studio.list.background" file="clear.png"/>"#).contains("transparent first pixel"))
        XCTAssertTrue(try line(#"<bitmap id="studio.list.background" file="sheet.png"/>"#).contains("first pixel -> rgb("))
    }

    /// The `<color>` path obeys `boost` too, and it is the one that decides whether a skin's
    /// sub-windows are readable. This is Anaheim's `studio-colors.xml` in miniature: every colour is
    /// declared `value="0,0,0"` and gets all of its contrast from its `boost="1"` groups, so without the
    /// lift the list text and the surface it sits on both resolve to black — the
    /// black-on-black playlist and library that made the skin unusable.
    func testBoostOneColorsStayLegibleAgainstTheirBackground() throws {
        let loaded = try WinampModernSkinLoader().load(from: try makeArchive(xml: """
        <WasabiXML>
          <gammaset id="1. black">
            <gammagroup id="text" value="1216,2048,3808" gray="0" boost="1"/>
            <gammagroup id="Base" value="-3136,-3040,-2944" gray="0" boost="1"/>
          </gammaset>
          <color id="studio.list.text" value="0,0,0" gammagroup="text"/>
          <color id="wasabi.edit.background" value="0,0,0" gammagroup="Base"/>
          <container id="main"><layout id="normal" w="100" h="100"/></container>
        </WasabiXML>
        """))
        defer { loaded.teardown() }
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: RenderHost())
        defer { renderer.teardown() }
        let palette = renderer.palette

        func component(_ color: NSColor) -> (CGFloat, CGFloat, CGFloat) {
            let c = color.usingColorSpace(.deviceRGB) ?? color
            return (c.redComponent, c.greenComponent, c.blueComponent)
        }
        let (tr, tg, tb) = component(palette.listText)
        // Black is lifted to 128 and then scaled by each amount: a light blue.
        XCTAssertEqual(tr * 255, 166, accuracy: 0.5)
        XCTAssertEqual(tg * 255, 192, accuracy: 0.5)
        XCTAssertEqual(tb * 255, 247, accuracy: 0.5)

        // The same lift, scaled down hard: the near-black surface the skin intends.
        let (br, _, bb) = component(palette.contentBackground)
        XCTAssertEqual(br * 255, 30, accuracy: 0.5)
        XCTAssertEqual(bb * 255, 36, accuracy: 0.5)

        XCTAssertGreaterThan(tb - bb, 0.5,
                             "Text must stay legible against the surface it sits on; multiplying "
                             + "collapses both to black.")
    }

    /// A `boost="1"` group halves the sprite into the upper half first, so every channel has something
    /// to scale. This is what makes Anaheim Player 01's black-template bitmaps visible.
    func testBoostOneGammaLiftsPixels() throws {
        let xml = """
        <WasabiXML>
          <elements>
            <gammaset id="only"><gammagroup id="Test" value="2048,0,0" boost="1"/></gammaset>
            <bitmap id="band.green" file="sheet.png" x="0" y="4" w="16" h="4" gammagroup="Test"/>
          </elements>
          <container id="Main">
            <layout id="normal" w="16" h="16">
              <layer id="green" image="band.green" x="0" y="0" w="16" h="16"/>
            </layout>
          </container>
        </WasabiXML>
        """
        let pixels = try render(xml: xml, size: CGSize(width: 16, height: 16))
        // (0,255,0) -> (127,254,127), then red × 1.5.
        assertColor(pixels, x: 8, y: 8, equals: [190, 254, 127],
                    "a boosted group lifts the dark channels before it scales them")
    }

    /// Winamp 5.9.2 fills a list with the first pixel of `studio.list.background`, themed, when the skin
    /// declares no `wasabi.list.background` colour; the skin's edit colour does not come into it (MMD3).
    func testListPlateIsTheFirstPixelOfTheListBackgroundBitmap() throws {
        // The cut starts on the red band's last row, so only its top row is red: a mean would be greenish.
        let bitmap = #"<bitmap id="studio.list.background" file="sheet.png" x="0" y="3" w="16" h="5" gammagroup="Test"/>"#
        let edit = #"<color id="wasabi.edit.background" value="0,0,0"/>"#
        XCTAssertEqual(try listPlate(bitmap + edit), [127, 0, 0], "themed first pixel, before the edit colour")
        XCTAssertEqual(try listPlate(bitmap + edit + #"<color id="wasabi.list.background" value="1,2,3"/>"#),
                       [1, 2, 3], "a declared list colour still wins")
        XCTAssertEqual(try listPlate(#"<bitmap id="studio.list.background" file="missing.png"/>"# + edit),
                       [0, 0, 0], "a bitmap the skin does not ship answers nothing")
    }

    /// A theme switch recolours the bitmap, so the plate follows it.
    func testListPlateFollowsTheColourTheme() throws {
        let resources = #"<bitmap id="studio.list.background" file="sheet.png" x="0" y="0" w="4" h="4" gammagroup="Test"/>"#
        XCTAssertEqual(try listPlate(resources, theme: "plain"), [255, 0, 0])
    }

    private func listPlate(_ resources: String, theme: String = "half") throws -> [Int] {
        let xml = """
        <WasabiXML>
          <elements>
            <gammaset id="half"><gammagroup id="Test" value="-2048,0,0"/></gammaset>
            <gammaset id="plain"><gammagroup id="Test" value="0,0,0"/></gammaset>
            \(resources)
          </elements>
          <container id="Main"><layout id="normal" w="16" h="16"/></container>
        </WasabiXML>
        """
        let loaded = try WinampModernSkinLoader().load(from: try makeArchive(xml: xml))
        defer { loaded.teardown() }
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: RenderHost())
        defer { renderer.teardown() }
        // Set every time: a skin's chosen theme is remembered, also from one test to the next. Coming from
        // the other theme with the palette already read, the switch has to drop what was cached.
        renderer.activateTheme(theme == "half" ? "plain" : "half")
        _ = renderer.palette
        XCTAssertTrue(renderer.activateTheme(theme))
        let color = try XCTUnwrap(renderer.palette.contentBackground.usingColorSpace(.deviceRGB))
        return [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 255).rounded()) }
    }

    /// The default colour theme is the **first gammaset in the document**, which skins name freely
    /// ("clean | orange (default)"). Choosing the alphabetically first name handed MMD3 a green theme
    /// on every launch.
    func testDefaultColorThemeIsTheFirstGammasetInDocumentOrder() throws {
        let xml = """
        <WasabiXML>
          <elements>
            <gammaset id="zulu (default)"><gammagroup id="Display" value="0,0,0"/></gammaset>
            <gammaset id="alpha"><gammagroup id="Display" value="4096,0,0"/></gammaset>
          </elements>
          <container id="Main">
            <layout id="normal" w="16" h="16"/>
          </container>
        </WasabiXML>
        """
        let loaded = try WinampModernSkinLoader().load(from: try makeArchive(xml: xml))
        defer { loaded.teardown() }
        let catalog = WasabiColorThemeCatalog(loadedSkin: loaded)
        XCTAssertEqual(catalog.activeTheme, "zulu (default)")
        XCTAssertEqual(catalog.themeNames, ["zulu (default)", "alpha"],
                       "The theme list keeps document order, as Winamp's ColorThemes list does.")
    }

    /// A `boost="0"` group scales, so a red-channel gamma on a pure-green sprite leaves it green —
    /// there is no red to scale. This is the Anexa case: real artwork tinted, never washed out.
    func testBoostZeroGammaScalesPixels() throws {
        let xml = """
        <WasabiXML>
          <elements>
            <gammaset id="only"><gammagroup id="Test" value="2048,0,0" boost="0"/></gammaset>
            <bitmap id="band.green" file="sheet.png" x="0" y="4" w="16" h="4" gammagroup="Test"/>
          </elements>
          <container id="Main">
            <layout id="normal" w="16" h="16">
              <layer id="green" image="band.green" x="0" y="0" w="16" h="16"/>
            </layout>
          </container>
        </WasabiXML>
        """
        let pixels = try render(xml: xml, size: CGSize(width: 16, height: 16))
        // Red starts at 0, ×1.5 stays 0. Green stays 255 (×1). Blue stays 0 (×1).
        assertColor(pixels, x: 8, y: 8, equals: [0, 255, 0],
                    "a scaling gamma cannot introduce red into a pure-green sprite")
    }

    /// A red band (255,0,0) under a three-channel gamma, both ways round: scaling brightens only the
    /// channel that already has signal, boosting lifts all three first.
    func testBoostDecidesWhetherDarkChannelsLightUp() throws {
        func xml(boost: String) -> String {
            """
            <WasabiXML>
              <elements>
                <gammaset id="only"><gammagroup id="Test" value="2048,1024,3072" boost="\(boost)"/></gammaset>
                <bitmap id="band.red" file="sheet.png" x="0" y="0" w="16" h="4" gammagroup="Test"/>
              </elements>
              <container id="Main">
                <layout id="normal" w="16" h="16">
                  <layer id="band" image="band.red" x="0" y="0" w="16" h="16"/>
                </layout>
              </container>
            </WasabiXML>
            """
        }
        // (255,0,0) × (1.5, 1.25, 1.75): R clamps to 255, G and B have nothing to scale.
        assertColor(try render(xml: xml(boost: "0"), size: CGSize(width: 16, height: 16)),
                    x: 8, y: 8, equals: [255, 0, 0],
                    "zero channels stay zero under multiplication")
        // (255,0,0) -> (254,127,127), then × (1.5, 1.25, 1.75).
        assertColor(try render(xml: xml(boost: "1"), size: CGSize(width: 16, height: 16)),
                    x: 8, y: 8, equals: [255, 158, 222],
                    "the lift makes dark channels visible")
    }

    // MARK: - Animated layers

    /// Scripts drive a knob as a frame *range*: `setStartFrame` / `setEndFrame` / `setSpeed` / `play`,
    /// then poll `isPlaying()`. On a layer that says `autoreplay="0"`, as MMD3's knobs do, the play
    /// head walks from start to end at the set speed and stops there.
    func testAnimatedLayerPlaysAFrameRangeAndStops() throws {
        let object = try makeAnimatedLayer(attributes: [
            "startframe": "0", "endframe": "10", "speed": "100", "playing": "1", "animstart": "1000",
            "autoreplay": "0"
        ])
        let mid = WasabiAnimation.state(of: object, frameCount: 23, clock: 1000.35)
        XCTAssertEqual(mid.frame, 3)
        XCTAssertTrue(mid.isPlaying)

        let done = WasabiAnimation.state(of: object, frameCount: 23, clock: 1002)
        XCTAssertEqual(done.frame, 10, "the play head stops on the end frame")
        XCTAssertFalse(done.isPlaying, "isPlaying() must go false so the driving timer can finish")
    }

    /// B452 — a once-only intro drawn while the window was still ordered out has spent its start;
    /// the first time the window shows it starts over. A layer a script plays (`playing`) is left alone.
    func testRestartAtFirstVisibleRestampsASelfPlayingLayerOnly() throws {
        let intro = try makeAnimatedLayer(attributes: ["autoplay": "1", "autoreplay": "0", "animstart": "5"])
        WasabiAnimation.restartAtFirstVisible(intro, clock: 90)
        XCTAssertEqual(intro.attributes["animstart"], "90.0")
        let scripted = try makeAnimatedLayer(attributes: ["playing": "1", "animstart": "5"])
        WasabiAnimation.restartAtFirstVisible(scripted, clock: 90)
        XCTAssertEqual(scripted.attributes["animstart"], "5")
        let unstamped = try makeAnimatedLayer(attributes: ["autoplay": "1"])
        WasabiAnimation.restartAtFirstVisible(unstamped, clock: 90)
        XCTAssertNil(unstamped.attributes["animstart"], "an undrawn layer is stamped by its first draw")
    }

    /// B256 — an unranged `play()` loops, unless the layer says `autoreplay="0"`: then it plays once
    /// to the last frame and stops, so its `onStop` arrives (Moon Groove's PLAY/PAUSE/STOP status).
    func testAnUnrangedPlayWithoutAutoreplayStopsOnTheLastFrame() throws {
        let once = try makeAnimatedLayer(attributes: [
            "autoreplay": "0", "speed": "100", "playing": "1", "animstart": "1000"
        ])
        XCTAssertEqual(WasabiAnimation.state(of: once, frameCount: 5, clock: 1000.25).frame, 2)
        let done = WasabiAnimation.state(of: once, frameCount: 5, clock: 1001)
        XCTAssertEqual(done.frame, 4)
        XCTAssertFalse(done.isPlaying)

        let looping = try makeAnimatedLayer(attributes: ["speed": "100", "playing": "1", "animstart": "1000"])
        let wrapped = WasabiAnimation.state(of: looping, frameCount: 5, clock: 1000.65)
        XCTAssertEqual(wrapped.frame, 1, "with no autoreplay=\"0\" it is still the classic loop")
        XCTAssertTrue(wrapped.isPlaying)
    }

    /// B280 — a markup self-play starts when first shown, not at uptime 0: Official_Zwan_Skin's
    /// once-only intro strips were over before the window opened. A `play()` stamp is never moved.
    func testAMarkupSelfPlayStartsWhenFirstShown() throws {
        let intro = try makeAnimatedLayer(attributes: ["autoplay": "1", "autoreplay": "0", "speed": "100"])
        WasabiAnimation.stampFirstShow(intro, clock: 1000)
        WasabiAnimation.stampFirstShow(intro, clock: 2000)
        XCTAssertEqual(WasabiAnimation.state(of: intro, frameCount: 5, clock: 1000.25).frame, 2)
        XCTAssertEqual(WasabiAnimation.state(of: intro, frameCount: 5, clock: 1001).frame, 4)

        let played = try makeAnimatedLayer(attributes: ["autoplay": "1", "playing": "1", "animstart": "500"])
        WasabiAnimation.stampFirstShow(played, clock: 1000)
        XCTAssertEqual(played.attributes["animstart"], "500")
    }

    /// A knob turned down runs the range backwards.
    func testAnimatedLayerPlaysAFrameRangeBackwards() throws {
        let object = try makeAnimatedLayer(attributes: [
            "startframe": "20", "endframe": "5", "speed": "100", "playing": "1", "animstart": "1000",
            "autoreplay": "0"
        ])
        XCTAssertEqual(WasabiAnimation.state(of: object, frameCount: 23, clock: 1000.55).frame, 15)
        XCTAssertEqual(WasabiAnimation.state(of: object, frameCount: 23, clock: 1009).frame, 5)
    }

    /// Without `autoreplay="0"` a range replays: Hitchhikers_Guide sets its robot's whole sheet as the
    /// range, `play()`s it on a click or in `onPlay`, and stops it from a 20 s timer and `onStop`.
    func testAFrameRangeReplaysUnlessAutoreplayIsOff() throws {
        let robot = try makeAnimatedLayer(attributes: [
            "startframe": "0", "endframe": "11", "speed": "70", "playing": "1", "animstart": "1000"
        ])
        let wrapped = WasabiAnimation.state(of: robot, frameCount: 12, clock: 1000 + 0.07 * 14 + 0.01)
        XCTAssertEqual(wrapped.frame, 2, "past the end frame it starts the range again")
        XCTAssertTrue(wrapped.isPlaying)
    }

    /// `stop()` (an explicit `playing="0"`) wins over the XML's `autoplay`, so a script can freeze a
    /// layer the skin declared as self-playing.
    func testExplicitPlayingStateOverridesAutoplay() throws {
        let object = try makeAnimatedLayer(attributes: ["autoplay": "1", "playing": "0", "frame": "4"])
        let state = WasabiAnimation.state(of: object, frameCount: 23, clock: 5000)
        XCTAssertEqual(state.frame, 4)
        XCTAssertFalse(state.isPlaying)
    }

    // MARK: - Scene culling

    /// Skins park objects outside the layout to hide them. MMD3 keeps a dummy volume slider at
    /// (400,400) whose `thumb` is the 44×1012 knob *sheet*, and a slider centres its thumb on its
    /// track — so an unculled object painted a column of knobs down the window.
    func testObjectOutsideItsParentIsCulledWithItsSubtree() throws {
        let xml = """
        <WasabiXML>
          <elements>
            <bitmap id="band.green" file="sheet.png" x="0" y="4" w="16" h="4"/>
          </elements>
          <groupdef id="probe.group">
            <layer id="child" image="band.green" x="0" y="0" w="4" h="4"/>
          </groupdef>
          <container id="Main">
            <layout id="normal" w="16" h="16">
              <layer id="onscreen" image="band.green" x="0" y="0" w="4" h="4"/>
              <group id="probe.group" x="400" y="400" w="8" h="8"/>
            </layout>
          </container>
        </WasabiXML>
        """
        let loaded = try WinampModernSkinLoader().load(from: try makeArchive(xml: xml))
        defer { loaded.teardown() }
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: RenderHost())
        defer { renderer.teardown() }

        let ids = renderer.sceneNodes().compactMap { $0.object.xmlID }
        XCTAssertTrue(ids.contains("onscreen"))
        XCTAssertFalse(ids.contains("probe.group"), "an off-layout object draws nothing")
        XCTAssertFalse(ids.contains("child"), "and neither do its children")
    }

    // MARK: - Script robustness

    /// Winamp ignores a call on a null object; skins ship with them. MMD3 checks menu commands from a
    /// function that also runs before the menu is built, and throwing there aborted the rest of
    /// `onScriptLoaded` — every drawer, knob, and LED it had yet to wire up.
    func testMethodCallOnANullObjectIsANoOp() throws {
        var code = Data()
        code.append(pushVariable(2))            // an integer variable, not an object
        code.append(callMethod(0))              // v2.getId()
        code.append(assignToVariable(1))        // stash the (null) result
        let program = try MakiBytecodeParser().parse(makeScript(code: code, methodName: "getid"),
                                                     source: WalSourceLocation(path: "/null.maki"))
        let dispatcher = NoOpDispatcher()
        let interpreter = MakiInterpreter(dispatcher: dispatcher)
        XCTAssertNoThrow(try interpreter.execute(program: program, at: 0),
                         "a null receiver must not abort the event")
        XCTAssertEqual(program.variables[1].value.stringValue, "")
    }

    // MARK: - Helpers

    private func makeAnimatedLayer(attributes: [String: String]) throws -> WasabiObject {
        let attributePairs = attributes.map { "\($0.key)=\"\($0.value)\"" }.joined(separator: " ")
        let xml = """
        <WasabiXML>
          <elements>
            <bitmap id="band.green" file="sheet.png" x="0" y="0" w="16" h="16"/>
          </elements>
          <container id="Main">
            <layout id="normal" w="16" h="16">
              <animatedlayer id="knob" image="band.green" x="0" y="0" w="4" h="4" \(attributePairs)/>
            </layout>
          </container>
        </WasabiXML>
        """
        let loaded = try WinampModernSkinLoader().load(from: try makeArchive(xml: xml))
        addTeardownBlock { loaded.teardown() }
        return try XCTUnwrap(loaded.runtime.graph.objects(xmlID: "knob").first)
    }

    private func render(xml: String, size: CGSize) throws -> [UInt8] {
        let loaded = try WinampModernSkinLoader().load(from: try makeArchive(xml: xml))
        defer { loaded.teardown() }
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: RenderHost())
        defer { renderer.teardown() }
        let width = Int(size.width)
        let height = Int(size.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height,
                                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            renderer.draw(in: context)
        }
        return pixels
    }

    /// `y` is measured from the top of the 16-wide canvas, matching the skin's coordinate system.
    private func assertColor(_ pixels: [UInt8], x: Int, y: Int, equals expected: [UInt8],
                             _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        let offset = (y * 16 + x) * 4
        let actual = Array(pixels[offset..<(offset + 3)])
        for (channel, pair) in zip(actual, expected).enumerated() {
            XCTAssertEqual(Int(pair.0), Int(pair.1), accuracy: 2,
                           "\(message) — at (\(x),\(y)) channel \(channel), got \(actual)",
                           file: file, line: line)
        }
    }

    private func makeArchive(xml: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WinampModernPhase10Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Synthetic.wal")
        let archive = try Archive(url: url, accessMode: .create)
        for (path, payload) in [("skin.xml", Data(xml.utf8)), ("sheet.png", try makeBandedPNG()),
                                ("clear.png", try makeClearPNG())] {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(payload.count),
                                 compressionMethod: .none) { position, size in
                let start = Int(position)
                guard start < payload.count else { return Data() }
                return payload.subdata(in: start..<min(payload.count, start + size))
            }
        }
        return url
    }

    /// One fully transparent pixel.
    private func makeClearPNG() throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        return try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    /// 16×16, four solid four-row bands top-to-bottom: red, green, blue, white.
    private func makeBandedPNG() throws -> Data {
        let side = 16
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        let bands: [[UInt8]] = [[255, 0, 0], [0, 255, 0], [0, 0, 255], [255, 255, 255]]
        for row in 0..<side {
            let band = bands[row / 4]
            for column in 0..<side {
                let offset = (row * side + column) * 4
                pixels[offset] = band[0]
                pixels[offset + 1] = band[1]
                pixels[offset + 2] = band[2]
                pixels[offset + 3] = 255
            }
        }
        let image = try pixels.withUnsafeMutableBytes { bytes -> CGImage in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: side, height: side,
                                                  bitsPerComponent: 8, bytesPerRow: side * 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            return try XCTUnwrap(context.makeImage())
        }
        return try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    // MARK: - Minimal MAKI assembler (mirrors the Phase 8 helpers)

    private final class NoOpDispatcher: MakiMethodDispatching {
        func signature(for method: String, classGUID: String?) -> MakiMethodSignature? {
            .init(argumentCount: 0)
        }
        func invoke(method: String, on object: MakiObjectReference, arguments: [MakiValue],
                    program: MakiProgram) throws -> MakiValue { .string("called") }
        func makeObject(classGUID: String, program: MakiProgram) throws -> MakiObjectReference {
            MakiObjectReference(.system)
        }
    }

    private func pushVariable(_ index: UInt32) -> Data {
        var data = Data([1])
        appendUInt32(index, to: &data)
        return data
    }

    private func assignToVariable(_ index: UInt32) -> Data {
        var data = Data([3])
        appendUInt32(index, to: &data)
        return data
    }

    private func callMethod(_ index: UInt32) -> Data {
        var data = Data([24])
        appendUInt32(index, to: &data)
        return data
    }

    /// One class, one method (named by the caller), three variables: v0 system object, v1 string
    /// result slot, v2 a plain integer — the stand-in for an unassigned object variable.
    private func makeScript(code: Data, methodName: String) -> Data {
        var data = Data([0x46, 0x47])
        appendUInt16(0x0403, to: &data)
        appendUInt32(23, to: &data)

        appendUInt32(1, to: &data)                                  // classes
        data.append(contentsOf: repeatElement(UInt8(0), count: 16))

        appendUInt32(1, to: &data)                                  // methods
        appendUInt16(0, to: &data)
        appendUInt16(0, to: &data)
        appendString(methodName, to: &data)

        appendUInt32(3, to: &data)                                  // variables
        appendVariable(typeOffset: 0, object: true, system: true, to: &data)
        appendVariable(typeOffset: MakiValueKind.string.rawValue, to: &data)
        appendVariable(typeOffset: MakiValueKind.integer.rawValue, initial: 5, to: &data)

        appendUInt32(0, to: &data)                                  // constants
        appendUInt32(0, to: &data)                                  // bindings
        appendUInt32(UInt32(code.count), to: &data)
        data.append(code)
        return data
    }

    private func appendVariable(typeOffset: UInt8, object: Bool = false, system: Bool = false,
                                initial: UInt16 = 0, to data: inout Data) {
        data.append(typeOffset)
        data.append(object ? 1 : 0)
        appendUInt16(0, to: &data)
        appendUInt16(initial, to: &data)
        appendUInt16(0, to: &data)
        appendUInt16(0, to: &data)
        appendUInt16(0, to: &data)
        data.append(0)
        data.append(system ? 1 : 0)
    }

    private func appendUInt16(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(truncatingIfNeeded: value))
        data.append(UInt8(truncatingIfNeeded: value >> 8))
    }

    private func appendUInt32(_ value: UInt32, to data: inout Data) {
        for shift in stride(from: 0, through: 24, by: 8) {
            data.append(UInt8(truncatingIfNeeded: value >> UInt32(shift)))
        }
    }

    private func appendString(_ value: String, to data: inout Data) {
        let bytes = Data(value.utf8)
        appendUInt16(UInt16(bytes.count), to: &data)
        data.append(bytes)
    }

    private final class RenderHost: WinampModernHost {
        var playbackState: PlaybackState = .stopped
        var currentTime: TimeInterval = 0
        var duration: TimeInterval = 0
        var volume: Double = 0.5
        var shuffleEnabled = false
        var repeatEnabled = false
        var trackTitle = ""
        var trackInfo = ""
        var spectrumLevels: [Float] = []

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
