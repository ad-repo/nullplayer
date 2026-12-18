import AppKit
import XCTest
@testable import NullPlayer

/// A `Panel`'s `CoverFrame` goes over the panel and the controls it holds: the Onkyo M-504's VU
/// dial (frame 1 of `VU_Mask_L.Skin`, its markings clear over the green backlight panel), and
/// Denon Classic Style's meters, as AIMP 5.40 draws them.
final class AIMPSkinPanelCoverTests: XCTestCase {
    /// What the right-hand pixel shows ("red", "white" or "other") of a 100x100 panel whose picture
    /// is white on its left half in frame 0 and on its right half in frame 1, holding a red panel
    /// that fills it.
    @MainActor private static func right(_ skinAttributes: String, panel: String = "", x: Int = 75) throws -> String {
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,100"/></properties>
          <controls><control class="Panel" name="Dial"><properties>
            <property name="Skin" \(skinAttributes) value="DialSkin"/>\(panel)<property name="PlaceInfo" margins="0,0,0,0" Size="100,100"/></properties>
            <controls><control class="Panel" name="Light"><properties><property name="Color" value="-65536"/>
              <property name="PlaceInfo" margins="0,0,0,0" Size="100,100"/></properties></control></controls>
          </control></controls>
        </item></items></layout>
        """, files: [("DialSkin.img", AIMPTestProject.picture(100, 200, frames: 2) { frame, x, _ in (x < 50) == (frame == 0) })])
        let image = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 100), host: AIMPSkinHostState(player: .probe))).image
        // The renderer's colour space shifts pure red a little (255, 38, 0).
        let p = try XCTUnwrap(pixel(image, x: x, y: 50))
        return p[0] > 200 && p[1] > 200 && p[2] > 200 ? "white" : p[0] > 200 && p[1] < 100 && p[2] < 100 ? "red" : "other \(p)"
    }

    @MainActor func testACoverFrameGoesOverThePanelAndWhatItHolds() throws {
        XCTAssertEqual(try Self.right(""), "red", "no cover: the red panel it holds")
        XCTAssertEqual(try Self.right(#"CoverFrame="1""#), "white", "frame 1 over the red")
    }

    /// 0 and -1 (none) draw nothing more.
    @MainActor func testACoverFrameOfZeroOrNoneChangesNothing() throws {
        XCTAssertEqual(try Self.right(#"CoverFrame="0""#), "red")
        XCTAssertEqual(try Self.right(#"CoverFrame="-1""#), "red")
    }

    /// A cover that is the frame the panel shows is not drawn again over what it holds.
    @MainActor func testACoverFrameThePanelShowsIsNotDrawnAgain() throws {
        XCTAssertEqual(try Self.right(#"CoverFrame="1""#, panel: #"<property name="Frame" value="1"/>"#), "red")
    }

    /// 0 is none even over a panel showing another frame: frame 0's white left half is not drawn
    /// over the red it holds.
    @MainActor func testACoverFrameOfZeroOverAnotherFrameChangesNothing() throws {
        XCTAssertEqual(try Self.right(#"CoverFrame="0""#, panel: #"<property name="Frame" value="1"/>"#, x: 25), "red")
    }

    /// A mirrored panel's cover is mirrored as its picture is: frame 1's white right half lands on
    /// the left.
    @MainActor func testAMirroredPanelsCoverIsMirrored() throws {
        let flipped = #"<property name="FlipHorizontally" value="True"/>"#
        XCTAssertEqual(try Self.right(#"CoverFrame="1""#, panel: flipped, x: 25), "white")
        XCTAssertEqual(try Self.right(#"CoverFrame="1""#, panel: flipped, x: 75), "red")
    }

    private static func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8]? {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let color = rep.colorAt(x: x * rep.pixelsWide / image.width, y: y * rep.pixelsHigh / image.height)?
            .usingColorSpace(.sRGB) else { return nil }
        return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map { UInt8(($0 * 255).rounded()) }
    }
}
