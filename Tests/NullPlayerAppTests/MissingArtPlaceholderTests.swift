import XCTest
@testable import NullPlayer

/// The picture for library items with no art (#1263).
@MainActor
final class MissingArtPlaceholderTests: XCTestCase {
    /// A reset chosen after an image must not be overwritten by that image, however long the image takes to read.
    func testChangesApplyInTheOrderTheyWereQueued() async {
        var applied: [String] = []
        let image = MissingArtPlaceholder.queue {
            try? await Task.sleep(nanoseconds: 50_000_000)
            applied.append("image")
            return true
        }
        let reset = MissingArtPlaceholder.queue {
            applied.append("reset")
            return true
        }
        _ = await (image.value, reset.value)
        XCTAssertEqual(applied, ["image", "reset"])
    }

    func testTheDiscIsRoundWithAClearHole() throws {
        let disc = try XCTUnwrap(MissingArtDisc.image)
        let bitmap = NSBitmapImageRep(cgImage: disc), side = disc.width
        XCTAssertEqual(side, disc.height)
        XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: 1, y: 1)).alphaComponent, 0, "corner")
        XCTAssertLessThan(try XCTUnwrap(bitmap.colorAt(x: side / 2, y: side / 2)).alphaComponent, 0.2, "hole")
        XCTAssertGreaterThan(try XCTUnwrap(bitmap.colorAt(x: side / 2, y: side / 5)).alphaComponent, 0.5, "disc: see-through, but there")
    }
}
