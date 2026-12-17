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

    /// A tabbed group shows one page. A script showing a page turns the group to it; a page going
    /// off by its own binding turns nothing; a page coming on by it turns the group to it. Sharp
    /// GF-777's seek group in AIMP 5.40: FF during play shows `FF` and sets the APLD count, which
    /// hides `Null`; REW stays up (shown beside the page the group fell to, `Prev`, both seek
    /// timers ran and REW went down); the count back at 0 on stop shows `Null` again (#939).
    func testAShownPageTurnsItsGroupAndAPageComingOnByItsBindingTurnsItBack() throws {
        let skin = try Self.seekSkin()
        let engine = Self.engine(on: skin)
        engine.loaded()
        XCTAssertEqual(Self.shown(engine), ["Null"])
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node(
            "<program><procedure><name text=\"Execute\"/><compoundstmt>\(AIMPSkinScriptTests.set("FF", "Visible", "1"))"
                + "\(AIMPSkinScriptTests.set("APLD", "Position", "1"))</compoundstmt></procedure></program>")))
        engine.settle()
        XCTAssertEqual(Self.shown(engine), ["FF"], "FF alone: not beside Prev")
        engine.settle()
        XCTAssertEqual(Self.shown(engine), ["FF"], "Null going off turns nothing")
        engine.setCounter("APLD", to: 0)
        engine.settle()
        XCTAssertEqual(Self.shown(engine), ["Null"], "Null back on: the group turns to it")
        XCTAssertNil(engine.state.script["Seek"].activePage)
    }

    /// A second turn before the first is handed back holds from the reading it finds: the first
    /// turn's page script already moved the counter, which handed back with the first's reading
    /// lost the second click.
    func testASecondTurnBeforeTheFirstIsHandedBackHolds() throws {
        let skin = try Self.skin(follow: true)
        let engine = Self.engine(on: skin)
        engine.loaded()
        engine.state.turn("Function", to: 1, mirroring: true, flow: engine.flow)
        engine.settle()
        XCTAssertEqual(engine.flow.value("State", "Position"), 1, "the first page's script moved the counter")
        engine.state.turn("Function", to: 2, mirroring: true, flow: engine.flow)
        engine.settle()
        XCTAssertEqual(engine.flow.activePage("Function"), 2, "the second click's page")
        engine.settle()
        XCTAssertEqual(engine.flow.activePage("Function"), 2, "handed back on it")
        XCTAssertEqual(engine.flow.value("State", "Position"), 2)
    }

    /// In a group no page binding turns, a script showing a page does not turn it: G.O.A.T.'s and
    /// Unfavourable's scripts, run at load, show page after page, and AIMP 5.40 opens them on their first.
    func testAPageShownInAGroupNoPageBindingTurnsLeavesTheGroup() throws {
        let skin = try Self.skin(follow: false)
        let engine = Self.engine(on: skin)
        engine.loaded()
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node(
            "<program><procedure><name text=\"Execute\"/><compoundstmt>\(AIMPSkinScriptTests.set("Phono", "Visible", "1"))</compoundstmt></procedure></program>")))
        engine.settle()
        XCTAssertNil(engine.state.script["Function"].activePage, "not turned")
        XCTAssertEqual(engine.state.script["Phono"].visible, true, "the page shown, as set")
    }

    /// A page its own bindings hide is shown as set, not turned to (the group showed none); turned
    /// to another page later, the group shows that one alone.
    func testAPageItsBindingsHideIsShownNotTurnedToAndGoesOnATurn() throws {
        let engine = Self.engine(on: try Self.seekSkin())
        engine.loaded()
        engine.setCounter("APLD", to: 1)
        try Self.run(AIMPSkinScriptTests.set("Null", "Visible", "1"), on: engine)
        XCTAssertNil(engine.state.script["Seek"].activePage, "not turned to a page its binding hides")
        XCTAssertEqual(engine.state.script["Null"].visible, true)
        try Self.run(AIMPSkinScriptTests.set("FF", "Visible", "1"), on: engine)
        XCTAssertEqual(Self.shown(engine), ["FF"], "the page shown before goes: one page shows")
    }

    /// A group with an `ActivePage` binding is not turned by a page shown, whatever its pages' bindings.
    func testAPageShownInABoundGroupLeavesItToTheBinding() throws {
        let engine = Self.engine(on: try Self.seekSkin(bound: true))
        engine.loaded()
        try Self.run(AIMPSkinScriptTests.set("FF", "Visible", "1"), on: engine)
        XCTAssertNil(engine.state.script["Seek"].activePage)
        XCTAssertEqual(engine.state.script["FF"].visible, true)
    }

    /// A key's or click's turn of a group its pages' bindings turn holds, as before: only a turn a
    /// script's shown page made is handed back as a page comes on.
    func testAKeysTurnOfAGatedGroupHoldsAsAPageComesOn() throws {
        let engine = Self.engine(on: try Self.seekSkin())
        engine.loaded()
        engine.setCounter("APLD", to: 1)
        engine.state.turn("Seek", to: 1, mirroring: true, flow: engine.flow)
        engine.settle()
        engine.setCounter("APLD", to: 0)
        engine.settle()
        XCTAssertEqual(engine.state.script["Seek"].activePage, 1, "held as Null comes on")
        XCTAssertEqual(Self.shown(engine), ["Prev"])
    }

    /// A job's hand-back, worked out off the main actor, leaves a turn a click made meanwhile; a
    /// script's own turn is still theirs.
    func testAJobsHandBackLeavesATurnMadeWhileItRan() throws {
        let skin = try Self.skin(follow: true)
        let engine = Self.engine(on: skin)
        engine.loaded()
        engine.state.turn("Function", to: 1, mirroring: true, flow: engine.flow)
        var job = engine.state
        job.release(.page, of: "Function")
        let handedBack = AIMPSkinState.Changes(from: engine.state, to: job)
        var scripted = engine.state
        scripted.turn("Function", to: 0, mirroring: false, flow: engine.flow)
        let turned = AIMPSkinState.Changes(from: engine.state, to: scripted)
        engine.state.turn("Function", to: 2, mirroring: true, flow: engine.flow)
        var state = engine.state
        handedBack.apply(to: &state)
        XCTAssertEqual(state.script["Function"].activePage, 2, "the click made while the job ran stands")
        turned.apply(to: &state)
        XCTAssertEqual(state.script["Function"].activePage, 0, "a script's own turn is theirs")
    }

    // MARK: - Helpers

    /// `statement` run once as a script on `engine`, then settled.
    private static func run(_ statement: String, on engine: AIMPSkinScript.Engine) throws {
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node(
            "<program><procedure><name text=\"Execute\"/><compoundstmt>\(statement)</compoundstmt></procedure></program>")))
        engine.settle()
    }

    /// The pages of `Seek` shown.
    private static func shown(_ engine: AIMPSkinScript.Engine) -> [String] {
        ["Null", "Prev", "FF"].filter { engine.flow.isVisible($0) }
    }

    /// `Seek`, Sharp GF-777's `NullPrevFF`: `Null` shown while counter `APLD` is 0, `Prev` and `FF`
    /// with no bindings; `bound`, its page also bound to counter `Page`.
    private static func seekSkin(bound: Bool = false) throws -> AIMPSkin {
        let form = """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <items><item class="LayoutTabbedGroup" name="Seek"><properties><property name="Alignment" value="laClient"/>\(bound ? #"<property name="Bindings"><link Source="Page" SourcePin="Position" TargetPin="ActivePage"/></property>"# : "")</properties>
            <items><item class="LayoutContainer" name="Null"><properties><property name="Bindings">
              <link Source="APLD" SourcePin="Position" TargetPin="Visibility" Expression="not value"/></property></properties></item>
              <item class="LayoutContainer" name="Prev"/><item class="LayoutContainer" name="FF"/></items></item></items>
        </item></items></layout>
        """
        let apld = "<provider name=\"APLD\" class=\"LogicalOperatorCounter\"><properties><property name=\"Module\" value=\"8\"/></properties></provider>"
        let page = "<provider name=\"Page\" class=\"LogicalOperatorCounter\"><properties><property name=\"Module\" value=\"3\"/></properties></provider>"
        return try AIMPSkinScriptTests.skin(form: form, scripts: [:], schema: "<providers>\(apld)\(page)</providers>")
    }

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
