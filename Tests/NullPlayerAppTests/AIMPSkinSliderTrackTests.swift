import AppKit
import XCTest
@testable import NullPlayer

/// A centred slider track runs its lane drawn as its picture fills, not stretched whole (row 22):
/// AIMP 5.40 keeps J.R ThunderStorm's 50-px seek track (centred, columns 17 and 30) round-ended
/// over its 218-px slider, where stretching the picture whole tapered its ends.
final class AIMPSkinSliderTrackTests: XCTestCase {
    /// A 20×4 `ACLIMG32` track, opaque only in its 3-px caps, centred (draw byte 2), with stretch
    /// columns 8 and 10 (two pixels each) in its clear middle.
    private static func cappedTrack(slicedAlong: Bool = false) -> Data {
        let (width, height) = (20, 4)
        var pixels = Data()
        for _ in 0..<height { for x in 0..<width { pixels += x < 3 || x >= 17 ? Data([0xFF, 0xFF, 0xFF, 0xFF]) : Data(count: 4) } }
        let u32 = AIMPTestProject.u32
        // Its caps as stretch columns, or as margins along its length.
        var layt = Data([0]) + u32(1) + (slicedAlong ? u32(3) + u32(0) + u32(3) + u32(0) : Data(count: 16)) + Data(count: 16)
        layt += Data([2]) + (slicedAlong ? Data(count: 16) : u32(8) + u32(2) + u32(10) + u32(2))
        let draw = u32(0) + Data([2])
        var data = AIMPTestProject.aclImage(width: width, height: height, pixels: pixels)
        data += Data("layt".utf8) + u32(layt.count) + layt
        data += Data("draw".utf8) + u32(draw.count) + draw
        return data
    }

    /// Sliced only along its length, a centred track fills the slider across: AIMP 5.40 drew a
    /// synthetic 40×8 track sliced 6 and 6 over the whole height of a 20-px slider.
    func testATrackSlicedOnlyAlongItsLengthFillsTheSliderAcross() throws {
        let alpha = try Self.alphas(track: Self.cappedTrack(slicedAlong: true), height: 12)
        XCTAssertEqual([4, 15].map { alpha(1, $0) }, [255, 255], "its cap from top to bottom, not 4 px")
        XCTAssertEqual([45, 50, 55].map { alpha($0, 10) }, [0, 0, 0], "its clear middle at its own size")
        XCTAssertEqual([30, 70].map { alpha($0, 10) }, [255, 255], "its caps stretched over the rest")
    }

    func testACentredTrackKeepsItsCapsAlongItsLane() throws {
        let alpha = try Self.alphas(track: Self.cappedTrack(), height: 4)
        // Row 9 of the window, the track's second row.
        XCTAssertEqual([1, 98].map { alpha($0, 9) }, [255, 255], "its caps at both ends")
        XCTAssertEqual([4, 10, 60, 95].map { alpha($0, 9) }, [0, 0, 0, 0], "3 px each, not stretched with the rest")
    }

    /// A double click puts an effect's slider back to its default, or where the skin's own right click sets it (#1299),
    /// after the first click moved it; the volume's and a band's go where they were clicked.
    @MainActor
    func testADoubleClickResetsAnEffectsSlider() throws {
        let own = #"<link Source="prvReverb" TargetPin="ContextMenu" Expression="25"/>"#
        let cases: [(provider: String, extra: String, last: AIMPSkinCommand)] = [
            ("prvTempo", "", .set(.speed, 0.5)),
            ("prvPitch", "", .set(.pitch, 0.5)),
            ("prvReverb", "", .set(.soundEffect(.reverb), 0)),
            ("prvReverb", own, .set(.soundEffect(.reverb), 0.25)),
            ("prvTrueBass", "", .set(.trueBass, 0)),
            ("prvVolume", "", .set(.volume, 0.8)),
        ]
        for (provider, extra, last) in cases {
            let skin = try AIMPTestProject.skin([
                ("AIMPMainForm.xml", Self.sliderMain(binding: provider, extra: extra)),
                ("Back.img", AIMPTestProject.picture(100, 20) { _, _, _ in true }),
            ])
            let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
            view.scheduler.timing = .probe(clock: 1000)
            let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
            runtime.scripts.timing = .inline
            var asked: [AIMPSkinCommand] = []
            runtime.onAction = { asked.append($0) }
            view.runtime = runtime
            runtime.start()
            defer { runtime.stop() }
            for clicks in [1, 2] {
                try Self.click(view, count: clicks)
                if clicks == 1, provider != "prvVolume" { XCTAssertNotEqual(asked.last, last, "\(provider): one click moves it") }
            }
            XCTAssertEqual(asked.last, last, provider)
        }
    }

    /// A 100×20 main form with one horizontal slider bound to `provider`, plus `extra` in its bindings.
    private static func sliderMain(binding provider: String, extra: String) -> Data {
        Data("""
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="Texture" value="Back"/></properties>
          <controls><control class="SliderHorizontal" name="Knob"><properties>
            <property name="Bindings"><link Source="\(provider)" SourcePin="Action" TargetPin="Action"/>\(extra)</property>
            <property name="PlaceInfo" anchors="1,1,0,0" margins="0,0,0,0" Size="100,20"/>
          </properties></control></controls>
        </item></items></layout>
        """.utf8)
    }

