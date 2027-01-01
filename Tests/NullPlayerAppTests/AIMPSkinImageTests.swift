import CoreGraphics
import CoreImage
import Foundation
import os
import XCTest
@testable import NullPlayer

/// Pictures without a corpus: frames cut from side-by-side and stacked strips, pixels decoded on
/// first draw within the skin's budget and let go least recently drawn first, and AIMP 3.0's BMPs.
final class AIMPSkinImageTests: XCTestCase {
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

    /// Two windows drawing one picture that is not resident decode it once: the second waits for the
    /// first's decode instead of making its own. The decode sleeps on purpose: without that window the
    /// second thread can arrive after the first has finished, and the wait is never exercised.
    func testAPictureDrawnFromTwoThreadsDecodesOnce() throws {
        let decodes = OSAllocatedUnfairLock(initialState: 0)
        let picture = Self.ase(width: 10, height: 1, frames: 1, stacked: false, budget: AIMPSkinPixelBudget()) { _, _ in 1 } onDecode: {
            decodes.withLock { $0 += 1 }
            Thread.sleep(forTimeInterval: 0.1)
        }
        DispatchQueue.concurrentPerform(iterations: 2) { _ in XCTAssertNotNil(picture.frame(0)) }
        XCTAssertEqual(decodes.withLock { $0 }, 1)
    }

