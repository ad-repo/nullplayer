import XCTest
@testable import NullPlayer

/// B489 (#877): a `file="$solid"` bitmap drawn as a layer's `image=` had no pixels. D-Reliction's beat
/// visualizers cut a region out of one (`player.Beat Layer`) every frame, so they showed nothing.
final class WinampModernB489Tests: XCTestCase {

    func testASolidBitmapIsItsColourAtItsDeclaredSize() throws {
        let renderer = try makeRenderer(#"<bitmap id="fill" file="$solid" color="255,0,0" w="4" h="2"/>"#)
        let bitmap = try XCTUnwrap(renderer.resources.bitmap(identifier: "fill"))
        XCTAssertEqual(bitmap.width, 4)
        XCTAssertEqual(bitmap.height, 2)
        XCTAssertEqual(try pixel(of: bitmap.image), [255, 0, 0, 255])
    }

    /// No `w`/`h`, as D-Reliction's is: one pixel, which a layer stretches to its rect.
    func testAnUnsizedSolidIsOnePixel() throws {
        let renderer = try makeRenderer(#"<bitmap id="fill" file="$solid" color="0,0,255"/>"#)
        let bitmap = try XCTUnwrap(renderer.resources.bitmap(identifier: "fill"))
        XCTAssertEqual(bitmap.width, 1)
        XCTAssertEqual(bitmap.height, 1)
        XCTAssertEqual(try pixel(of: bitmap.image), [0, 0, 255, 255])
    }

    /// `alpha="0"` is a skin's invisible placeholder (cPro_MMD's `player.led.off` declares no colour
    /// at all); it must stay clear, not draw the white an absent colour falls back to.
    func testAZeroAlphaSolidIsClear() throws {
        let renderer = try makeRenderer(#"<bitmap id="led" file="$solid" w="14" h="14" alpha="0"/>"#)
        let bitmap = try XCTUnwrap(renderer.resources.bitmap(identifier: "led"))
        XCTAssertEqual(try pixel(of: bitmap.image)[3], 0)
    }

    // MARK: - Fixtures

    private func makeRenderer(_ bitmap: String) throws -> WasabiSceneRenderer {
        let loaded = try makeWinampModernSkin(xml: """
        <WasabiXML>
          \(bitmap)
          <container id="main"><layout id="normal" w="16" h="16"/></container>
        </WasabiXML>
        """)
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: WinampModernStubHost())
        addTeardownBlock { renderer.teardown() }
        return renderer
    }

    /// The top-left pixel, straight RGBA.
    private func pixel(of image: CGImage) throws -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8,
                                              bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return rgba
    }
}
