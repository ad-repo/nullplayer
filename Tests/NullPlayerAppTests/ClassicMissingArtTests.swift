import AppKit
import XCTest
import ZIPFoundation
@testable import NullPlayer

/// A classic skin can leave out balance.bmp and eqmain.bmp. The balance slider is drawn from its volume.bmp then,
/// and the equalizer from the built-in Silver skin's eqmain.bmp.
final class ClassicMissingArtTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("missing-art-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    func testTheBalanceSliderIsDrawnFromVolumeWhereTheSkinHasNoBalance() throws {
        let volume = try bitmap(.systemPink, width: 68, height: 433)
        let drawn = try pixels(of: load(["volume.bmp": volume])) { $0.drawBalanceSlider(value: 0, isPressed: false, in: $1) }
        let expected = try pixels(of: load(["balance.bmp": volume])) { $0.drawBalanceSlider(value: 0, isPressed: false, in: $1) }
        XCTAssertEqual(drawn, expected)
    }

    func testASkinsOwnBalanceIsKept() throws {
        let skin = try load(["volume.bmp": bitmap(.systemPink, width: 68, height: 433),
                             "balance.bmp": bitmap(.systemGreen, width: 47, height: 433)])
        XCTAssertIdentical(skin.balanceSheet, skin.balance)
    }

    func testTheEqualizerIsTheBuiltInSkinsWhereTheSkinHasNone() throws {
        let silver = try SkinLoader.shared.load(from: XCTUnwrap(BundleHelper.url(
            forResource: "NullPlayer-Silver", withExtension: "wsz", subdirectory: "Resources/Skins")))
        XCTAssertNil(silver.borrowedEqmain)
        let skin = try load(["main.bmp": bitmap(.systemPink, width: 275, height: 116)])
        XCTAssertNil(skin.eqmain, "the title colours of other windows are read from it")
        let drawn = try equalizer(of: skin), expected = try equalizer(of: silver)
        let title = 275 * Int(SkinElements.titleBarHeight)
        XCTAssertEqual(drawn.dropFirst(title), expected.dropFirst(title))
        // Silver's own title bar is blank, so the name and the two buttons are written on it
        let written = (0..<title).filter { drawn[$0] != expected[$0] }.map { CGFloat($0 % 275) }
        for (what, columns) in [("name", 110...165), ("roll-up button", 254...263), ("close button", 264...273)]
            as [(String, ClosedRange<CGFloat>)] {
            XCTAssertTrue(written.contains(where: columns.contains), "no \(what)")
        }
        XCTAssertTrue(skin.spriteSheets.contains { $0 === skin.equalizerSheet }, "never smoothed")
    }

    func testASkinsOwnEqualizerIsKept() throws {
        let skin = try load(["eqmain.bmp": bitmap(.systemGreen, width: 275, height: 315)])
        XCTAssertNil(skin.borrowedEqmain)
        XCTAssertIdentical(skin.equalizerSheet, skin.eqmain)
    }

    private func equalizer(of skin: Skin) throws -> [UInt32] {
        typealias Positions = SkinElements.Equalizer.Positions
        return try pixels(of: skin) { renderer, context in
            renderer.drawEqualizerBackground(in: context, bounds: NSRect(origin: .zero, size: Skin.baseEQSize), isActive: true)
            for (button, position) in [(ButtonType.eqOnOff, Positions.onButton), (.eqAuto, Positions.autoButton),
                                       (.eqPresets, Positions.presetsButton)] {
                renderer.drawButton(button, state: .normal, at: position, in: context)
            }
            renderer.drawEQSlider(in: SkinElements.Equalizer.Sliders.column(atX: SkinElements.Equalizer.Sliders.bandX(0)),
                                  value: 6, in: context)
            renderer.drawEQGraph(bands: [Float](repeating: 3, count: 10), isEnabled: true, in: context)
        }
    }

    private func pixels(of skin: Skin, _ draw: (SkinRenderer, CGContext) -> Void) throws -> [UInt32] {
        let width = 275, height = 116
        var pixels = [UInt32](repeating: 0, count: width * height)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.interpolationQuality = .none
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            // Sprites are drawn into the current context
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            draw(SkinRenderer(skin: skin), context)
            NSGraphicsContext.restoreGraphicsState()
        }
        XCTAssertTrue(pixels.contains { $0 != 0 }, "nothing drawn")
        return pixels
    }

    private func load(_ files: [String: Data]) throws -> Skin {
        let wsz = folder.appendingPathComponent("\(UUID().uuidString).wsz")
        let archive = try Archive(url: wsz, accessMode: .create)
        for (path, data) in files {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate) {
                data.subdata(in: Int($0)..<Int($0) + $1)
            }
        }
        return try SkinLoader.shared.load(from: wsz)
    }

    private func bitmap(_ color: NSColor, width: Int, height: Int) throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 3,
            hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let bytes = try XCTUnwrap(rep.bitmapData), rgb = try XCTUnwrap(color.usingColorSpace(.deviceRGB))
        for y in 0..<height {
            for x in 0..<width {
                let pixel = bytes + y * rep.bytesPerRow + x * 3
                pixel[0] = UInt8(rgb.redComponent * 255)
                pixel[1] = UInt8(rgb.greenComponent * 255)
                pixel[2] = UInt8(rgb.blueComponent * 255)
            }
        }
        return try XCTUnwrap(rep.representation(using: .bmp, properties: [:]))
    }
}
