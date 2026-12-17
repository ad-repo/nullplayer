import XCTest
@testable import NullPlayer

/// The visualization screen's modes: VisNext / VisPrev step them, wrapping (the choice is kept per
/// skin: `AIMPSkinStoreTests`).
@MainActor
final class AIMPVisualModeTests: XCTestCase {
    /// Off until chosen, as AIMP 5.40's (disabled): the display shows the skin's own picture
    /// (`AIMP_TASKS.md` row 81). Its right-click menu offers the modes, the one in use ticked,
    /// above NullPlayer's Visualizations menu.
    func testOffUntilChosenFromTheDisplaysMenu() throws {
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinScriptTests.skin(scripts: [:]), player: .probe)
        XCTAssertEqual(runtime.state.script.visualMode, .off)
        let target = AIMPSkinPlaylistMenuTarget()
        target.runtime = runtime
        let menu = try XCTUnwrap(AIMPSkinMainWindowController.popupMenu(.visualization, playlist: target, clickedRow: nil, perform: { _ in }))
        XCTAssertEqual(menu.items.prefix(4).map(\.title), ["(disabled)", "Spectrum", "Oscilloscope", "VU Meters"])
        XCTAssertEqual(menu.items[0].state, .on)
        XCTAssertTrue(menu.items[4].isSeparatorItem)
        XCTAssertGreaterThan(menu.items.count, 5, "NullPlayer's Visualizations menu follows")
        let spectrum = try XCTUnwrap(menu.items[1] as? ClosureMenuItem)
        _ = spectrum.target?.perform(spectrum.action, with: spectrum)
        XCTAssertEqual(runtime.state.script.visualMode, .spectrum)
    }

    /// `prvVisual.DisplayValue` reads whether a mode runs: A4's placeholder icon (`not Value`) shows
    /// while off and hides once one is chosen (`AIMP_TASKS.md` row 71).
    func testDisplayValueReadsWhetherAModeRuns() throws {
        let skin = try AIMPSkinScriptTests.skin(scripts: [:])
        var state = AIMPSkinState()
        func read() -> Double { AIMPSkinDataflow(skin: skin, host: .init(), state: state).value("prvVisual", "DisplayValue") }
        XCTAssertEqual(read(), 0)
        for mode in [AIMPVisualMode.spectrum, .scope, .vu] {
            state.script.visualMode = mode
            XCTAssertEqual(read(), 1, "\(mode)")
        }
    }

    func testStepsWrapBothWays() {
        XCTAssertEqual(AIMPVisualMode.spectrum.stepped(by: 1), .scope)
        XCTAssertEqual(AIMPVisualMode.off.stepped(by: 1), .spectrum)
        XCTAssertEqual(AIMPVisualMode.spectrum.stepped(by: -1), .off)
        XCTAssertEqual(AIMPVisualMode.vu.stepped(by: -5), .scope)
    }

    func testAIMPKnowsTheStepActions() {
        XCTAssertEqual(AIMPAction("acVisualNext"), .visualNext)
        XCTAssertEqual(AIMPAction("acVisualPrev"), .visualPrev)
    }
}
