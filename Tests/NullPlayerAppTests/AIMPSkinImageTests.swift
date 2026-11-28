import CoreGraphics
import Foundation
import XCTest
@testable import NullPlayer

/// Pictures without a corpus: frames cut from side-by-side and stacked strips, pixels decoded on
/// first draw within the skin's budget and let go least recently drawn first, and AIMP 3.0's BMPs.
final class AIMPSkinImageTests: XCTestCase {
    func testAClickOnAKeysClearPixelsReachesTheKeyUnderIt() throws {
        // Bento's logo: a 68-px About key, clear on its left, over its 29-px OPT key.
        let context = try XCTUnwrap(CGContext(data: nil, width: 68, height: 39, bitsPerComponent: 8, bytesPerRow: 68 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 39, y: 0, width: 29, height: 39))
        let logo = try XCTUnwrap(context.makeImage())
        let options = AIMPSkinTarget(control: .init(value: 1), name: "OPT", kind: .action(.options), rect: CGRect(x: 275, y: 127, width: 29, height: 14))
        var about = AIMPSkinTarget(control: .init(value: 2), name: "About", kind: .action(.mainAbout), rect: CGRect(x: 273, y: 117, width: 68, height: 39))
        about.pixels = AIMPAlphaMask(logo)

        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 285, y: 134))?.name, "OPT")
        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 330, y: 130))?.name, "About")
        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 300, y: 150))?.name, "About",
                       "clear with nothing under it: the key still takes it")
        about.pixels = nil
        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 285, y: 134))?.name, "About", "no picture: its rect")
    }

    /// A scroll view's own area takes the wheel but no click: a press on its bare face reaches no
    /// target (the window moves), one on a key in it the key.
    func testAClickOnAScrollViewsBareFaceReachesNoTarget() {
        let area = AIMPSkinTarget(control: .init(value: Int.min), name: "View", kind: .viewScroll(view: "View", maxTop: 50, thumb: 0),
                                  rect: CGRect(x: 0, y: 0, width: 100, height: 100))
        let key = AIMPSkinTarget(control: .init(value: 1), name: "Key", kind: .action(.options), rect: CGRect(x: 10, y: 10, width: 20, height: 20))
        XCTAssertNil(AIMPSkinTarget.topmost([area, key], at: CGPoint(x: 60, y: 60)))
        XCTAssertEqual(AIMPSkinTarget.topmost([area, key], at: CGPoint(x: 15, y: 15))?.name, "Key")
    }

    /// A target cut by what holds it is in sight only where it shows, for the wheel and drags as for clicks.
    func testAClippedTargetIsInSightOnlyWhereItShows() {
        var slider = AIMPSkinTarget(control: .init(value: 1), name: "Slider", kind: .seek, rect: CGRect(x: 0, y: 0, width: 100, height: 10))
        slider.visibleRect = CGRect(x: 0, y: 0, width: 50, height: 10)
        XCTAssertTrue(slider.isInSight(at: CGPoint(x: 20, y: 5)))
        XCTAssertFalse(slider.isInSight(at: CGPoint(x: 70, y: 5)), "the hidden half")
        XCTAssertFalse(slider.hit(CGPoint(x: 70, y: 5)))
    }

    /// A control held in a smaller one shows its tooltip only over the part that draws.
    @MainActor func testAClippedControlsTooltipCoversOnlyWhatShows() throws {
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <controls><control class="Panel" name="Holder"><properties><property name="PlaceInfo" margins="10,10,0,0" Size="50,40"/></properties>
            <controls><control class="Button" name="Child"><properties><property name="Bindings">
              <link Source="acPlayerPlay" TargetPin="Action"/><link Source="acPlayerPlay" TargetPin="Hint"/></property>
              <property name="PlaceInfo" margins="0,0,0,0" Size="100,20"/></properties></control></controls>
          </control></controls>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 100), form: nil,
                                                         host: AIMPSkinHostState(), state: AIMPSkinState()))
        let child = try XCTUnwrap(frame.namedRects["Child"])
        XCTAssertGreaterThan(child.width, 60, "the child is wider than its holder")
        XCTAssertNotNil(frame.hint(at: CGPoint(x: child.minX + 5, y: child.midY)))
        XCTAssertNil(frame.hint(at: CGPoint(x: child.minX + 70, y: child.midY)), "past the holder's edge, where it does not draw")
    }

    func testFramesOfASideBySideStripAreItsColumns() throws {
        // Three 2×1 frames side by side: each pixel's blue byte is its x.
        let image = Self.ase(width: 6, height: 1, frames: 3, stacked: false, budget: AIMPSkinPixelBudget()) { x, _ in UInt8(x) }
        XCTAssertEqual(image.frameSize, CGSize(width: 2, height: 1))
        XCTAssertEqual(Self.blue(image.frame(1)), [2, 3])
        XCTAssertEqual(Self.blue(image.frame(9)), [4, 5], "clamped to the last")
    }

    func testFramesOfAStackedStripAreItsRows() throws {
        let image = Self.ase(width: 1, height: 4, frames: 2, stacked: true, budget: AIMPSkinPixelBudget()) { _, y in UInt8(y) }
        XCTAssertEqual(Self.blue(image.frame(0)), [0, 1])
        XCTAssertEqual(Self.blue(image.frame(1)), [2, 3])
    }

    func testPicturesDecodeWhenDrawnAndTheLeastRecentlyDrawnGo() throws {
        let budget = AIMPSkinPixelBudget(limit: 20)
        var decodes = 0
        let pictures = (0..<3).map { _ in
            Self.ase(width: 10, height: 1, frames: 1, stacked: false, budget: budget) { _, _ in 1 } onDecode: { decodes += 1 }
        }
        XCTAssertEqual(budget.residentPixels, 0, "nothing decodes as the skin loads")
        XCTAssertNotNil(pictures[0].frame(0))
        XCTAssertNotNil(pictures[1].frame(0))
        XCTAssertEqual(budget.residentPixels, 20)
        XCTAssertNotNil(pictures[0].frame(0), "drawn again: resident, no decode")
        XCTAssertEqual(decodes, 2)
        XCTAssertNotNil(pictures[2].frame(0))
        XCTAssertEqual(budget.residentPixels, 20, "the third pushed out the least recently drawn")
        XCTAssertNotNil(pictures[0].frame(0))
        XCTAssertEqual(decodes, 3, "the first stayed")
        XCTAssertNotNil(pictures[1].frame(0))
        XCTAssertEqual(decodes, 4, "the second decodes again")
    }

    /// A picture released while decoded gives its charge back: left in the budget, the charge was
    /// never subtracted, and live pictures were let go early.
    func testAReleasedPictureGivesBackItsPixels() throws {
        let budget = AIMPSkinPixelBudget(limit: 100)
        do {
            let released = Self.ase(width: 10, height: 1, frames: 1, stacked: false, budget: budget) { _, _ in 1 }
            XCTAssertNotNil(released.frame(0))
            XCTAssertEqual(budget.residentPixels, 10)
        }
        let kept = Self.ase(width: 20, height: 1, frames: 1, stacked: false, budget: budget) { _, _ in 1 }
        XCTAssertNotNil(kept.frame(0))
        XCTAssertEqual(budget.residentPixels, 20)
    }

    /// A nine-sliced picture whose margins are wider than its rect keeps its corners unscaled, cut
    /// at the rect's edge: nothing is drawn beside it.
    func testNineSliceMarginsWiderThanTheRectStayInsideIt() throws {
        let image = Self.ase(width: 10, height: 10, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(), margins: [4, 0, 4, 0]) { _, _ in 9 }
        let context = try XCTUnwrap(CGContext(data: nil, width: 30, height: 10, bitsPerComponent: 8, bytesPerRow: 30 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 10, y: 0, width: 3, height: 10))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func alpha(_ x: Int) -> UInt8 { bytes[5 * 30 * 4 + x * 4 + 3] }
        XCTAssertEqual((10..<13).map(alpha), [255, 255, 255])
        XCTAssertEqual(alpha(9), 0, "the right corner does not run out past the left edge")
        XCTAssertEqual(alpha(13), 0, "the left corner does not run out past the right edge")
    }

    /// A strip of very many tiny frames makes a frame's picture as it is drawn, not every one up
    /// front: the first, the last, and past the last (clamped) each read their own pixels.
    func testAStripOfManyFramesMakesEachFrameAsItIsDrawn() throws {
        let frames = 100_000
        let image = Self.ase(width: frames, height: 1, frames: frames, stacked: false, budget: AIMPSkinPixelBudget()) { x, _ in
            x == 0 ? 7 : x == frames - 1 ? 9 : 1
        }
        XCTAssertEqual(Self.blue(image.frame(0)), [7])
        XCTAssertEqual(Self.blue(image.frame(frames - 1)), [9])
        XCTAssertEqual(Self.blue(image.frame(frames * 2)), [9], "clamped to the last")
        for i in stride(from: 1, to: 3_000, by: 1) { XCTAssertEqual(Self.blue(image.frame(i)), [1]) }
        XCTAssertEqual(Self.blue(image.frame(0)), [7], "made again once the cache started over")
    }

    /// Stretch columns of unequal width, shrunk until the narrow one goes below nothing: the pieces
    /// still drawn add up past the rect, and are cut at its edge, not drawn beside it.
    func testStretchColumnsShrunkPastOneColumnStayInsideTheRect() throws {
        let image = Self.ase(width: 100, height: 4, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             columns: [10, 1, 80, 10]) { _, _ in 9 }
        XCTAssertNotNil(image.stretchColumns)
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 4, bitsPerComponent: 8, bytesPerRow: 200 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // Widths 10, -4, 69, 5, 10: 94 pixels drawn for a 90-pixel rect.
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 50, y: 0, width: 90, height: 4))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func alpha(_ x: Int) -> UInt8 { bytes[2 * 200 * 4 + x * 4 + 3] }
        XCTAssertEqual(alpha(50), 255)
        XCTAssertEqual(alpha(139), 255)
        XCTAssertEqual((140..<145).map(alpha), [0, 0, 0, 0, 0], "nothing past the rect's right edge")
    }

    func testCoversBlurOncePerCoverAndLevel() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let cover = try XCTUnwrap(context.makeImage()), other = try XCTUnwrap(context.makeImage())
        let covers = AIMPSkinBlurredCovers()
        var made = 0
        func blur() -> CGImage? { made += 1; return cover }
        _ = covers.image(cover, level: 40, blur: blur)
        _ = covers.image(cover, level: 40, blur: blur)
        XCTAssertEqual(made, 1, "the same cover at the same level is made once")
        _ = covers.image(cover, level: 60, blur: blur)
        _ = covers.image(other, level: 40, blur: blur)
        XCTAssertEqual(made, 3, "another level or another cover is made anew")
    }

    func testFirstFrameBlankAndLastFrameFlatAreReadOnceWhenFirstAsked() {
        // Frame 0 transparent, frame 1 one opaque colour over 18 pixels.
        let budget = AIMPSkinPixelBudget()
        var decodes = 0
        let image = Self.ase(width: 3, height: 12, frames: 2, stacked: true, budget: budget) { _, y in y < 6 ? 0 : 200 } onDecode: { decodes += 1 }
        XCTAssertEqual(decodes, 0, "nothing decodes until the flags are first asked")
        XCTAssertTrue(image.firstFrameBlank)
        XCTAssertTrue(image.lastFrameFlat)
        XCTAssertNotNil(image.frame(1))
        XCTAssertEqual(decodes, 1, "the first ask decodes the picture into its budget; asking or drawing after does not again")
    }

    func testBitmapsDecodeToPremultipliedTopDown() throws {
        // 2×2, 32 bits bottom-up: bottom row straight-alpha half-white, top row opaque red.
        let rows: [[UInt8]] = [[255, 255, 255, 128, 255, 255, 255, 128], [0, 0, 255, 255, 0, 0, 255, 255]]
        let pixels = try AIMPSkinBitmap.pixels(Data(Self.bitmap(width: 2, height: 2, bits: 32, rows: rows)), name: "a.bmp")
        XCTAssertEqual(Array(pixels.prefix(4)), [0, 0, 255, 255], "the top row first")
        XCTAssertEqual(Array(pixels.suffix(4)), [128, 128, 128, 128], "premultiplied")

        // All alpha bytes 0: no alpha, opaque.
        let flat = try AIMPSkinBitmap.pixels(Data(Self.bitmap(width: 1, height: 1, bits: 32, rows: [[10, 20, 30, 0]])), name: "b.bmp")
        XCTAssertEqual(Array(flat), [10, 20, 30, 255])

        // 24 bits, rows padded to four bytes.
        let rgb = try AIMPSkinBitmap.pixels(Data(Self.bitmap(width: 1, height: 1, bits: 24, rows: [[1, 2, 3, 0]])), name: "c.bmp")
        XCTAssertEqual(Array(rgb), [1, 2, 3, 255])
    }

    func testBitmapPictureTakesItsLayoutFromMainIni() throws {
        let rows = (0..<2).map { _ in [UInt8](repeating: 9, count: 8 * 4) }
        let data = Data(Self.bitmap(width: 8, height: 2, bits: 32, rows: rows))
        let layout = AIMPSkinImage.Layout(frames: 4)
        let image = try AIMPSkinImage(bitmap: data, name: "AddBtn.bmp", layout: layout, budget: AIMPSkinPixelBudget()) { data }
        XCTAssertEqual(image.frameSize, CGSize(width: 2, height: 2))
        XCTAssertEqual(image.frame(3)?.width, 2)
    }

    // MARK: - Building pictures

    /// An `ASEIMG32` whose blue byte at (x, y) is `blue(x, y)`, opaque where it is not 0.
    private static func ase(width: Int, height: Int, frames: Int, stacked: Bool, budget: AIMPSkinPixelBudget, margins: [Int] = [0, 0, 0, 0],
                            columns: [Int]? = nil, blue: (Int, Int) -> UInt8, onDecode: @escaping () -> Void = {}) -> AIMPSkinImage {
        var header = [UInt8](repeating: 0, count: 70)
        header.replaceSubrange(0..<8, with: Array("ASEIMG32".utf8))
        func put(_ value: Int, at: Int) { for i in 0..<4 { header[at + i] = UInt8((value >> (8 * i)) & 0xFF) } }
        put(frames, at: 18)
        header[27] = stacked ? 1 : 0
        for (i, margin) in margins.enumerated() { put(margin, at: 28 + 4 * i) }
        if let columns {
            header[44] = 1
            for (i, value) in columns.enumerated() { put(value, at: 45 + 4 * i) }
        }
        put(width, at: 62)
        put(height, at: 66)
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                let b = blue(x, y)
                pixels += [b, 0, 0, b == 0 ? 0 : 255]
            }
        }
        let data = Data(header + pixels)
        return try! AIMPSkinImage(data, name: "test.myimg", budget: budget) {
            onDecode()
            return data
        }
    }

    private static func blue(_ image: CGImage?) -> [UInt8] {
        guard let image, let data = image.dataProvider?.data as Data? else { return [] }
        return stride(from: 0, to: image.width * image.height * 4, by: 4).map { data[$0] }
    }

    /// A Windows bitmap, rows bottom-up as given (each already padded).
    private static func bitmap(width: Int, height: Int, bits: Int, rows: [[UInt8]]) -> [UInt8] {
        func u32(_ v: Int) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * $0)) & 0xFF) } }
        let pixels = rows.flatMap { $0 }
        return Array("BM".utf8) + u32(54 + pixels.count) + u32(0) + u32(54)
            + u32(40) + u32(width) + u32(height) + [1, 0, UInt8(bits), 0] + u32(0) + u32(pixels.count)
            + u32(0) + u32(0) + u32(0) + u32(0) + pixels
    }
}
