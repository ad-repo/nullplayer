import XCTest
import ZIPFoundation
@testable import NullPlayer

/// B144 — cPro2 Styler's time and bitrate readouts drew on top of each other, and the elapsed clock
/// came back with its digits chopped off at the bottom.
///
/// Reported live on the three Styler skins: `0:30/ 4:31` with the separator sitting on the last
/// digit, the stereo icon overlapping `858kbps`, and every round digit flat-bottomed. Settled
/// against the author's own **1:1** Winamp screenshots of the skin
/// (`deviantart.com/victhor/art/cPro2-Styler-Skin-project-468424123`) rather than by reasoning: the
/// info panel is 40px there and its stereo sprite 13px, which is what makes the shot measurable.
///
/// Two independent rules came out of it.
///
/// **A `<text>` reserves two pixels on each side, and `getTextWidth()` carries them.** ClassicPro's
/// `info-text.m` puts the total time at `trackTime.getTextWidth() - 4 + 21` inside a box that starts
/// at 21 and is `getTextWidth()` wide — a deliberate 4px tuck — and lays the bitrate row out as
/// `getTextWidth() + 18` around a right-aligned `w="-5" relatw="1"`. Neither has any clearance unless
/// the number a script reads back is wider than the ink drawn from it. In the reference `2:12` is
/// 35px of ink with the `/` 2px past it, putting Winamp's `getTextWidth("2:12")` at 42 against 37.24
/// of Century Gothic advances; the bitrate row clears its icon by 4px and needs the same margin.
/// Two font sizes, two string lengths, the same +4 — so it is neither per-glyph nor size-scaled. It
/// is also what [B87](WinampModernB87Tests.swift) met from the other side: ClassicPro's SUI tab is
/// `getAutoWidth() + 14` inside `w="-15" relatw="1"` and its v2 engine `getTextWidth() + 23` inside
/// `w="-26"`, boxes 1 and 3 short of the string they were sized for — the margin, less the slack a
/// tab wants.
///
/// **A line is centred in the cell the skin declared, even when it does not fit.** The renderer
/// centred on the *face's* `ascender - descender` and clamped the offset at zero, so any line taller
/// than its box became `valign="top"`. Century Gothic reports 23.5 for a 24px cell and puts 19.3 of
/// it above the baseline against digits only 14 tall, so Styler's clock sat a pixel low in its 22px
/// box — and ClassicPro's `two.info.text.time` group is exactly 20px (`h="50" relath="2"`, half the
/// info panel), so that pixel went through the group's clip and took the bottom off every `0`, `3`
/// and `9`. `WasabiTextMetrics.lineHeight(of:)` already answers `fontsize` for `getAutoHeight()`;
/// the renderer now centres on the same number, and the offset may go negative.
///
/// The vertical scissor moved to the object's own box at the same time. It used to follow the
/// *shifted* rect, which is the same rect while the line fits and is dragged out of the box the
/// moment a negative offset exists — carrying the cut above the box with it, where BB27 and B87 both
/// say the box bounds the string.
final class WinampModernB144Tests: XCTestCase {

    // MARK: - The box margin

    /// The rule itself: a script measuring a string is told four pixels more than the ink.
    func testGetTextWidthCarriesTheBoxMargin() throws {
        let runtime = try makeRuntime()
        let label = try object(named: "label", in: runtime)
        let metrics = runtime.metrics
        let font = try XCTUnwrap(metrics.font(identifier: nil,
                                              size: WasabiTextMetrics.pointSize(of: label)) as NSFont?)

        let reported = try width(of: label, in: runtime, method: "gettextwidth")
        let ink = metrics.measuredWidth(of: "Playback Stopped", font: font)

        XCTAssertEqual(CGFloat(reported), (ink + WasabiTextMetrics.boxMargin).rounded(.up),
                       "the string, plus two pixels on each side")
    }

    /// `getAutoWidth()` is the same measurement, and ClassicPro sizes its SUI tabs from it.
    func testGetAutoWidthCarriesTheSameMargin() throws {
        let runtime = try makeRuntime()
        let label = try object(named: "label", in: runtime)

        XCTAssertEqual(try width(of: label, in: runtime, method: "getautowidth"),
                       try width(of: label, in: runtime, method: "gettextwidth"))
    }