    /// A press, drag and release at 80 px across `view`, as the `count`th click of a double click.
    private static func click(_ view: AIMPSkinMainView, count: Int) throws {
        let location = view.convert(NSPoint(x: 80, y: 10), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                                                         windowNumber: 0, context: nil, eventNumber: 0, clickCount: count, pressure: 1))
            switch type {
            case .leftMouseDown: view.mouseDown(with: event)
            case .leftMouseDragged: view.mouseDragged(with: event)
            default: view.mouseUp(with: event)
            }
        }
    }

    /// A 100×20 window holding a 100-px slider `height` px high, centred, its track `track`: the alpha
    /// drawn at a window pixel.
    private static func alphas(track: Data, height: Int) throws -> (Int, Int) -> UInt8 {
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="Texture" value="Back"/></properties>
          <controls><control class="SliderHorizontal" name="Seek"><properties>
            <property name="Skin" value="Track"/><property name="PlaceInfo" anchors="1,1,0,0" margins="0,\((20 - height) / 2),0,0" Size="100,\(height)"/>
          </properties></control></controls>
        </item></items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)),
                                             ("Back.img", AIMPTestProject.picture(100, 20) { _, _, _ in false }),
                                             ("Track.img", track)])
        let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 20))).image)
        return { x, y in
            let color = rep.colorAt(x: x * rep.pixelsWide / 100 + rep.pixelsWide / 200, y: y * rep.pixelsHigh / 20 + rep.pixelsHigh / 40)
            return UInt8(((color?.alphaComponent ?? 0) * 255).rounded())
        }
    }

    /// A slider's lit frame runs to its thumb's middle, so AndroEvolution's 18-px end-cap thumb meets
    /// the fill at any position (its 680-px seek bar 6 % in: to 40 + 9, not 41); with no thumb, or one
    /// held still, to the value.
    func testAFillRunsToTheThumbsMiddle() {
        let track = CGRect(x: 60, y: 0, width: 680, height: 20)
        let thumb = AIMPSkinPainter.thumbRect(in: track, thumb: CGSize(width: 18, height: 20), fraction: 0.06, vertical: false)
        XCTAssertEqual(AIMPSkinPainter.filledRect(in: track, thumb: thumb, fraction: 0.06, vertical: false).maxX, thumb.midX)
        XCTAssertEqual(AIMPSkinPainter.filledRect(in: track, thumb: nil, fraction: 0.06, vertical: false).width, 41)
        let upright = CGRect(x: 0, y: 100, width: 7, height: 104)
        let knob = AIMPSkinPainter.thumbRect(in: upright, thumb: CGSize(width: 7, height: 30), fraction: 0.25, vertical: true)
        let filled = AIMPSkinPainter.filledRect(in: upright, thumb: knob, fraction: 0.25, vertical: true)
        XCTAssertEqual(filled.minY, knob.midY, "upright, from the bottom to the knob's middle")
        XCTAssertEqual(filled.maxY, upright.maxY)
        let short = CGRect(x: 50, y: 0, width: 20, height: 7)
        let held = AIMPSkinPainter.thumbRect(in: short, thumb: CGSize(width: 30, height: 7), fraction: 1, vertical: false)
        XCTAssertEqual(AIMPSkinPainter.filledRect(in: short, thumb: held, fraction: 1, vertical: false).width, 20, "a thumb held still: to the value")
    }

    /// A horizontal slider shorter than its thumb holds it still too.
    func testAThumbWiderThanItsTrackStaysPut() {
        let track = CGRect(x: 50, y: 0, width: 20, height: 7), thumb = CGSize(width: 30, height: 7)
        XCTAssertEqual(AIMPSkinPainter.thumbRect(in: track, thumb: thumb, fraction: 0, vertical: false),
                       AIMPSkinPainter.thumbRect(in: track, thumb: thumb, fraction: 1, vertical: false))
        XCTAssertEqual(AIMPSkinPainter.thumbRect(in: track, thumb: thumb, fraction: 1, vertical: false).midX, track.midX)
    }

    /// A vertical slider shorter than its thumb holds the thumb still, centred on it: its travel,
    /// negative, ran it backwards (Loreen's EQ bands, squeezed in a window opened too short, rose
    /// as their band fell).
    func testAThumbTallerThanItsTrackStaysPut() {
        let track = CGRect(x: 0, y: 100, width: 7, height: 20), thumb = CGSize(width: 7, height: 30)
        let low = AIMPSkinPainter.thumbRect(in: track, thumb: thumb, fraction: 0, vertical: true)
        let high = AIMPSkinPainter.thumbRect(in: track, thumb: thumb, fraction: 1, vertical: true)
        XCTAssertEqual(low, high)
        XCTAssertEqual(low.midY, track.midY)
        // With room, high is up (Cocoa-flipped canvas: smaller y), low down.
        let room = CGRect(x: 0, y: 100, width: 7, height: 104)
        XCTAssertLessThan(AIMPSkinPainter.thumbRect(in: room, thumb: thumb, fraction: 1, vertical: true).minY,
                          AIMPSkinPainter.thumbRect(in: room, thumb: thumb, fraction: 0, vertical: true).minY)
    }
}
