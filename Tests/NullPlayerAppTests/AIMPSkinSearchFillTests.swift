import AppKit
import XCTest
@testable import NullPlayer

/// AIMP 3.0's quick search box filled with its `Color` (ad-repo/nullplayer#934).
final class AIMPSkinSearchFillTests: XCTestCase {
    /// Windows 7: AIMP 5.40 draws its search box flat (235, 243, 250), hiding the "Поиск…" drawn into
    /// the window's picture there; NullPlayer showed it under its "Quick search".
    @MainActor func testWindows7sSearchBoxCoversItsOwnPicturedText() throws {
        let skin = try AIMPCorpusSkin.load("Windows 7.acs")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: AIMPSkinHostState(player: .probe)))
        // The box is 322,38 to 529,55. The top bar of the picture's "П" (dark grey, 109, at
        // 325–329,41) is under the fill now, left of where "Quick search" starts.
        for x in 325...329 {
            let rgba = try XCTUnwrap(Self.pixel(frame.image, x: x, y: 41))
            XCTAssertGreaterThan(rgba[0], 220, "x \(x): the box's light blue, not the picture's letter")
            XCTAssertGreaterThan(rgba[2], rgba[0], "x \(x): bluish")
        }
    }

    private static func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8]? {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let color = rep.colorAt(x: x * rep.pixelsWide / image.width, y: y * rep.pixelsHigh / image.height)?
            .usingColorSpace(.sRGB) else { return nil }
        return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map { UInt8(($0 * 255).rounded()) }
    }
}
