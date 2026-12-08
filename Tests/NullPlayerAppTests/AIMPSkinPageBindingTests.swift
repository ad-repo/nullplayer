import XCTest
@testable import NullPlayer

/// A tabbed group whose `ActivePage` is bound, turned by a click or a script: the binding sets the
/// page as its source changes, and a turn holds until it next does (`AIMPSkinState.turn`,
/// `AIMPSkinState.handBack`). Sharp GF-777's function switch (ad-repo/nullplayer#939).
@MainActor
final class AIMPSkinPageBindingTests: XCTestCase {
    /// A turn holds over the counter the page follows, the script bound to the page runs on it and
    /// moves the counter after it, and the group goes back to the binding, on the same page: AIMP
    /// 5.40 raises Sharp GF-777's antenna as its function switch is clicked to radio.
    func testATurnHoldsOverTheBindingAndThePagesScriptMovesItsSourceAfter() throws {
        let skin = try Self.skin(follow: true)
        let engine = Self.engine(on: skin)
        engine.loaded()
        XCTAssertEqual(engine.flow.activePage("Function"), 0)
        var state = engine.state
        state.turn("Function", to: 1, mirroring: true, flow: engine.flow)
        let clicked = Self.engine(on: skin, state: state)
        clicked.settle()
        XCTAssertEqual(clicked.flow.activePage("Function"), 1, "the click's page")
        XCTAssertEqual(clicked.state.script.variables["given"], "1", "the page's script ran on it")
        XCTAssertEqual(clicked.flow.value("State", "Position"), 1, "and moved the counter after it")
        let next = Self.engine(on: skin, state: clicked.state)
        next.settle()
        XCTAssertNil(next.state.script["Function"].activePage, "handed back to the binding")
        XCTAssertEqual(next.flow.activePage("Function"), 1)
    }

    /// With nothing moving the counter after it, a turn holds until the counter moves, then the
    /// binding sets the page; the counter moving back later does not bring the turn back.
    func testATurnHoldsUntilTheBindingsSourceMoves() throws {
        let skin = try Self.skin(follow: false)
        let engine = Self.engine(on: skin)
        engine.loaded()
        var state = engine.state
        state.turn("Function", to: 2, mirroring: true, flow: engine.flow)
        let clicked = Self.engine(on: skin, state: state)
        clicked.settle()
        XCTAssertEqual(clicked.flow.activePage("Function"), 2, "held, the counter unmoved")
        clicked.setCounter("State", to: 1)
        clicked.settle()
        XCTAssertEqual(clicked.flow.activePage("Function"), 1, "the counter moved: the binding's page")
        clicked.setCounter("State", to: 0)
        clicked.settle()
        XCTAssertEqual(clicked.flow.activePage("Function"), 0, "the counter back where the turn found it")
    }

    /// A script's `Set('ActivePage', …)` (`HostBridge.set`) turns the group over its binding, and
    /// `ExecuteAction` on a link to its `ActivePage` (`Bindings.perform`) does too: each holds
    /// until the counter the page follows moves.
    func testAScriptsSetAndExecuteActionTurnOverTheBinding() throws {
        let skin = try Self.skin(follow: false)
        let execute = AIMPSkinScriptTests.assign("B", "<dsgn><node text=\"TASEBindings\"/><node text=\"Create\"/></dsgn>")
            + AIMPSkinScriptTests.assign("L", AIMPSkinScriptTests.call("B", "LinkAdd", "Action"))
            + "<callstmt>\(AIMPSkinScriptTests.call("L", "Set", "Source", "Function"))</callstmt>"
            + "<callstmt>\(AIMPSkinScriptTests.call("L", "Set", "SourcePin", "ActivePage"))</callstmt>"
            + "<callstmt>\(AIMPSkinScriptTests.call("L", "Set", "Expression", "Value - 1"))</callstmt>"
            + "<callstmt>\(AIMPSkinScriptTests.call("B", "ExecuteAction", "Action"))</callstmt>"
        // Each to page 2: `Value - 1` on page 0 wraps to the last.
        for statement in [AIMPSkinScriptTests.set("Function", "ActivePage", "2"), execute] {
            let engine = Self.engine(on: skin)
            engine.loaded()
            try engine.run(AIMPSkinScript.compile(AIMPTestProject.node(
                "<program><procedure><name text=\"Execute\"/><compoundstmt>\(statement)</compoundstmt></procedure></program>")))
            engine.settle()
            XCTAssertEqual(engine.flow.activePage("Function"), 2, "held, the counter unmoved")
            engine.setCounter("State", to: 1)
            engine.settle()
            XCTAssertNil(engine.state.script["Function"].activePage, "handed back to the binding")
            XCTAssertNil(engine.state.script["Function"].pageGate, "its gate with it")
            XCTAssertEqual(engine.flow.activePage("Function"), 1)
        }
    }