    /// An object showing nothing measures nothing. `autowidthsource` collapses a group whose source a
    /// script has not filled in yet, and a margin around an empty string would give it a 4px box.
    func testAnEmptyStringStillMeasuresZero() throws {
        let runtime = try makeRuntime()
        let label = try object(named: "label", in: runtime)
        _ = label.setAttribute("text", value: "")

        XCTAssertEqual(try width(of: label, in: runtime, method: "gettextwidth"), 0)
    }

    /// **Measurement only.** The margin moves the boxes a script computes and never the ink inside
    /// one: a right-aligned string still ends at its box's right edge, which is where Winamp's
    /// `DT_RIGHT` puts it, and four pixels of inset here would undo the clearance the rule exists to
    /// give.
    func testTheMarginDoesNotInsetTheDrawnString() throws {
        let scene = try makeScene(canvas: CGSize(width: 120, height: 40), markup: """
              <text id="label" x="0" y="0" w="120" h="40" fontsize="16" color="255,255,255"
                    align="right" text="Xy"/>
        """)
        let ink = try XCTUnwrap(scene.inkColumns())

        XCTAssertEqual(ink.upperBound, 120, accuracy: 2, "flush against the box's right edge")
    }

    // MARK: - Vertical placement

    /// The reported chop: a line taller than its box is centred in it, so half the overflow is above
    /// the box and the digits no longer hang off the bottom.
    func testALineTallerThanItsBoxIsCentredNotTopAligned() throws {
        let scene = try makeScene(canvas: CGSize(width: 200, height: 60), markup: """
              <text id="label" x="0" y="20" w="200" h="20" fontsize="30" color="255,255,255"
                    text="0:09"/>
        """)
        let rows = try XCTUnwrap(scene.inkRows())
        let centre = (rows.lowerBound + rows.upperBound) / 2

        XCTAssertEqual(centre, 30, accuracy: 2, "the ink straddles the middle of its own box")
    }

    /// The same string in a box with room to spare is where it always was — the change is only ever
    /// about the case that does not fit.
    func testALineThatFitsIsUnmoved() throws {
        let scene = try makeScene(canvas: CGSize(width: 200, height: 60), markup: """
              <text id="label" x="0" y="10" w="200" h="40" fontsize="14" color="255,255,255"
                    text="0:09"/>
        """)
        let rows = try XCTUnwrap(scene.inkRows())
        let centre = (rows.lowerBound + rows.upperBound) / 2

        XCTAssertEqual(centre, 30, accuracy: 2, "centred in a box it fits, as before")
    }

    /// BB27 and B87's rule, which the negative offset must not take with it: the box is still what
    /// bounds a string vertically. Nothing may reach the row above it.
    func testTheBoxStillBoundsAnOverflowingLine() throws {
        let scene = try makeScene(canvas: CGSize(width: 200, height: 90), markup: """
              <text id="above" x="0" y="0"  w="200" h="30" fontsize="12" color="255,255,255"
                    text="Xy"/>
              <text id="label" x="0" y="40" w="200" h="10" fontsize="40" color="255,255,255"
                    text="0:09"/>
        """)
        let rows = try XCTUnwrap(scene.inkRows(in: 30..<90))

        XCTAssertGreaterThanOrEqual(rows.lowerBound, 40, "nothing above the box")
        XCTAssertLessThanOrEqual(rows.upperBound, 50, "nothing below it")
    }

    /// `valign` places a line that **fits**: `top` pins it to the box's top edge.
    func testAnExplicitTopAlignmentPlacesALineThatFits() throws {
        let centred = try makeScene(canvas: CGSize(width: 200, height: 60), markup: """
              <text id="label" x="0" y="10" w="200" h="40" fontsize="14" color="255,255,255"
                    text="0:09"/>
        """)
        let topped = try makeScene(canvas: CGSize(width: 200, height: 60), markup: """
              <text id="label" x="0" y="10" w="200" h="40" fontsize="14" color="255,255,255"
                    valign="top" text="0:09"/>
        """)
        let a = try XCTUnwrap(centred.inkRows())
        let b = try XCTUnwrap(topped.inkRows())

        XCTAssertLessThan(b.lowerBound, a.lowerBound,
                          "the line pinned to the top rides higher than the centred one")
    }

