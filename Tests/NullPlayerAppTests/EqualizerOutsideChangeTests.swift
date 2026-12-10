import XCTest
@testable import NullPlayer

/// An open Equalizer window follows an EQ change made outside it (the MCP `eq` tool, a skin's preset),
/// in Classic and Original (M106). The windows keep slider copies; the engine's EQ setters post
/// `.eqChangedOutsideEqualizer`, and each window reloads from the engine.
@MainActor
final class EqualizerOutsideChangeTests: XCTestCase {
    private var engine: AudioEngine { WindowManager.shared.audioEngine }

    override func tearDown() {
        EQPreset.allPresets[0].apply(to: engine)  // Flat
        super.tearDown()
    }

    private func applyRockOutside() throws {
        let rock = try XCTUnwrap(EQPreset.allPresets.first { $0.name == "Rock" })
        rock.apply(to: engine)
    }

    func testClassicEqualizerReloadsItsSliders() throws {
        EQPreset.allPresets[0].apply(to: engine)
        let view = EQView(frame: NSRect(x: 0, y: 0, width: 275, height: 116))
        try applyRockOutside()
        let engineBands = (0..<10).map { engine.getEQBand($0) }
        XCTAssertEqual(view.bands, engineBands)
    }

    /// Picking a preset in a window that is already open must leave its sliders on the new curve: the
    /// window's own preset write used to reload the old bands between the preamp and the band writes.
    func testSelectingAPresetInAnOpenClassicWindowKeepsItsCurve() throws {
        EQPreset.allPresets[0].apply(to: engine)
        engine.setEQEnabled(true)
        let view = EQView(frame: NSRect(x: 0, y: 0, width: 275, height: 116))
        view.applyPreset(try XCTUnwrap(EQPreset.allPresets.first { $0.name == "Rock" }))
        XCTAssertEqual(view.bands, (0..<10).map { engine.getEQBand($0) })
        XCTAssertNotEqual(view.bands, Array(repeating: 0, count: 10))
    }

    func testSelectingAPresetInAnOpenOriginalWindowKeepsItsCurve() throws {
        EQPreset.allPresets[0].apply(to: engine)
        engine.setEQEnabled(true)
        let view = ModernEQView(frame: NSRect(x: 0, y: 0, width: 275, height: 116))
        view.applyPreset(try XCTUnwrap(EQPreset.allPresets.first { $0.name == "Rock" }))
        XCTAssertEqual(view.bands, (0..<view.bands.count).map { engine.getEQBand($0) })
        XCTAssertNotEqual(view.bands, Array(repeating: 0, count: view.bands.count))
    }

    func testOriginalEqualizerReloadsItsSliders() throws {
        EQPreset.allPresets[0].apply(to: engine)
        let view = ModernEQView(frame: NSRect(x: 0, y: 0, width: 275, height: 116))
        try applyRockOutside()
        let engineBands = (0..<view.bands.count).map { engine.getEQBand($0) }
        XCTAssertEqual(view.bands, engineBands)
    }
}
