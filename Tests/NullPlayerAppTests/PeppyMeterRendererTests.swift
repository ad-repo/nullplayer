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
        // The window's shape picks the artwork set. One size for each, with bars above and below the picture:
        // 480x320, 800x480 and 1280x400. The last set is partial, so its size also gives other meters side bars.
        for size in [CGSize(width: 275, height: 203), CGSize(width: 600, height: 375), CGSize(width: 900, height: 300)] {
            for template in library.templates {
                for volume in stride(from: 0.0, through: 100, by: 25) {
                    XCTAssertEqual(try paintedOutsidePicture(template, volume: volume, size: size), 0,
                                   "\(template.name) at \(volume) in \(size)")
                }
            }
        }
    }

    /// Relax grows from the middle and Fantasy from the sides: at full volume each has a bar in both halves.
    /// Relax drew its two bars on top of each other, and Fantasy its right one outside the picture.
    func testSymmetricBarsMirrorEachOther() throws {
        let library = PeppyMeterLibrary.shared
        for name in ["relax", "fantasy"] {
            let template = try XCTUnwrap(library.template(named: name))
            for size in [CGSize(width: 480, height: 320), CGSize(width: 800, height: 480)] {
                let silent = try pixels(of: template, volume: 0, size: size)
                for volume in [50.0, 100] {
                    let loud = try pixels(of: template, volume: volume, size: size)
                    let width = Int(size.width)
                    var lit = Set<Int>()
                    for i in stride(from: 0, to: loud.count, by: 4) where loud[i..<i + 4] != silent[i..<i + 4] {
                        lit.insert(i / 4 % width)
                    }
                    let left = lit.filter { $0 < width / 2 }
                    let mirroredRight = Set(lit.subtracting(left).map { width - 1 - $0 })
                    XCTAssertGreaterThan(left.count, width / 6, "\(name) at \(volume) in \(size)")
                    // The layouts themselves place the two bars up to 3 pixels off the picture's middle.
                    XCTAssertEqual(columns(left, missingFrom: mirroredRight, tolerance: 3), [],
                                   "left bar of \(name) at \(volume) in \(size)")
                    XCTAssertEqual(columns(mirroredRight, missingFrom: left, tolerance: 3), [],
                                   "right bar, mirrored, of \(name) at \(volume) in \(size)")
                }
            }
        }
    }

    /// The columns that have none of `other` within `tolerance`.
    private func columns(_ columns: Set<Int>, missingFrom other: Set<Int>, tolerance: Int) -> [Int] {
        columns.filter { column in !(column - tolerance...column + tolerance).contains(where: other.contains) }.sorted()
    }

    /// The RGBA pixels of the meter drawn on a clear canvas.
    private func pixels(of template: PeppyMeterTemplate, volume: Double, size: CGSize) throws -> [UInt8] {
        let width = Int(size.width), height = Int(size.height)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        PeppyMeterRenderer.draw(template: template, leftVolume: volume, rightVolume: volume,
                                in: CGRect(origin: .zero, size: size), context: context)
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: data, count: width * height * 4))
    }

    /// Counts the painted pixels outside the fitted background picture.
    private func paintedOutsidePicture(_ template: PeppyMeterTemplate, volume: Double, size: CGSize) throws -> Int {
        let width = Int(size.width), height = Int(size.height)
        let pixels = try pixels(of: template, volume: volume, size: size)

        let library = PeppyMeterLibrary.shared
        let used = library.template(named: template.name, preferredFor: size) ?? template
        let native = library.nativeSize(for: used)
        let scale = min(size.width / native.width, size.height / native.height)
        let barX = (size.width - native.width * scale) / 2, barY = (size.height - native.height * scale) / 2
        // A pixel the picture's edge crosses is partly the picture's.
        let columns = Int(barX.rounded(.down))..<Int((size.width - barX).rounded(.up))
        let rows = Int(barY.rounded(.down))..<Int((size.height - barY).rounded(.up))

        // Only the bars are visited: a debug build is slow over every pixel of every meter.
        let allColumns = Array(0..<width), sideColumns = allColumns.filter { !columns.contains($0) }
        var painted = 0
        for y in 0..<height {
            for x in rows.contains(y) ? sideColumns : allColumns where pixels[(y * width + x) * 4 + 3] > 0 {
                painted += 1
            }
        }
        return painted
    }
}
