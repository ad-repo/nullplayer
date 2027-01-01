import CoreGraphics
import XCTest
@testable import NullPlayer

/// What keeps a large window's frame cheap (`plexamp-skin-guide/reference/harness.md` § *Frame cost*): layers bounded by
/// what they paint, pictures faded before they are drawn, and a resize that doesn't wait for every frame.
final class PlexampLayerTests: XCTestCase {
    private func node(_ properties: [String: Any], _ frame: CGRect, type: String = "box", when: [String] = [], children: [PlexampSceneNode] = []) -> PlexampSceneNode {
        let n = PlexampSceneNode(node: PlexampNode(type: type, properties: properties, style: [:], children: children.map(\.node), item: nil, blocks: [:], when: when), entry: nil)
        n.frame = frame
        n.children = children
        return n
    }

    /// 200x120 points at 1x, y down, on a grey ground.
    private func window() -> CGContext {
        let c = CGContext.premultipliedSRGB(width: 200, height: 120)!
        c.setFillColor(CGColor(gray: 0.3, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        c.translateBy(x: 0, y: 120)
        c.scaleBy(x: 1, y: -1)
        return c
    }

    private func pixels(_ c: CGContext) -> [UInt8] {
        Array(UnsafeBufferPointer(start: c.data!.assumingMemoryBound(to: UInt8.self), count: c.bytesPerRow * c.height))
    }

    private func worst(_ a: CGContext, _ b: CGContext) -> Int { zip(pixels(a), pixels(b)).map { abs(Int($0) - Int($1)) }.max() ?? 0 }

    /// Crossbar's transport row: keys turned in 3D, one blurred, under a shadow. Its layer was the whole window.
    func testAGroupHoldingTurnedBlurredAndShadowedNodesIsBounded() throws {
        let renderer = PlexampRenderer(skin: try PlexampSkinDefault.skin(), shaders: nil)
        let dc = PlexampDrawContext(cg: window(), pixelScale: 1)
        let key = CGRect(x: 500, y: 500, width: 44, height: 44)
        func area(_ properties: [String: Any]) -> CGRect? {
            renderer.layerArea(node([:], key, children: [node(properties, key)]), reach: 0, dc)
        }
        let turned = try XCTUnwrap(area(["rotateY": "=turn", "perspective": 300.0]))
        XCTAssertTrue(turned.contains(key))
        XCTAssertLessThan(turned.width, 100)
        // Every angle's corners are inside, whatever the expression gives as it is drawn.
        for turn in stride(from: 0.0, to: 1, by: 0.05) {
            for p in PlexampPerspective.project([CGPoint(x: 500, y: 500), CGPoint(x: 544, y: 500), CGPoint(x: 544, y: 544), CGPoint(x: 500, y: 544)],
                                                centre: CGPoint(x: 522, y: 522), rotateX: turn, rotateY: turn, perspective: 300) {
                XCTAssertTrue(turned.contains(p), "\(turn): \(p)")
            }
        }
        XCTAssertTrue(try XCTUnwrap(area(["blur": 10.0])).contains(key.insetBy(dx: -30, dy: -30)))
        XCTAssertTrue(try XCTUnwrap(area(["shadow": "#000000", "shadowBlur": 6.0, "shadowY": 2.0])).contains(key.insetBy(dx: -14, dy: -14)))
        XCTAssertNil(area(["blur": "=en * 100.0"]), "a blur worked out as it is drawn has no bound")
        XCTAssertNil(area(["rotateY": 0.1, "perspective": 40.0]), "a turn that comes near the eye has none either")
    }

    /// A turned node drawn `stretch` times wider: its bound takes that in, and an expression's stretch has none.
    func testAStretchedTurnedNodeIsBoundedAsWideAsItIsDrawn() throws {
        let renderer = PlexampRenderer(skin: try PlexampSkinDefault.skin(), shaders: nil)
        let dc = PlexampDrawContext(cg: window(), pixelScale: 1)
        let key = CGRect(x: 500, y: 500, width: 44, height: 44)
        func area(_ properties: [String: Any]) -> CGRect? {
            renderer.layerArea(node([:], key, children: [node(properties, key)]), reach: 0, dc)
        }
        XCTAssertTrue(try XCTUnwrap(area(["rotateY": 0.01, "perspective": 1000.0, "stretch": 3.0])).contains(CGPoint(x: 588, y: 522)))
        XCTAssertNil(area(["rotateY": 0.01, "perspective": 1000.0, "stretch": "=s"]))
    }

    func testParticlesAreGatheredOnlyWhereTheyOverlap() {
        let box = { (x: CGFloat) in CGRect(x: x, y: 0, width: 10, height: 10) }
        // The last joins the first two groups into one.
        let groups = PlexampParticles.overlapping([box(0), box(15), box(100), box(8)])
        XCTAssertEqual(groups.map(\.members).sorted { $0[0] < $1[0] }, [[0, 1, 3], [2]])
        XCTAssertEqual(PlexampParticles.overlapping((0..<300).map { box(CGFloat($0) * 20) }).count, 1)
        XCTAssertTrue(PlexampParticles.overlapping([]).isEmpty)
    }

    func testAFadedPictureLooksAsOneDrawnUnderAnAlpha() throws {
        let source = CGContext.premultipliedSRGB(width: 60, height: 40)!
        source.setFillColor(CGColor(srgbRed: 0.9, green: 0.4, blue: 0.1, alpha: 0.7))
        source.fillEllipse(in: CGRect(x: 0, y: 0, width: 60, height: 40))
        let picture = try XCTUnwrap(source.makeImage()), rect = CGRect(x: 20, y: 30, width: 60, height: 40)
        let alpha = window(), faded = window()
        alpha.setAlpha(0.35)
        alpha.draw(flipped: picture, in: rect)
        faded.draw(flipped: picture, in: rect, opacity: 0.35)
        XCTAssertLessThanOrEqual(worst(alpha, faded), 2)
        XCTAssertGreaterThan(worst(faded, window()), 20, "it was drawn")
    }

    /// Inside a transparency layer the device's origin is the layer's: bounded by the bitmap's edges, what was drawn
    /// there lost its start (the queue's first covers, Synthwave's glow).
    func testAGroupInsideATransparencyLayerIsWhole() throws {
        let renderer = PlexampRenderer(skin: try PlexampSkinDefault.skin(), shaders: nil)
        let group = CGRect(x: 90, y: 50, width: 60, height: 40)
        func paint(_ c: CGContext) { c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(group) }
        let straight = window(), layered = window()
        paint(straight)
        layered.beginTransparencyLayer(in: CGRect(x: 80, y: 40, width: 100, height: 70), auxiliaryInfo: nil)
        XCTAssertTrue(renderer.drawLayered(area: group, opacity: 1, PlexampDrawContext(cg: layered, pixelScale: 1).covered) { paint($0.cg) })
        layered.endTransparencyLayer()
        XCTAssertLessThanOrEqual(worst(straight, layered), 1)
    }

    /// Noise of every opacity, `width` x `height`: what a rounding or an offset gone wrong shows in.
    private func noise(_ width: Int, _ height: Int) -> CGImage {
        let c = CGContext.premultipliedSRGB(width: width, height: height)!
        let p = c.data!.assumingMemoryBound(to: UInt8.self)
        var seed: UInt32 = 7
        func next() -> Int { seed = seed &* 1_664_525 &+ 1_013_904_223; return Int(seed >> 24) }
        for y in 0..<height {
            for x in 0..<width {
                let q = p + y * c.bytesPerRow + x * 4, alpha = next()
                for k in 0..<3 { q[k] = UInt8(next() * alpha / 255) }
                q[3] = UInt8(alpha)
            }
        }
        return c.picture()!
    }

    private func large() -> CGContext {
        let c = CGContext.premultipliedSRGB(width: 900, height: 700)!
        c.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.7, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 900, height: 700))
        c.translateBy(x: 0, y: 700)
        c.scaleBy(x: 2, y: -2)
        return c
    }

