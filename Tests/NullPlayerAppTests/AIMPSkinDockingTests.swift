import AppKit
import XCTest
@testable import NullPlayer

/// AIMP skin windows dock and snap by their visible edges (`WindowManager.dockingFrame(of:)`), inside
/// the soft shadow a skin draws around its frame, as AIMP 5.40 does: two windows' frame lines meet,
/// their windows overlapping by both margins. Every other window's docking frame is its frame.
@MainActor
final class AIMPSkinDockingTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
        super.tearDown()
    }

    /// A4 3.2's margins, measured on its forms: 7 above and below, 8 left, 12 right.
    private let a4 = NSEdgeInsets(top: 7, left: 8, bottom: 7, right: 12)

    /// Kantaris's speakers docked either side of its deck, and a form apart below it: from 50 % to
    /// 100 % UI size the speakers stay flush to the grown deck's edges and the gap below doubles.
    func testFormsKeepTheirPlaceFromTheDeckAsTheUIScaleChanges() {
        let half = NSRect(x: 400, y: 500, width: 330, height: 100)
        let left = NSRect(x: 280, y: 500, width: 120, height: 100), right = NSRect(x: 730, y: 500, width: 120, height: 100)
        let below = NSRect(x: 450, y: 380, width: 200, height: 80)
        func place(_ frame: NSRect) -> CGPoint { CGPoint(x: frame.minX - half.minX, y: frame.maxY - half.maxY) }
        // The deck grows from its top-left corner, as `fit` holds it.
        let full = NSRect(x: half.minX, y: half.maxY - 200, width: 660, height: 200)
        let kept = { (frame: NSRect) in
            AIMPSkinFormWindowMaterializer.kept(place(frame), by: 2, beside: full, size: NSSize(width: frame.width * 2, height: frame.height * 2))
        }
        XCTAssertEqual(kept(left).maxX, full.minX, "left speaker flush")
        XCTAssertEqual(kept(left).maxY, full.maxY)
        XCTAssertEqual(kept(right).minX, full.maxX, "right speaker flush")
        XCTAssertEqual(full.minY - kept(below).maxY, 2 * (half.minY - below.maxY), "gap below doubled")
        XCTAssertEqual(kept(below).minX - full.minX, 2 * (below.minX - half.minX))
    }

    func testTheDockingFrameIsTheFrameLessItsMargins() {
        let frame = NSRect(x: 100, y: 200, width: 300, height: 150)
        let docking = DockingGeometry.dockingFrame(frame, insets: a4)
        XCTAssertEqual(docking, NSRect(x: 108, y: 207, width: 280, height: 136), "y up: the bottom margin raises the origin")
        XCTAssertEqual(DockingGeometry.windowFrame(forDockingFrame: docking, insets: a4), frame)
        XCTAssertEqual(DockingGeometry.dockingFrame(frame, insets: NSEdgeInsets()), frame, "no margin: the frame itself")
    }

    /// A deck's shadow that widens as its window becomes key (Analogue's, 10 px of its 35-px margin to
    /// 26) moves the window's corner, not the deck (#1161); a panel opened beside the deck leaves the
    /// window's corner where it is.
    @MainActor
    func testARefitHoldsTheVisibleDeckAsItsShadowWidens() {
        let corner = NSPoint(x: 426, y: 874), visible = NSRect(x: 435, y: 565, width: 1000, height: 300)
        func topLeft(_ onCanvas: NSPoint, left: CGFloat, top: CGFloat) -> NSPoint {
            AIMPSkinMainWindowController.refitTopLeft(corner, onCanvas: onCanvas, visibleFrom: visible,
                                                      insets: NSEdgeInsets(top: top, left: left, bottom: 0, right: 0), scale: 1)
        }
        XCTAssertEqual(topLeft(NSPoint(x: 410, y: 876), left: 25, top: 11), NSPoint(x: 410, y: 876))
        XCTAssertEqual(topLeft(NSPoint(x: 410, y: 876), left: 26, top: 11), NSPoint(x: 410, y: 876), "a pixel off is the same edge")
        XCTAssertEqual(topLeft(NSPoint(x: 226, y: 874), left: 9, top: 9), corner, "a 200-px panel opened on the left")
    }

    /// A refit under a drag moves the window's origin: the pointer keeps the spot of the skin it holds.
    @MainActor
    func testADragKeepsItsSpotThroughARefit() throws {
        let window = SkinnedBorderlessWindow(contentRect: NSRect(x: 600, y: 400, width: 100, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        func event(_ type: NSEvent.EventType, _ x: CGFloat) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 20), modifierFlags: [], timestamp: 0,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        var drag = SkinnedWindowDrag()
        drag.begin(try event(.leftMouseDown, 50))
        window.setFrame(NSRect(x: 584, y: 400, width: 116, height: 40), display: false)
        drag.windowOriginMoved(from: NSPoint(x: 600, y: 400), to: NSPoint(x: 584, y: 400))
        // The pointer has not moved on screen: 50 from 600 is 66 from 584.
        drag.move(try event(.leftMouseDragged, 66))
        XCTAssertEqual(window.frame.minX, 584)
        drag.end(try event(.leftMouseUp, 66))
    }

    /// The visible edge is the frame line (alpha 200 and up), not the shadow's ramp before it, looked
    /// for along three lines a side; a side any line finds no such pixel on is not inset.
    func testTheVisibleEdgeIsTheFrameLinePastTheShadow() throws {
        // 60x40: an 8-px ramp of alpha 0…190 all round a solid body, a 4-px one on the right.
        let insets = (top: 8, left: 8, bottom: 8, right: 4)
        let image = try XCTUnwrap(Self.image(width: 60, height: 40) { x, y in
            let depth = min(x - 0 < insets.left ? Double(x) / Double(insets.left) : 1,
                            59 - x < insets.right ? Double(59 - x) / Double(insets.right) : 1,
                            y < insets.top ? Double(y) / Double(insets.top) : 1,
                            39 - y < insets.bottom ? Double(39 - y) / Double(insets.bottom) : 1)
            return depth < 1 ? UInt8(190 * depth) : 255
        })
        let frame = AIMPSkinFrame(image: image, targets: [], alpha: AIMPAlphaMask(image))
        let measured = frame.visibleEdgeInsets(of: CGRect(x: 0, y: 0, width: 60, height: 40), farthest: 40)
        XCTAssertEqual([measured.top, measured.left, measured.bottom, measured.right], [8, 8, 8, 4])

        // Drawn at twice the size (a Retina frame), in skin pixels all the same.
        let double = try XCTUnwrap(Self.image(width: 120, height: 80) { x, y in
            x < 16 || y < 16 || x >= 112 || y >= 64 ? 120 : 255
        })
        var retina = AIMPSkinFrame(image: double, targets: [], alpha: AIMPAlphaMask(double))
        retina.scale = 2
        let halved = retina.visibleEdgeInsets(of: CGRect(x: 0, y: 0, width: 60, height: 40), farthest: 40)
        XCTAssertEqual([halved.top, halved.left, halved.bottom, halved.right], [8, 8, 8, 4])

        // A glow all the way in (nothing reaches 200): docked by the whole rect.
        let faint = try XCTUnwrap(Self.image(width: 60, height: 40) { _, _ in 150 })
        let none = AIMPSkinFrame(image: faint, targets: [], alpha: AIMPAlphaMask(faint))
            .visibleEdgeInsets(of: CGRect(x: 0, y: 0, width: 60, height: 40), farthest: 40)
        XCTAssertEqual([none.top, none.left, none.bottom, none.right], [0, 0, 0, 0])
    }

    /// A4 3.2's main form and its Music Library form below it, their frame lines touching: docked by
    /// their docking frames, as a drag of the deck carries the library; by their window frames they
    /// overlap by both margins, which no frame-based dock check counts.
    func testTwoAIMPWindowsWithMarginsDockAtTheirVisibleEdges() {
        let deck = window(NSRect(x: 100, y: 500, width: 420, height: 160))
        let deckDocking = DockingGeometry.dockingFrame(deck.frame, insets: a4)
        // The library's visible top on the deck's visible bottom: its window 7 + 7 px up into the deck's.
        let library = window(DockingGeometry.windowFrame(
            forDockingFrame: NSRect(x: deckDocking.minX, y: deckDocking.minY - 300, width: deckDocking.width, height: 300), insets: a4))
        XCTAssertEqual(library.frame.maxY - deck.frame.minY, a4.bottom + a4.top, "the windows overlap by both margins")

        let docking: (NSWindow) -> NSRect = { DockingGeometry.dockingFrame($0.frame, insets: self.a4) }
        XCTAssertTrue(DockingGeometry(threshold: 3).framesAreDocked(deckDocking, docking(library)))
        XCTAssertFalse(DockingGeometry(threshold: 3).framesAreDocked(deck.frame, library.frame), "by window frames, no dock")
        XCTAssertEqual(WindowManager.windowsDocked(below: deckDocking, among: [library], threshold: 3, dockingFrame: docking), [library])
        XCTAssertEqual(WindowManager.windowsDocked(below: deck.frame, among: [library], threshold: 3), [], "by window frames, nothing under the deck")

        // Side by side: the library's visible left edge on the deck's visible right edge.
        library.setFrame(DockingGeometry.windowFrame(
            forDockingFrame: NSRect(x: deckDocking.maxX, y: deckDocking.minY, width: 280, height: deckDocking.height), insets: a4), display: false)
        XCTAssertTrue(DockingGeometry(threshold: 3).framesAreDocked(deckDocking, docking(library)))
        XCTAssertEqual(deck.frame.maxX - library.frame.minX, a4.right + a4.left)
    }

    /// Outside AIMP every window docks by its own frame.
    func testOtherWindowsDockByTheirFrames() {
        let plain = window(NSRect(x: 0, y: 0, width: 275, height: 116))
        XCTAssertEqual(WindowManager.shared.dockingFrame(of: plain), plain.frame)
    }

    // MARK: - Helpers

    private func window(_ frame: NSRect) -> NSWindow {
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.setFrame(frame, display: false)
        // Ordered in, so it docks as a shown window does.
        window.orderInUnseen()
        windows.append(window)
        return window
    }

    /// A white `width`×`height` picture whose alpha at each pixel (top row first) is `alpha(x, y)`.
    private static func image(width: Int, height: Int, alpha: (Int, Int) -> UInt8) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for y in 0..<height {
            for x in 0..<width {
                let a = alpha(x, y), at = y * width * 4 + x * 4
                (data[at], data[at + 1], data[at + 2], data[at + 3]) = (a, a, a, a)
            }
        }
        return context.makeImage()
    }
}
