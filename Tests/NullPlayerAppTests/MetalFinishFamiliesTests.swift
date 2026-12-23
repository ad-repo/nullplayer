import AppKit
import XCTest
@testable import NullPlayer

/// Which Audion faces and Sonique skins are read as metal (`MetalFinish.match` with no other evidence).
/// Reads the installed corpus; skipped where none of it is.
final class MetalFinishFamiliesTests: XCTestCase {
    private func installed(_ path: String) -> URL? {
        let url = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/NullPlayer/" + path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func testAudionFaces() async throws {
        var checked = 0
        for (name, metal) in [("Ecks 1.0", true), ("MetalFace", true), ("Interlinked 1.0", true),
                              ("Zenith Retro Radio", false), ("Audion iPod 1.2", false), ("Black Bar", false)] {
            guard let folder = installed("AudionFaces/" + name) else { continue }
            let style = AudionFacePalette.windowStyle(for: try await AudionFaceLoader.load(folder: folder))
            XCTAssertEqual(style.metalFinish != nil, metal, name)
            checked += 1
        }
        if checked == 0 { throw XCTSkip("no corpus") }
    }

    func testSoniqueSkins() throws {
        var checked = 0
        for (name, metal) in [("metalloid", true), ("pmd2", true), ("wood", false), ("paper", false), ("goldstorm", false)] {
            guard let file = installed("SoniqueSkins/\(name).sgf") else { continue }
            let style = SoniqueSkinPalette.windowStyle(for: try SoniqueSkinLoader.load(contentsOf: file))
            XCTAssertEqual(style.metalFinish != nil, metal, name)
            checked += 1
        }
        if checked == 0 { throw XCTSkip("no corpus") }
    }

    /// NullPlayer's default Sonique skin stands in when none is chosen; its windows keep its colours.
    func testTheDefaultSoniqueSkinIsNotMetal() {
        XCTAssertNil(SoniqueSkinPalette.windowStyle(for: .defaultSkin).metalFinish)
    }

    /// A `.wmz` palette carries its player's metal into the style.
    func testAWMPPaletteWearsItsMetal() {
        var palette = WMPSurfacePalette(viewID: "main")
        XCTAssertNil(palette.surfaceStyle.metalFinish)
        palette.metalFinish = .gunmetal
        XCTAssertEqual(palette.surfaceStyle.metalFinish, .gunmetal)
    }

    /// A `.wal` colour the user set by hand wins over the metal.
    func testAHandSetWalColourKeepsTheWindowsFlat() {
        let palette = WasabiPalette.fallback
        XCTAssertEqual(SkinnedSurfaceStyle(palette: palette, on: .aluminum).metalFinish, .aluminum)
        XCTAssertNil(SkinnedSurfaceStyle(palette: palette, on: nil).metalFinish)
        let chosen = WasabiPalette.make(overrides: [.listText: .red]) { _ in nil }
        XCTAssertNil(SkinnedSurfaceStyle(palette: chosen, on: .aluminum).metalFinish)
    }

    /// A face is sampled only inside the renderer's canvas budget; a larger one publishes the flat style.
    func testSampleBudgetGatesOversizedFaces() {
        XCTAssertTrue(MetalFinish.fitsSample(CGSize(width: 4096, height: 4096)))
        XCTAssertFalse(MetalFinish.fitsSample(CGSize(width: 4097, height: 4096)))
        XCTAssertFalse(MetalFinish.fitsSample(CGSize(width: 0, height: 100)))
    }
}
