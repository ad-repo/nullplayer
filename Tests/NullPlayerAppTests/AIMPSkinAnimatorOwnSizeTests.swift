import AppKit
import XCTest
@testable import NullPlayer

/// An animator whose frames are bigger than it every way is drawn at their size, grown from the sides
/// it is anchored to, as a key's picture is (ad-repo/nullplayer#892): Antares v1.7's speakers hold
/// 206x206 woofer cones on 16x16 animators, which AIMP 5.40 draws whole and NullPlayer squeezed to a dot.
final class AIMPSkinAnimatorOwnSizeTests: XCTestCase {
    /// A 200x200 form holding one `class` control placed by `anchors`, `margins` and `size`, its
    /// picture `frame` big with four frames.
    private func rect(_ className: String = "Animator", anchors: String = "1,1,0,0", margins: String = "35,40,0,0",
                      size: String = "16,16", frame: (Int, Int) = (60, 60)) throws -> CGRect {
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="Texture" value="Back"/></properties>
          <controls><control class="\(className)" name="Cone"><properties>
            <property name="Skin" value="Cone"/><property name="PlaceInfo" anchors="\(anchors)" margins="\(margins)" Size="\(size)"/>
          </properties></control></controls>
        </item></items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Back.img", AIMPTestProject.picture(200, 200)),
                                             ("Cone.img", AIMPTestProject.picture(frame.0, frame.1 * 4, frames: 4))])
        let tree = try XCTUnwrap(AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: .init()))
            .tree(size: CGSize(width: 200, height: 200)))
        func find(_ item: AIMPSkinLayout.Item) -> AIMPSkinLayout.Control? {
            item.controls.first { $0.control.name == "Cone" } ?? item.items.lazy.compactMap(find).first
        }
        let cone = try XCTUnwrap(find(tree.root))
        XCTAssertEqual(cone.placed, cone.rect, "masked and mirrored where it is drawn")
        return cone.rect
    }

    /// Anchored left and top, it grows right and down from where the skin put it (Antares' cones).
    func testAnchoredTopLeftItGrowsRightAndDown() throws {
        XCTAssertEqual(try rect(), CGRect(x: 35, y: 40, width: 60, height: 60), "its frames' size, not 16x16")
    }

    /// Anchored right and bottom, it grows left and up from that corner.
    func testAnchoredBottomRightItGrowsLeftAndUp() throws {
        // Its 16x16 rect at 174,164.
        XCTAssertEqual(try rect(anchors: "0,0,1,1", margins: "0,0,10,20"), CGRect(x: 130, y: 120, width: 60, height: 60))
    }

    /// Anchored both ways or neither, it grows about its middle.
    func testAnchoredBothWaysOrNeitherItGrowsAboutItsMiddle() throws {
        XCTAssertEqual(try rect(anchors: "1,1,1,1", margins: "92,92,92,92"), CGRect(x: 70, y: 70, width: 60, height: 60))
        // Free: its 16x16 rect at 138,138 (half the parent's room past its margins), centred on 146.
        XCTAssertEqual(try rect(anchors: "0,0,0,0", margins: "92,92,0,0"), CGRect(x: 116, y: 116, width: 60, height: 60))
    }

    /// Frames bigger one way only, or smaller, still fill the animator as it is placed (the WMP
    /// skins' 25x25 textures stretched over their 632x492 panels).
    func testFramesNotBiggerEveryWayFillItAsPlaced() throws {
        XCTAssertEqual(try rect(frame: (60, 10)), CGRect(x: 35, y: 40, width: 16, height: 16))
        XCTAssertEqual(try rect(anchors: "1,1,1,1", margins: "10,10,10,10", size: "180,180", frame: (25, 25)),
                       CGRect(x: 10, y: 10, width: 180, height: 180))
    }

    /// One with no size is left as it is: nothing shows AIMP drawing it (Telefunken Magnetophon 77's
    /// 0x0 `AnimatorLeft`, 1x1 frames).
    func testOneWithNoSizeIsLeftAlone() throws {
        XCTAssertEqual(try rect(size: "0,0", frame: (1, 1)), CGRect(x: 35, y: 40, width: 0, height: 0))
    }

    /// Drawn where it grew: its mask frame masks the grown frame, and a mirrored one is mirrored
    /// there, not in the 16x16 rect the skin gave it.
    func testItsMaskAndMirrorFollowItsFrame() throws {
        // Frames white on their left half, clear on their right; the mask frame wholly white.
        func skin(_ properties: String) throws -> AIMPSkin {
            let main = """
            <layout><items><item class="LayoutContainer" name="Main"><properties><property name="Texture" value="Back"/></properties>
              <controls><control class="Animator" name="Cone"><properties>
                \(properties)<property name="PlaceInfo" anchors="1,1,0,0" margins="35,40,0,0" Size="16,16"/>
              </properties></control></controls>
            </item></items></layout>
            """
            return try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Back.img", AIMPTestProject.picture(200, 200) { _, _, _ in false }),
                                             ("Cone.img", AIMPTestProject.picture(60, 240, frames: 4) { frame, x, _ in frame == 3 || x < 30 })])
        }
        func alpha(_ skin: AIMPSkin, x: Int, y: Int) throws -> UInt8 {
            let image = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 200))).image
            let rep = NSBitmapImageRep(cgImage: image)
            let color = try XCTUnwrap(rep.colorAt(x: x * rep.pixelsWide / image.width, y: y * rep.pixelsHigh / image.height))
            return UInt8((color.alphaComponent * 255).rounded())
        }
        let masked = try skin(#"<property name="Skin" value="Cone" MaskFrame="3"/>"#)
        XCTAssertEqual(try alpha(masked, x: 55, y: 80), 255, "drawn past the 16x16 rect, under a mask as big")
        let mirrored = try skin(#"<property name="Skin" value="Cone"/><property name="FlipHorizontally" value="True"/>"#)
        XCTAssertEqual(try alpha(mirrored, x: 40, y: 60), 0, "its white left half mirrored to the right of the 60-px frame")
        XCTAssertEqual(try alpha(mirrored, x: 85, y: 60), 255)
    }

    /// Other controls grow the same way (Pioneer RT-707's reel in AIMP 5.40); a key keeps its place,
    /// the painter growing what is drawn (`AIMPSkinPainter.ownSizeRect(_:_:image:in:)`).
    func testOtherControlsGrowButKeysKeepTheirPlace() throws {
        XCTAssertEqual(try rect("Gauge"), CGRect(x: 35, y: 40, width: 60, height: 60))
        XCTAssertEqual(try rect("DigitsDisplay"), CGRect(x: 35, y: 40, width: 60, height: 60))
        XCTAssertEqual(try rect("Button"), CGRect(x: 35, y: 40, width: 16, height: 16))
    }
}
