import XCTest
@testable import NullPlayer

/// An open Equalizer window follows an EQ change made outside it (the MCP `eq` tool), in Classic
/// and Original (M106). The windows keep slider copies; `.eqChangedOutsideEqualizer` reloads them.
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
        XCTAssertNotEqual(view.bands, engineBands, "precondition: the view still shows Flat")
        NotificationCenter.default.post(name: .eqChangedOutsideEqualizer, object: nil)
        XCTAssertEqual(view.bands, engineBands)
    }

    func testOriginalEqualizerReloadsItsSliders() throws {
        EQPreset.allPresets[0].apply(to: engine)
        let view = ModernEQView(frame: NSRect(x: 0, y: 0, width: 275, height: 116))
        try applyRockOutside()
        let engineBands = (0..<view.bands.count).map { engine.getEQBand($0) }
        XCTAssertNotEqual(view.bands, engineBands, "precondition: the view still shows Flat")
        NotificationCenter.default.post(name: .eqChangedOutsideEqualizer, object: nil)
        XCTAssertEqual(view.bands, engineBands)
    }
}