    /// A line **taller** than its box, in a face the **skin ships**, is centred whatever edge
    /// `valign` names. Anunaki's digital clock is the measured case: its `lcd.ttf` 60px digits in a
    /// 40px `valign="top"` box lost their bottoms pinned to the top edge, and only line up with the
    /// 25px `AM` beside them once centred.
    func testAnOversizedLineInAShippedFaceIsCentredWhateverItsVerticalAlignment() throws {
        let face = try Data(contentsOf: URL(fileURLWithPath: "/System/Library/Fonts/Supplemental/Arial.ttf"))
        let declared = #"<truetypefont id="shipped" file="shipped.ttf"/>"#
        let centred = try makeScene(canvas: CGSize(width: 200, height: 60), markup: """
              <text id="label" x="0" y="20" w="200" h="20" fontsize="30" color="255,255,255"
                    font="shipped" text="0:09"/>
        """, elements: declared, files: ["shipped.ttf": face])
        let topped = try makeScene(canvas: CGSize(width: 200, height: 60), markup: """
              <text id="label" x="0" y="20" w="200" h="20" fontsize="30" color="255,255,255"
                    font="shipped" valign="top" text="0:09"/>
        """, elements: declared, files: ["shipped.ttf": face])

        XCTAssertEqual(try XCTUnwrap(topped.inkRows()), try XCTUnwrap(centred.inkRows()))
    }

    /// …but a **system** face keeps the edge it is given, as GDI's `DT_TOP` does. ClassicPro's Now
    /// Playing rating is Arial `*****` at `fontsize="40"` in an `h="20" valign="top"` box, and the
    /// stars fit their 14px group only top-aligned; centred, the group's clip took their tops.
    func testAnOversizedLineInASystemFaceKeepsItsTopAlignment() throws {
        let centred = try makeScene(canvas: CGSize(width: 200, height: 60), markup: """
              <text id="label" x="0" y="20" w="200" h="20" fontsize="30" color="255,255,255"
                    text="0:09"/>
        """)
        let topped = try makeScene(canvas: CGSize(width: 200, height: 60), markup: """
              <text id="label" x="0" y="20" w="200" h="20" fontsize="30" color="255,255,255"
                    valign="top" text="0:09"/>
        """)

        XCTAssertGreaterThan(try XCTUnwrap(topped.inkRows()).lowerBound,
                             try XCTUnwrap(centred.inkRows()).lowerBound,
                             "pinned to the top edge, the oversized line sits lower than centred")
    }

    // MARK: - Top-aligned text (B493)

    /// The last ink row of a top-aligned line, against Winamp's screenshots: Arial 14 in
    /// wasabi_player_skin ends on row 10 of its box, and the same size in a face nobody has on row 11
    /// (cPro Satin Carbon's title). It was row 9 for both.
    func testATopAlignedLineSitsWhereWinampPutsIt() throws {
        func bottom(font: String, valign: String) throws -> CGFloat {
            let scene = try makeScene(canvas: CGSize(width: 100, height: 20), markup: """
                  <text x="0" y="0" w="100" h="20" font="\(font)" fontsize="14" text="HHH" valign="\(valign)"/>
            """)
            return try XCTUnwrap(scene.inkRows()).upperBound
        }
        XCTAssertEqual(try bottom(font: "Arial", valign: "top"), 11)
        XCTAssertEqual(try bottom(font: "no.such.font", valign: "top"), 12)
        XCTAssertEqual(try bottom(font: "no.such.font", valign: "center"), try bottom(font: "Arial", valign: "center"),
                       "a centred line is not moved")
        XCTAssertEqual(try bottom(font: "Arial", valign: "bottom"), try bottom(font: "Arial", valign: "top"),
                       "Big Bento's song info, on Winamp's screenshot")
    }

    // MARK: - A negative right padding

