import XCTest
@testable import NullPlayer

/// The AIMP window layer's own pieces, without a window: what a click or the wheel does to a target,
/// and what the host maps from the player.
@MainActor
final class AIMPSkinWindowTests: XCTestCase {

    /// The level model's 0–100 above its floor as the host's 0–1, which AIMP's meters read on a
    /// linear 0–145 with 100 at 0 dB: RMS at −8 dBFS stands on that mark.
    func testMeterLevelPutsMinusEightDBFSOnTheZeroDBMark() {
        let floor = -42.0
        XCTAssertEqual(AIMPSkinAudioEngineHost.meterLevel(0, floor: floor), 0)
        let minusEight = (1 - 8 / 42.0) * 100
        XCTAssertEqual(AIMPSkinAudioEngineHost.meterLevel(minusEight, floor: floor), 100.0 / 145, accuracy: 0.01)
        XCTAssertEqual(AIMPSkinAudioEngineHost.meterLevel(100, floor: floor), 1, "full scale pins the needle")
    }

    /// A counter key's or tab selector's `Expression`, sorted once: whether the wheel steps it one
    /// position a notch, by its `ScrollDelta`, or not at all.
    func testAStepIsSortedByWhatTheWheelDoes() {
        for spelling in ["Value + 1", "value+1", "(value+1)mod 3", "(Value + 1) MOD 6"] {
            XCTAssertEqual(AIMPSkinStep(spelling).wheel, .next, spelling)
        }
        XCTAssertEqual(AIMPSkinStep("Value + ScrollDelta").wheel, .scrollDelta)
        XCTAssertEqual(AIMPSkinStep("Value XOR 1").wheel, .none)
        XCTAssertEqual(AIMPSkinStep("3").wheel, .none)
        XCTAssertEqual(AIMPSkinStep("3").position, 3, "a right-click's ContextMenu value")
        XCTAssertNil(AIMPSkinStep("Value + 1").position)
        XCTAssertEqual(AIMPSkinStep(nil).wheel, .none)
        XCTAssertNil(AIMPSkinStep(nil).next(from: 2), "no expression: the position stays")
    }

    /// `ScrollDelta` is the wheel's notches, one for a click: what the view used to splice into the
    /// expression's text.
    func testAStepEvaluatesScrollDeltaAsTheNotches() {
        XCTAssertEqual(AIMPSkinStep("Value + ScrollDelta").next(from: 4), 5)
        XCTAssertEqual(AIMPSkinStep("Value + ScrollDelta").next(from: 4, notches: -3), 1)
        XCTAssertEqual(AIMPSkinStep("Value-ScrollDelta").next(from: 4, notches: -2), 6)
        for notches in [-3, -1, 1, 2] {
            let spliced = AIMPSkinExpression.evaluate("Value-ScrollDelta".replacingOccurrences(of: "ScrollDelta", with: "(\(notches))"), value: 4)
            XCTAssertEqual(AIMPSkinStep("Value-ScrollDelta").next(from: 4, notches: notches), spliced)
        }
        XCTAssertEqual(AIMPSkinStep("(value+1) mod 3").next(from: 2), 0)
        XCTAssertEqual(AIMPSkinStep("(value+1) mod 3").next(from: 2, notches: 5), 0, "notches are ScrollDelta's alone")
    }

    func testDragsAreTheKindsOwn() {
        let draggable: [AIMPSkinTarget.Kind] = [.knob(provider: nil), .slider(provider: nil, vertical: false), .seek]
        let keys: [AIMPSkinTarget.Kind] = [.action(.playerPlay), .menu(nil), .maximize]
        let others: [AIMPSkinTarget.Kind] = [.handler("OnClick"), .toggle(item: "Meters"), .counter(name: "C", step: AIMPSkinStep("Value + 1")),
                                             .page(group: "G", step: AIMPSkinStep(nil)), .playlistScroll(maxTop: 3, thumb: 8)]
        for kind in draggable { XCTAssertTrue(kind.isDraggable, "\(kind)"); XCTAssertFalse(kind.passesDragsThrough, "\(kind)") }
        for kind in keys { XCTAssertFalse(kind.isDraggable, "\(kind)"); XCTAssertTrue(kind.passesDragsThrough, "\(kind)") }
        for kind in others { XCTAssertFalse(kind.isDraggable, "\(kind)"); XCTAssertFalse(kind.passesDragsThrough, "\(kind)") }
    }

