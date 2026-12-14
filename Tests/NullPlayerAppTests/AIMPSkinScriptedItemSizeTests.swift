import XCTest
@testable import NullPlayer

/// An item's `SizeMinimal` and `SizeMaximal` as a script sets them (`AIMPSkinItem.Layout.scripted`),
/// laid out by the frame (`AIMPSkinLayout.layout(of:)`), the window kept as it is; and the timer that
/// steps the counter whose script sets them. Flo 4K's slip: its timer steps a counter to 30, whose
/// script widens an empty left panel to the screen less 24 px; AIMP 5.40 leaves the 3840x21 bar a
/// 24-px stub at its right edge, the rest see-through. The fixture is that layout, made up.
@MainActor
final class AIMPSkinScriptedItemSizeTests: XCTestCase {
    /// A fixed deck: an empty `Slip` panel docked left of a 24x22 `Bar`, a `Side` client beside it.
    private func deck() throws -> AIMPSkin {
        let form = """
        <layout><items><item class="LayoutContainer" name="Row"><items>
          <item class="LayoutTexture" name="Slip"><properties><property name="Alignment" value="laLeft"/></properties></item>
          <item class="LayoutContainer" name="Bar"><properties><property name="Alignment" value="laClient"/>
            <property name="SizeMinimal" value="24,22"/><property name="Color" value="-1"/></properties></item>
          <item class="LayoutContainer" name="Side"><properties><property name="Alignment" value="laClient"/>
            <property name="Color" value="-1"/></properties></item>
        </items></item></items></layout>
        """
        return try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.utf8)), ("Schema.xml", Data("<schema/>".utf8))])
    }

    private func rects(_ skin: AIMPSkin, _ set: [String: [String: String]], width: CGFloat = 400) -> [String: CGRect] {
        var state = AIMPSkinState()
        for (name, properties) in set { state.script[name].properties = properties }
        return AIMPSkinRenderer.frame(skin, size: CGSize(width: width, height: 22), host: AIMPSkinHostState(), state: state)?.namedRects ?? [:]
    }

    func testAScriptSetsOneSideOrBothOfAnItemsSizes() {
        let written = AIMPSkinItem.Layout(isTabbedGroup: false, dock: .left, level: 0, margins: nil, size: nil,
                                          sizeMinimal: CGSize(width: 24, height: 22), sizeMaximal: nil, autoHide: false,
                                          autoHideThreshold: nil, autoSize: true, isRow: true, savedShown: true,
                                          fixedWidth: false, fixedHeight: false, splitter: nil)
        XCTAssertEqual(written.scripted(["SizeMinimal.Width": "100"]).sizeMinimal, CGSize(width: 100, height: 22), "the side set, the other as written")
        XCTAssertEqual(written.scripted(["sizeminimal.height": "40"]).sizeMinimal, CGSize(width: 24, height: 40), "names in any case")
        XCTAssertEqual(written.scripted(["SizeMinimal.All": "30", "SizeMinimal.Width": "50"]).sizeMinimal, CGSize(width: 50, height: 30),
                       "both, then the side set too")
        XCTAssertEqual(written.scripted(["SizeMaximal.Width": "80"]).sizeMaximal, CGSize(width: 80, height: 0), "a side not written is 0")
        XCTAssertEqual(written.scripted(["SizeMinimal.Width": "-126"]).sizeMinimal, CGSize(width: 0, height: 22), "never below none")
        let untouched = written.scripted(["SizeMinimal.Width": "wide", "SizeMinimal.Depth": "9", "SizeMinimal": "9", "Color": "1"])
        XCTAssertEqual(untouched.sizeMinimal, written.sizeMinimal, "what is no number, no side or no size is left")
        XCTAssertNil(untouched.sizeMaximal)
        // A slip retracted to 0 over none the skin wrote is none again, not a 0x0 the measures read as written.
        XCTAssertNil(written.scripted(["SizeMaximal.Width": "0"]).sizeMaximal, "0 over none is none")
        XCTAssertNil(written.scripted(["SizeMaximal.All": "0"]).sizeMaximal)
        XCTAssertNil(written.scripted(["SizeMaximal.Width": "0", "SizeMaximal.Height": "-3"]).sizeMaximal, "both sides, one by one")
        XCTAssertEqual(written.scripted(["SizeMaximal.Width": "0", "SizeMaximal.Height": "10"]).sizeMaximal, CGSize(width: 0, height: 10))
        XCTAssertEqual(written.scripted(["SizeMinimal.All": "0"]).sizeMinimal, CGSize.zero, "0 over a written size is kept")
        XCTAssertNil(written.scripted(["AlignmentMargins.All": "0"]).margins, "margins of 0 over none are none")
        XCTAssertEqual(written.scripted(["AlignmentMargins.Left": "0", "AlignmentMargins.Right": "-5"]).margins?.right, -5)
    }

    /// The panel widened by the script takes its room from the clients beside it; the frame keeps its
    /// size, and so does the window it fits (`AIMPSkinRenderer.scriptedNatural`).
    func testAPanelAScriptWidensTakesTheRoomItsClientsShare() throws {
        let skin = try deck()
        XCTAssertEqual(rects(skin, [:])["Slip"]?.width, 0, "as written, the panel takes no room")
        let slipped = rects(skin, ["Slip": ["SizeMinimal.Width": "376"]])
        XCTAssertEqual(slipped["Slip"], CGRect(x: 0, y: 0, width: 376, height: 22))
        XCTAssertEqual(slipped["Bar"], CGRect(x: 376, y: 0, width: 24, height: 22), "the bar at its least, a stub at the right edge")
        XCTAssertEqual(slipped["Side"]?.width, 0)
        var state = AIMPSkinState()
        state.script["Slip"].properties = ["SizeMinimal.Width": "376"]
        // The bar's 24 px and the slip's 376: the 400 px the window is, as Flo 4K's 3840-px window holds its slip.
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin, state: state)?.width, 400, "its least, as the slip lays it out")
        XCTAssertTrue(state.layoutMoved(from: AIMPSkinState()), "and the frame is laid out again")
    }

    /// A client a script caps leaves the rest of the row to the others.
    func testAClientAScriptCapsSharesTheRowNoWiderThanThat() throws {
        let capped = rects(try deck(), ["Side": ["SizeMaximal.Width": "50"]])
        XCTAssertEqual(capped["Side"]?.width, 50)
        XCTAssertEqual(capped["Bar"]?.width, 350)
    }

    /// The script's own call, `FindObject('Slip').Set('SizeMinimal.Width', …)`, keeps the size for the frame.
    func testAScriptsSetIsWhatTheFrameReads() throws {
        let skin = try deck()
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>\(AIMPSkinScriptTests.set("Slip", "SizeMinimal.Width", "376"))</compoundstmt></procedure></program>
        """)))
        let frame = AIMPSkinRenderer.frame(skin, size: CGSize(width: 400, height: 22), host: AIMPSkinHostState(), state: engine.state)
        XCTAssertEqual(frame?.namedRects["Slip"]?.width, 376)
        XCTAssertEqual(frame?.namedRects["Bar"]?.minX, 376)
    }

    /// What a size script sets as the skin loads is not kept; set later, it is. AIMP 5.40 opens
    /// Unfavourable with its menu shut (48 px), though its unbound counters run then, the last
    /// opening it (282).
    func testASizeSetAsTheSkinLoadsIsNotKept() throws {
        let program = { (width: String) in
            "<program><procedure><name text=\"Execute\"/><compoundstmt>\(AIMPSkinScriptTests.set("Menu", "SizeMinimal.Width", width))"
                + "\(AIMPSkinScriptTests.set("Menu", "Tag", "7"))</compoundstmt></procedure></program>"
        }
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Menu"><properties><property name="Alignment" value="laLeft"/>
          <property name="SizeMinimal" value="48,22"/></properties></item></items></layout>
        """, scripts: ["Open": program("282")], schema: """
        <providers><provider name="Open" class="ScriptableOperatorCounter"><properties><property name="Script" value="Open"/>
          <property name="Module" value="2"/></properties></provider></providers>
        """)
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        engine.loaded()
        XCTAssertEqual(engine.state.script["Menu"].properties["Tag"], "7", "the counter's script ran as the skin loaded")
        XCTAssertNil(engine.state.script["Menu"].properties["SizeMinimal.Width"], "its size was not kept")
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node(program("282"))))
        XCTAssertEqual(engine.state.script["Menu"].properties["SizeMinimal.Width"], "282", "set later, it is")
    }

    /// A timer's `Action` bound to a counter's `Position` with no `Expression` steps the counter by
    /// one, as a key bound so does, while its gate lets it; with one, it sets what the expression
    /// gives (Pioneer CT-F1000's tape counter).
    func testATimerStepsACounterItIsBoundTo() throws {
        let skin = try AIMPSkinScriptTests.skin(schema: """
        <providers><provider name="Slide" class="LogicalOperatorCounter"><properties><property name="Module" value="40"/></properties></provider>
          <provider name="Shaped" class="LogicalOperatorCounter"><properties><property name="Module" value="40"/></properties></provider>
          <provider name="Step" class="LogicalOperatorTimer"><properties><property name="Interval" value="10"/><property name="Bindings">
            <link Source="Slide" SourcePin="Position" TargetPin="Accessibility" Expression="value&lt;3"/>
            <link Source="Slide" SourcePin="Position" TargetPin="Action"/></property></properties></provider>
          <provider name="Jump" class="LogicalOperatorTimer"><properties><property name="Interval" value="10"/><property name="Bindings">
            <link Source="Shaped" SourcePin="Position" TargetPin="Action" Expression="5"/></property></properties></provider></providers>
        """)
        var state = AIMPSkinState()
        for tick in 1...6 {
            var host = AIMPSkinHostState()
            host.feedback.clock = Double(tick)
            let engine = AIMPSkinScript.Engine(skin: skin, host: host, state: state)
            engine.fireTimers()
            state = engine.state
        }
        XCTAssertEqual(state.script["Slide"].counter, 3, "stepped to where its gate stops it")
        XCTAssertEqual(state.script["Shaped"].counter, 5, "set to its expression")
    }
}
