import AppKit
import XCTest
import ZIPFoundation
@testable import NullPlayer

/// B488: a script that writes geometry every tick — cPro's beat meter resizes two bars about 87 times
/// a second — must cost what it moved, not the whole window. These pin the pieces that make it so:
/// the scene damage a write produces, the memoized walk that produces it, the partial frame that
/// repaints it, and the clock-driven repaints that ask only when something they draw changed.
final class WinampModernB488Tests: XCTestCase {
    private static let sceneXML = """
    <WasabiXML>
      <bitmap id="panel" file="$solid" color="40,40,40" w="200" h="100"/>
      <bitmap id="bar" file="$solid" color="255,255,255" w="10" h="10"/>
      <container id="main">
        <layout id="normal" w="200" h="100" background="panel">
          <group id="meters" x="0" y="0" w="200" h="50">
            <group id="bars" x="0" y="0" w="200" h="50">
              <layer id="left" image="bar" x="10" y="10" w="20" h="10"/>
              <layer id="right" image="bar" x="100" y="10" w="20" h="10"/>
            </group>
          </group>
          <songticker id="ticker" x="0" y="60" w="200" h="12"/>
          <text id="clock" display="time" x="0" y="80" w="40" h="10"/>
          <slider id="seeker" action="seek" thumb="bar" x="50" y="80" w="140" h="10"/>
          <group id="info" x="0" y="90" w="200" h="10">
            <text id="title" display="songtitle" x="0" y="0" h="10"/>
          </group>
        </layout>
      </container>
    </WasabiXML>
    """

    // MARK: - Scene damage

    func testTheFirstWalkDamagesEverythingAndAQuietOneNothing() throws {
        let (renderer, _, _) = try makeRenderer()
        XCTAssertTrue(renderer.takeSceneDamage().isInfinite, "with no previous walk there is nothing to diff against")
        XCTAssertTrue(renderer.takeSceneDamage().isNull, "a scene nothing wrote to has no damage")
    }

    /// The beat meter's case: one bar moves, and the damage is where it was and where it is — not the
    /// other bar, not the window.
    func testAGeometryWriteDamagesOnlyTheOldAndNewBoxes() throws {
        let (renderer, loaded, _) = try makeRenderer()
        _ = renderer.takeSceneDamage()
        let left = try object("left", in: loaded)
        XCTAssertTrue(left.setAttribute("x", value: "40"))
        XCTAssertEqual(renderer.takeSceneDamage(), CGRect(x: 10, y: 10, width: 50, height: 10))
        XCTAssertTrue(left.setAttribute("w", value: "5"))
        XCTAssertEqual(renderer.takeSceneDamage(), CGRect(x: 40, y: 10, width: 20, height: 10),
                       "a narrower bar damages the width it gave up")
    }

    func testHidingAnObjectDamagesItsBox() throws {
        let (renderer, loaded, _) = try makeRenderer()
        _ = renderer.takeSceneDamage()
        XCTAssertTrue(try object("right", in: loaded).setAttribute("visible", value: "0"))
        XCTAssertEqual(renderer.takeSceneDamage(), CGRect(x: 100, y: 10, width: 20, height: 10))
    }

    /// The memo copies every subtree the writes did not touch; what it serves must be what a walk
    /// from scratch would have produced. The first write is two groups deep, so only `meters`' own
    /// subtree stamp says the copy is stale: its parent's family stamp does not move.
    func testTheMemoizedSceneMatchesAFullWalk() throws {
        let (renderer, loaded, host) = try makeRenderer()
        func describe(_ nodes: [WasabiSceneNode]) -> [String] {
            nodes.map { "\($0.object.xmlID ?? $0.object.typeName) \($0.frame) \($0.clipping.rect)" }
        }
        func assertMatchesAFreshWalk(_ message: String) throws {
            let fresh = try WasabiSceneRenderer(loadedSkin: loaded, host: host)
            defer { fresh.teardown() }
            XCTAssertEqual(describe(renderer.sceneNodes()), describe(fresh.sceneNodes()), message)
        }
        _ = renderer.sceneNodes()
        XCTAssertTrue(try object("left", in: loaded).setAttribute("x", value: "60"))
        try assertMatchesAFreshWalk("a write two groups deep")
        XCTAssertTrue(try object("meters", in: loaded).setAttribute("y", value: "5"))
        XCTAssertTrue(try object("ticker", in: loaded).setAttribute("w", value: "150"))
        XCTAssertTrue(try object("right", in: loaded).setAttribute("visible", value: "0"))
        try assertMatchesAFreshWalk("a moved group, a resized sibling and a hidden layer")
    }