    // MARK: - The view's collaborators

    func testSizingClampsToFourTimesTheNaturalSizeAndSizesFromItsEdges() {
        var sizing = AIMPSkinSizing(minimum: CGSize(width: 100, height: 50), edge: 4)
        XCTAssertEqual(sizing.clamped(CGSize(width: 20, height: 900)), CGSize(width: 100, height: 200))
        let bounds = NSRect(x: 0, y: 0, width: 200, height: 100)
        XCTAssertNil(sizing.edges(at: NSPoint(x: 100, y: 50), in: bounds, scale: 2), "the middle")
        XCTAssertEqual(sizing.edges(at: NSPoint(x: 195, y: 50), in: bounds, scale: 2)?.right, true, "8 view points of band at 2x")
        XCTAssertEqual(sizing.edges(at: NSPoint(x: 195, y: 95), in: bounds, scale: 2)?.bottom, true)
        XCTAssertNil(AIMPSkinSizing().edges(at: NSPoint(x: 359, y: 95), in: bounds, scale: 1), "a form of fixed size")

        sizing.drag = (NSPoint(x: 500, y: 500), sizing.canvas, true, true)
        // Screen points grow upward: down and right by 20 at 2x is 10 skin pixels each way.
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 520, y: 480), scale: 2), CGSize(width: 110, height: 60))
        XCTAssertNil(sizing.dragged(to: NSPoint(x: 400, y: 600), scale: 2), "already at its natural size")
    }

    /// Maximize fills the screen from its top-left corner; restore goes back to the size, and the
    /// place, the window had.
    func testMaximizeFillsTheScreenAndGoesBack() {
        var sizing = AIMPSkinSizing(minimum: CGSize(width: 100, height: 50), edge: 4)
        sizing.canvas = CGSize(width: 150, height: 60)
        let screen = CGRect(x: 10, y: 20, width: 1001, height: 601)
        let placed = NSPoint(x: 300, y: 400)
        XCTAssertEqual(sizing.toggleMaximized(screen: screen, scale: 2, from: placed), NSPoint(x: 10, y: 621))
        XCTAssertEqual(sizing.canvas, CGSize(width: 500, height: 300))
        XCTAssertEqual(sizing.unmaximized, CGSize(width: 150, height: 60))
        XCTAssertEqual(sizing.toggleMaximized(screen: screen, scale: 2, from: NSPoint(x: 10, y: 621)), placed, "back where it was")
        XCTAssertEqual(sizing.canvas, CGSize(width: 150, height: 60))
        XCTAssertNil(sizing.unmaximized)
    }

    /// A drag from a maximized form, past four times its natural size: the edge it does not move
    /// keeps its size, and the one it moves may stay up to where it started.
    func testADragFromMaximizedKeepsTheEdgeItDoesNotMove() {
        var sizing = AIMPSkinSizing(minimum: CGSize(width: 100, height: 50), edge: 4)
        _ = sizing.toggleMaximized(screen: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 1, from: .zero)
        XCTAssertEqual(sizing.canvas, CGSize(width: 1000, height: 800))
        sizing.drag = (NSPoint(x: 500, y: 500), sizing.canvas, false, true)
        XCTAssertNil(sizing.dragged(to: NSPoint(x: 500, y: 499), scale: 1), "held at the size it started from, its width kept")
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 500, y: 600), scale: 1), CGSize(width: 1000, height: 700))
        sizing.canvas = CGSize(width: 150, height: 60)
        sizing.drag = (NSPoint(x: 500, y: 500), sizing.canvas, true, true)
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 2000, y: 0), scale: 1), CGSize(width: 400, height: 200),
                       "a form within its limits keeps them")
    }

    /// A control under the pointer that stops being drawn (a page turned away) has its pointer left;
    /// a skin switch forgets the old skin's.
    func testAControlNoLongerDrawnIsLeftAndASkinSwitchForgetsThem() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 360, height: 96))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist()), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        var frame = try XCTUnwrap(view.drawnFrame)
        frame.mouseHandlers = [.init(name: "Lamp", rect: CGRect(x: 0, y: 0, width: 20, height: 20), enter: nil, move: nil, leave: "LampLeave")]
        view.drawnFrame = frame
        view.runMouseHandlers(at: CGPoint(x: 5, y: 5))
        XCTAssertEqual(view.pointerOverHandlers["Lamp"], .some("LampLeave"))
        frame.mouseHandlers = []
        view.drawnFrame = frame
        view.runMouseHandlers(at: CGPoint(x: 5, y: 5))
        XCTAssertTrue(view.pointerOverHandlers.isEmpty, "no longer drawn: left")

        view.pointerOverHandlers["Lamp"] = .some(nil)
        view.runtime = AIMPSkinRuntime(skin: runtime.skin, player: .probe)
        XCTAssertTrue(view.pointerOverHandlers.isEmpty, "not the new skin's")
    }

    /// A skin drawing a soft shadow in a transparent margin (clicks pass through it) is sized from
    /// where its visible pixels end, not from the view's own edge.
    func testTheSizingBandRunsAlongTheVisibleEdge() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 360, height: 96))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist()), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        var frame = try XCTUnwrap(view.drawnFrame)
        // Opaque but for a 12-pixel transparent band down the right and along the bottom.
        let width = frame.image.width, height = frame.image.height, margin = 12
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        // CoreGraphics counts rows from the bottom: the band "along the bottom" of the view is rows 0..<margin.
        context.fill(CGRect(x: 0, y: margin, width: width - margin, height: height - margin))
        frame.alpha = AIMPAlphaMask(context.makeImage())
        view.drawnFrame = frame
        view.refreshSizingBounds()
        let band = view.sizingBounds
        XCTAssertLessThan(band.width, view.bounds.width, "the transparent right margin is left out")
        XCTAssertLessThan(band.height, view.bounds.height, "and the bottom one")
        XCTAssertTrue(view.isInside(NSPoint(x: band.maxX - 0.5, y: band.midY)), "the band ends on visible pixels")
        XCTAssertFalse(view.isInside(NSPoint(x: band.maxX + 0.5, y: band.midY)))
        XCTAssertTrue(view.isInside(NSPoint(x: band.midX, y: band.maxY - 0.5)))
        XCTAssertFalse(view.isInside(NSPoint(x: band.midX, y: band.maxY + 0.5)))
    }

    /// The view grown to a new UI scale while its frame stays the same size (a 2x screen, whose frames
    /// are drawn at the cap either way, `renderScale`) measures the sizing band again: it is in view
    /// points, and stayed at the old border.
    func testTheSizingBandFollowsTheViewGrownAtTheSameFrameSize() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 360, height: 96))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist()), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        let before = try XCTUnwrap(view.drawnFrame).image
        XCTAssertEqual(view.sizingBounds.size, view.bounds.size)
        view.setFrameSize(NSSize(width: 450, height: 120))
        view.render(clock: 0)
        let after = try XCTUnwrap(view.drawnFrame).image
        XCTAssertEqual(CGSize(width: after.width, height: after.height), CGSize(width: before.width, height: before.height),
                       "the frame drawn is the same size")
        XCTAssertEqual(view.sizingBounds.size, NSSize(width: 450, height: 120))
    }

    /// A form's visible edges are known when its first content is reported: the window controller
    /// opens and places its window then, beside the deck by those edges (`dockingInsets`).
    func testAFormsVisibleEdgesAreKnownWhenItsContentIsReported() throws {
        // 40x40, a 6-px glow (drawn, alpha 100) round an opaque body.
        var pixels = Data(count: 40 * 40 * 4)
        for y in 0..<40 {
            for x in 0..<40 {
                let a: UInt8 = x < 6 || y < 6 || x >= 34 || y >= 34 ? 100 : 255
                pixels.replaceSubrange((y * 40 + x) * 4..<(y * 40 + x) * 4 + 4, with: [a, a, a, a])
            }
        }
        var picture = Data("ACLIMG32".utf8) + Data(count: 8)
        picture += Data("bits".utf8) + AIMPTestProject.u32(12 + pixels.count)
            + AIMPTestProject.u32(0) + AIMPTestProject.u32(40) + AIMPTestProject.u32(40) + pixels
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="40,40"/></properties>
          <controls><control class="Button" name="Face"><properties><property name="PlaceInfo" margins="0,0,0,0" Size="40,40"/>
            <property name="Skin" value="Face.Skin"/></properties></control></controls>
        </item></items></layout>
        """, files: [("Face.Skin.img", picture)])
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 40, height: 40))
        let delegate = ContentDelegate()
        view.delegate = delegate
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        let insets = try XCTUnwrap(delegate.insetsWhenContentChanged)
        XCTAssertEqual([insets.top, insets.left, insets.bottom, insets.right], [6, 6, 6, 6])
    }

    /// Records the view's docking insets when its content is reported; asks nothing else.
    private final class ContentDelegate: AIMPSkinMainViewDelegate {
        let playlistCommands = AIMPSkinPlaylistMenuTarget()
        var insetsWhenContentChanged: NSEdgeInsets?

        func skinView(_ view: AIMPSkinMainView, didMoveLibraryArea rect: NSRect?, colours: AIMPSkinControl.Library?) {}
        func companionMenuItems() -> [NSMenuItem] { [] }
        func menu(for popup: AIMPSkinPopup, clickedRow: Int?, in window: NSWindow?) -> NSMenu? { nil }
        func skinViewDidChangeDisplaySize(_ view: AIMPSkinMainView, fromDockingFrame oldDocking: NSRect?) {}
        func skinViewDidChangeContent(_ view: AIMPSkinMainView) { insetsWhenContentChanged = view.dockingInsets }
    }

    /// The blur stands behind a skin that draws see-through areas inside its frame (a Windows 7 glass
    /// bar), across each row it draws, clear above and below it; none for a skin drawn opaque, or one
    /// whose only translucency is a soft shadow around it.
    func testTheGlassBlurIsMaskedToTranslucentSkins() throws {
        func image(_ fill: (CGContext) -> Void) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(data: nil, width: 20, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            fill(context)
            return try XCTUnwrap(context.makeImage())
        }
        func fill(_ context: CGContext, _ alpha: CGFloat, _ rect: CGRect) {
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: alpha)); context.fill(rect)
        }
        XCTAssertNil(AIMPSkinGlassView.mask(for: try image { fill($0, 1, CGRect(x: 0, y: 0, width: 10, height: 10)) }),
                     "nothing partly transparent: no blur")
        XCTAssertNil(AIMPSkinGlassView.mask(for: try image {
            fill($0, 0.1, CGRect(x: 0, y: 0, width: 20, height: 10)); fill($0, 1, CGRect(x: 4, y: 2, width: 12, height: 6))
        }), "a soft shadow around an opaque skin: no blur")
        // Opaque ends, a faint glass bar between them; the top row drawn nothing.
        let glass = try image {
            fill($0, 1, CGRect(x: 0, y: 0, width: 4, height: 9)); fill($0, 1, CGRect(x: 16, y: 0, width: 4, height: 9))
            fill($0, 0.1, CGRect(x: 4, y: 0, width: 6, height: 9)); fill($0, 0.02, CGRect(x: 10, y: 0, width: 6, height: 9))
        }
        let mask = try XCTUnwrap(AIMPSkinGlassView.mask(for: glass))
        let context = try XCTUnwrap(CGContext(data: nil, width: 20, height: 10, bitsPerComponent: 8, bytesPerRow: 20,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue))
        context.draw(mask, in: CGRect(x: 0, y: 0, width: 20, height: 10))
        let alpha = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: 200)
        XCTAssertEqual((0..<20).map { alpha[20 * 5 + $0] }, Array(repeating: 255, count: 20), "the whole row, faint glass too")
        XCTAssertEqual((0..<20).map { alpha[$0] }, Array(repeating: 0, count: 20), "not a row the skin draws nothing in")

        // A shadow ramp outside the frame line stays clear; the faint glass inside it is blurred.
        let framed = try image {
            fill($0, 0.1, CGRect(x: 0, y: 0, width: 20, height: 10))
            fill($0, 1, CGRect(x: 3, y: 0, width: 1, height: 10)); fill($0, 1, CGRect(x: 16, y: 0, width: 1, height: 10))
            fill($0, 1, CGRect(x: 3, y: 1, width: 14, height: 1)); fill($0, 1, CGRect(x: 3, y: 8, width: 14, height: 1))
        }
        let framedMask = try XCTUnwrap(AIMPSkinGlassView.mask(for: framed))
        context.clear(CGRect(x: 0, y: 0, width: 20, height: 10))
        context.draw(framedMask, in: CGRect(x: 0, y: 0, width: 20, height: 10))
        XCTAssertEqual((0..<20).map { alpha[20 * 5 + $0] }, (0..<20).map { (3...16).contains($0) ? 255 : 0 })
    }

    /// A frame drawn under a resting pointer leaves a control it no longer draws there, with no
    /// pointer move; one still drawn under the pointer stays entered.
    func testAFrameDrawnUnderAStillPointerLeavesWhatItNoLongerDraws() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 360, height: 96))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist()), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        var frame = try XCTUnwrap(view.drawnFrame)
        let lamp = AIMPSkinFrame.MouseHandlers(name: "Lamp", rect: CGRect(x: 0, y: 0, width: 20, height: 20), enter: nil, move: nil, leave: nil)
        let knob = AIMPSkinFrame.MouseHandlers(name: "Knob", rect: CGRect(x: 0, y: 0, width: 40, height: 40), enter: nil, move: nil, leave: nil)
        frame.mouseHandlers = [lamp, knob]
        view.drawnFrame = frame
        view.pointerMoved(to: CGPoint(x: 5, y: 5))
        view.runMouseHandlers(at: CGPoint(x: 5, y: 5))
        XCTAssertEqual(Set(view.pointerOverHandlers.keys), ["Lamp", "Knob"])
        frame.mouseHandlers = [knob]
        view.drawnFrame = frame
        view.leaveMouseHandlersNoLongerUnderPointer()
        XCTAssertEqual(Set(view.pointerOverHandlers.keys), ["Knob"], "the lamp no longer drawn: left; the knob still under it")
        view.pointerMoved(to: nil)
        view.leaveMouseHandlersNoLongerUnderPointer()
        XCTAssertTrue(view.pointerOverHandlers.isEmpty, "the pointer outside the window: everything left")
    }

    /// A crop moved under a resting pointer, with the control it is over moved along with it: the
    /// pointer is still over the control, so it is not left.
    func testACropMovedUnderAStillPointerKeepsTheControlItCarried() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 360, height: 96))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist()), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        var frame = try XCTUnwrap(view.drawnFrame)
        frame.mouseHandlers = [.init(name: "Knob", rect: CGRect(x: 0, y: 0, width: 40, height: 40), enter: nil, move: nil, leave: nil)]
        view.drawnFrame = frame
        view.pointerMoved(to: CGPoint(x: 10, y: 5))
        view.runMouseHandlers(at: CGPoint(x: 10, y: 5))
        XCTAssertEqual(Set(view.pointerOverHandlers.keys), ["Knob"])
        // The knob drawn 100 skin pixels on, the crop 100 on with it: the same place in the window.
        frame.mouseHandlers = [.init(name: "Knob", rect: CGRect(x: 100, y: 0, width: 40, height: 40), enter: nil, move: nil, leave: nil)]
        view.drawnFrame = frame
        view.repointAfterCropMove(from: view.contentRect.offsetBy(dx: -100, dy: 0), bounds: view.bounds)
        guard case .at(let point) = view.pointer else { return XCTFail("the pointer is still in the window") }
        XCTAssertEqual(point.x, 110, accuracy: 0.001)
        XCTAssertEqual(point.y, 5, accuracy: 0.001)
        view.leaveMouseHandlersNoLongerUnderPointer()
        XCTAssertEqual(Set(view.pointerOverHandlers.keys), ["Knob"], "still under the pointer: not left")
    }

    /// A UI scale change draws the skin again at it, not the old frame enlarged.
    func testAScaleChangeDrawsTheSkinAgainAtIt() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 360, height: 96))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLibraryHostTests.skin(), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        let before = try XCTUnwrap(view.drawnFrame?.image.width)
        view.uiScale = 2
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(view.drawnFrame?.image.width, before * 2)
    }

    func testAPressHandsOverToTheKnobUnderItOnceThePointerMoves() {
        let press = AIMPSkinPress()
        let key = AIMPSkinTarget(control: .init(value: 1), name: "Mute", kind: .action(.playerVolumeMute), rect: .zero)
        let knob = AIMPSkinTarget(control: .init(value: 2), name: "Volume", kind: .knob(provider: .volume), rect: .zero)
        press.begin(key, under: (knob, NSPoint(x: 10, y: 10)))
        XCTAssertNil(press.handOver(at: NSPoint(x: 12, y: 11)), "within 3 points it stays the key's")
        XCTAssertEqual(press.target?.name, "Mute")
        XCTAssertEqual(press.handOver(at: NSPoint(x: 14, y: 10))?.target.name, "Volume")
        XCTAssertEqual(press.target?.name, "Volume")
        XCTAssertNil(press.handOver(at: NSPoint(x: 40, y: 40)), "once")
        press.knobStart = (NSPoint(x: 10, y: 10), 0.5)
        let ended = press.end()
        XCTAssertEqual(ended?.target.name, "Volume")
        XCTAssertEqual(ended?.holdFired, false)
        XCTAssertNil(press.knobStart)
        XCTAssertNil(press.end(), "nothing held")
    }

    func testAHeldKeyActsAfterAPauseThenRepeatsAndItsReleaseDoesNotClick() {
        let press = AIMPSkinPress()
        press.begin(AIMPSkinTarget(control: .init(value: 1), name: "Next", kind: .action(.playerNextTrack), rect: .zero), under: nil)
        var fired = 0
        press.hold(repeats: true) { fired += 1 }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(fired, 0, "not before 0.4 s")
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        XCTAssertGreaterThanOrEqual(fired, 2, "once, then every 0.1 s")
        XCTAssertEqual(press.end()?.holdFired, true)
        let after = fired
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        XCTAssertEqual(fired, after, "let go, it stops")
    }

    func testGaugesEaseAtTheirSpeedsWhilePlaying() {
        var gauges = AIMPSkinGauges()
        let vu = AIMPSkinControl.ID(value: 7)
        gauges.ease([vu: (value: 40, up: 5, down: 2)], playing: true, clock: 10)
        XCTAssertEqual(gauges.levels[vu], 40, "a first frame shows the value")
        gauges.ease([vu: (value: 100, up: 5, down: 2)], playing: true, clock: 10 + 2.0 / 30)
        XCTAssertEqual(gauges.levels[vu] ?? 0, 50, accuracy: 1e-9, "two thirtieths at 5 up")
        gauges.ease([vu: (value: 0, up: 5, down: 2)], playing: true, clock: 10 + 3.0 / 30)
        XCTAssertEqual(gauges.levels[vu] ?? 0, 48, accuracy: 1e-9, "one at 2 down")
        gauges.ease([vu: (value: 0, up: 5, down: 2)], playing: false, clock: 11)
        XCTAssertEqual(gauges.levels, [:], "stopped, they read their values")
    }

    /// The probe draws as it asks, at its own clock; a window draws off the main thread, one frame at
    /// a time, and requests made meanwhile wait as one: the latest, measuring if any of them asked to.
    func testFramesDrawAtOnceForTheProbeAndOneAtATimeForAWindow() throws {
        let skin = try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist())
        func input(measures: Bool, content: Int = 0) -> AIMPSkinFrameScheduler.RenderInput {
            AIMPSkinFrameScheduler.RenderInput(skin: skin, size: CGSize(width: 40, height: 20), form: nil, host: AIMPSkinHostState(player: .probe),
                                               state: AIMPSkinState(), interaction: .init(), measures: measures,
                                               generation: .init(skin: 1, content: content))
        }
        let probe = AIMPSkinFrameScheduler()
        probe.timing = .probe(clock: 42)
        XCTAssertEqual(probe.now, 42)
        var shown = 0
        probe.draw(input(measures: true)) { _ in shown += 1 }
        XCTAssertEqual(shown, 1, "drawn before draw returns")

        let window = AIMPSkinFrameScheduler()
        XCTAssertNil(window.probeClock)
        var outputs: [AIMPSkinFrameScheduler.RenderOutput] = []
        window.draw(input(measures: false)) { outputs.append($0) }
        // A layout change lands while the first frame draws; a later request does not lose it.
        window.draw(input(measures: true, content: 1)) { outputs.append($0) }
        window.draw(input(measures: false, content: 2)) { outputs.append($0) }
        XCTAssertTrue(outputs.isEmpty, "drawn off the main thread")
        let landed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in outputs.count == 2 }, object: nil)
        wait(for: [landed], timeout: 5)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(outputs.count, 2, "the two requests made while drawing drew once")
        guard outputs.count == 2 else { return }
        XCTAssertNil(outputs[0].measured)
        XCTAssertEqual(outputs[1].generation.content, 2, "the latest")
        XCTAssertNotNil(outputs[1].measured, "measured, as one of the requests it stands for asked")
    }

    /// A hover source a frame draws for the first time (a page turned) counts in its measure though the
    /// window's last hover rects lack it: a panel shown only while the pointer is away from it (an
    /// inverse `IsActive` gate) is measured, not left out of every measured bound.
    func testAMeasureCountsAHoverSourceTheFrameFirstDraws() throws {
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,20"/></properties>
          <items>
            <item class="LayoutContainer" name="A"><properties><property name="Alignment" value="laLeft"/>
              <property name="SizeMinimal" value="10,20"/><property name="SizeMaximal" value="10,20"/></properties></item>
            <item class="LayoutContainer" name="B"><properties><property name="Alignment" value="laLeft"/>
              <property name="SizeMinimal" value="10,20"/><property name="SizeMaximal" value="10,20"/></properties></item>
            <item class="LayoutContainer" name="OverA"><properties><property name="Alignment" value="laLeft"/>
              <property name="SizeMinimal" value="10,20"/><property name="SizeMaximal" value="10,20"/>
              <property name="Bindings"><link Source="A" SourcePin="IsActive" TargetPin="Visibility"/></property></properties></item>
            <item class="LayoutContainer" name="AwayFromB"><properties><property name="Alignment" value="laRight"/>
              <property name="SizeMinimal" value="20,20"/><property name="SizeMaximal" value="20,20"/><property name="Color" value="-1"/>
              <property name="Bindings"><link Source="B" SourcePin="IsActive" TargetPin="Visibility" Expression="1 - Value"/></property></properties></item>
          </items>
        </item></items></layout>
        """)
        XCTAssertEqual(skin.index.hoverSources, ["A", "B"])
        var host = AIMPSkinHostState(player: .probe)
        host.feedback.hoverRects = ["A": CGRect(x: 0, y: 0, width: 10, height: 20)]
        let output = AIMPSkinFrameScheduler.draw(.init(skin: skin, size: CGSize(width: 100, height: 20), form: nil, host: host,
                                                       state: AIMPSkinState(), interaction: .init(), measures: true,
                                                       generation: .init(skin: 1, content: 0)))
        XCTAssertNil(output.frame?.drawnBounds, "the pointer anywhere: the panel is hidden")
        XCTAssertEqual(output.measured?.bounds, CGRect(x: 80, y: 0, width: 20, height: 20), "the pointer away from B: measured")
    }

    func testTheSearchFieldTypesIntoTheListsSearchAndEscapeClearsIt() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 360, height: 96))
        view.runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist()), player: .probe)
        XCTAssertFalse(view.search.isTyping(at: NSPoint(x: 20, y: 10)))
        view.search.begin(.playlist, in: CGRect(x: 0, y: 0, width: 100, height: 20))
        XCTAssertEqual(view.skinState.lists.searchEditing, .playlist)
        XCTAssertTrue(view.search.isTyping(at: NSPoint(x: 20, y: 10)))
        view.skinState.lists.setSearch(.playlist, "abc")
        let editor = NSTextView()
        XCTAssertTrue(view.search.control(NSTextField(), textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        XCTAssertEqual(view.skinState.lists.search(.playlist), "")
        XCTAssertNil(view.skinState.lists.searchEditing)
        XCTAssertFalse(view.search.isTyping(at: NSPoint(x: 20, y: 10)))
    }
}
