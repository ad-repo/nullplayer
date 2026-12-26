import CoreGraphics
import XCTest
@testable import NullPlayer

/// A shadowed group drawn apart with its shadow kept (`PlexampRenderer.drawShadowed`) looks as Core Graphics'
/// own shadowed transparency layer does, comes from the cache while it looks the same, and is cast again
/// when its shadow changes.
final class PlexampShadowTests: XCTestCase {
    /// A window-like context: 100x60 points at 2x, y down, on a grey ground.
    private func window() -> CGContext {
        let c = CGContext.premultipliedSRGB(width: 200, height: 120)!
        c.setFillColor(CGColor(gray: 0.3, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        c.translateBy(x: 0, y: 120)
        c.scaleBy(x: 2, y: -2)
        return c
    }

    private func group(_ c: CGContext) {
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(CGRect(x: 30, y: 20, width: 30, height: 12))
        c.setFillColor(CGColor(srgbRed: 0, green: 0.6, blue: 1, alpha: 0.5))
        c.fillEllipse(in: CGRect(x: 52, y: 26, width: 10, height: 10))
    }

    private func pixels(_ c: CGContext) -> [UInt8] {
        Array(UnsafeBufferPointer(start: c.data!.assumingMemoryBound(to: UInt8.self), count: c.bytesPerRow * c.height))
    }

    func testAShadowedGroupLooksAsATransparencyLayerDoes() throws {
        let renderer = PlexampRenderer(skin: try PlexampSkinDefault.skin(), shaders: nil)
        let area = CGRect(x: 30, y: 20, width: 32, height: 16).insetBy(dx: -14, dy: -14)
        let red = PlexampShadow(offset: CGSize(width: 0, height: -2), blur: 8, color: CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.8))

        let layered = window()
        layered.setShadow(offset: red.offset, blur: red.blur, color: red.color)
        layered.setAlpha(0.7)
        layered.beginTransparencyLayer(in: area, auxiliaryInfo: nil)
        group(layered)
        layered.endTransparencyLayer()

        let drawn = window()
        XCTAssertTrue(renderer.drawShadowed(key: "k", area: area, shadow: red, opacity: 0.7, drawn, group))
        let a = pixels(layered), b = pixels(drawn)
        XCTAssertLessThanOrEqual(zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 0, 2)

        let again = window()
        XCTAssertTrue(renderer.drawShadowed(key: "k", area: area, shadow: red, opacity: 0.7, again, group))
        XCTAssertEqual(pixels(again), b, "a group that looks the same draws its kept shadow")

        let blue = PlexampShadow(offset: red.offset, blur: red.blur, color: CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 0.8))
        let recast = window()
        XCTAssertTrue(renderer.drawShadowed(key: "k", area: area, shadow: blue, opacity: 0.7, recast, group))
        XCTAssertNotEqual(pixels(recast), b, "a changed shadow is cast again")
    }
}
