import AppKit
import XCTest
@testable import NullPlayer

final class PeppyMeterRendererTests: XCTestCase {

    /// A window of another shape than the meter leaves bars around its picture. Many needles turn on a
    /// point below the picture, and must not show in the bar under it (#1156).
    func testNoMeterDrawsOutsideItsPicture() throws {
        let library = PeppyMeterLibrary.shared
        library.loadIfNeeded()
        XCTAssertFalse(library.templates.isEmpty)
        for size in [CGSize(width: 275, height: 203), CGSize(width: 300, height: 400), CGSize(width: 900, height: 200)] {
            for template in library.templates {
                for volume in stride(from: 0.0, through: 100, by: 25) {
                    XCTAssertEqual(try paintedOutsidePicture(template, volume: volume, size: size), 0,
                                   "\(template.name) at \(volume) in \(size)")
                }
            }
        }
    }

    /// Draws the meter on a clear canvas and counts the painted pixels outside the fitted background picture.
    private func paintedOutsidePicture(_ template: PeppyMeterTemplate, volume: Double, size: CGSize) throws -> Int {
        let width = Int(size.width), height = Int(size.height)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        PeppyMeterRenderer.draw(template: template, leftVolume: volume, rightVolume: volume,
                                in: CGRect(origin: .zero, size: size), context: context)

        let library = PeppyMeterLibrary.shared
        let used = library.template(named: template.name, preferredFor: size) ?? template
        let native = library.nativeSize(for: used)
        let scale = min(size.width / native.width, size.height / native.height)
        let barX = (size.width - native.width * scale) / 2, barY = (size.height - native.height * scale) / 2
        // A pixel the picture's edge crosses is partly the picture's.
        let columns = Int(barX.rounded(.down))..<Int((size.width - barX).rounded(.up))
        let rows = Int(barY.rounded(.down))..<Int((size.height - barY).rounded(.up))

        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var painted = 0
        for y in 0..<height {
            for x in 0..<width where !(columns.contains(x) && rows.contains(y)) && pixels[(y * width + x) * 4 + 3] > 0 {
                painted += 1
            }
        }
        return painted
    }
}
