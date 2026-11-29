import CoreGraphics
import Foundation
import XCTest
@testable import NullPlayer

/// What a click and a tooltip reach without a corpus: a key's clear pixels, a scroll view's bare
/// face, and a target clipped by what holds it.
final class AIMPSkinHitTestTests: XCTestCase {
    func testAClickOnAKeysClearPixelsReachesTheKeyUnderIt() throws {
        // Bento's logo: a 68-px About key, clear on its left, over its 29-px OPT key.
        let context = try XCTUnwrap(CGContext(data: nil, width: 68, height: 39, bitsPerComponent: 8, bytesPerRow: 68 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 39, y: 0, width: 29, height: 39))
        let logo = try XCTUnwrap(context.makeImage())
        let options = AIMPSkinTarget(control: .init(value: 1), name: "OPT", kind: .action(.options), rect: CGRect(x: 275, y: 127, width: 29, height: 14))
        var about = AIMPSkinTarget(control: .init(value: 2), name: "About", kind: .action(.mainAbout), rect: CGRect(x: 273, y: 117, width: 68, height: 39))
        about.pixels = AIMPAlphaMask(logo)

        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 285, y: 134))?.name, "OPT")
        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 330, y: 130))?.name, "About")
        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 300, y: 150))?.name, "About",
                       "clear with nothing under it: the key still takes it")
        about.pixels = nil
        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 285, y: 134))?.name, "About", "no picture: its rect")
    }

    /// A scroll view's own area takes the wheel but no click: a press on its bare face reaches no
    /// target (the window moves), one on a key in it the key.
    func testAClickOnAScrollViewsBareFaceReachesNoTarget() {
        let area = AIMPSkinTarget(control: .init(value: Int.min), name: "View", kind: .viewScroll(view: "View", maxTop: 50, thumb: 0),
                                  rect: CGRect(x: 0, y: 0, width: 100, height: 100))
        let key = AIMPSkinTarget(control: .init(value: 1), name: "Key", kind: .action(.options), rect: CGRect(x: 10, y: 10, width: 20, height: 20))
        XCTAssertNil(AIMPSkinTarget.topmost([area, key], at: CGPoint(x: 60, y: 60)))
        XCTAssertEqual(AIMPSkinTarget.topmost([area, key], at: CGPoint(x: 15, y: 15))?.name, "Key")
    }

    /// A target cut by what holds it is in sight only where it shows, for the wheel and drags as for clicks.
    func testAClippedTargetIsInSightOnlyWhereItShows() {
        var slider = AIMPSkinTarget(control: .init(value: 1), name: "Slider", kind: .seek, rect: CGRect(x: 0, y: 0, width: 100, height: 10))
        slider.visibleRect = CGRect(x: 0, y: 0, width: 50, height: 10)
        XCTAssertTrue(slider.isInSight(at: CGPoint(x: 20, y: 5)))
        XCTAssertFalse(slider.isInSight(at: CGPoint(x: 70, y: 5)), "the hidden half")
        XCTAssertFalse(slider.hit(CGPoint(x: 70, y: 5)))
    }

    /// A control held in a smaller one shows its tooltip only over the part that draws.
    @MainActor func testAClippedControlsTooltipCoversOnlyWhatShows() throws {
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <controls><control class="Panel" name="Holder"><properties><property name="PlaceInfo" margins="10,10,0,0" Size="50,40"/></properties>
            <controls><control class="Button" name="Child"><properties><property name="Bindings">
              <link Source="acPlayerPlay" TargetPin="Action"/><link Source="acPlayerPlay" TargetPin="Hint"/></property>
              <property name="PlaceInfo" margins="0,0,0,0" Size="100,20"/></properties></control></controls>
          </control></controls>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 100), form: nil,
                                                         host: AIMPSkinHostState(), state: AIMPSkinState()))
        let child = try XCTUnwrap(frame.namedRects["Child"])
        XCTAssertGreaterThan(child.width, 60, "the child is wider than its holder")
        XCTAssertNotNil(frame.hint(at: CGPoint(x: child.minX + 5, y: child.midY)))
        XCTAssertNil(frame.hint(at: CGPoint(x: child.minX + 70, y: child.midY)), "past the holder's edge, where it does not draw")
    }
}