    /// Blended straight onto the bitmap, a picture lands where Core Graphics draws it, cut by the clip and by the window.
    func testABlendedPictureLooksAsCoreGraphicsDrawsIt() {
        let picture = noise(760, 640)
        for (rect, clip) in [(CGRect(x: 20, y: 10, width: 380, height: 320), nil),
                             (CGRect(x: -30, y: -15, width: 380, height: 320), CGRect(x: 0, y: 20, width: 320, height: 290)),
                             (CGRect(x: 100, y: 60, width: 380, height: 320), nil)] as [(CGRect, CGRect?)] {
            for opacity in [1, 0.4] {
                let drawn = large(), blended = large()
                if let clip { drawn.clip(to: clip); blended.clip(to: clip) }
                drawn.draw(flipped: picture, in: rect, opacity: opacity)
                XCTAssertTrue(blended.blend(picture, in: rect, opacity: opacity), "\(rect)")
                XCTAssertLessThanOrEqual(worst(drawn, blended), 2, "\(rect) at \(opacity)")
            }
        }
        XCTAssertFalse(large().blend(noise(40, 40), in: CGRect(x: 0, y: 0, width: 20, height: 20), opacity: 1), "too small to hand out")
        let turned = large()
        turned.rotate(by: 0.1)
        XCTAssertFalse(turned.blend(picture, in: CGRect(x: 0, y: 0, width: 380, height: 320), opacity: 1))
        XCTAssertFalse(PlexampDrawContext(cg: turned, pixelScale: 2).covered.isPlain)
        XCTAssertTrue(PlexampDrawContext(cg: turned, pixelScale: 2).covered.onto(large()).isPlain, "a surface of its own is plain again")
    }

