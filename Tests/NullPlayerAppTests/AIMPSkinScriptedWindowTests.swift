import XCTest
@testable import NullPlayer

/// A fixed window sized by its scripts' item sizes and margins (`AIMPSkinRenderer.scriptedNatural`), and
/// what those scripts read to size them: `ActualWidth`/`ActualHeight` (`AIMPSkinScript.Engine.actualSize`)
/// and `AlignmentMargins`. Soot's settings window: a 200-px side pane, a pane of two rows the timer
/// `SetCustomLabelsDelayed` sizes to the widest line of hidden caption templates (`\n` between
/// captions), and a dialog layer as wide as the window, pulled back over it by as much. AIMP 5.40
/// shows it 727 px wide, rows at 230 and 460. The fixture is that layout, made up.
@MainActor
final class AIMPSkinScriptedWindowTests: XCTestCase {
    /// `Settings`: `Content` (margins 5) holding a hidden template bar, `Side` (200), `Pane` (536,
    /// its `Rows` 25 px in from the left, 18 from the right) and `Layer` (736, margin −736).
    private func settings(scripts: [String: String] = [:]) throws -> AIMPSkin {
        let form = """
        <layout><items><item class="LayoutContainer" name="Content"><properties><property name="Alignment" value="laClient"/>
          <property name="AlignmentMargins" value="5,5,5,5"/><property name="AllowResizeByWidth" value="False"/>
          <property name="SizeMinimal" value="600,400"/></properties><items>
          <item class="LayoutContainer" name="Templates"><properties><property name="Alignment" value="laBottom"/>
            <property name="InitialVisible" value="False"/></properties><controls>
            <control class="TextDisplayEx" name="Lines"><properties><property name="PlaceInfo" anchors="1,1,0,0" margins="0,0,0,0" Size="100,40"/>
              <property name="AutoSize" value="csWidth,csHeight"/><property name="Template" value="Short\\nA much longer line\\nMid"/></properties></control>
            <control class="TextDisplayEx" name="Longest"><properties><property name="PlaceInfo" anchors="1,1,0,0" margins="0,0,0,0" Size="100,40"/>
              <property name="AutoSize" value="csWidth,csHeight"/><property name="Template" value="A much longer line"/></properties></control>
          </controls></item>
          <item class="LayoutContainer" name="Side"><properties><property name="Alignment" value="laLeft"/><property name="SizeMinimal" value="200,0"/></properties></item>
          <item class="LayoutContainer" name="Pane"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="536,0"/></properties><items>
            <item class="LayoutContainer" name="Rows"><properties><property name="Alignment" value="laClient"/>
              <property name="AlignmentMargins" value="25,0,18,18"/></properties></item>
          </items></item>
          <item class="LayoutContainer" name="Layer"><properties><property name="Alignment" value="laRight"/><property name="SizeMinimal" value="736,0"/>
            <property name="AlignmentMargins" value="-736,0,0,0"/></properties></item>
        </items></item></items></layout>
        """
        let schema = #"<forms><form name="Settings" master="AIMPMainForm"><properties><property name="InitialVisible" value="False"/></properties></form></forms>"#
        return try AIMPSkinScriptTests.skin(entries: [("Settings.xml", form)], scripts: scripts, schema: schema)
    }

    private func setting(_ properties: [String: [String: String]]) -> AIMPSkinState {
        var state = AIMPSkinState()
        for (name, set) in properties { state.script[name].properties = set }
        return state
    }

    /// FastScript's tree of `FindObject('object').Get('property')`.
    private func get(_ object: String, _ property: String) -> String {
        "<dsgn><node text=\"FindObject\"/><expr><string text=\"'\(object)'\"/></expr><node text=\"Get\"/>"
            + "<expr><string text=\"'\(property)'\"/></expr></dsgn>"
    }

    func testAScriptSetsAnItemsMarginsSideBySideOrAll() {
        let written = AIMPSkinItem.Layout(isTabbedGroup: false, dock: .right, level: 0,
                                          margins: AIMPSkinImage.Margins(left: -736, top: 0, right: 0, bottom: 0), size: nil,
                                          sizeMinimal: CGSize(width: 736, height: 0), sizeMaximal: nil, autoHide: false,
                                          autoHideThreshold: nil, autoSize: true, isRow: true, savedShown: true,
                                          fixedWidth: false, fixedHeight: false, splitter: nil)
        XCTAssertEqual(written.scripted(["AlignmentMargins.Left": "-717"]).margins, AIMPSkinImage.Margins(left: -717, top: 0, right: 0, bottom: 0),
                       "negative, the other sides as written")
        XCTAssertEqual(written.scripted(["alignmentmargins.all": "3", "AlignmentMargins.Top": "9"]).margins,
                       AIMPSkinImage.Margins(left: 3, top: 9, right: 3, bottom: 3), "all, then the side set too")
        XCTAssertEqual(written.scripted(["AlignmentMargins.Left": "-1e12"]).margins?.left, -AIMPSkinPolicy.frameSide, "held within a frame's side")
        XCTAssertTrue(AIMPSkinItem.Layout.isScripted("AlignmentMargins.Bottom"))
        XCTAssertTrue(AIMPSkinItem.Layout.isScripted("SizeMinimal.Width"))
        XCTAssertFalse(AIMPSkinItem.Layout.isScripted("AlignmentMargins.Middle"))
        XCTAssertFalse(AIMPSkinItem.Layout.isScripted("PlaceInfo.Margins.Left"), "a control's margins are its placement's")
    }