    /// A text with no width is as wide as what the host gives it to show, which no graph stamp
    /// sees: a new track has to re-solve it even when the next walk copies everything else.
    func testAHostSizedTextFollowsTheHostAcrossAMemoizedWalk() throws {
        let (renderer, loaded, host) = try makeRenderer()
        host.trackTitle = "Short"
        func titleWidth(_ renderer: WasabiSceneRenderer) throws -> CGFloat {
            try XCTUnwrap(renderer.sceneNodes().first { $0.object.xmlID == "title" }).frame.width
        }
        let short = try titleWidth(renderer)
        host.trackTitle = "A much longer title than before"
        XCTAssertTrue(try object("left", in: loaded).setAttribute("x", value: "60"))
        let fresh = try WasabiSceneRenderer(loadedSkin: loaded, host: host)
        defer { fresh.teardown() }
        XCTAssertGreaterThan(try titleWidth(fresh), short, "the fixture's title really is sized by its text")
        XCTAssertEqual(try titleWidth(renderer), try titleWidth(fresh))
    }

    // MARK: - The partial frame

    /// The live damage check's claim as a unit test: repainting only the damage, and recording only
    /// the nodes that meet it, leaves the same pixels a whole repaint does.
    func testRepaintingOnlyTheDamageMatchesAWholeRepaint() throws {
        let (renderer, loaded, _) = try makeRenderer()
        let scale: CGFloat = 2
        let width = 400, height = 200
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func job(_ rects: [CGRect]) -> WinampModernCanvas.Job {
            renderer.canvasJob(pixelWidth: width, pixelHeight: height, scale: scale, rects: rects,
                               colorSpace: space, pressed: nil, hovered: nil)
        }
        let window = WinampModernCanvas()
        XCTAssertNotNil(window.render(job([whole])))
        _ = renderer.takeSceneDamage()

        XCTAssertTrue(try object("left", in: loaded).setAttribute("x", value: "40"))
        let damage = renderer.takeSceneDamage()
        guard !damage.isNull, !damage.isInfinite else { return XCTFail("a moved bar has a finite damage box") }
        // Skin space is top-left, the canvas bottom-left.
        let device = CGRect(x: damage.minX * scale, y: (100 - damage.maxY) * scale,
                            width: damage.width * scale, height: damage.height * scale).integral
        let partial = try XCTUnwrap(window.render(job([device])))
        let repainted = try XCTUnwrap(WinampModernCanvas().render(job([whole])))
        XCTAssertEqual(bytes(partial.picture), bytes(repainted.picture))
    }

    func testADrawListKeepsOnlyDrawsThatMeetItsRegions() {
        let list = WasabiDrawList(ctm: CGAffineTransform(scaleX: 2, y: 2), clip: CGRect(x: 0, y: 0, width: 400, height: 200),
                                  regions: [CGRect(x: 0, y: 0, width: 40, height: 40)])
        XCTAssertTrue(list.mayDraw(CGRect(x: 5, y: 5, width: 5, height: 5)), "inside a region, in user space")
        XCTAssertFalse(list.mayDraw(CGRect(x: 100, y: 50, width: 10, height: 10)), "inside the clip, outside every region")
        list.clip(to: CGRect(x: 15, y: 15, width: 5, height: 5))
        XCTAssertFalse(list.mayDraw(CGRect(x: 5, y: 5, width: 5, height: 5)), "outside the narrowed clip")
        let whole = WasabiDrawList(ctm: .identity, clip: CGRect(x: 0, y: 0, width: 400, height: 200))
        XCTAssertTrue(whole.mayDraw(CGRect(x: 300, y: 150, width: 10, height: 10)), "a whole frame keeps every draw")
    }