    /// A large node on its way out, itself drawn as one picture, fades with the transparency layer it goes out in: blended
    /// onto the bitmap it would show whole, under the layer.
    func testALargeNodeLeavingFades() throws {
        let renderer = PlexampRenderer(skin: try PlexampSkinDefault.skin(), shaders: nil)
        let frame = CGRect(x: 20, y: 20, width: 400, height: 300)
        let leaver = node(["animate": ["seconds": 1.0], "fill": "#FF0000", "opacity": 0.9], frame, when: ["playing"], children: [node(["fill": "#FF0000"], frame)])
        let parent = node([:], frame)
        func step(_ time: Double, _ kids: [PlexampSceneNode]) -> CGContext {
            let c = large(), dc = PlexampDrawContext(cg: c, pixelScale: 2)
            renderer.machine.inputs["realTime"] = .float(time)
            renderer.motion.beginFrame(now: time)
            renderer.drawExits(of: parent, kids, in: dc)
            for kid in kids { renderer.draw(kid, in: dc) }
            return c
        }
        // Come in and at rest, then gone from the tree.
        for time in [10, 12.0] { _ = step(time, [leaver]) }
        _ = step(12.1, [])
        let late = step(13, [])
        // Red of the middle pixel: 51 on the ground, 235 whole.
        let red = pixels(late)[350 * late.bytesPerRow + 450 * 4]
        XCTAssertGreaterThan(red, 51, "it still shows")
        XCTAssertLessThan(red, 130, "nearly gone")
    }

    func testTheDifferenceOfTwoBitmapsIsTheBoxTheyDifferIn() {
        let a = CGContext.premultipliedSRGB(width: 300, height: 260)!, b = CGContext.premultipliedSRGB(width: 300, height: 260)!
        XCTAssertEqual(a.difference(from: b), .zero)
        a.setFillColor(CGColor(gray: 1, alpha: 1))
        a.fill(CGRect(x: 40, y: 260 - 90, width: 5, height: 10)) // rows 80 to 90 from the top
        a.fill(CGRect(x: 200, y: 260 - 121, width: 1, height: 1))
        XCTAssertEqual(a.difference(from: b), CGRect(x: 40, y: 80, width: 161, height: 41))
        XCTAssertNil(a.difference(from: CGContext.premultipliedSRGB(width: 301, height: 260)!))
    }

