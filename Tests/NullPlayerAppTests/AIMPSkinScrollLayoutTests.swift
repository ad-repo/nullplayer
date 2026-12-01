import XCTest
@testable import NullPlayer

/// ad-repo/nullplayer#848: scrolling a skin's playlist re-measured its whole window (outline, glass
/// mask, shadow) on every step.
final class AIMPSkinScrollLayoutTests: XCTestCase {
    /// A list scrolled or its selection changed moves no part of a form; a quick search does (its
    /// rows decide whether the playlist scrolls), as does a script's change.
    func testScrollingIsNotALayoutChange() {
        let old = AIMPSkinState()
        var scrolled = old
        scrolled.lists.playlistTop = 12
        scrolled.lists.select(3)
        XCTAssertFalse(scrolled.layoutMoved(from: old))
        var searched = old
        searched.lists.setSearch(.playlist, "abc")
        XCTAssertTrue(searched.layoutMoved(from: old))
        var editing = old
        editing.lists.searchEditing = .playlist
        XCTAssertTrue(editing.layoutMoved(from: old))
        var scripted = old
        scripted.script.config["x"] = "1"
        XCTAssertTrue(scripted.layoutMoved(from: old))
    }

    /// The glass mask from a frame's own alpha is the mask of its image cropped the same way.
    func testGlassMaskFromAlphaMatchesTheImagesMask() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 24, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        func fill(_ alpha: CGFloat, _ rect: CGRect) { context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: alpha)); context.fill(rect) }
        fill(0.1, CGRect(x: 0, y: 0, width: 40, height: 24))
        fill(1, CGRect(x: 6, y: 2, width: 2, height: 20)); fill(1, CGRect(x: 30, y: 2, width: 2, height: 20))
        fill(1, CGRect(x: 6, y: 2, width: 26, height: 2)); fill(0.3, CGRect(x: 8, y: 8, width: 22, height: 6))
        let image = try XCTUnwrap(context.makeImage())
        let alpha = try XCTUnwrap(AIMPAlphaMask(image))
        for crop in [CGRect(x: 0, y: 0, width: 40, height: 24), CGRect(x: 4, y: 1, width: 30, height: 20)] {
            let fromImage = try XCTUnwrap(AIMPSkinGlassView.mask(for: try XCTUnwrap(image.cropping(to: crop))))
            let fromAlpha = try XCTUnwrap(AIMPSkinGlassView.mask(alpha: alpha, crop: crop))
            XCTAssertEqual(fromImage.width, fromAlpha.width)
            XCTAssertEqual(fromImage.height, fromAlpha.height)
            XCTAssertEqual(fromImage.dataProvider?.data as Data?, fromAlpha.dataProvider?.data as Data?, "crop \(crop)")
        }
    }
}
