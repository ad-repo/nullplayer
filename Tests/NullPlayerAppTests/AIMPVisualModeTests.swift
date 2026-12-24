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
        let runtime = AIMPSkinRuntime(skin: try AIMPScriptFixtures.skin(scripts: [:]), player: .probe)
        XCTAssertEqual(runtime.state.script.visualMode, .off)
        let target = AIMPSkinPlaylistMenuTarget()
        target.runtime = runtime
        let menu = try XCTUnwrap(AIMPSkinMainWindowController.popupMenu(.visualization, playlist: target, clickedRow: nil, perform: { _ in }))
        XCTAssertEqual(menu.items.prefix(5).map(\.title), ["Off", "Spectrum", "Oscilloscope", "VU Meters", "Effects"])
        XCTAssertEqual(menu.items[0].state, .on)
        XCTAssertTrue(menu.items[5].isSeparatorItem)
        XCTAssertEqual(menu.items.last?.title, "Visualizations Window")
        XCTAssertNotNil(menu.items.last?.submenu, "NullPlayer's Visualizations menu follows, as a submenu")
        let spectrum = try XCTUnwrap(menu.items[1] as? ClosureMenuItem)
        _ = spectrum.target?.perform(spectrum.action, with: spectrum)
        XCTAssertEqual(runtime.state.script.visualMode, .spectrum)
    }

    /// `prvVisual.DisplayValue` reads whether a mode runs: A4's placeholder icon (`not Value`) shows
    /// while off and hides once one is chosen (`AIMP_TASKS.md` row 71).
    func testDisplayValueReadsWhetherAModeRuns() throws {
        let skin = try AIMPScriptFixtures.skin(scripts: [:])
        var state = AIMPSkinState()
        func read() -> Double { AIMPSkinDataflow(skin: skin, host: .init(), state: state).value("prvVisual", "DisplayValue") }
        XCTAssertEqual(read(), 0)
        for mode in [AIMPVisualMode.spectrum, .scope, .vu, .effects] {
            state.script.visualMode = mode
            XCTAssertEqual(read(), 1, "\(mode)")
        }
    }

    /// VisNext and VisPrev stop at every effect, first to last, between the VU meters and off.
    func testStepsStopAtEachEffectAndWrapBothWays() {
        let count = SkinEffectSelection.catalogue.count
        let effects = (0..<count).map(AIMPVisualStop.effect)
        func walk(_ step: Int, from start: AIMPVisualStop, stops: Int) -> [AIMPVisualStop] {
            var at = start
            return (0..<stops).map { _ in
                at = AIMPVisualMode.stepped(from: at, by: step, effects: count)
                return at
            }
        }
        XCTAssertEqual(walk(1, from: .mode(.vu), stops: count + 1), effects + [.mode(.off)])
        XCTAssertEqual(walk(1, from: .mode(.off), stops: 4), [.mode(.spectrum), .mode(.scope), .mode(.vu), effects[0]])
        XCTAssertEqual(walk(-1, from: .mode(.off), stops: count + 1), effects.reversed() + [.mode(.vu)])
        XCTAssertEqual(walk(1, from: .effect(count - 1), stops: 2), [.mode(.off), .mode(.spectrum)], "wraps past the last effect")
        XCTAssertEqual(AIMPVisualMode.stepped(from: .effect(1), by: 1, effects: count), .effect(2), "on from the effect chosen in the menu")
    }

    /// Effects ▸ lists every effect; while one runs it is ticked, and its options are a submenu.
    func testTheMenuListsTheEffectsAndTheRunningOnesOptions() throws {
        let runtime = AIMPSkinRuntime(skin: try AIMPScriptFixtures.skin(scripts: [:]), player: .probe)
        runtime.setVisual(.effects)
        let options = NSMenu()
        options.addItem(NSMenuItem(title: "Next Preset", action: nil, keyEquivalent: ""))
        let menu = AIMPSkinMainWindowController.visualizationMenu(runtime, effects: options)
        XCTAssertEqual(menu.items[4].state, .on)
        let effects = try XCTUnwrap(menu.items[4].submenu)
        XCTAssertEqual(effects.items.map(\.title), SkinEffectSelection.catalogue.map(\.title))
        XCTAssertEqual(effects.items.filter { $0.state == .on }.map(\.title), [SkinEffectSelection.aimp.current.title])
        XCTAssertEqual(menu.items[6].title, "\(SkinEffectSelection.aimp.current.title) Options")
        XCTAssertEqual(menu.items[6].submenu?.items.map(\.title), ["Next Preset"])
        XCTAssertEqual(menu.items.last?.title, "Visualizations Window")
    }

    /// While effects run, a key drawn over the display goes out again on the cover, clear around it, so the
    /// window can put it over the effect (ZiX v3.6's arrows were hidden).
    func testAKeyOverTheDisplayIsOnTheEffectsCover() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,40"/></properties>
          <controls><control class="Button" name="Under"><properties><property name="Skin" value="Key"/>
            <property name="PlaceInfo" margins="40,5,0,0" Size="10,10"/></properties></control>
          <control class="VisualDisplay" name="Vis"><properties>
            <property name="PlaceInfo" margins="0,0,0,0" Size="60,30"/></properties></control>
          <control class="Button" name="Next"><properties><property name="Skin" value="Key"/>
            <property name="PlaceInfo" margins="5,5,0,0" Size="10,10"/></properties></control></controls>
        </item></items></layout>
        """, files: [("Key.img", AIMPTestProject.picture(10, 10, frames: 1))])
        var state = AIMPSkinState()
        XCTAssertNil(try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 40), state: state)).effectsCover)
        state.script.visualMode = .effects
        let cover = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 40), state: state)?.effectsCover)
        XCTAssertNotEqual(AIMPTestProject.pixel(cover, x: 10, y: 10)?[3], 0, "the key after the display")
        XCTAssertEqual(AIMPTestProject.pixel(cover, x: 45, y: 10)?[3], 0, "one drawn before it lies under the effect")
        XCTAssertEqual(AIMPTestProject.pixel(cover, x: 30, y: 25)?[3], 0, "the display itself")
    }

    /// A display inside a panel with its own opacity clears what the skin painted under it on the cover, the item's
    /// background included (the cover holds controls only).
    func testADisplayInAPanelWithOpacityLeavesNoBackgroundOnTheCover() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,40"/><property name="Color" value="-16777216"/></properties>
          <controls><control class="Panel" name="Panel"><properties><property name="BlendingModeOpacity" value="128"/>
            <property name="PlaceInfo" margins="0,0,0,0" Size="100,40"/></properties>
            <controls><control class="VisualDisplay" name="Vis"><properties>
              <property name="PlaceInfo" margins="0,0,0,0" Size="60,30"/></properties></control>
            <control class="Button" name="Next"><properties><property name="Skin" value="Key"/>
              <property name="PlaceInfo" margins="20,5,0,0" Size="10,10"/></properties></control></controls></control></controls>
        </item></items></layout>
        """, files: [("Key.img", AIMPTestProject.picture(10, 10, frames: 1))])
        var state = AIMPSkinState()
        state.script.visualMode = .effects
        let cover = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 40), state: state)?.effectsCover)
        XCTAssertEqual(AIMPTestProject.pixel(cover, x: 30, y: 25)?[3], 0, "the display itself is clear")
        XCTAssertNotEqual(AIMPTestProject.pixel(cover, x: 25, y: 10)?[3], 0, "the key after the display")
    }

    /// A key drawn before a translucent panel that holds a display is outside the panel's layer, which the display's
    /// clear cannot reach: it must not stay on the cover over the effect, while a key after the display does.
    func testAKeyBeforeAPanelWithOpacityIsNotOnTheCover() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,40"/></properties>
          <controls><control class="Button" name="Before"><properties><property name="Skin" value="Key"/>
            <property name="PlaceInfo" margins="40,5,0,0" Size="10,10"/></properties></control>
          <control class="Panel" name="Panel"><properties><property name="BlendingModeOpacity" value="128"/>
            <property name="PlaceInfo" margins="0,0,0,0" Size="100,40"/></properties>
            <controls><control class="VisualDisplay" name="Vis"><properties>
              <property name="PlaceInfo" margins="0,0,0,0" Size="60,30"/></properties></control>
            <control class="Button" name="After"><properties><property name="Skin" value="Key"/>
              <property name="PlaceInfo" margins="5,5,0,0" Size="10,10"/></properties></control></controls></control></controls>
        </item></items></layout>
        """, files: [("Key.img", AIMPTestProject.picture(10, 10, frames: 1))])
        var state = AIMPSkinState()
        state.script.visualMode = .effects
        let cover = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 40), state: state)?.effectsCover)
        XCTAssertEqual(AIMPTestProject.pixel(cover, x: 45, y: 10)?[3], 0, "the key before the panel lies under the effect")
        XCTAssertNotEqual(AIMPTestProject.pixel(cover, x: 10, y: 10)?[3], 0, "the key after the display")
    }

    /// A visualization display's rect goes out with the frame, for the effects surface over it.
    func testTheFrameCarriesTheDisplaysRect() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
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

    /// A spectrum's or level meter's `pmDisplay` opens NullPlayer's own menu, as bare skin does: the modes that
    /// menu lists never draw in it (ZiX v3.6's deck). A left press still moves the window, and a menu of
    /// another kind stays.
    func testASpectrumAndALevelMeterOfferNoVisualizationMenu() throws {
        func control(_ name: String, _ cls: String, _ menu: String, y: Int) -> String {
            """
            <control class="\(cls)" name="\(name)"><properties><property name="PopupMenu" value="\(menu)"/>
              <property name="PlaceInfo" margins="0,\(y),0,0" Size="60,10"/></properties></control>
            """
        }
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,60"/></properties>
          <controls>\(control("Bars", "SpectrumDisplay", "pmDisplay", y: 0))\(control("Level", "Gauge", "pmDisplay", y: 15))
          \(control("Screen", "VisualDisplay", "pmDisplay", y: 30))\(control("Sorter", "Gauge", "pmSort", y: 45))</controls>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 60)))
        func target(_ y: CGFloat) throws -> AIMPSkinTarget { try XCTUnwrap(frame.target(at: CGPoint(x: 5, y: y))) }
        for y in [5.0, 20] {
            XCTAssertNil(try target(y).rightClick)
            XCTAssertTrue(try target(y).kind.movesWindow)
        }
        XCTAssertEqual(try target(35).rightClick, .menu(.visualization))
        XCTAssertEqual(try target(50).rightClick, .menu(.sort))
    }

    func testAIMPKnowsTheStepActions() {
        XCTAssertEqual(AIMPAction("acVisualNext"), .visualNext)
        XCTAssertEqual(AIMPAction("acVisualPrev"), .visualPrev)
    }

    /// A script's step walks the skin's own modes, effects included, and never writes the family's effect; a press does.
    func testAScriptsStepKeepsTheFamilysEffect() throws {
        let runtime = AIMPSkinRuntime(skin: try AIMPScriptFixtures.skin(scripts: [:]), player: .probe)
        let family = SkinEffectSelection.aimp.current.id
        let other = try XCTUnwrap(SkinEffectSelection.catalogue.first { $0.id != family }).id
        runtime.setVisual(.vu)
        runtime.stepVisual(by: 1, byUser: false)
        XCTAssertEqual(runtime.state.script.visualMode, .effects, "the effects screen, one mode on")
        XCTAssertEqual(SkinEffectSelection.aimp.current.id, family, "no family write")
        runtime.stepVisual(by: 1, byUser: false)
        XCTAssertEqual(runtime.state.script.visualMode, .off, "and on from it")
        runtime.runEffect(other)
        XCTAssertEqual(SkinEffectSelection.aimp.current.id, other, "a press chooses the family's effect")
        _ = SkinEffectSelection.aimp.select(family)
    }
}