    /// A key's turn (`AIMPSkinRuntime.turnPage`) holds over the binding until the counter moves.
    func testAKeysTurnHoldsUntilTheBindingsSourceMoves() throws {
        let runtime = AIMPSkinRuntime(skin: try Self.skin(follow: false), player: .probe)
        runtime.scripts.timing = .inline
        runtime.start()
        defer { runtime.stop() }
        runtime.tick()
        runtime.turnPage("Function", by: AIMPSkinStep("Value + 1"))
        runtime.tick()
        XCTAssertEqual(runtime.flow.activePage("Function"), 1, "the key's page, the counter unmoved")
        runtime.setCounter("State", to: 2)
        runtime.tick()
        XCTAssertNil(runtime.state.script["Function"].activePage, "handed back to the binding")
        XCTAssertEqual(runtime.flow.activePage("Function"), 2)
    }

    /// A binding that reads no page (its expression's infinity) neither hands a turn back nor
    /// moves the page it was turned from, as a script's `Visible` holds over bindings that read nothing.
    func testABindingReadingNoPageLeavesTheTurn() throws {
        // State 0 reads infinity, else State.
        let huge = "1" + String(repeating: "0", count: 200)
        let skin = try Self.skin(follow: false, expression: "if(value, value, \(huge) * \(huge))")
        let engine = Self.engine(on: skin)
        engine.loaded()
        XCTAssertNil(engine.flow.boundPage("Function"), "infinity is no page")
        engine.setCounter("State", to: 1)
        engine.settle()
        engine.state.turn("Function", to: 2, mirroring: true, flow: engine.flow)
        engine.setCounter("State", to: 0)
        engine.settle()
        XCTAssertEqual(engine.flow.activePage("Function"), 2, "held over a binding that reads nothing")
        engine.setCounter("State", to: 1)
        engine.settle()
        XCTAssertEqual(engine.state.script["Function"].activePage, 2, "back where the turn found it: still held")
        engine.setCounter("State", to: 2)
        engine.settle()
        XCTAssertNil(engine.state.script["Function"].activePage, "the binding's page moved")
    }

    // MARK: - Helpers

    /// `Function`, three pages, its page bound to counter `State` through `expression`; with
    /// `follow`, `Follow`, bound to the page, sets `State` to it and notes it in `Given`.
    private static func skin(follow: Bool, expression: String? = nil) throws -> AIMPSkin {
        let page = { (name: String) in #"<item class="LayoutContainer" name="\#(name)"/>"# }
        let form = """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <items><item class="LayoutTabbedGroup" name="Function"><properties><property name="Alignment" value="laClient"/>
            <property name="Bindings"><link Source="State" SourcePin="Position" TargetPin="ActivePage"\(expression.map { " Expression=\"\($0)\"" } ?? "")/></property></properties>
            <items>\(page("Tape"))\(page("Radio"))\(page("Phono"))</items></item></items>
        </item></items></layout>
        """
        let state = "<provider name=\"State\" class=\"LogicalOperatorCounter\"><properties><property name=\"Module\" value=\"3\"/></properties></provider>"
        let followProvider = """
        <provider name="Follow" class="ScriptableOperatorCounter"><properties><property name="Script" value="Follow"/>
          <property name="Module" value="3"/>
          <property name="Bindings"><link Source="Function" SourcePin="ActivePage" TargetPin="Position"/></property></properties></provider>
        """
        let followScript = """
        <program><procedure><name text="Execute"/>
          <parameters><varparams/><var><ident text="State"/><type text="Integer"/></var></parameters>
          <compoundstmt>\(AIMPSkinScriptTests.assign("Given", "<dsgn><node text=\"State\"/></dsgn>"))<callstmt><dsgn><node text="FindObject"/><expr><string text="'State'"/></expr><node text="Set"/><expr><string text="'Position'"/></expr><expr><dsgn><node text="State"/></dsgn></expr></dsgn></callstmt></compoundstmt>
        </procedure></program>
        """
        return try AIMPSkinScriptTests.skin(form: form, scripts: follow ? ["Follow": followScript] : [:],
                                            schema: "<providers>\(state)\(follow ? followProvider : "")</providers>")
    }

    private static func engine(on skin: AIMPSkin, state: AIMPSkinState = AIMPSkinState()) -> AIMPSkinScript.Engine {
        AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: state)
    }
}