    // MARK: - Repaints that ask only when something changed

    /// The animation clock repaints a ticker only while its last draw scrolled it. cPro's title fits
    /// its box and was repainted 30 times a second regardless.
    func testTheRendererNotesWhetherATickerScrolled() throws {
        let (renderer, loaded, host) = try makeRenderer()
        let ticker = try object("ticker", in: loaded).stableID
        host.trackTitle = "Fits"
        draw(renderer)
        XCTAssertEqual(renderer.tickerScrolls[ticker], false)
        host.trackTitle = String(repeating: "A title far too long for its box ", count: 6)
        renderer.invalidateSceneCache()
        draw(renderer)
        XCTAssertEqual(renderer.tickerScrolls[ticker], true)
    }

    /// The playback clock calls about 30 times a second; a readout changes once a second and the seek
    /// thumb once per pixel, so most calls repaint nothing.
    @MainActor
    func testTheClockRepaintsOnlyWhatItsTickChanged() throws {
        let (view, host) = try makeView()
        host.duration = 100
        host.currentTime = 10
        // The plan the tick takes, not the window's branch for it: a headless view that is off screen
        // answers every repaint request the same way, so the branch says nothing about the clock.
        func repaints() -> Bool { view.takeClockRepaint() != .none }
        XCTAssertTrue(repaints(), "the first tick paints what nothing has painted yet")
        XCTAssertFalse(repaints(), "the same moment again changes nothing")
        host.currentTime = 10.01
        XCTAssertFalse(repaints(), "same readout, thumb within the same pixel")
        host.currentTime = 11
        XCTAssertTrue(repaints(), "the readout moved on a second")
    }

    // MARK: - Fixtures

    private func object(_ id: String, in loaded: WinampModernLoadedSkin) throws -> WasabiObject {
        try XCTUnwrap(loaded.runtime.graph.objects(xmlID: id).first)
    }

    private func makeRenderer() throws -> (WasabiSceneRenderer, WinampModernLoadedSkin, TestHost) {
        let loaded = try makeSkin(xml: Self.sceneXML)
        let host = TestHost()
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: host)
        addTeardownBlock { renderer.teardown() }
        return (renderer, loaded, host)
    }

    @MainActor
    private func makeView() throws -> (WinampModernMainView, TestHost) {
        let loaded = try makeSkin(xml: Self.sceneXML)
        let host = TestHost()
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: host)
        let runtime = try WinampModernScriptRuntime(loadedSkin: loaded, host: host)
        let view = WinampModernMainView(renderer: renderer, scripts: runtime, host: host)
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        addTeardownBlock { view.teardown() }
        return (view, host)
    }

    private func draw(_ renderer: WasabiSceneRenderer) {
        let context = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 800,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        renderer.draw(in: context)
    }

    private func bytes(_ image: CGImage) -> Data {
        image.dataProvider?.data as Data? ?? Data()
    }

    private func makeSkin(xml: String) throws -> WinampModernLoadedSkin {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WinampModernB488Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("B488-\(UUID().uuidString).wal")
        let archive = try Archive(url: url, accessMode: .create)
        let payload = Data(xml.utf8)
        try archive.addEntry(with: "skin.xml", type: .file, uncompressedSize: Int64(payload.count),
                             compressionMethod: .none) { position, size in
            let start = Int(position)
            guard start < payload.count else { return Data() }
            return payload.subdata(in: start..<min(payload.count, start + size))
        }
        let loaded = try WinampModernSkinLoader(engineStore: nil).load(from: url)
        addTeardownBlock { loaded.teardown() }
        return loaded
    }

    private final class TestHost: WinampModernHost {
        var playbackState: PlaybackState = .playing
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