    /// A picture's masks are held to a byte limit, not only a count: three 16 MiB masks (a large
    /// control's, each a full-size grey picture) do not all stay, so the first is made again.
    func testAPicturesMasksAreHeldToAByteLimit() throws {
        let picture = Self.ase(width: 1, height: 1, frames: 1, stacked: false, budget: AIMPSkinPixelBudget()) { _, _ in 1 }
        var made = 0
        func mask(_ frame: Int) -> CGImage? {
            picture.mask(frame: frame, width: 4_096, height: 4_096) {
                made += 1
                return CGContext(data: nil, width: 4_096, height: 4_096, bitsPerComponent: 8, bytesPerRow: 4_096,
                                 space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage()
            }
        }
        for frame in 0..<3 { XCTAssertNotNil(mask(frame)) }
        XCTAssertNotNil(mask(0))
        XCTAssertEqual(made, 4, "the oldest mask was let go for the third")
    }

    /// Pictures drawn in another frame are let go for a new one; a frame whose own pictures pass the
    /// budget starves it instead of letting go of what it drew (which would decode them all again
    /// every frame): the picture past it draws nothing, and nothing decodes after.
    func testAFramePastTheBudgetStarvesItRatherThanDecodingEveryFrame() throws {
        let budget = AIMPSkinPixelBudget(limit: 20)
        var decodes = 0
        let pictures = (0..<4).map { _ in
            Self.ase(width: 10, height: 1, frames: 1, stacked: false, budget: budget) { _, _ in 1 } onDecode: { decodes += 1 }
        }
        budget.beginFrame()
        XCTAssertNotNil(pictures[0].frame(0))
        XCTAssertNotNil(pictures[1].frame(0))
        budget.beginFrame()
        XCTAssertNotNil(pictures[2].frame(0), "the last frame's pictures go for this one's")
        XCTAssertNotNil(pictures[1].frame(0))
        XCTAssertFalse(budget.isStarved)
        let admitted = decodes
        XCTAssertNil(pictures[3].frame(0), "a third picture in one frame: past the budget")
        XCTAssertEqual(decodes, admitted, "refused before it decodes: room is made first")
        XCTAssertTrue(budget.isStarved)
        XCTAssertNotNil(pictures[2].frame(0), "this frame's pictures stay")
        budget.beginFrame()
        let before = decodes
        XCTAssertNil(pictures[0].frame(0), "starved: nothing decodes again")
        XCTAssertEqual(decodes, before)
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

    /// Text wider than its box ends in "..." and fits it, as AIMP 5.40 draws Dark v1.7's track count
    /// of 15315 in its 34-px display ("1..."); without it the number runs out of both sides (#866).
    func testADisplaysTextTooWideForItsBoxEndsInAnEllipsis() throws {
        func inkColumns(ellipsizes: Bool) throws -> ClosedRange<Int>? {
            let context = try XCTUnwrap(CGContext(data: nil, width: 300, height: 40, bitsPerComponent: 8, bytesPerRow: 300 * 4,
                                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.translateBy(x: 0, y: 40)
            context.scaleBy(x: 1, y: -1)
            let box = CGRect(x: 100, y: 8, width: 34, height: 24)
            AIMPSkinCanvas(context: context, clock: 0).draw("15315", font: AIMPSkinFont(name: "Tahoma", height: 19, bold: false, color: 0xFFFF_FFFF),
                                                          at: CGPoint(x: box.minX, y: box.midY), centeredIn: box, overflow: ellipsizes ? .ellipsize : .clip)
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            let inked = (0..<300).filter { x in (0..<40).contains { y in bytes[y * 300 * 4 + x * 4 + 3] > 0 } }
            return inked.first.map { $0...inked.last! }
        }
        let spilled = try XCTUnwrap(inkColumns(ellipsizes: false))
        XCTAssertTrue(spilled.lowerBound < 100 && spilled.upperBound >= 134, "the whole number is wider than the box")
        let fitted = try XCTUnwrap(inkColumns(ellipsizes: true))
        XCTAssertTrue(fitted.lowerBound >= 100 && fitted.upperBound < 134, "cut to fit: \(fitted)")
    }

    /// A flat font's style bit 8 strikes its text out, as AIMP 5.40 draws it (row 64): a rule
    /// through spaces, which draw no ink of their own.
    func testAStruckOutFontRulesThroughItsText() throws {
        func inkedRows(style: Int) throws -> [Int] {
            let context = try XCTUnwrap(CGContext(data: nil, width: 100, height: 30, bitsPerComponent: 8, bytesPerRow: 100 * 4,
                                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.translateBy(x: 0, y: 30)
            context.scaleBy(x: 1, y: -1)
            let font = try XCTUnwrap(AIMPSkinFont(flat: "Tahoma,0,17,\(style)"))
            AIMPSkinCanvas(context: context, clock: 0).draw("      ", font: font, at: CGPoint(x: 10, y: 15), centeredIn: nil)
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            return (0..<30).filter { y in (0..<100).contains { x in bytes[y * 100 * 4 + x * 4 + 3] > 0 } }
        }
        XCTAssertEqual(try inkedRows(style: 0), [], "spaces draw nothing")
        let struck = try inkedRows(style: 8)
        XCTAssertFalse(struck.isEmpty, "the rule runs through them")
        XCTAssertTrue(struck.allSatisfy { (13...17).contains($0) }, "through the middle of the line, centred on 15: \(struck)")
    }

    /// Where a line starts and the room it ellipsizes to: right-aligned 4 px inside its edge, no
    /// further left than it; centred in its box; else from where it starts to the clip's edge.
    func testALinesPlacementFollowsItsAlignment() {
        let clip = CGRect(x: 10, y: 0, width: 50, height: 12)
        func place(_ width: CGFloat, box: CGRect? = nil, edge: CGRect? = nil, from x: CGFloat = 14, clip: CGRect? = clip) -> [CGFloat?] {
            let p = AIMPSkinCanvas.placement(width: width, from: x, centeredIn: box, rightOf: edge, clip: clip)
            return [p.x, p.room]
        }
        XCTAssertEqual(place(20, box: CGRect(x: 0, y: 0, width: 34, height: 12)), [7, 34], "centred in its box")
        XCTAssertEqual(place(20, edge: clip), [36, 46], "4 px in from the right")
        XCTAssertEqual(place(60, edge: clip), [10, 46], "no further left than the edge")
        XCTAssertEqual(place(20, from: 30), [30, 30], "from where it starts")
        XCTAssertEqual(place(20, clip: nil), [14, nil], "unbounded")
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
        XCTAssertEqual((1..<3_000).map { Self.blue(image.frame($0)) }, Array(repeating: [1], count: 2_999), "every frame between")
        XCTAssertEqual(Self.blue(image.frame(0)), [7], "made again once NullPlayer's frame cache started over")
    }

    /// Stretch columns of unequal width, shrunk until the narrow one goes below nothing: the pieces
    /// still drawn add up past the rect, and are cut at its edge, not drawn beside it.
    func testStretchColumnsShrunkPastOneColumnStayInsideTheRect() throws {
        let image = Self.ase(width: 100, height: 4, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             columns: [10, 1, 80, 10], fill: 1) { _, _ in 9 }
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

    /// An `ASEIMG32` whose fill byte is 1 and that names no columns repeats across a wider rect, as
    /// AIMP 5.40 draws it (its conversion writes `ACLIMG32` draw 1, tiled): Elabore's 11-px grid
    /// column fills its 188-px equalizer box as 17 columns (ad-repo/nullplayer#873).
    func testAnAIMP3PictureThatFillsByTilingRepeatsAcrossItsRect() throws {
        // A 4-px column: blue 50 at its left edge, clear after it.
        let image = Self.ase(width: 4, height: 2, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(), fill: 1) { x, _ in
            x == 0 ? 50 : 0
        }
        XCTAssertEqual(image.fill, .tile)
        XCTAssertNil(image.stretchColumns)
        let context = try XCTUnwrap(CGContext(data: nil, width: 12, height: 2, bitsPerComponent: 8, bytesPerRow: 12 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 0, y: 0, width: 12, height: 2))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let drawn = (0..<12).filter { bytes[$0 * 4 + 3] > 0 }
        XCTAssertEqual(drawn, [0, 4, 8], "the edge repeats every 4 px, not stretched to one 3-px bar")
    }

    /// AIMP 3.0's `MySknImg` counts its fill from 1, which AIMP 5.40's conversion lowers by one:
    /// 1 nine-slices (Lost Minimal's 78-px `MainClient` panel stretches down its window, not
    /// repeated every 78 px), 2 tiles (Crysis 2 Nanosuite's hex wallpaper), 3 centres. `ASEIMG32`'s
    /// counts from 0, as `ACLIMG32`'s does.
    func testAnAIMP3PictureReadsItsFillByItsHeader() {
        let fills = (0...4).map { fill in
            Self.ase(width: 2, height: 2, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(), fill: UInt8(fill),
                     tag: "MySknImg") { _, _ in 10 }.fill
        }
        XCTAssertEqual(fills, [.stretch, .stretch, .tile, .center, .stretch])
        let ase = (0...3).map { fill in
            Self.ase(width: 2, height: 2, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(), fill: UInt8(fill)) { _, _ in 10 }.fill
        }
        XCTAssertEqual(ase, [.stretch, .tile, .center, .stretch])
    }

    /// An `ASEIMG32` or `MySknImg` says at byte 22 whether it is hit on a frame's drawn pixels, then which frame:
    /// Gentator's mute switch 1 and 0, Kibtech's shuffle 1 and 6, the last of its seven; ESET NOD32's
    /// mute switch 0, its whole rect (AIMP 5.40, #1242). A frame it does not have is none.
    func testAnAIMP3PictureNamesItsHitMaskFrame() {
        for tag in ["ASEIMG32", "MySknImg"] {
            func named(_ on: UInt8, _ frame: Int) -> Int? {
                Self.ase(width: 14, height: 2, frames: 7, stacked: false, budget: AIMPSkinPixelBudget(), tag: tag, hitTest: (on, frame)) { _, _ in 10 }.namedHitFrame
            }
            XCTAssertEqual(named(1, 0), 0, tag)
            XCTAssertEqual(named(1, 6), 6, tag)
            XCTAssertNil(named(0, 6), tag)
            XCTAssertNil(named(1, 7), tag)
            XCTAssertNil(named(1, 0xFFFF_FFFF), tag)
        }
    }

    /// A centred picture with margins keeps its middle its size and stretches its margins over the
    /// rest, shared by their widths, the near one rounded (AIMP 5.40, ad-repo/nullplayer#874):
    /// Kvadro Dark's 4-px group header, sliced 1 and 1, is a rule the width of the header, not a
    /// 4-px dot in its middle.
    func testACentredPictureWithMarginsStretchesItsMarginsAndKeepsItsMiddle() throws {
        // Sliced 1 and 1: blue 10, then a 2-px middle of 20, then 30.
        let rule = Self.ase(width: 4, height: 1, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                            margins: [1, 0, 1, 0], fill: 2) { x, _ in x == 0 ? 10 : x < 3 ? 20 : 30 }
        XCTAssertEqual(rule.fill, .center)
        XCTAssertEqual(AIMPSkinCanvas.drawnRect(rule, in: CGRect(x: 0, y: 0, width: 9, height: 1)),
                       CGRect(x: 0, y: 0, width: 9, height: 1), "drawn over the whole rect")
        // 7 px to share, 3.5 each: the near margin takes 4.
        XCTAssertEqual(try Self.painted(rule, width: 9, height: 1)[0], [10, 10, 10, 10, 20, 20, 30, 30, 30])
        // Sliced 2 and 8 around a 2-px middle: in 62 px, 60 shared 12 and 48 (AIMP: 2 and 8 around
        // 10 in 120 px are 22 and 88).
        let uneven = Self.ase(width: 12, height: 1, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                              margins: [2, 0, 8, 0], fill: 2) { x, _ in x < 2 ? 10 : x < 4 ? 20 : 30 }
        let row = try Self.painted(uneven, width: 62, height: 1)[0]
        XCTAssertEqual([row.filter { $0 == 10 }.count, row.filter { $0 == 20 }.count, row.filter { $0 == 30 }.count], [12, 2, 48])
        // A rect over 4,096 px is sliced once into a cached raster, the same way round.
        let large = try Self.painted(rule, width: 100, height: 50)[25]
        XCTAssertEqual([large.filter { $0 == 10 }.count, large.filter { $0 == 20 }.count, large.filter { $0 == 30 }.count], [49, 2, 49])
    }

    /// Along a side with no margins, a centred picture with margins on the other stretches whole
    /// (AIMP 5.40 draws a 20-px picture sliced 3 and 3 across, none down, three times as tall in a
    /// 60-px rect), not at its own height in the middle.
    func testACentredPictureStretchesAlongTheSideWithoutMargins() throws {
        let image = Self.ase(width: 4, height: 2, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             margins: [1, 0, 1, 0], fill: 2) { _, y in y == 0 ? 10 : 20 }
        let rows = try Self.painted(image, width: 9, height: 6)
        // Smoothed where the two rows meet; the top and bottom reach the rect's edges.
        XCTAssertEqual([0, 1, 4, 5].map { rows[$0][4] }, [10, 10, 20, 20])
    }

    /// A stretch span of no width takes none of a wider rect's extra width: the other takes it all
    /// (Kibtech skin AIO's 20-px top panel, columns 10–19 and 20–20, fills its info bar in AIMP 5.40;
    /// centred, it left the bar bare but for one 20-px square).
    func testAStretchSpanOfNoWidthLeavesTheExtraToTheOther() throws {
        let image = Self.ase(width: 20, height: 1, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             columns: [10, 10, 20, 0], fill: 2) { x, _ in x < 10 ? 10 : 20 }
        XCTAssertEqual(image.fill, .center)
        XCTAssertNotNil(image.drawnStretch)
        let row = try Self.painted(image, width: 60, height: 1)[0]
        XCTAssertEqual(Array(row.prefix(10)), Array(repeating: 10, count: 10), "the first ten columns keep their size")
        XCTAssertEqual(Array(row.dropFirst(10)), Array(repeating: 20, count: 50), "columns 10–19 take the rest, to the right edge")
    }

    /// Stretch columns are drawn over a picture's nine-slice margins (AIMP 5.40: a 20-px test
    /// picture sliced 3 and 3 with columns 8–9 and 12–13 stretches by its columns, drawn 0 or 2).
    func testStretchColumnsWinOverMargins() throws {
        // A 6-px picture: blue 10, then a 1-px stretched column of blue 20, then blue 30; sliced 1 and 1.
        let image = Self.ase(width: 6, height: 1, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             margins: [1, 0, 1, 0], columns: [2, 1, 4, 1], fill: 0) { x, _ in x < 2 ? 10 : x < 4 ? 20 : 30 }
        XCTAssertNotNil(image.drawnStretch)
        let row = try Self.painted(image, width: 16, height: 1)[0]
        XCTAssertEqual(row.filter { $0 == 10 }.count, 2, "the left two keep their size, not the left one alone")
        XCTAssertEqual(row.last, 30)
    }

    /// An `ASEIMG32` that fills by tiling and names two columns is drawn by its columns, not tiled,
    /// as `ACLIMG32` draws them (SKUMFUK2's playlist tabs, 311×23, fill 1, columns 204 and 311).
    func testAnAIMP3PictureThatTilesStillStretchesItsColumns() throws {
        // A 6-px picture: blue 10, then a 1-px stretched column of blue 20, then blue 30.
        let image = Self.ase(width: 6, height: 1, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             columns: [2, 1, 4, 1], fill: 1) { x, _ in x < 2 ? 10 : x < 4 ? 20 : 30 }
        XCTAssertEqual(image.fill, .tile)
        XCTAssertNotNil(image.drawnStretch)
        let context = try XCTUnwrap(CGContext(data: nil, width: 16, height: 1, bitsPerComponent: 8, bytesPerRow: 16 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 0, y: 0, width: 16, height: 1))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let blue = (0..<16).map { bytes[$0 * 4 + 2] }
        XCTAssertEqual(Array(blue.prefix(2)), [10, 10], "the left two keep their size")
        XCTAssertEqual(blue.last, 30, "the right one keeps its size, at the right")
        XCTAssertEqual(blue.filter { $0 == 10 }.count, 2, "not tiled")
    }

    /// Stretch spans that fit down a tall picture and not across it are its rows: the bar keeps its
    /// top and bottom their size and runs the length of a taller rect (CyberLink PowerPlayer's
    /// 20×52 scroll track over its 303-px playlist, AIMP 5.40), not stretched whole or left out.
    func testStretchSpansThatFitOnlyDownATallPictureAreItsRows() throws {
        // Rows 0–4 blue 10, 5–11 blue 20, 12–19 blue 30; rows 5–7 and 10–12 stretch.
        let image = Self.ase(width: 4, height: 20, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             columns: [5, 2, 10, 2], fill: 1) { _, y in y < 5 ? 10 : y < 12 ? 20 : 30 }
        XCTAssertNil(image.stretchColumns, "they do not fit across a 4-px picture")
        XCTAssertNotNil(image.stretchRows)
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 60, bitsPerComponent: 8, bytesPerRow: 4 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: 60)
        context.scaleBy(x: 1, y: -1)
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 0, y: 0, width: 4, height: 60))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func blue(_ y: Int) -> UInt8 { bytes[y * 4 * 4 + 2 * 4 + 2] }
        XCTAssertEqual([0, 4].map(blue), [10, 10], "the top five rows keep their size")
        XCTAssertEqual([5, 30, 47].map(blue), [20, 20, 20], "the stretched rows and what lies between take the rest")
        XCTAssertEqual([52, 59].map(blue), [30, 30], "the bottom eight rows keep their size, at the bottom")
    }

    /// A control's mask is made at its size, which script and markup geometry let reach a million
    /// pixels a side: one past `frameSide` a side, or `decodedPixels` in all, is not made (the
    /// control draws unmasked), and one within is.
    func testAMaskPastTheFrameLimitsIsNotMade() throws {
        let pixels = Data(repeating: 255, count: 4 * 4 * 4)
        let data = AIMPTestProject.aclImage(width: 4, height: 4, pixels: pixels)
        let image = try AIMPSkinImage(data, name: "mask.img", budget: AIMPSkinPixelBudget()) { data }
        let side = CGFloat(AIMPSkinPolicy.frameSide)
        XCTAssertNotNil(AIMPSkinCanvas.mask(image, frame: 0, size: CGSize(width: 40, height: 20)))
        XCTAssertNil(AIMPSkinCanvas.mask(image, frame: 0, size: CGSize(width: side + 1, height: 1)), "a side past frameSide")
        XCTAssertNil(AIMPSkinCanvas.mask(image, frame: 0, size: CGSize(width: side, height: side)), "past decodedPixels in all")
    }

    /// A centred picture that names margins and spans that fit only down it is drawn its own width at its
    /// rect's left, stretched down it (AIMP 5.40, A187; J.R ThunderStorm's right frame, #1380).
    func testACentredPictureWithRowSpansAndMarginsStretchesDown() throws {
        let u32 = AIMPTestProject.u32
        var data = AIMPTestProject.aclImage(width: 4, height: 20, pixels: Data(repeating: 255, count: 4 * 20 * 4))
        var layt = Data([0]) + u32(1) + u32(0) + u32(5) + u32(0) + u32(5) + Data(count: 16) + Data([0])
        layt += [8, 2, 20, 0].reduce(Data()) { $0 + u32($1) }
        data += Data("layt".utf8) + u32(layt.count) + layt
        data += Data("draw".utf8) + u32(5) + u32(1) + Data([2])
        let image = try AIMPSkinImage(data, name: "test.img", budget: AIMPSkinPixelBudget()) { data }
        XCTAssertEqual(AIMPSkinCanvas.drawnRect(image, in: CGRect(x: 0, y: 0, width: 10, height: 60)), CGRect(x: 0, y: 0, width: 4, height: 60))
    }

    /// Stretch spans take the place of the margins: a tall picture that names margins and spans that
    /// fit only down it is stretched whole, neither by the margins nor by the spans as rows (AIMP
    /// 5.40, a synthetic 12×60 picture sliced 5 and 5 with spans at 20 and 40).
    func testStretchSpansTakeThePlaceOfTheMargins() throws {
        let u32 = AIMPTestProject.u32
        // Rows 0–4 blue 10, 5–11 blue 20, 12–19 blue 30, as above; sliced 5 above and 5 below.
        var pixels = Data()
        for y in 0..<20 { for _ in 0..<4 { pixels += Data([y < 5 ? 10 : y < 12 ? 20 : 30, 0, 0, 255]) } }
        var data = AIMPTestProject.aclImage(width: 4, height: 20, pixels: pixels)
        var layt = Data([0]) + u32(1) + u32(0) + u32(5) + u32(0) + u32(5) + Data(count: 16) + Data([0])
        layt += [5, 2, 10, 2].reduce(Data()) { $0 + u32($1) }
        data += Data("layt".utf8) + u32(layt.count) + layt
        let image = try AIMPSkinImage(data, name: "test.img", budget: AIMPSkinPixelBudget()) { data }
        XCTAssertEqual(image.margins, .init(), "the spans are on")
        XCTAssertNil(image.drawnStretch, "neither across a 4-px picture nor down one that names margins")
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 60, bitsPerComponent: 8, bytesPerRow: 4 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: 60)
        context.scaleBy(x: 1, y: -1)
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 0, y: 0, width: 4, height: 60))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func blue(_ y: Int) -> UInt8 { bytes[y * 4 * 4 + 2 * 4 + 2] }
        // Three times over: 0–14 blue 10, 15–35 blue 20, 36–59 blue 30. By the margins, rows 5–39
        // would be 20; by the spans, 10 would end at row 4.
        XCTAssertEqual([0, 12].map(blue), [10, 10])
        XCTAssertEqual([20, 33].map(blue), [20, 20])
        XCTAssertEqual([38, 59].map(blue), [30, 30])
    }

    /// Stretch pieces meet on whole pixels: in a rect of fractional length (Windows Media Player 8's
    /// 95.67-px thumb, W8 Light's frame) a boundary mid-pixel left two antialiased edges, a seam of
    /// alpha 191 through an opaque picture.
    func testStretchPiecesInAFractionalRectLeaveNoSeam() throws {
        let image = Self.ase(width: 4, height: 20, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             columns: [5, 2, 10, 2], fill: 1) { _, y in y < 5 ? 10 : y < 12 ? 20 : 30 }
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 60, bitsPerComponent: 8, bytesPerRow: 4 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: 60)
        context.scaleBy(x: 1, y: -1)
        // The far span ends at 51.5: between rows 51 and 52.
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 0, y: 0, width: 4, height: 59.5))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual((0..<59).filter { bytes[$0 * 4 * 4 + 2 * 4 + 3] != 255 }, [], "every whole row inside the rect is opaque")
    }

    /// A span running to the picture's edge leaves no far fixed piece: the span is then the last
    /// piece, and it ends where the rect does (59.5), not on the next whole pixel past it.
    func testAStretchSpanAtThePicturesEdgeEndsWhereTheRectDoes() throws {
        let image = Self.ase(width: 4, height: 20, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             columns: [5, 2, 15, 5], fill: 1) { _, y in y < 5 ? 10 : y < 12 ? 20 : 30 }
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 60, bitsPerComponent: 8, bytesPerRow: 4 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: 60)
        context.scaleBy(x: 1, y: -1)
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 0, y: 0, width: 4, height: 59.5))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func alpha(_ y: Int) -> UInt8 { bytes[y * 4 * 4 + 2 * 4 + 3] }
        XCTAssertEqual((0..<59).filter { alpha($0) != 255 }, [], "every whole row inside the rect is opaque")
        XCTAssertLessThan(alpha(59), 255, "row 59 is half inside the rect")
        XCTAssertGreaterThan(alpha(59), 0, "row 59 is half drawn, not left empty")
    }

    /// At a fractional scale pieces still meet on whole device pixels: at 1.5 a boundary on skin row
    /// 5 is device row 7.5, a seam through an opaque picture.
    func testStretchPiecesAtAFractionalScaleLeaveNoSeam() throws {
        let image = Self.ase(width: 4, height: 20, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             columns: [5, 2, 10, 2], fill: 1) { _, y in y < 5 ? 10 : y < 12 ? 20 : 30 }
        let context = try XCTUnwrap(CGContext(data: nil, width: 6, height: 60, bitsPerComponent: 8, bytesPerRow: 6 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: 60)
        context.scaleBy(x: 1.5, y: -1.5)
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 0, y: 0, width: 4, height: 40))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual((0..<60).filter { bytes[$0 * 6 * 4 + 3 * 4 + 3] != 255 }, [], "every device row is opaque")
    }

    /// A tiled span repeats its copies on whole device pixels too: a 3-px span at 1.5 is 4.5 device px a
    /// copy, and copies meeting mid-pixel left a 75%-opaque seam across a row of a tiled rect.
    func testTiledSpanCopiesLeaveNoSeamAtAFractionalScale() throws {
        // The 3-px span (skin columns 5–7) is 20, 60, 100; the fixed columns around it are 200, so a span
        // drawn once and stretched shows one 20-to-100 ramp, not three bright-dim cycles.
        let image = Self.ase(width: 20, height: 4, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             columns: [5, 3, 12, 3], fill: 1) { x, _ in x >= 5 && x < 8 ? UInt8(20 + 40 * (x - 5)) : 200 }
        let context = try XCTUnwrap(CGContext(data: nil, width: 60, height: 6, bitsPerComponent: 8, bytesPerRow: 60 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: 6)
        context.scaleBy(x: 1.5, y: -1.5)
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 0, y: 0, width: 40, height: 4))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let row = (0..<60).map { bytes[3 * 60 * 4 + $0 * 4 + 2] }
        XCTAssertEqual((0..<60).filter { bytes[3 * 60 * 4 + $0 * 4 + 3] != 255 }, [], "every device column of the tiled span is opaque")
        // Runs of the span's darkest column (20): one per copy. A stretched span shows the ramp once.
        let darkRuns = (0..<60).filter { row[$0] <= 25 && ($0 == 0 || row[$0 - 1] > 25) }.count
        XCTAssertGreaterThanOrEqual(darkRuns, 3, "the span repeats: its darkest column recurs in each copy")
    }

    /// A boundary that would round past the rect's edge stays where it falls: a 10-row picture with
    /// spans at rows 1 and 9 in a rect from 0.625 to 8.75 drew its middle to row 9, past the edge.
    func testARoundedBoundaryStaysInsideTheRect() throws {
        let image = Self.ase(width: 4, height: 10, frames: 1, stacked: false, budget: AIMPSkinPixelBudget(),
                             columns: [1, 1, 9, 1], fill: 1) { _, _ in 20 }
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 10, bitsPerComponent: 8, bytesPerRow: 4 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: 10)
        context.scaleBy(x: 1, y: -1)
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 0, y: 0.625, width: 4, height: 8.125))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func alpha(_ y: Int) -> UInt8 { bytes[y * 4 * 4 + 2 * 4 + 3] }
        XCTAssertLessThan(alpha(8), 255, "row 8 is three quarters inside the rect")
        XCTAssertGreaterThan(alpha(8), 0)
        XCTAssertEqual(alpha(9), 0)
    }

    /// A glass blurs as AIMP 5.40's measured: Himera 1.1's `BlurLevel` 6 running line sigma 0.6, its
    /// `BlurLevel` 8 meter glasses 0.7, W10's `BlurLevel` 100 glass 3 (a linear map gave 1.5, 2 and 25).
    func testAGlassBlursAsAIMPs() {
        XCTAssertEqual(AIMPSkinCanvas.blurSigma(level: 6), 0.6, accuracy: 0.05)
        XCTAssertEqual(AIMPSkinCanvas.blurSigma(level: 8), 0.7, accuracy: 0.05)
        XCTAssertEqual(AIMPSkinCanvas.blurSigma(level: 100), 3, accuracy: 0.05)
    }

    /// `blurred` blurs by `blurSigma(level:) * scale` pixels of the image: at scale 2 it matches a
    /// Core Image Gaussian of twice the sigma, pixel for pixel (a cover at scale 1 is the same curve).
    func testAGlassBlurIsItsSigmaTimesItsScale() throws {
        func pixels(_ image: CGImage) throws -> [UInt8] {
            let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            return Array(UnsafeBufferPointer(start: bytes, count: image.width * image.height * 4))
        }
        let context = try XCTUnwrap(CGContext(data: nil, width: 64, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 32, y: 0, width: 32, height: 8))
        let edge = try XCTUnwrap(context.makeImage())
        let source = CIImage(cgImage: edge)
        let direct = source.clampedToExtent().applyingGaussianBlur(sigma: AIMPSkinCanvas.blurSigma(level: 20) * 2)
            .cropped(to: source.extent)
        let expected = try XCTUnwrap(AIMPSkinCanvas.blurContext.createCGImage(direct, from: source.extent))
        let actual = try XCTUnwrap(AIMPSkinCanvas.blurred(edge, level: 20, scale: 2))
        XCTAssertEqual(try pixels(actual), try pixels(expected), "scale 2 blurs by twice the skin sigma")
    }

    /// `layt`'s fill byte and `draw`'s mean different things (row 115, AIMP 5.40 on a synthetic skin):
    /// both tiling, the picture tiles whole, its columns and margins unused; `layt` stretching and
    /// `draw` tiling, its columns stand and repeat their pixels (GPbasic's `MainClient.Texture`);
    /// `layt` tiling with `draw` centring keeps its columns (J.R Black on Black's scroll bar).
    func testLaytAndDrawFillsDecideColumnsAndTheirRepeat() throws {
        func acl(layt laytFill: UInt8, draw drawFill: UInt8, margins: [Int] = [0, 0, 0, 0], flags: Int = 1) -> AIMPSkinImage {
            let u32 = AIMPTestProject.u32
            let pixels = Data(repeating: 0xFF, count: 120 * 20 * 4)
            var data = AIMPTestProject.aclImage(width: 120, height: 20, pixels: pixels)
            var layt = Data([0]) + u32(1) + margins.reduce(Data()) { $0 + u32($1) } + Data(count: 16) + Data([laytFill])
            layt += [40, 10, 70, 10].reduce(Data()) { $0 + u32($1) }
            data += Data("layt".utf8) + u32(layt.count) + layt
            data += Data("draw".utf8) + u32(5) + u32(flags) + Data([drawFill])
            return try! AIMPSkinImage(data, name: "test.img", budget: AIMPSkinPixelBudget()) { data }
        }
        // Flags 3: AIMP keeps the margins and tiles only the middle, its columns off.
        let framed = acl(layt: 1, draw: 1, margins: [20, 0, 20, 0], flags: 3)
        XCTAssertEqual(framed.margins, .init(left: 20, top: 0, right: 20, bottom: 0))
        XCTAssertNil(framed.stretchColumns)
        let whole = acl(layt: 1, draw: 1, margins: [20, 0, 20, 0])
        XCTAssertNil(whole.stretchColumns, "tiled whole, its columns unused")
        XCTAssertEqual(whole.margins, .init(), "and its margins")
        XCTAssertFalse(whole.tilesSpans)
        let spans = acl(layt: 0, draw: 1)
        XCTAssertNotNil(spans.stretchColumns)
        XCTAssertTrue(spans.tilesSpans, "its columns repeat their pixels")
        let centred = acl(layt: 1, draw: 2)
        XCTAssertNotNil(centred.stretchColumns, "a tiling `layt` alone keeps the columns")
        XCTAssertFalse(centred.tilesSpans)
        XCTAssertFalse(acl(layt: 0, draw: 0).tilesSpans, "a stretched picture stretches its columns")
    }

    /// A picture whose draw byte says centred but which names stretch spans is drawn by them over the
    /// whole rect (`paint`), so that is where it is drawn (`drawnRect`): a blurred glass masked by it
    /// is clipped to the rect, not to a frame-sized middle the picture does not draw in.
    func testAStretchedCentredPictureIsDrawnOverTheWholeRect() throws {
        func acl(width: Int, height: Int, frames: Int, columns: [Int]?, flags: Int = 1) -> AIMPSkinImage {
            let u32 = AIMPTestProject.u32
            let pixels = Data(repeating: 0xFF, count: width * height * 4)
            var data = AIMPTestProject.aclImage(width: width, height: height, pixels: pixels)
            // Side by side, `frames` frames, no margins, then the fill byte and the two spans.
            var layt = Data([0]) + u32(frames) + Data(count: 32) + Data([0])
            layt += (columns ?? [0, 0, 0, 0]).reduce(Data()) { $0 + u32($1) }
            data += Data("layt".utf8) + u32(layt.count) + layt
            data += Data("draw".utf8) + u32(5) + u32(flags) + Data([2])
            return try! AIMPSkinImage(data, name: "test.img", budget: AIMPSkinPixelBudget()) { data }
        }
        let rect = CGRect(x: 0, y: 0, width: 60, height: 20)
        let stretched = acl(width: 20, height: 10, frames: 1, columns: [5, 2, 12, 2])
        XCTAssertEqual(stretched.fill, .center)
        XCTAssertNotNil(stretched.drawnStretch)
        XCTAssertEqual(AIMPSkinCanvas.drawnRect(stretched, in: rect), rect)

        let centred = acl(width: 20, height: 10, frames: 1, columns: nil)
        XCTAssertEqual(AIMPSkinCanvas.drawnRect(centred, in: rect), CGRect(x: 20, y: 5, width: 20, height: 10))
        // Frames side by side each take the columns (AIMP 5.40 stretches a two-frame strip's first
        // frame by them).
        let strip = acl(width: 40, height: 10, frames: 2, columns: [5, 2, 12, 2])
        // Bit 1 of `draw`'s first word turns the columns off (Terran's window frame, AIMP 5.40).
        XCTAssertNil(acl(width: 20, height: 10, frames: 1, columns: [5, 2, 12, 2], flags: 3).drawnStretch)
        XCTAssertNotNil(strip.drawnStretch)
        XCTAssertEqual(AIMPSkinCanvas.drawnRect(strip, in: rect), rect)
        // Columns that fit across the strip but not a frame are not drawn: it stays centred.
        let wide = acl(width: 40, height: 10, frames: 2, columns: [5, 2, 30, 2])
        XCTAssertNil(wide.drawnStretch)
        XCTAssertEqual(AIMPSkinCanvas.drawnRect(wide, in: rect), CGRect(x: 20, y: 5, width: 20, height: 10))
        // Spans that fit down a strip's tall frames and not across one are its rows, though the
        // whole strip is wider than they are long (WMP 12 BS's `Button53`, four 108×200 frames, rows
        // 1–22 and 174–200: AIMP 5.40 draws its hover glyph its own size in a 500-px key).
        let tall = acl(width: 40, height: 30, frames: 4, columns: [1, 4, 20, 4])
        XCTAssertEqual(tall.drawnStretch?.down, true)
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

    /// A single-frame picture drawing nothing is `firstFrameDrawsNothing` (aero_style's spectrum), not
    /// a blank first of several frames.
    func testASingleFrameBlankPictureDrawsNothingButIsNoBlankFirstFrame() {
        let image = Self.ase(width: 3, height: 4, frames: 1, stacked: false, budget: AIMPSkinPixelBudget()) { _, _ in 0 } onDecode: {}
        XCTAssertTrue(image.firstFrameDrawsNothing)
        XCTAssertFalse(image.firstFrameBlank)
    }

    func testBitmapsDecodeToPremultipliedTopDown() throws {
        // 2×2, 32 bits bottom-up: bottom row straight-alpha half-white, top row opaque red.
        let rows: [[UInt8]] = [[255, 255, 255, 128, 255, 255, 255, 128], [0, 0, 255, 255, 0, 0, 255, 255]]
        let pixels = try AIMPSkinBitmap.pixels(Data(AIMPTestProject.bitmap(width: 2, height: 2, bits: 32, rows: rows)), name: "a.bmp")
        XCTAssertEqual(Array(pixels.prefix(4)), [0, 0, 255, 255], "the top row first")
        XCTAssertEqual(Array(pixels.suffix(4)), [128, 128, 128, 128], "premultiplied")

        // All alpha bytes 0: no alpha, opaque.
        let flat = try AIMPSkinBitmap.pixels(Data(AIMPTestProject.bitmap(width: 1, height: 1, bits: 32, rows: [[10, 20, 30, 0]])), name: "b.bmp")
        XCTAssertEqual(Array(flat), [10, 20, 30, 255])

        // 24 bits, rows padded to four bytes.
        let rgb = try AIMPSkinBitmap.pixels(Data(AIMPTestProject.bitmap(width: 1, height: 1, bits: 24, rows: [[1, 2, 3, 0]])), name: "c.bmp")
        XCTAssertEqual(Array(rgb), [1, 2, 3, 255])
    }

    func testBitmapPictureTakesItsLayoutFromTheLayoutGiven() throws {
        let rows = (0..<2).map { _ in [UInt8](repeating: 9, count: 8 * 4) }
        let data = Data(AIMPTestProject.bitmap(width: 8, height: 2, bits: 32, rows: rows))
        let layout = AIMPSkinImage.Layout(frames: 4)
        let image = try AIMPSkinImage(bitmap: data, name: "AddBtn.bmp", layout: layout, budget: AIMPSkinPixelBudget()) { data }
        XCTAssertEqual(image.frameSize, CGSize(width: 2, height: 2))
        XCTAssertEqual(image.frame(3)?.width, 2)
    }

    /// A scroll thumb with nothing to stretch by keeps its own height, as AIMP 5.40 draws CyberLink
    /// PowerPlayer's 31-px thumb over a 42-row playlist; sliced, it runs the share in view.
    func testAThumbWithNothingToStretchByKeepsItsOwnHeight() throws {
        func thumb(margins: AIMPSkinImage.Margins) throws -> CGFloat {
            let data = Data(AIMPTestProject.bitmap(width: 80, height: 31, bits: 32, rows: (0..<31).map { _ in [UInt8](repeating: 9, count: 80 * 4) }))
            let picture = try AIMPSkinImage(bitmap: data, name: "Thumb.bmp", layout: AIMPSkinImage.Layout(frames: 4, margins: margins),
                                            budget: AIMPSkinPixelBudget()) { data }
            return AIMPSkinLayout.thumb(picture, length: 303, visible: 8, total: 42, top: 0, maxTop: 34).length
        }
        XCTAssertEqual(try thumb(margins: .init()), 31)
        XCTAssertEqual(try thumb(margins: .init(left: 0, top: 6, right: 0, bottom: 6)), 303 * 8 / 42, accuracy: 0.01)
    }

    /// A 0×0 picture (an `ACLIMG32` with no pixel chunk) has no height to keep, so its thumb takes the
    /// share in view as a picture-less one does; a zero-length thumb would make the bar a wheel-only area.
    func testAZeroHeightThumbKeepsTheProportionalFallback() throws {
        let data = Data("ACLIMG32".utf8) + Data(count: 8)
        let picture = try AIMPSkinImage(data, name: "Thumb.img", budget: AIMPSkinPixelBudget()) { data }
        XCTAssertEqual(picture.frameSize, .zero)
        XCTAssertEqual(AIMPSkinLayout.thumb(picture, length: 100, visible: 100, total: 1000, top: 0, maxTop: 900).length, 10)
    }

    // MARK: - Building pictures

    /// An `ASEIMG32` whose blue byte at (x, y) is `blue(x, y)`, opaque where it is not 0.
    private static func ase(width: Int, height: Int, frames: Int, stacked: Bool, budget: AIMPSkinPixelBudget, margins: [Int] = [0, 0, 0, 0],
                            columns: [Int]? = nil, fill: UInt8 = 0, tag: String = "ASEIMG32",
                            hitTest: (on: UInt8, frame: Int) = (0, 0), blue: (Int, Int) -> UInt8,
                            onDecode: @escaping () -> Void = {}) -> AIMPSkinImage {
        let data = AIMPSkinTestFixtures.ase(width: width, height: height, frames: frames, stacked: stacked, margins: margins, columns: columns,
                                            fill: fill, tag: tag, hitTest: hitTest, blue: blue)
        return try! AIMPSkinImage(data, name: "test.myimg", budget: budget) {
            onDecode()
            return data
        }
    }

    /// A plain picture stretched over a rect of more than 4,096 px paints its pixels at each quality (CYBERWAVE,
    /// #1295), twice over so a made picture is drawn again. Hard-edged at `.none`, smoothed at `.high`: the quality
    /// is in the made picture's key, so one never stands in for the other.
    func testALargePlainPictureIsPaintedAtEachQuality() throws {
        let halves = Self.ase(width: 2, height: 1, frames: 1, stacked: false, budget: AIMPSkinPixelBudget()) { x, _ in x == 0 ? 10 : 200 }
        for _ in 0..<2 {
            let hard = try Self.painted(halves, width: 100, height: 50, quality: .none)
            XCTAssertEqual(hard, Array(repeating: Array(repeating: 10, count: 50) + Array(repeating: 200, count: 50), count: 50))
            let smooth = try Self.painted(halves, width: 100, height: 50, quality: .high)[25]
            XCTAssertTrue(smooth.contains { $0 > 60 && $0 < 150 }, "smoothed between its two pixels")
        }
    }

    /// A made picture is reused, not made again, also after a long animation's worth of others (PowerPlayer
    /// cycles 411 frames, #1295).
    func testAMadePictureIsKeptThroughALongAnimation() throws {
        let frames = Self.ase(width: 2, height: 100, frames: 100, stacked: true, budget: AIMPSkinPixelBudget()) { x, y in UInt8(1 + x + y) }
        let sources = try (0..<100).map { try XCTUnwrap(frames.frame($0)) }
        func made(_ source: CGImage) throws -> CGImage {
            try XCTUnwrap(AIMPSkinCanvas.resampled(source, margins: nil, tiled: false, insideOut: false,
                                                   width: 100, height: 50, scale: 1, quality: .high))
        }
        let first = try sources.map(made)
        for (source, picture) in zip(sources, first) { XCTAssertTrue(try made(source) === picture) }
    }

    /// `image` painted into a `width`×`height` rect: each row's blue, top row first.
    private static func painted(_ image: AIMPSkinImage, width: Int, height: Int, quality: CGInterpolationQuality = .default) throws -> [[UInt8]] {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = quality
        AIMPSkinCanvas(context: context, clock: 0).paint(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<height).map { y in (0..<width).map { x in bytes[(y * width + x) * 4 + 2] } }
    }

    private static func blue(_ image: CGImage?) -> [UInt8] {
        guard let image, let data = image.dataProvider?.data as Data? else { return [] }
        return stride(from: 0, to: image.width * image.height * 4, by: 4).map { data[$0] }
    }

    /// `BI_BITFIELDS`' masks are read at bytes 54–65: a header that says it is 44 bytes and puts
    /// its rows at 58 would have its masks read from its pixels, so it does not read; a 40-byte
    /// header's masks after it, and rows after them, do.
    func testBitfieldRowsStartAfterTheMasks() throws {
        let u32 = AIMPTestProject.u32
        func bitfields(infoSize: Int, offset: Int) -> Data {
            var header = Data("BM".utf8) + u32(70) + u32(0) + u32(offset) + u32(infoSize) + u32(1) + u32(1)
            header += Data([1, 0, 32, 0]) + u32(3) + u32(4) + u32(0) + u32(0) + u32(0) + u32(0)
            let masks = u32(0xFF_0000) + u32(0xFF00) + u32(0xFF)
            return Data((header + masks + Data(repeating: 0x80, count: 70)).prefix(70))
        }
        XCTAssertThrowsError(try AIMPSkinBitmap.header(bitfields(infoSize: 44, offset: 58), name: "short.bmp")) { error in
            XCTAssertEqual((error as? AIMPSkinFinding)?.code, .entryUnreadable)
        }
        XCTAssertEqual(try AIMPSkinBitmap.header(bitfields(infoSize: 40, offset: 66), name: "plain.bmp").pixelOffset, 66)
    }

}