    /// The memory of a picture let go is used again; one still held, by itself or by its context, is never written over.
    func testAHeldPictureKeepsItsMemory() throws {
        func filled(_ red: CGFloat) -> CGContext {
            let c = CGContext.premultipliedSRGB(width: 512, height: 512)!
            c.setFillColor(CGColor(srgbRed: red, green: 0, blue: 0, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
            return c
        }
        let held = try autoreleasepool { try XCTUnwrap(filled(1).picture()) }
        for _ in 0..<20 { autoreleasepool { _ = filled(0).picture() } }
        let bytes = try XCTUnwrap(held.dataProvider?.data)
        XCTAssertEqual(CFDataGetBytePtr(bytes)?[0], 255)
        let clear = CGContext.premultipliedSRGB(width: 512, height: 512)!
        XCTAssertTrue(pixels(clear).allSatisfy { $0 == 0 }, "memory used before comes back clear")
    }

    func testAResizeStepWaitsOnlyForAPictureFarFromItsSize() {
        let size = CGSize(width: 1200, height: 800)
        XCTAssertTrue(PlexampSkinMainView.passes(CGSize(width: 1100, height: 740), for: size))
        XCTAssertFalse(PlexampSkinMainView.passes(CGSize(width: 960, height: 640), for: size))
        XCTAssertFalse(PlexampSkinMainView.passes(.zero, for: size), "nothing drawn yet")
        XCTAssertEqual(PlexampSkinMainView.pixelRatio(backing: 2, resizing: true), 1)
        XCTAssertEqual(PlexampSkinMainView.pixelRatio(backing: 1, resizing: true), 1)
        XCTAssertEqual(PlexampSkinMainView.pixelRatio(backing: 2, resizing: false), 2)
    }

    /// A picture `faded` can't make (opaque, so not premultiplied RGBA) drawn under an opacity takes its alpha from the
    /// fallback's save, not the caller's context: a fill drawn after it comes out opaque.
    func testAFadeFallbackLeavesNoAlphaBehind() throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let opaque = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        opaque.setFillColor(CGColor(gray: 1, alpha: 1))
        opaque.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        let white = try XCTUnwrap(opaque.makeImage())
        XCTAssertNil(white.faded(0.5))

        let c = window()
        // The bitmap's rows run down from the top here, so user space's y 10..30 is rows 10..30.
        c.draw(flipped: white, in: CGRect(x: 100, y: 10, width: 40, height: 20), opacity: 0.5)
        c.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        c.fill(CGRect(x: 10, y: 10, width: 40, height: 20))

        let bytes = pixels(c), row = 20 * c.bytesPerRow
        let picture = Int(bytes[row + 120 * 4]), fill = Array(bytes[(row + 30 * 4)..<(row + 30 * 4 + 4)])
        XCTAssertLessThan(picture, 250, "the picture is faded")
        XCTAssertGreaterThan(picture, 100, "the picture is drawn")
        // The same fill on a window nothing was drawn on: the colour the bitmap gives red, opaque.
        let control = window()
        control.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        control.fill(CGRect(x: 10, y: 10, width: 40, height: 20))
        let alone = Array(pixels(control)[(row + 30 * 4)..<(row + 30 * 4 + 4)])
        XCTAssertEqual(fill, alone, "a fill after the fallback is as opaque as one alone")
    }

    /// A window with its user space reversed about its centre (a scale of -1), as a node turned 180 degrees is drawn in.
    private func reversed() -> CGContext {
        let c = window()
        c.translateBy(x: 100, y: 60)
        c.scaleBy(x: -1, y: -1)
        c.translateBy(x: -100, y: -60)
        return c
    }

    /// Reversed, a picture is drawn turned, so it is not copied onto the bitmap as it is: `blend` leaves that to the
    /// fallback, which draws it turned as Core Graphics does.
    func testAReversedPictureIsNotBlendedOntoTheBitmap() {
        let picture = noise(512, 512), rect = CGRect(x: 100, y: 50, width: 256, height: 256)
        XCTAssertTrue(large().blend(picture, in: rect, opacity: 1), "the same picture blends unreversed")
        let turned = large()
        turned.translateBy(x: 225, y: 175)
        turned.scaleBy(x: -1, y: -1)
        turned.translateBy(x: -225, y: -175)
        XCTAssertFalse(turned.blend(picture, in: rect, opacity: 1))
    }

    /// Reversed, a group's layer is drawn back through the same reversed space, so it would come out turned twice:
    /// the caller's transparency layer draws it once.
    func testAGroupInAReversedSpaceIsDrawnOnce() {
        let renderer = PlexampRenderer(skin: try! PlexampSkinDefault.skin(), shaders: nil)
        let group = CGRect(x: 20, y: 10, width: 60, height: 40)
        func paint(_ c: CGContext) { c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 20, y: 10, width: 20, height: 10)) }
        let direct = reversed()
        paint(direct)
        let layered = reversed(), dc = PlexampDrawContext(cg: layered, pixelScale: 1).covered
        if !renderer.drawLayered(area: group, opacity: 1, dc, { paint($0.cg) }) {
            layered.beginTransparencyLayer(in: group, auxiliaryInfo: nil)
            paint(layered)
            layered.endTransparencyLayer()
        }
        XCTAssertLessThanOrEqual(worst(direct, layered), 1)
    }

    /// A scrolling box's fade is kept for the places it was drawn at; a box scaled about its centre comes out at its
    /// own scale, not the kept one (a 100x100 box clipped to its viewport: both scales fill the same device pixels).
    func testAScrolledBoxFadesAtItsOwnScale() throws {
        let skin = try PlexampSkinDefault.skin()
        let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        let row = node(["fill": "#FF0000"], CGRect(x: 0, y: 0, width: 100, height: 100))
        let box = node([:], frame, children: [row])
        func drawn(_ renderer: PlexampRenderer, scale: CGFloat) -> CGContext {
            let c = CGContext.premultipliedSRGB(width: 100, height: 100)!
            c.clip(to: CGRect(x: 0, y: 0, width: 100, height: 100))
            c.setFillColor(CGColor(gray: 0.3, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            c.translateBy(x: 0, y: 100)
            c.scaleBy(x: 1, y: -1)
            c.translateBy(x: 50, y: 50)
            c.scaleBy(x: scale, y: scale)
            c.translateBy(x: -50, y: -50)
            var dc = PlexampDrawContext(cg: c, pixelScale: 1)
            dc.scrollBox = (node: ObjectIdentifier(box.node), frame: frame, offset: 0, fade: 100)
            renderer.draw(box, in: dc)
            return c
        }
        let kept = PlexampRenderer(skin: skin, shaders: nil)
        _ = drawn(kept, scale: 1)
        let again = drawn(kept, scale: 2), fresh = drawn(PlexampRenderer(skin: skin, shaders: nil), scale: 2)
        XCTAssertLessThanOrEqual(worst(again, fresh), 2)
    }

    /// A `w`x`h` window at 1x, y down, grey, reversed about its centre when `reversed` (a node turned 180 degrees).
    private func canvas(_ w: Int, _ h: Int, reversed: Bool) -> CGContext {
        let c = CGContext.premultipliedSRGB(width: w, height: h)!
        c.setFillColor(CGColor(gray: 0.3, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 1, y: -1)
        if reversed {
            c.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
            c.scaleBy(x: -1, y: -1)
            c.translateBy(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2)
        }
        return c
    }

    /// An opaque picture with no symmetry, so a turned copy of it differs from it.
    private func opaquePattern(_ w: Int, _ h: Int) -> CGContext {
        let c = CGContext.premultipliedSRGB(width: w, height: h)!
        for y in 0..<h {
            for x in 0..<w {
                let q = c.data!.advanced(by: y * c.bytesPerRow + x * 4).assumingMemoryBound(to: UInt8.self)
                q[0] = UInt8((x * 7 + y * 3) & 255); q[1] = UInt8((x * 5 ^ y * 11) & 255); q[2] = UInt8((x + y) & 255); q[3] = 255
            }
        }
        return c
    }

    /// A device-mapped picture (a GPU result, made in device pixels) lands on the device pixels it was made for at any
    /// size, reversed or not: `drawDevice` is the way to draw one, `draw(_:in:)` takes a source picture.
    func testADevicePictureLandsOnItsPixelsInAReversedSpace() {
        for (w, h, box) in [(700, 600, CGRect(x: 40, y: 30, width: 560, height: 480)), (200, 120, CGRect(x: 20, y: 10, width: 60, height: 40))] {
            let pattern = opaquePattern(Int(box.width), Int(box.height)), image = pattern.picture()!
            // Opaque, so the picture is the box's pixels as they are: copied row by row into a plain window's bitmap.
            let expected = canvas(w, h, reversed: false)
            for row in 0..<Int(box.height) {
                memcpy(expected.data! + (Int(box.minY) + row) * expected.bytesPerRow + Int(box.minX) * 4,
                       pattern.data! + row * pattern.bytesPerRow, Int(box.width) * 4)
            }
            for reversed in [false, true] {
                let drawn = canvas(w, h, reversed: reversed)
                PlexampDrawContext(cg: drawn, pixelScale: 1).drawDevice(image, at: box)
                XCTAssertEqual(worst(drawn, expected), 0, "\(w)x\(h) reversed \(reversed)")
            }
        }
    }

    /// A source picture (a node's own drawing, in its own space) is drawn turned in a reversed space, as Core Graphics
    /// draws the node there directly: `draw(_:in:)` keeps that for both sizes.
    func testASourcePictureIsTurnedWithItsSpace() {
        for (w, h) in [(700, 600), (200, 120)] {
            let frame = CGRect(x: 40, y: 30, width: CGFloat(w) * 0.8, height: CGFloat(h) * 0.7)
            let content = CGContext.premultipliedSRGB(width: Int(frame.width), height: Int(frame.height))!
            content.translateBy(x: 0, y: frame.height)
            content.scaleBy(x: 1, y: -1)
            content.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            content.fill(CGRect(x: 2, y: 3, width: 10, height: 6))
            content.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
            content.fill(CGRect(x: frame.width - 30, y: frame.height - 20, width: 12, height: 9))
            for reversed in [false, true] {
                let direct = canvas(w, h, reversed: reversed), via = canvas(w, h, reversed: reversed)
                direct.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
                direct.fill(CGRect(x: frame.minX + 2, y: frame.minY + 3, width: 10, height: 6))
                direct.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
                direct.fill(CGRect(x: frame.minX + frame.width - 30, y: frame.minY + frame.height - 20, width: 12, height: 9))
                PlexampDrawContext(cg: via, pixelScale: 1).draw(content.picture()!, in: frame)
                XCTAssertLessThanOrEqual(worst(via, direct), 2, "\(w)x\(h) reversed \(reversed)")
            }
        }
    }

    /// The foot fade kept for a scrolling box is the same while the box scrolls: its placing doesn't move with the offset.
    func testAScrolledBoxKeepsItsFootFadeWhileItScrolls() throws {
        let renderer = PlexampRenderer(skin: try PlexampSkinDefault.skin(), shaders: nil)
        let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        let box = node([:], frame, children: [node(["fill": "#FF0000"], frame)])
        func drawn(shift: CGFloat, offset: CGFloat) -> CGContext {
            let c = CGContext.premultipliedSRGB(width: 100, height: 100)!
            c.setFillColor(CGColor(gray: 0.3, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            c.translateBy(x: 0, y: 100 + shift)
            c.scaleBy(x: 1, y: -1)
            var dc = PlexampDrawContext(cg: c, pixelScale: 1)
            dc.scrollBox = (node: ObjectIdentifier(box.node), frame: frame, offset: offset, fade: 40)
            renderer.draw(box, in: dc)
            return c
        }
        _ = drawn(shift: 0.4, offset: 0)
        let first = renderer.effects.fade?.picture
        _ = drawn(shift: 0.4, offset: 13.5)
        XCTAssertTrue(renderer.effects.fade?.picture === first, "scrolling keeps the foot's fade")
    }

    /// A foot fade kept at one fraction of a pixel is not drawn at another: the same whole pixel, moved by 0.3 px more,
    /// draws the foot 0.3 px lower, and a fresh render of that is what the kept one must match.
    func testAFootFadeKeptAtOneFractionIsNotReusedAtAnother() throws {
        let skin = try PlexampSkinDefault.skin()
        let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        let box = node([:], frame, children: [node(["fill": "#FF0000"], frame)])
        func drawn(_ renderer: PlexampRenderer, shift: CGFloat) -> CGContext {
            let c = CGContext.premultipliedSRGB(width: 100, height: 100)!
            c.setFillColor(CGColor(gray: 0.3, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            c.translateBy(x: 0, y: 100 + shift)
            c.scaleBy(x: 1, y: -1)
            var dc = PlexampDrawContext(cg: c, pixelScale: 1)
            dc.scrollBox = (node: ObjectIdentifier(box.node), frame: frame, offset: 0, fade: 40)
            renderer.draw(box, in: dc)
            return c
        }
        let kept = PlexampRenderer(skin: skin, shaders: nil)
        _ = drawn(kept, shift: 0.4)
        let again = drawn(kept, shift: 0.7), fresh = drawn(PlexampRenderer(skin: skin, shaders: nil), shift: 0.7)
        XCTAssertEqual(worst(again, fresh), 0)
    }

    /// Frosted glass shows what is behind it where it is: in a space reversed or turned a quarter, and over a box
    /// hanging past the window's edge, the same pixels as the plain box over the same place.
    func testABackdropBlurShowsWhatIsBehindItInAnySpace() throws {
        guard let shaders = PlexampShaderRuntime() else { throw XCTSkip("no Metal device") }
        let renderer = PlexampRenderer(skin: try PlexampSkinDefault.skin(), shaders: shaders)
        // Two colours, so a turned or stretched backdrop differs from the right one however blurred.
        func glass(_ box: CGRect, angle: CGFloat = 0) -> CGContext {
            let c = canvas(200, 200, reversed: false)
            c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: 45, height: 200))
            c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: 200, height: 35))
            c.translateBy(x: 100, y: 100)
            if angle == .pi { c.scaleBy(x: -1, y: -1) } else if angle != 0 { c.concatenate(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)) }
            c.translateBy(x: -100, y: -100)
            let frame = box.applying(c.userSpaceToDeviceSpaceTransform.inverted())
            renderer.drawBackdropBlur(frame: frame, radius: 0, amount: 4, key: "k", PlexampDrawContext(cg: c, pixelScale: 1))
            return c
        }
        let box = CGRect(x: 20, y: 20, width: 80, height: 50), plain = glass(box)
        XCTAssertGreaterThan(worst(plain, canvas(200, 200, reversed: false)), 50, "it draws")
        XCTAssertLessThanOrEqual(worst(glass(box, angle: .pi), plain), 2, "reversed")
        XCTAssertLessThanOrEqual(worst(glass(box, angle: .pi / 2), plain), 2, "turned a quarter")
        XCTAssertLessThanOrEqual(worst(glass(CGRect(x: -40, y: 20, width: 100, height: 50)), glass(CGRect(x: 0, y: 20, width: 60, height: 50))), 2, "past the edge")
    }

    /// A wide blur kept from one space is not shown in another that covers the same pixels, but is kept through a pulse
    /// too small to see.
    func testAWideBlurKeptInOneSpaceIsNotReusedReversed() throws {
        guard let shaders = PlexampShaderRuntime() else { throw XCTSkip("no Metal device") }
        let skin = try PlexampSkinDefault.skin(), frame = CGRect(x: 60, y: 60, width: 80, height: 80)
        func drawn(_ renderer: PlexampRenderer, reversed: Bool, pulse: CGFloat = 1) -> CGContext {
            let c = canvas(200, 200, reversed: reversed)
            c.scaleBy(x: pulse, y: pulse)
            renderer.drawBlurred(frame: frame, amount: 20, key: "k", PlexampDrawContext(cg: c, pixelScale: 1)) {
                $0.cg.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
                $0.cg.fill(CGRect(x: 60, y: 60, width: 30, height: 20))
            }
            return c
        }
        let kept = PlexampRenderer(skin: skin, shaders: shaders)
        let plain = drawn(kept, reversed: false)
        let pulsed = drawn(kept, reversed: false, pulse: 1.0002)
        XCTAssertEqual(kept.effects.wideBlurs.count, 1, "kept through the pulse")
        XCTAssertLessThanOrEqual(worst(pulsed, drawn(PlexampRenderer(skin: skin, shaders: shaders), reversed: false, pulse: 1.0002)), 2)
        let again = drawn(kept, reversed: true)
        XCTAssertGreaterThan(worst(plain, again), 10, "reversed, it lies elsewhere")
        XCTAssertLessThanOrEqual(worst(again, drawn(PlexampRenderer(skin: skin, shaders: shaders), reversed: true)), 1)
    }
}
