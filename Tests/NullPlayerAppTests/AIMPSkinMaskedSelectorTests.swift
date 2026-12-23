import AppKit
import XCTest
@testable import NullPlayer

/// A `SliderMasked` selector over a tabbed group or a few-position counter is set where it is
/// pressed, from its mask's grey under the pointer, as AIMP 5.40 sets Sharp GF-777's function
/// switch and Pioneer CT-F1000's TAPE switch (ad-repo/nullplayer#944), not stepped a position a click.
@MainActor
final class AIMPSkinMaskedSelectorTests: XCTestCase {
    /// The mask's rows, top down, from row 2 of a 10 × 16 lever (columns from the right of a 16 × 10 one).
    private static let rows: [UInt8] = [255, 230, 192, 191, 128, 127, 64, 63, 0]

    /// A press reads round(grey / 255 × (pages − 1)), white the last page; pressing the page it
    /// already shows leaves it.
    func testAPressPicksThePageItsMasksGreyReadsWhiteTheLast() throws {
        let (view, runtime) = try Self.open(Self.groupSkin(mask: true))
        defer { runtime.stop() }
        let lever = try XCTUnwrap(Self.lever(view))
        XCTAssertEqual(lever.kind, .pick(.page(group: "Function"), positions: 3))
        for (row, grey) in Self.rows.enumerated() {
            view.pick(lever, at: CGPoint(x: 4.5, y: Double(row) + 2.5))
            runtime.tick()
            XCTAssertEqual(runtime.flow.activePage("Function"), Int((Double(grey) / 255 * 2).rounded()), "grey \(grey)")
        }
    }

    /// Only the mask's drawn pixels take a press; a press or drag on clear mask leaves the page.
    func testOnlyTheMasksDrawnPixelsTakeAPress() throws {
        let (view, runtime) = try Self.open(Self.groupSkin(mask: true))
        defer { runtime.stop() }
        let frame = try XCTUnwrap(view.drawnFrame)
        XCTAssertNil(frame.target(at: CGPoint(x: 0.5, y: 6.5)), "beside the track")
        XCTAssertEqual(frame.target(at: CGPoint(x: 4.5, y: 6.5))?.name, "Lever", "on the track")
        let lever = try XCTUnwrap(Self.lever(view))
        view.pick(lever, at: CGPoint(x: 4.5, y: 2.5))
        runtime.tick()
        view.pick(lever, at: CGPoint(x: 0.5, y: 10.5))
        runtime.tick()
        XCTAssertEqual(runtime.flow.activePage("Function"), 2, "a drag off the track leaves it")
    }

    /// A point past the lever's end reads nothing, though the mask's last column is drawn: a drag
    /// off the end leaves it where it was.
    func testAPointPastTheLeversEndReadsNothing() throws {
        let (view, runtime) = try Self.open(Self.groupSkin(mask: true, track: 0...9))
        defer { runtime.stop() }
        let lever = try XCTUnwrap(Self.lever(view))
        XCTAssertNotNil(lever.maskGrey(at: CGPoint(x: 9.5, y: 4.5)), "the last column, drawn")
        XCTAssertNil(lever.maskGrey(at: CGPoint(x: 12, y: 4.5)), "past the right end")
        XCTAssertNil(lever.maskGrey(at: CGPoint(x: 4.5, y: 17)), "past the foot")
    }

    /// A drag hands a key's press only to a selector's drawn pixels: a key over its clear part
    /// keeps its click.
    func testADragHandsAPressToASelectorOnlyOnItsMask() throws {
        let (view, runtime) = try Self.open(Self.groupSkin(mask: true))
        defer { runtime.stop() }
        XCTAssertNil(view.draggable(at: CGPoint(x: 0.5, y: 6.5)), "beside the track")
        XCTAssertEqual(view.draggable(at: CGPoint(x: 4.5, y: 6.5))?.name, "Lever", "on the track")
    }