    /// A layer as wide as the window and pulled back by as much takes no room beside the panes, in the
    /// size the window opens at too: 5 + 200 + 536 + 5, not 736 more (Soot's: 1482 for AIMP's 746).
    func testALayerPulledBackByItsWidthTakesNoRoomInTheWindow() throws {
        let skin = try settings()
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin, form: "Settings")?.width, 746)
        let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 746, height: 410), form: "Settings")?.namedRects)
        XCTAssertEqual(rects["Pane"], CGRect(x: 205, y: 5, width: 536, height: 400))
        XCTAssertEqual(rects["Layer"], CGRect(x: 5, y: 5, width: 736, height: 400), "over the whole content")
    }

    /// A text with `\n` in it is as many lines, as wide as the widest: hidden, it still measures so.
    func testATemplatesLinesMeasureAsTheWidestAndAsManyAsWritten() throws {
        let skin = try settings()
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        let lines = try XCTUnwrap(engine.actualSize(of: "Lines")), longest = try XCTUnwrap(engine.actualSize(of: "Longest"))
        XCTAssertGreaterThan(longest.width, 60, "measured, not the written 100 nor 0")
        XCTAssertEqual(lines.width, longest.width, "the widest line")
        XCTAssertEqual(lines.height, longest.height * 3, "three lines")
        XCTAssertEqual(engine.actualSize(of: "Side"), CGSize(width: 200, height: 400), "an item as laid out, at the size the window opens at")
        XCTAssertNil(engine.actualSize(of: "Nowhere"))
    }

    /// What Soot's timer reads: `ActualWidth`, `ActualHeight` and an item's `AlignmentMargins`, through
    /// the script's own calls.
    func testAScriptReadsWhatIsLaidOutAndAnItemsMargins() throws {
        let program = """
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPSkinScriptTests.assign("Given", get("Side", "ActualWidth")))
          \(AIMPSkinScriptTests.assign("Seen", get("Rows", "AlignmentMargins.Left") + "<op text=\"+\"/>" + get("Rows", "AlignmentMargins.Right")))
          \(AIMPSkinScriptTests.assign("Defaulted", get("Layer", "alignmentmargins.left")))
        </compoundstmt></procedure></program>
        """
        let engine = AIMPSkinScript.Engine(skin: try settings(), host: AIMPSkinHostState(), state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node(program)))
        XCTAssertEqual(engine.state.script.variables["given"], "200")
        XCTAssertEqual(engine.state.script.variables["seen"], "43", "25 and 18, as written")
        XCTAssertEqual(engine.state.script.variables["defaulted"], "-736", "any case")
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>\(AIMPSkinScriptTests.set("Layer", "AlignmentMargins.Left", "-610"))
          \(AIMPSkinScriptTests.assign("Defaulted", get("Layer", "AlignmentMargins.Left")))</compoundstmt></procedure></program>
        """)))
        XCTAssertEqual(engine.state.script.variables["defaulted"], "-610", "as the script set it")
    }

    /// The window a script's sizes narrow: one that opened at its least takes the new least, the
    /// frame laid out by it; sizes that need more widen it.
    func testAWindowThatOpensAtItsLeastTakesTheLeastItsScriptsSet() throws {
        let skin = try settings()
        let natural = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin, form: "Settings"))
        XCTAssertEqual(AIMPSkinRenderer.scriptedNatural(skin, form: "Settings", natural: natural, state: AIMPSkinState()), natural,
                       "no item set: as it opened")
        let narrowed = setting(["Pane": ["SizeMinimal.Width": "517"], "Layer": ["SizeMinimal.Width": "717", "AlignmentMargins.Left": "-717"]])
        let size = AIMPSkinRenderer.scriptedNatural(skin, form: "Settings", natural: natural, state: narrowed)
        XCTAssertEqual(size.width, 727, "5 + 200 + 517 + 5: Soot's, in AIMP 5.40")
        XCTAssertEqual(size.height, natural.height)
        let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, form: "Settings", state: narrowed)?.namedRects)
        XCTAssertEqual(rects["Pane"]?.maxX, 722, "the pane ends at the content's edge")
        XCTAssertEqual(rects["Layer"]?.width, 717)
        let widened = setting(["Pane": ["SizeMinimal.Width": "900"]])
        XCTAssertEqual(AIMPSkinRenderer.scriptedNatural(skin, form: "Settings", natural: natural, state: widened).width, 5 + 200 + 900 + 5,
                       "the layer, as written, still takes none")
        // The size a load sets is not kept (`AIMPSkinScript.HostBridge`): only a size set later moves the window.
        XCTAssertFalse(setting(["Pane": ["Tag": "1"]]).script.layouts.keys.contains("Pane"), "a property that is no size or margin")
    }

    /// A window sized by its picture keeps it while the least its scripts set fits (Flo 4K's slip:
    /// 3816 px beside its 24-px bar in a 3840-px window), and grows to a least that does not.
    func testAPicturedWindowOnlyGrowsToTheLeastItsScriptsSet() throws {
        let form = """
        <layout><items><item class="LayoutContainer" name="Row"><properties><property name="Texture" value="Face"/></properties><items>
          <item class="LayoutTexture" name="Slip"><properties><property name="Alignment" value="laLeft"/></properties></item>
          <item class="LayoutContainer" name="Bar"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="24,80"/></properties></item>
        </items></item></items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.utf8)), ("Schema.xml", Data("<schema/>".utf8)),
                                             ("Face.img", AIMPTestProject.picture(400, 80))])
        let natural = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        XCTAssertEqual(natural, CGSize(width: 400, height: 80), "its picture's size, more than its 24-px least")
        XCTAssertEqual(AIMPSkinRenderer.scriptedNatural(skin, natural: natural, state: setting(["Slip": ["SizeMinimal.Width": "376"]])), natural,
                       "the slip fits: the window keeps its size")
        XCTAssertEqual(AIMPSkinRenderer.scriptedNatural(skin, natural: natural, state: setting(["Slip": ["SizeMinimal.Width": "100"]])), natural,
                       "nor narrows")
        XCTAssertEqual(AIMPSkinRenderer.scriptedNatural(skin, natural: natural, state: setting(["Slip": ["SizeMinimal.Width": "500"]])).width, 524)
    }

    /// The window refits as an item shown does when a script sets an item's size (`AIMPSkinSizing`).
    func testAFixedWindowsRefitTakesItsScriptsSizes() throws {
        let skin = try settings()
        var sizing = AIMPSkinSizing()
        sizing.load(skin, form: "Settings")
        XCTAssertEqual(sizing.canvas.width, 746)
        let narrowed = setting(["Pane": ["SizeMinimal.Width": "517"], "Layer": ["SizeMinimal.Width": "717", "AlignmentMargins.Left": "-717"]])
        let refit = try XCTUnwrap(sizing.refit(skin, form: "Settings", state: narrowed, pages: false, shown: true))
        XCTAssertTrue(sizing.apply(AIMPSkinSizing.measure(refit)))
        XCTAssertEqual(sizing.canvas.width, 727)
    }

    /// Soot v4.0.1's settings window after its timer has sized its rows: AIMP 5.40 shows it 727 px wide,
    /// rows at 230 and 460, its close key at the top right. NullPlayer's captions measure a few pixels
    /// wider in the Mac's stand-in for Segoe UI (731 on the maintainer's machine).
    func testSootsSettingsWindowFitsItsRows() throws {
        let skin = try AIMPCorpusSkin.load("Soot v4.0.1.acs5")
        func run(_ state: AIMPSkinState, _ body: (AIMPSkinScript.Engine) -> Void) -> AIMPSkinState {
            let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: state)
            body(engine)
            return engine.state
        }
        let settled = run(run(run(AIMPSkinState()) { $0.loaded() }) { $0.fireTimers() }) { $0.settle() }
        let natural = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin, form: "SettingsWindow"))
        XCTAssertEqual(natural.width, 746, "as written: side pane, pane and shadow")
        let size = AIMPSkinRenderer.scriptedNatural(skin, form: "SettingsWindow", natural: natural, state: settled)
        XCTAssertEqual(size.width, 727, accuracy: 8)
        let rects = try XCTUnwrap(AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: settled))
            .tree(size: size, form: "SettingsWindow")?.offers.namedRects)
        XCTAssertEqual(rects["liStRow1"]?.minX, 230)
        XCTAssertEqual(rects["liStRow2"]?.minX, 460)
        XCTAssertEqual(rects["liStMainPane"]?.maxX, size.width - 5, "the pane ends inside the window")
        XCTAssertEqual(rects["csfButtonClose"]?.maxX, size.width - 5, "the close key at its top right")
        XCTAssertLessThanOrEqual(rects["liStScrollbar"]?.maxX ?? .infinity, size.width - 5)
    }
}
