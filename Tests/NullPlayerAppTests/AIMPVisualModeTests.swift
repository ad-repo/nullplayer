import XCTest
@testable import NullPlayer

/// The visualization screen's modes: VisNext / VisPrev step them, wrapping (the choice is kept per
/// skin: `AIMPSkinStoreTests`).
@MainActor
final class AIMPVisualModeTests: XCTestCase {
    /// Off until chosen, as AIMP 5.40's (disabled): the display shows the skin's own picture
    /// (`AIMP_TASKS.md` row 81). Its right-click menu offers the modes, the one in use ticked, then
    /// NullPlayer's Visualizations menu as a submenu: it acts on the window, not the display (#1044).
    func testOffUntilChosenFromTheDisplaysMenu() throws {
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinScriptTests.skin(scripts: [:]), player: .probe)
        XCTAssertEqual(runtime.state.script.visualMode, .off)
        let target = AIMPSkinPlaylistMenuTarget()
        target.runtime = runtime
        let menu = try XCTUnwrap(AIMPSkinMainWindowController.popupMenu(.visualization, playlist: target, clickedRow: nil, perform: { _ in }))
        XCTAssertEqual(menu.items.prefix(5).map(\.title), ["(disabled)", "Spectrum", "Oscilloscope", "VU Meters", "Effects"])
        XCTAssertEqual(menu.items[0].state, .on)
        XCTAssertTrue(menu.items[5].isSeparatorItem)
        XCTAssertEqual(menu.items.last?.title, "Visualizations")
        XCTAssertNotNil(menu.items.last?.submenu, "NullPlayer's Visualizations menu follows, as a submenu")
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
        for mode in [AIMPVisualMode.spectrum, .scope, .vu, .effects] {
            state.script.visualMode = mode
            XCTAssertEqual(read(), 1, "\(mode)")
        }
    }

    func testStepsWrapBothWays() {
        XCTAssertEqual(AIMPVisualMode.spectrum.stepped(by: 1), .scope)
        XCTAssertEqual(AIMPVisualMode.off.stepped(by: 1), .spectrum)
        XCTAssertEqual(AIMPVisualMode.spectrum.stepped(by: -1), .off)
        XCTAssertEqual(AIMPVisualMode.vu.stepped(by: 1), .effects)
        XCTAssertEqual(AIMPVisualMode.effects.stepped(by: 1), .off)
        XCTAssertEqual(AIMPVisualMode.vu.stepped(by: -6), .scope)
    }

    /// While effects run, the effects' own items (the surface's Effect menu) follow the modes, ahead
    /// of the Visualizations submenu, and act on the display.
    func testEffectsBringTheirOwnItems() throws {
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinScriptTests.skin(scripts: [:]), player: .probe)
        runtime.setVisual(.effects)
        let effects = NSMenu()
        effects.addItem(NSMenuItem(title: "Effect", action: nil, keyEquivalent: ""))
        let menu = AIMPSkinMainWindowController.visualizationMenu(runtime, effects: effects)
        XCTAssertEqual(menu.items[4].state, .on)
        XCTAssertEqual(menu.items[6].title, "Effect")
        XCTAssertTrue(menu.items[7].isSeparatorItem)
        XCTAssertEqual(menu.items.last?.title, "Visualizations")
    }

    /// A visualization display's rect goes out with the frame, for the effects surface over it.
    func testTheFrameCarriesTheDisplaysRect() throws {
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,40"/></properties>
          <controls><control class="VisualDisplay" name="Vis"><properties>
            <property name="PlaceInfo" margins="0,0,0,0" Size="60,30"/></properties></control></controls>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 40)))
        XCTAssertEqual(frame.visualizations.map(\.size), [CGSize(width: 60, height: 30)])
    }

    /// An AIMP 3.0 skin's `MultiDisplay` opens the visualization menu on a right click, as AIMP 5.40
    /// does on 4CarPC (ad-repo/nullplayer#1041); it had no menu, so nothing could be turned on.
    func testAnAIMP3MultiDisplayOpensTheVisualizationMenu() throws {
        let skin = try AIMPCorpusSkin.load("4CarPC.acs3")
        let displays = skin.index.byName.values.compactMap { element -> AIMPSkinControl? in
            guard case .control(let control) = element, case .visualization = control.kind else { return nil }
            return control
        }
        XCTAssertFalse(displays.isEmpty)
        for display in displays { XCTAssertEqual(display.input.rightClick, .menu(.visualization)) }
    }

    func testAIMPKnowsTheStepActions() {
        XCTAssertEqual(AIMPAction("acVisualNext"), .visualNext)
        XCTAssertEqual(AIMPAction("acVisualPrev"), .visualPrev)
    }
}