    /// Big Bento's title says `rightpadding="-3"` where the text it swaps with says `offsetx="-3"`.
    func testANegativeRightPaddingMovesTheTextIn() throws {
        func ink(_ attributes: String) throws -> ClosedRange<CGFloat> {
            let scene = try makeScene(canvas: CGSize(width: 100, height: 20), markup: """
                  <text x="0" y="0" w="100" h="20" font="Arial" fontsize="14" text="HHH" \(attributes)/>
            """)
            return try XCTUnwrap(scene.inkColumns())
        }
        XCTAssertEqual(try ink(#"align="right" rightpadding="-3""#), try ink(#"align="right" offsetx="-3""#))
        XCTAssertEqual(try ink(#"align="center" leftpadding="5" rightpadding="-5""#), try ink(#"align="center""#),
                       "Winamp Modern's title is centred in its display, on the skin's own screenshot")
    }

    /// Drawn and measured alike, so a box sized from the measurement fits its string.
    func testANegativeRightPaddingMeasuresAsItDraws() throws {
        func width(_ padding: String) throws -> CGFloat {
            let scene = try makeScene(canvas: CGSize(width: 100, height: 20), markup: """
                  <text id="label" x="0" y="0" h="20" fontsize="14" text="HHH" rightpadding="\(padding)"/>
            """)
            return try XCTUnwrap(scene.renderer.sceneNodes().first { $0.object.xmlID == "label" }).frame.width
        }
        XCTAssertEqual(try width("-3"), try width("3"))
        XCTAssertEqual(try width("-3"), try width("0") + 3)
    }

    // MARK: - The frame round the embedded playlist (#1260)

    /// CPro_Plasticine in miniature: a frame 3 px wide with the engine's 1 px inset inside it.
    func testThePlaylistStaysInsideTheFrameDrawnRoundIt() throws {
        let side = Self.png(width: 6, height: 4) { x, _ in x < 3 ? (40, 40, 40) : (140, 190, 80) }
        let edge = Self.png(width: 4, height: 6) { _, y in y < 3 ? (40, 40, 40) : (140, 190, 80) }
        let fill = Self.png(width: 4, height: 4) { _, _ in (140, 190, 80) }
        let elements = """
        <bitmap id="l" file="l.png"/><bitmap id="t" file="t.png"/><bitmap id="m" file="m.png"/>
        """
        func frame(left: String) throws -> CGRect {
            let scene = try makeScene(canvas: CGSize(width: 100, height: 80), markup: """
                  <grid x="0" y="0" w="100" h="80" left="\(left)" top="t" middle="m"/>
                  <windowholder id="pl" x="1" y="1" w="98" h="60" hold="guid:{45F3F7C1-A6F3-4EE6-A15E-125E92FC3F8D}"/>
            """, elements: elements, files: ["l.png": side, "t.png": edge, "m.png": fill])
            return try XCTUnwrap(scene.renderer.componentHolders().first { $0.kind == .playlist }).frame
        }
        XCTAssertEqual(try frame(left: "l"), CGRect(x: 3, y: 3, width: 96, height: 58))
        XCTAssertEqual(try frame(left: "m"), CGRect(x: 1, y: 3, width: 98, height: 58), "no border on that side")
    }

    /// The library already inside its frame's inner edge is not bled back over the border: its inset
    /// is its own box (so the plate is drawn at it), and a holder with no frame has no inset at all.
    func testALibraryInsideItsFrameIsNotBledOverIt() throws {
        let side = Self.png(width: 6, height: 4) { x, _ in x < 3 ? (40, 40, 40) : (140, 190, 80) }
        let fill = Self.png(width: 4, height: 4) { _, _ in (140, 190, 80) }
        func inset(left: String) throws -> CGRect? {
            let scene = try makeScene(canvas: CGSize(width: 100, height: 80), markup: """
                  <grid x="0" y="0" w="100" h="80" left="\(left)" middle="m"/>
                  <windowholder id="lib" x="3" y="3" w="96" h="58" hold="guid:{6B0EDF80-C9A5-11D3-9F26-00C04F39FFC6}"/>
            """, elements: "<bitmap id=\"l\" file=\"l.png\"/><bitmap id=\"m\" file=\"m.png\"/>",
                                      files: ["l.png": side, "m.png": fill])
            let node = try XCTUnwrap(scene.renderer.currentScene().first { $0.object.tag.is(.windowHolder) })
            return scene.renderer.insetFrame(of: node, kind: .library)
        }
        XCTAssertEqual(try inset(left: "l"), CGRect(x: 3, y: 3, width: 96, height: 58))
        XCTAssertNil(try inset(left: "m"), "no border on that side: the plate bleeds as before")
    }

    /// The playlist's own backing is cut back with it; a filled header beside it keeps its box. A theme
    /// switch measures the border again, since the art it was measured on is themed.
    func testOnlyThePlaylistsOwnBackingIsCutBack() throws {
        let side = Self.png(width: 6, height: 4) { x, _ in x < 3 ? (40, 40, 40) : (140, 190, 80) }
        let fill = Self.png(width: 4, height: 4) { _, _ in (140, 190, 80) }
        let scene = try makeScene(canvas: CGSize(width: 100, height: 80), markup: """
              <grid x="0" y="0" w="100" h="80" left="l" middle="m"/>
              <rect id="header" x="1" y="1" w="98" h="18" filled="1"/>
              <rect id="backing" x="1" y="20" w="98" h="58" filled="1"/>
              <windowholder id="pl" x="1" y="30" w="98" h="48" hold="guid:{45F3F7C1-A6F3-4EE6-A15E-125E92FC3F8D}"/>
        """, elements: "<bitmap id=\"l\" file=\"l.png\"/><bitmap id=\"m\" file=\"m.png\"/>",
                                  files: ["l.png": side, "m.png": fill])
        func plate(_ id: String) throws -> CGRect {
            scene.renderer.plateFrame(of: try XCTUnwrap(scene.renderer.currentScene().first { $0.object.xmlID == id }))
        }
        XCTAssertEqual(try plate("header"), CGRect(x: 1, y: 1, width: 98, height: 18))
        XCTAssertEqual(try plate("backing"), CGRect(x: 3, y: 20, width: 96, height: 58))
        XCTAssertFalse(scene.renderer.gridBorders.isEmpty)
        scene.renderer.themeDidChange()
        XCTAssertTrue(scene.renderer.gridBorders.isEmpty)
    }

    private static func png(width: Int, height: Int, _ color: (Int, Int) -> (Int, Int, Int)) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32)!
        for y in 0..<height {
            for x in 0..<width {
                let (red, green, blue) = color(x, y)
                var pixel = [red, green, blue, 255]
                rep.setPixel(&pixel, atX: x, y: y)
            }
        }
        return rep.representation(using: .png, properties: [:])!
    }

    // MARK: - Unsized bitmap text

    /// A bitmap line with no `fontsize` keeps the 13px box a short glyph row was judged at; its
    /// `fontsize` is the only thing that waives the minimum. A wrapper's own `fontsize` is a size the
    /// text states, so it waives it too, and an explicit one stays as small as the skin wrote it.
    func testUnsizedBitmapTextKeepsItsThirteenPixelBoxAndDeclaredSizeIsKept() throws {
        let scene = try makeScene(canvas: CGSize(width: 200, height: 60), markup: """
              <Wasabi:Text id="unsized" x="0" y="0" w="100" font="tiny" text="abc" valign="center"/>
              <Wasabi:Text id="declared" x="0" y="20" w="100" font="tiny" fontsize="5" text="abc"/>
              <Skin:Label id="wrapped" x="0" y="40" w="100" font="tiny" fontsize="5"/>
        """, elements: Self.tinyBitmapFont + Self.labelWrapper)
        let unsized = try XCTUnwrap(object(id: "unsized", in: scene.renderer))
        let declared = try XCTUnwrap(object(id: "declared", in: scene.renderer))
        let wrapped = try XCTUnwrap(object(id: "wrapped", in: scene.renderer))
        let wrappedLine = try XCTUnwrap(wrapped.children.first { $0.xmlID == "line" })

        XCTAssertEqual(scene.renderer.intrinsicSize(of: unsized, bitmapID: nil, parentFrame: .zero,
                                                    isRoot: false).height, 13,
                       "a bitmap line the skin sized nothing for keeps the 13px minimum")
        XCTAssertEqual(scene.renderer.intrinsicSize(of: declared, bitmapID: nil, parentFrame: .zero,
                                                    isRoot: false).height, 5,
                       "an explicitly sized bitmap line is its own cell")
        XCTAssertEqual(scene.renderer.intrinsicSize(of: wrappedLine, bitmapID: nil, parentFrame: .zero,
                                                    isRoot: false).height, 5,
                       "a size a wrapper states reaches the bitmap text and waives the minimum too")
    }

    private static let tinyBitmapFont = #"<bitmapfont id="tiny" file="tiny.png" charwidth="3" charheight="5" vspacing="0"/>"#

    private static let labelWrapper = """
    <groupdef id="custom.label" xuitag="Skin:Label" embed_xui="line">
      <Wasabi:Text id="line" fitparent="1"/>
    </groupdef>
    """

    private func object(id: String, in renderer: WasabiSceneRenderer) -> WasabiObject? {
        func walk(_ object: WasabiObject) -> WasabiObject? {
            if object.xmlID == id { return object }
            for child in object.children {
                if let hit = walk(child) { return hit }
            }
            return nil
        }
        for root in renderer.loadedSkin.runtime.graph.roots {
            if let hit = walk(root) { return hit }
        }
        return nil
    }

    // MARK: - Fixture

    private struct Scene {
        let renderer: WasabiSceneRenderer

        func inkColumns(in band: Range<Int>? = nil) -> ClosedRange<CGFloat>? {
            extent(band: band, horizontal: true)
        }

        func inkRows(in band: Range<Int>? = nil) -> ClosedRange<CGFloat>? {
            extent(band: band, horizontal: false)
        }

        private func extent(band: Range<Int>?, horizontal: Bool) -> ClosedRange<CGFloat>? {
            let width = Int(renderer.canvasSize.width)
            let height = Int(renderer.canvasSize.height)
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let context = pixels.withUnsafeMutableBytes { bytes in
                CGContext(data: bytes.baseAddress, width: width, height: height,
                          bitsPerComponent: 8, bytesPerRow: width * 4,
                          space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            }
            guard let context else { return nil }
            renderer.invalidateSceneCache()
            // `NSString.draw(in:)` needs an AppKit context to draw into; without one the TrueType
            // path silently paints nothing and every measurement here reads empty.
            let saved = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            renderer.draw(in: context)
            NSGraphicsContext.current = saved
            var low = Int.max
            var high = Int.min
            // A row index is the scene's own y: the buffer is bottom-up and the renderer draws the
            // scene top-down, and the two cancel.
            let rows = horizontal ? 0..<height : (band ?? 0..<height)
            let columns = horizontal ? (band ?? 0..<width) : 0..<width
            for y in rows where y < height {
                for x in columns where x < width && pixels[(y * width + x) * 4 + 3] > 8 {
                    let value = horizontal ? x : y
                    low = min(low, value)
                    high = max(high, value + 1)
                }
            }
            guard low <= high else { return nil }
            return CGFloat(low)...CGFloat(high)
        }
    }

    private func width(of object: WasabiObject, in runtime: WinampModernScriptRuntime,
                       method: String) throws -> Int32 {
        try runtime.invoke(method: method, on: MakiObjectReference(.gui(object.stableID)),
                           arguments: [], program: emptyProgram()).integerValue
    }

    private func makeRuntime() throws -> WinampModernScriptRuntime {
        let xml = """
        <WasabiXML>
          <container id="Main">
            <layout id="normal" w="200" h="40">
              <text id="label" x="0" y="0" w="200" h="20" fontsize="13" text="Playback Stopped"/>
            </layout>
          </container>
        </WasabiXML>
        """
        let loaded = try WinampModernSkinLoader(engineStore: nil).load(from: try makeArchive(xml: xml))
        addTeardownBlock { loaded.teardown() }
        let runtime = try WinampModernScriptRuntime(loadedSkin: loaded, host: Host())
        addTeardownBlock { runtime.teardown() }
        return runtime
    }

    private func object(named xmlID: String, in runtime: WinampModernScriptRuntime) throws
        -> WasabiObject {
        try XCTUnwrap(runtime.loadedSkin.runtime.graph.objects(xmlID: xmlID).first)
    }

    private func emptyProgram() -> MakiProgram {
        MakiProgram(version: 0x0403, classes: [], methods: [], variables: [], bindings: [],
                    instructions: [], source: WalSourceLocation(path: "/Skins/Synthetic/test.maki"),
                    ownerID: nil, parameter: nil)
    }

    private func makeScene(canvas: CGSize, markup: String, elements: String = "",
                           files: [String: Data] = [:]) throws -> Scene {
        let xml = """
        <WasabiXML>
          <elements>\(elements)</elements>
          <container id="Main">
            <layout id="normal" w="\(Int(canvas.width))" h="\(Int(canvas.height))">
        \(markup)
            </layout>
          </container>
        </WasabiXML>
        """
        let loaded = try WinampModernSkinLoader(engineStore: nil).load(from: try makeArchive(xml: xml, files: files))
        addTeardownBlock { loaded.teardown() }
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: Host(), clock: { 0 })
        addTeardownBlock { renderer.teardown() }
        return Scene(renderer: renderer)
    }

    private func makeArchive(xml: String, files: [String: Data] = [:]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WinampModernB144Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("B144-\(UUID().uuidString).wal")
        let archive = try Archive(url: url, accessMode: .create)
        for (path, payload) in files.merging(["skin.xml": Data(xml.utf8)], uniquingKeysWith: { $1 }) {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(payload.count),
                                 compressionMethod: .none) { position, size in
                let start = Int(position)
                guard start < payload.count else { return Data() }
                return payload.subdata(in: start..<min(payload.count, start + size))
            }
        }
        return url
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