    /// A counter knob of more than 12 positions still turns by dragging.
    func testACounterOfManyPositionsStillTurnsByDragging() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="40,20"/></properties>
          <controls>
            <control class="SliderMasked" name="Lever"><properties><property name="Bindings"><link Source="Tone" SourcePin="Position" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="0,0,0,0" Size="10,16"/><property name="Skin" value="Lever.Skin"/></properties></control>
          </controls>
        </item></items></layout>
        """, files: [("Lever.Skin.img", Self.strip(positions: 3, horizontal: false))],
        schema: #"<providers><provider name="Tone" class="LogicalOperatorCounter"><properties><property name="Module" value="13"/></properties></provider></providers>"#)
        let (view, runtime) = try Self.open(skin)
        defer { runtime.stop() }
        XCTAssertEqual(try XCTUnwrap(Self.lever(view)).kind, .knob(provider: .named("Tone")))
    }

    /// A strip of one picture per position has no mask, however grey its last picture: it steps.
    func testAStripOfOnePicturePerPositionSteps() throws {
        let (view, runtime) = try Self.open(Self.groupSkin(mask: true, frames: 3))
        defer { runtime.stop() }
        let lever = try XCTUnwrap(Self.lever(view))
        guard case .page = lever.kind else { return XCTFail("picks") }
        view.activate(lever, at: .zero)
        runtime.tick()
        XCTAssertEqual(runtime.flow.activePage("Function"), 1, "a press steps to the next page")
    }

    /// A named mask one flat colour is never drawn but read for no grey: it steps. K-2's glass-lid
    /// sliders name a solid black mask; read for its grey, a press picked the page the lid was on,
    /// and the lid never opened.
    func testANamedFlatMaskSteps() throws {
        let (view, runtime) = try Self.open(Self.groupSkin(mask: true, frames: 3, hitTestMask: 2, blackMask: true))
        defer { runtime.stop() }
        let lever = try XCTUnwrap(Self.lever(view))
        guard case .page = lever.kind else { return XCTFail("\(lever.kind)") }
        view.activate(lever, at: .zero)
        runtime.tick()
        XCTAssertEqual(runtime.flow.activePage("Function"), 1)
    }

    /// One whose skin names its last frame its `HitTestMask` has that mask, though it has a frame a
    /// page: it is set where it is pressed, and its pages spread over the pictures before the mask,
    /// which is never drawn. AIMP 5.40 draws K-2's record-size switch (three sizes, two pictures and
    /// `HitTestMask="2"`) down for 17 cm, up for 25 and 30, and sets it by where it is pressed.
    func testAStripNamingItsLastFrameItsHitTestMaskPicksAndNeverDrawsIt() async throws {
        let (view, runtime) = try Self.open(Self.groupSkin(mask: true, frames: 3, hitTestMask: 2))
        defer { runtime.stop() }
        let lever = try XCTUnwrap(Self.lever(view))
        XCTAssertEqual(lever.kind, .pick(.page(group: "Function"), positions: 3))
        var drawn: [Int] = []
        for page in 0...2 {
            view.pick(lever, at: CGPoint(x: 4.5, y: [10.5, 6.5, 2.5][page]))
            runtime.tick()
            XCTAssertEqual(runtime.flow.activePage("Function"), page)
            let (skin, state) = (runtime.skin, runtime.state)
            drawn.append(try await AIMPSkinWorker.runOnDeepStack {
                let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: .probe), state: state)
                let root = try XCTUnwrap(AIMPSkinLayout(flow: flow).tree(size: CGSize(width: 40, height: 20))).root
                func frame(_ item: AIMPSkinLayout.Item) -> Int? {
                    for control in item.controls where control.control.name == "Lever" {
                        if case .frame(let frame) = control.look { return frame }
                    }
                    return item.items.lazy.compactMap(frame).first
                }
                return try XCTUnwrap(frame(root))
            })
        }
        XCTAssertEqual(drawn, [0, 1, 1], "two pictures, then the mask")
    }

    /// Named by the resource its `Skin` names, as `MaskFrame` may be (`AIMPSkinResource.Entry.hitTestMask`);
    /// its `Skin`'s own first.
    func testAHitTestMaskTheResourceNamesIsTheMask() throws {
        let skin = try Self.groupSkin(mask: true, frames: 3, resourceHitTestMask: 2)
        XCTAssertEqual(skin.index.controls.first { $0.name == "Lever" }?.hitTestMask, 2)
        let (view, runtime) = try Self.open(skin)
        defer { runtime.stop() }
        XCTAssertEqual(try XCTUnwrap(Self.lever(view)).kind, .pick(.page(group: "Function"), positions: 3))
        let own = try Self.groupSkin(mask: true, frames: 3, hitTestMask: 1, resourceHitTestMask: 2)
        XCTAssertEqual(own.index.controls.first { $0.name == "Lever" }?.hitTestMask, 1)
    }

    /// The wheel still steps it a notch.
    func testTheWheelStillStepsIt() throws {
        let (view, runtime) = try Self.open(Self.groupSkin(mask: true))
        defer { runtime.stop() }
        view.wheel(over: try XCTUnwrap(Self.lever(view)), steps: 1)
        runtime.tick()
        XCTAssertEqual(runtime.flow.activePage("Function"), 1)
    }

    /// A selector with no grey mask (its last frame one more picture) steps a page a click, as before.
    func testOneWithNoMaskStillSteps() throws {
        let (view, runtime) = try Self.open(Self.groupSkin(mask: false))
        defer { runtime.stop() }
        let lever = try XCTUnwrap(Self.lever(view))
        guard case .page = lever.kind else { return XCTFail("\(lever.kind)") }
        view.activate(lever, at: .zero)
        runtime.tick()
        XCTAssertEqual(runtime.flow.activePage("Function"), 1)
    }

    /// Over a counter, a horizontal lever reads its mask the same way: Sharp GF-777's tape
    /// operation, white at the right.
    func testAHorizontalLeverOverACounterPicksByItsMask() throws {
        let skin = try Self.counterSkin()
        let (view, runtime) = try Self.open(skin)
        defer { runtime.stop() }
        let lever = try XCTUnwrap(Self.lever(view))
        XCTAssertEqual(lever.kind, .pick(.counter(name: "Operation"), positions: 2))
        view.pick(lever, at: CGPoint(x: 12.5, y: 4.5))
        runtime.tick()
        XCTAssertEqual(runtime.flow.value("Operation", "Position"), 1, "near the right end, grey 230")
        view.pick(lever, at: CGPoint(x: 6.5, y: 4.5))
        runtime.tick()
        XCTAssertEqual(runtime.flow.value("Operation", "Position"), 0, "grey 63")
    }

    /// A counter's change lands later, off the main thread: a change made in the background reaches
    /// the counter once its outcome lands on the main actor.
    func testACountersChangeLandsOffTheMainThread() throws {
        let (_, runtime) = try Self.open(Self.counterSkin())
        defer { runtime.stop() }
        runtime.scripts.timing = .background
        runtime.setCounter("Operation", to: 1)
        runMainLoop(until: { runtime.flow.value("Operation", "Position") == 1 })
        XCTAssertEqual(runtime.flow.value("Operation", "Position"), 1)
    }

    /// A counter's change lands later, off the main thread: dragged to 1 and back to 0 before 1 lands,
    /// it ends at 0, where the pointer is. Starts at 0, so a change that never lands would pass; the
    /// delivery test above is what rules that out.
    func testADragBackBeforeACountersChangeLandsEndsWhereThePointerIs() throws {
        let (view, runtime) = try Self.open(Self.counterSkin())
        defer { runtime.stop() }
        // Each request is drained off the AIMP queue, then the main turn that takes its outcome, so the
        // outcomes land in order without a timed wait.
        func landOutcomes(_ count: Int) {
            for _ in 0..<count {
                let drained = DispatchSemaphore(value: 0)
                AIMPSkinFrameScheduler.queue.async { drained.signal() }
                drained.wait()
                let landed = expectation(description: "the outcome lands on the main actor")
                DispatchQueue.main.async { landed.fulfill() }
                wait(for: [landed], timeout: 5)
            }
            runtime.tick()
        }
        runtime.scripts.timing = .background
        let lever = try XCTUnwrap(Self.lever(view))
        view.press.begin(lever, under: nil)
        view.pick(lever, at: CGPoint(x: 12.5, y: 4.5))
        view.pick(lever, at: CGPoint(x: 6.5, y: 4.5))
        // Two requests: one out, one waiting.
        landOutcomes(2)
        XCTAssertEqual(runtime.flow.value("Operation", "Position"), 0)
    }

    /// A mask stored premultiplied reads its grey with the alpha taken out.
    func testAPremultipliedPixelsGreyIsReadWithoutItsAlpha() throws {
        // Grey 128 at half alpha, stored premultiplied: 64.
        let provider = try XCTUnwrap(CGDataProvider(data: Data([64, 64, 64, 128]) as CFData))
        let image = CGImage(width: 1, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        let mask = try XCTUnwrap(AIMPAlphaMask(image))
        XCTAssertEqual(try XCTUnwrap(mask.grey(0, 0)), 128, accuracy: 2)
    }

    // MARK: - Helpers

    /// A 3-page group `Function` with a 10 × 16 lever over it; `mask`, its strip ends in a grey
    /// mask (drawn across `track`), else in one more coloured picture.
    /// `frames`, the strip's frames, its last the grey one (4: a picture per page and a mask).
    /// `hitTestMask`, the `HitTestMask` its `Skin` names; `resourceHitTestMask`, the one its resource does.
    private static func groupSkin(mask: Bool, track: ClosedRange<Int> = 3...6, frames: Int = 4, hitTestMask: Int? = nil,
                                  resourceHitTestMask: Int? = nil, blackMask: Bool = false) throws -> AIMPSkin {
        let named = hitTestMask.map { #" HitTestMask="\#($0)""# } ?? ""
        let resource = resourceHitTestMask.map {
            #"<properties><resources><item><property name="ID" value="Lever.Skin"/><property name="Resource" HitTestMask="\#($0)"/></item></resources></properties>"#
        } ?? ""
        return try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="40,20"/></properties>
          <items><item class="LayoutTabbedGroup" name="Function"><properties><property name="PlaceInfo" margins="20,0,0,0" Size="10,10"/></properties>
            <items><item class="LayoutContainer" name="Tape"/><item class="LayoutContainer" name="Radio"/><item class="LayoutContainer" name="Phone"/></items>
          </item></items>
          <controls>
            <control class="SliderMasked" name="Lever"><properties><property name="Bindings"><link Source="Function" SourcePin="ActivePage" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="0,0,0,0" Size="10,16"/><property name="Skin" value="Lever.Skin"\(named)/></properties></control>
          </controls>
        </item></items></layout>
        """, files: [("Lever.Skin.img", strip(positions: frames - 1, horizontal: false, coloured: !mask, black: blackMask, track: track))], schema: resource)
    }

    /// A 2-position counter `Operation` with a 16 × 10 horizontal lever over it.
    private static func counterSkin() throws -> AIMPSkin {
        try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="40,20"/></properties>
          <controls>
            <control class="SliderMasked" name="Lever"><properties><property name="Bindings"><link Source="Operation" SourcePin="Position" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="0,0,0,0" Size="16,10"/><property name="Skin" value="Lever.Skin"/></properties></control>
          </controls>
        </item></items></layout>
        """, files: [("Lever.Skin.img", strip(positions: 2, horizontal: true))],
        schema: #"<providers><provider name="Operation" class="LogicalOperatorCounter"><properties><property name="Module" value="2"/></properties></provider></providers>"#)
    }

    /// A lever strip: `positions` flat pictures, then its mask, `rows` greys from row 2 (column 2
    /// from the right, for a horizontal one), drawn across `track` and clear elsewhere.
    /// `coloured`, the last frame is a red picture instead.
    /// `black`, a last frame solid black (K-2's glass-lid sliders' mask).
    private static func strip(positions: Int, horizontal: Bool, coloured: Bool = false, black: Bool = false, track: ClosedRange<Int> = 3...6) -> Data {
        let (width, height) = horizontal ? (16, 10) : (10, 16)
        let frames = positions + 1
        var pixels = Data(count: width * height * frames * 4)
        for frame in 0..<frames {
            for y in 0..<height {
                for x in 0..<width {
                    let at = ((frame * height + y) * width + x) * 4
                    var rgba: [UInt8] = [90, 90, 90, 255]
                    if frame == positions {
                        let (along, across) = horizontal ? (width - 1 - x, y) : (y, x)
                        let row = along - 2
                        rgba = black ? [0, 0, 0, 255] : coloured ? [255, 0, 0, 255]
                            : track.contains(across) && rows.indices.contains(row) ? [rows[row], rows[row], rows[row], 255] : [0, 0, 0, 0]
                    }
                    pixels.replaceSubrange(pixels.startIndex + at ..< pixels.startIndex + at + 4, with: rgba)
                }
            }
        }
        return AIMPTestProject.aclImage(width: width, height: height * frames, pixels: pixels, frames: frames)
    }

    private static func open(_ skin: AIMPSkin) throws -> (AIMPSkinMainView, AIMPSkinRuntime) {
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let view = AIMPSkinMainView(frame: CGRect(origin: .zero, size: size))
        view.scheduler.timing = .probe(clock: 1000)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        runtime.start()
        runtime.tick()
        return (view, runtime)
    }

    private static func lever(_ view: AIMPSkinMainView) -> AIMPSkinTarget? {
        view.drawnFrame?.targets.first { $0.name == "Lever" }
    }
}
