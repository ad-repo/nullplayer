import AppKit
import XCTest
@testable import NullPlayer

/// A centred slider track runs its lane drawn as its picture fills, not stretched whole (row 22):
/// AIMP 5.40 keeps J.R ThunderStorm's 50-px seek track (centred, columns 17 and 30) round-ended
/// over its 218-px slider, where stretching the picture whole tapered its ends.
final class AIMPSkinSliderTrackTests: XCTestCase {
    /// A 20×4 `ACLIMG32` track, opaque only in its 3-px caps, centred (draw byte 2), with stretch
    /// columns 8 and 10 (two pixels each) in its clear middle.
    private static func cappedTrack() -> Data {
        let (width, height) = (20, 4)
        var pixels = Data()
        for _ in 0..<height { for x in 0..<width { pixels += x < 3 || x >= 17 ? Data([0xFF, 0xFF, 0xFF, 0xFF]) : Data(count: 4) } }
        let u32 = AIMPTestProject.u32
        var layt = Data([0]) + u32(1) + Data(count: 32)
        layt += Data([2]) + u32(8) + u32(2) + u32(10) + u32(2)
        let draw = u32(0) + Data([2])
        var data = Data("ACLIMG32".utf8) + Data(count: 8)
        data += Data("bits".utf8) + u32(12 + pixels.count) + u32(0) + u32(width) + u32(height) + pixels
        data += Data("layt".utf8) + u32(layt.count) + layt
        data += Data("draw".utf8) + u32(draw.count) + draw
        return data
    }

    func testACentredTrackKeepsItsCapsAlongItsLane() throws {
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="Texture" value="Back"/></properties>
          <controls><control class="SliderHorizontal" name="Seek"><properties>
            <property name="Skin" value="Track"/><property name="PlaceInfo" anchors="1,1,0,0" margins="0,8,0,0" Size="100,4"/>
          </properties></control></controls>
        </item></items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)),
                                             ("Back.img", AIMPTestProject.picture(100, 20) { _, _, _ in false }),
                                             ("Track.img", Self.cappedTrack())])
        let image = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 20))).image
        let rep = NSBitmapImageRep(cgImage: image)
        // Row 9 of the window, the track's second row.
        func alpha(_ x: Int) -> UInt8 {
            let color = rep.colorAt(x: x * rep.pixelsWide / 100 + rep.pixelsWide / 200, y: 9 * rep.pixelsHigh / 20 + rep.pixelsHigh / 40)
            return UInt8(((color?.alphaComponent ?? 0) * 255).rounded())
        }
        XCTAssertEqual([1, 98].map(alpha), [255, 255], "its caps at both ends")
        XCTAssertEqual([4, 10, 60, 95].map(alpha), [0, 0, 0, 0], "3 px each, not stretched with the rest")
    }
}
