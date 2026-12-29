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

    /// A group shows the page it is on though that page's own `Visibility` binding is off, as it opens and as a key
    /// turns it: CyberLink PowerPlayer's two looks, each bound to a page number that starts at 0 (#1299).
    func testAGroupsPageShowsWithItsBindingOff() throws {
        func group(_ name: String, _ pages: [(String, String?)]) -> String {
            let items = pages.map { page, source in
                let gate = source.map { source in
                    #"<property name="Bindings"><link Source="\#(source)" SourcePin="ActivePage" TargetPin="Visibility"/></property>"#
                } ?? ""
                return #"<item class="LayoutContainer" name="\#(page)"><properties>\#(gate)</properties></item>"#
            }.joined()
            return #"<item class="LayoutTabbedGroup" name="\#(name)"><properties/><items>\#(items)</items></item>"#
        }
        let main = "<layout><items>" + group("Look", [("Black", "Colours"), ("Silver", "Greys")])
            + group("Colours", [("Blue", nil), ("Red", nil)]) + group("Greys", [("Light", nil), ("Dark", nil)]) + "</items></layout>"
        let runtime = AIMPSkinRuntime(skin: try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8))]), player: .probe)
        runtime.scripts.timing = .inline
        runtime.start()
        defer { runtime.stop() }
        func shown() -> [Double] { runtime.tick(); return ["Black", "Silver"].map { runtime.flow.value($0, "Visibility") } }
        XCTAssertEqual(shown(), [1, 0], "as it opens")
        runtime.turnPage("Look", by: AIMPSkinStep("(value + 1) MOD 2"))
        XCTAssertEqual(shown(), [0, 1], "its key turns it")
        runtime.turnPage("Look", by: AIMPSkinStep("(value + 1) MOD 2"))
        XCTAssertEqual(shown(), [1, 0], "and back")
        runtime.turnPage("Colours", by: AIMPSkinStep("(value + 1) MOD 2"))
        XCTAssertEqual(shown(), [1, 0], "its binding on")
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
        let execute = AIMPScriptFixtures.assign("B", "<dsgn><node text=\"TASEBindings\"/><node text=\"Create\"/></dsgn>")
            + AIMPScriptFixtures.assign("L", AIMPScriptFixtures.call("B", "LinkAdd", "Action"))
            + "<callstmt>\(AIMPScriptFixtures.call("L", "Set", "Source", "Function"))</callstmt>"
            + "<callstmt>\(AIMPScriptFixtures.call("L", "Set", "SourcePin", "ActivePage"))</callstmt>"
            + "<callstmt>\(AIMPScriptFixtures.call("L", "Set", "Expression", "Value - 1"))</callstmt>"
            + "<callstmt>\(AIMPScriptFixtures.call("B", "ExecuteAction", "Action"))</callstmt>"
        // Each to page 2: `Value - 1` on page 0 wraps to the last.
        for statement in [AIMPScriptFixtures.set("Function", "ActivePage", "2"), execute] {
            let engine = Self.engine(on: skin)
            engine.loaded()
            try engine.run(AIMPSkinScript.compile(AIMPTestProject.node(
                AIMPScriptFixtures.execute(statement))))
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
            AIMPScriptFixtures.execute(AIMPScriptFixtures.set("FF", "Visible", "1") + AIMPScriptFixtures.set("APLD", "Position", "1")))))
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

    /// In a group nothing else turns, a script showing a page turns the group to it, the page shown
    /// before going: AIMP 5.40 swaps Unfavourable's `Group_Full` page for the one each rail key's
    /// script shows (`Set('Visible', 1)`), table, then visualization (#1114).
    func testAScriptShowingAPageTurnsAGroupNothingElseTurns() throws {
        let engine = Self.engine(on: try Self.graphSkin())
        engine.loaded()
        XCTAssertEqual(Self.graphShown(engine), ["Spec1"])
        try Self.run(AIMPScriptFixtures.set("Spec2", "Visible", "1"), on: engine)
        XCTAssertEqual(engine.flow.activePage("Graph"), 1)
        XCTAssertEqual(Self.graphShown(engine), ["Spec2"], "one page shows")
        try Self.run(AIMPScriptFixtures.set("Spec3", "Visible", "1"), on: engine)
        XCTAssertEqual(Self.graphShown(engine), ["Spec3"])
        try Self.run(AIMPScriptFixtures.set("Spec1", "Visible", "1"), on: engine)
        XCTAssertEqual(Self.graphShown(engine), ["Spec1"], "and back to the first")
    }

    /// Analogue's display graph: a key turns the group, the counter bound to its page follows, and
    /// the counter's script shows that page with `Set('visible', 'true')`. One page shows each step,
    /// as AIMP 5.40 steps the graph a view at a time; at load the script shows the first (#1114).
    func testAKeyTurningAGroupWhoseScriptShowsItsPageLeavesOnePage() throws {
        let skin = try Self.graphSkin([.followsPage])
        let engine = Self.engine(on: skin)
        engine.loaded()
        XCTAssertEqual(Self.graphShown(engine), ["Spec1"], "the script ran at load on the first page")
        for page in 1...2 {
            var state = engine.state
            state.turn("Graph", to: page, mirroring: false, flow: engine.flow)
            let clicked = Self.engine(on: skin, state: state)
            clicked.settle()
            XCTAssertEqual(clicked.flow.activePage("Graph"), page)
            XCTAssertEqual(Self.graphShown(clicked), ["Spec\(page + 1)"], "one page shows")
            engine.state = clicked.state
        }
    }

    /// A bound script AIMP runs as the skin loads turns a group no page binding turns: Analogue's
    /// `TG_NavigatorDualPlaylistTopResizeScript` shows its playlist top's `_True` page, which left
    /// stacked on `_False` hid the playlist's rows (#1114).
    func testABoundScriptShowingAPageAsTheSkinLoadsTurnsTheGroup() throws {
        let engine = Self.engine(on: try Self.graphSkin([.bound]))
        engine.loaded()
        XCTAssertEqual(engine.flow.activePage("Graph"), 1)
        XCTAssertEqual(Self.graphShown(engine), ["Spec2"])
    }

    /// One a key fires, run as the skin loads, does not; a key's press does (G.O.A.T.'s `SizeAnim2`).
    func testAKeysScriptShowingAPageAsTheSkinLoadsLeavesTheGroupTillAPress() throws {
        let skin = try Self.graphSkin([.keys])
        XCTAssertTrue(skin.index.selectorCounters.contains("Compact"))
        XCTAssertFalse(skin.index.commandCounters.contains("Compact"), "read, so run at load")
        let engine = Self.engine(on: skin)
        engine.loaded()
        XCTAssertEqual(engine.flow.activePage("Graph"), 0, "not turned at load")
        try Self.run(AIMPScriptFixtures.set("Spec2", "Visible", "1"), on: engine)
        XCTAssertEqual(engine.flow.activePage("Graph"), 1, "turned once the skin is up")
        XCTAssertEqual(Self.graphShown(engine), ["Spec2"])
    }

    /// Nor once the load's budget put its first run off to a later tick: `settle` still runs it on
    /// no press. Here it runs first after the load, as it would on a tick the budget left it to.
    func testAKeysScriptTheLoadPutOffLeavesTheGroupToo() throws {
        let engine = Self.engine(on: try Self.graphSkin([.keys]))
        XCTAssertFalse(engine.settingUp)
        engine.settle()
        XCTAssertNotNil(engine.state.animation["Compact"].scriptInputs, "it ran")
        XCTAssertEqual(engine.flow.activePage("Graph"), 0, "not turned")
    }

    /// A page a script hid and shows again comes back: its hide goes as it turns the group to it, and
    /// another page's holds.
    func testAPageAScriptHidAndShowsAgainComesBack() throws {
        let engine = Self.engine(on: try Self.graphSkin())
        engine.loaded()
        try Self.run(AIMPScriptFixtures.set("Spec3", "Visible", "0"), on: engine)
        try Self.run(AIMPScriptFixtures.set("Spec1", "Visible", "0"), on: engine)
        XCTAssertEqual(Self.graphShown(engine), [])
        try Self.run(AIMPScriptFixtures.set("Spec1", "Visible", "1"), on: engine)
        XCTAssertEqual(Self.graphShown(engine), ["Spec1"])
        XCTAssertEqual(engine.state.script["Spec3"].visible, false, "another page's hide holds")
    }

    /// `Visible` and `Enabled` read text as Delphi reads it into a Boolean: `True` and `False` in any
    /// case, else a number. Read as a number, Analogue's `'true'` hid every page it showed (#1114).
    func testTextTrueAndFalseReadAsDelphiReadsThem() throws {
        let engine = Self.engine(on: try Self.graphSkin())
        engine.loaded()
        for (text, shown) in [("false", false), ("TRUE", true), ("False", false), ("true", true), ("0", false), ("1", true)] {
            try Self.run(AIMPScriptFixtures.set("Lamp", "Visible", text: text), on: engine)
            XCTAssertEqual(engine.flow.isVisible("Lamp"), shown, "Visible '\(text)'")
            try Self.run(AIMPScriptFixtures.set("Lamp", "Enabled", text: text), on: engine)
            XCTAssertEqual(engine.state.script["Lamp"].timerEnabled, shown, "Enabled '\(text)'")
        }
        try Self.run(AIMPScriptFixtures.set("Spec3", "visible", text: "True"), on: engine)
        XCTAssertEqual(Self.graphShown(engine), ["Spec3"], "a page shown by text turns its group too")
    }

    /// A page its own bindings hide is shown as set, not turned to (the group showed none); turned
    /// to another page later, the group shows that one alone.
    func testAPageItsBindingsHideIsShownNotTurnedToAndGoesOnATurn() throws {
        let engine = Self.engine(on: try Self.seekSkin())
        engine.loaded()
        engine.setCounter("APLD", to: 1)
        try Self.run(AIMPScriptFixtures.set("Null", "Visible", "1"), on: engine)
        XCTAssertNil(engine.state.script["Seek"].activePage, "not turned to a page its binding hides")
        XCTAssertEqual(engine.state.script["Null"].visible, true)
        try Self.run(AIMPScriptFixtures.set("FF", "Visible", "1"), on: engine)
        XCTAssertEqual(Self.shown(engine), ["FF"], "the page shown before goes: one page shows")
    }

    /// A group with an `ActivePage` binding is not turned by a page shown, whatever its pages' bindings.
    func testAPageShownInABoundGroupLeavesItToTheBinding() throws {
        let engine = Self.engine(on: try Self.seekSkin(bound: true))
        engine.loaded()
        try Self.run(AIMPScriptFixtures.set("FF", "Visible", "1"), on: engine)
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
            AIMPScriptFixtures.execute(statement))))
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
        return try AIMPScriptFixtures.skin(form: form, scripts: [:], schema: "<providers>\(apld)\(page)</providers>")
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
          <compoundstmt>\(AIMPScriptFixtures.assign("Given", "<dsgn><node text=\"State\"/></dsgn>"))<callstmt><dsgn><node text="FindObject"/><expr><string text="'State'"/></expr><node text="Set"/><expr><string text="'Position'"/></expr><expr><dsgn><node text="State"/></dsgn></expr></dsgn></callstmt></compoundstmt>
        </procedure></program>
        """
        return try AIMPScriptFixtures.skin(form: form, scripts: follow ? ["Follow": followScript] : [:],
                                            schema: "<providers>\(state)\(follow ? followProvider : "")</providers>")
    }

    /// The scripted counters of `graphSkin`.
    @MainActor private enum GraphScript {
        /// `GraphScript`, bound to `Graph`'s page, shows the page it reads with `Set('visible',
        /// 'true')`, as Analogue's `SW_GraphVarScript` does.
        case followsPage
        /// `Compact`, bound to nothing, which `CompactKey` fires and `CompactLamp` reads, shows
        /// `Spec2`, as G.O.A.T.'s `SizeAnim2`, which its skin menu fires, shows its compact caption.
        case keys
        /// `Wide`, bound to `Lamp`'s visibility, shows `Spec(State+1)` with `'true'`, as Analogue's
        /// `TG_NavigatorDualPlaylistTopResizeScript` shows its `_True` page at load.
        case bound

        var provider: String {
            switch self {
            case .followsPage: counter("GraphScript", module: 3, from: #"<link Source="Graph" SourcePin="ActivePage" TargetPin="Position"/>"#)
            case .keys: counter("Compact", module: 2, from: nil)
            case .bound: counter("Wide", module: 2, from: #"<link Source="Lamp" SourcePin="Visibility" TargetPin="Position"/>"#)
            }
        }

        var script: (name: String, program: String) {
            switch self {
            case .followsPage: ("GraphScript", Self.showing(pages: 3))
            case .keys: ("Compact", AIMPScriptFixtures.execute(AIMPScriptFixtures.set("Spec2", "Visible", "1")))
            case .bound: ("Wide", Self.showing(pages: 2))
            }
        }

        private func counter(_ name: String, module: Int, from link: String?) -> String {
            #"<provider name="\#(name)" class="ScriptableOperatorCounter"><properties><property name="Script" value="\#(name)"/>"#
                + #"<property name="Module" value="\#(module)"/>"#
                + (link.map { #"<property name="Bindings">\#($0)</property>"# } ?? "") + "</properties></provider>"
        }

        /// `case State of n: Spec(n+1) shown with 'true'`, for the first `pages` states.
        private static func showing(pages: Int) -> String {
            let selector = { (state: Int) in
                "<caseselector><set><expr><number text=\"\(state)\"/></expr></set><compoundstmt>\(AIMPScriptFixtures.set("Spec\(state + 1)", "visible", text: "true"))</compoundstmt></caseselector>"
            }
            return """
            <program><procedure><name text="Execute"/>
              <parameters><varparams/><var><ident text="State"/><type text="Integer"/></var></parameters>
              <compoundstmt><casestmt><expr><dsgn><node text="State"/></dsgn></expr>\((0..<pages).map(selector).joined())</casestmt></compoundstmt>
            </procedure></program>
            """
        }
    }

    /// `Graph`, Analogue's `SW_DisplayGraph`: three pages with no bindings, nothing binding its page,
    /// and `Lamp` beside it, with the scripted counters `scripts`.
    private static func graphSkin(_ scripts: [GraphScript] = []) throws -> AIMPSkin {
        let page = { (name: String) in #"<item class="LayoutContainer" name="\#(name)"/>"# }
        let compactLamp = #"<item class="LayoutContainer" name="CompactLamp"><properties><property name="Bindings">"#
            + #"<link Source="Compact" SourcePin="Position" TargetPin="Visibility"/></property></properties></item>"#
        let compactKey = #"<controls><control name="CompactKey" class="Button"><properties><property name="Bindings">"#
            + #"<link Source="Compact" SourcePin="Position" TargetPin="Action"/></property></properties></control></controls>"#
        let keys = scripts.contains(.keys)
        let form = """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <items><item class="LayoutTabbedGroup" name="Graph"><properties><property name="Alignment" value="laClient"/></properties>
            <items>\(page("Spec1"))\(page("Spec2"))\(page("Spec3"))</items></item>\(page("Lamp"))\(keys ? compactLamp : "")</items>
        </item></items>\(keys ? compactKey : "")</layout>
        """
        return try AIMPScriptFixtures.skin(form: form, scripts: Dictionary(uniqueKeysWithValues: scripts.map(\.script)),
                                            schema: "<providers>\(scripts.map(\.provider).joined())</providers>")
    }

    /// The pages of `Graph` shown.
    private static func graphShown(_ engine: AIMPSkinScript.Engine) -> [String] {
        ["Spec1", "Spec2", "Spec3"].filter { engine.flow.isVisible($0) }
    }

    private static func engine(on skin: AIMPSkin, state: AIMPSkinState = AIMPSkinState()) -> AIMPSkinScript.Engine {
        AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: state)
    }
}
