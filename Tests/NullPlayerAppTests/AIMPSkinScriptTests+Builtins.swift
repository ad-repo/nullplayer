import Foundation
import XCTest
@testable import NullPlayer

extension AIMPSkinScriptTests {
    // MARK: - Built-ins, as Delphi's

    /// `Round` rounds a half to even, as Delphi's: 2.5 is 2, 3.5 is 4.
    func testRoundHalvesToEven() throws {
        let round = { (n: String) in "<dsgn><node text=\"Round\"/><expr><number text=\"\(n)\"/></expr></dsgn>" }
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("Given", round("2.5")))\(AIMPScriptFixtures.assign("Seen", round("3.5")))\(AIMPScriptFixtures.assign("Defaulted", round("2.6")))
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.state.script.variables["given"], "2")
        XCTAssertEqual(engine.state.script.variables["seen"], "4")
        XCTAssertEqual(engine.state.script.variables["defaulted"], "3")
    }

    /// `%.3d` counts digits, the sign before them.
    func testFormatPadsTheDigitsAfterTheSign() throws {
        XCTAssertEqual(try AIMPSkinScript.format("%.3d", .number(-7)), "-007")
        XCTAssertEqual(try AIMPSkinScript.format("%.3d", .number(7)), "007")
        XCTAssertEqual(try AIMPSkinScript.format("%d", .number(-12)), "-12")
    }

    /// A `TDateTime` is read as the civil date and time it holds: a negative one is the day toward
    /// zero and an unsigned time, and a time beside a DST change reads as encoded.
    func testATDateTimeReadsItsCivilFields() throws {
        let saved = NSTimeZone.default
        defer { NSTimeZone.default = saved }
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        XCTAssertEqual(AIMPSkinScript.Builtin.format(dateTime: -1.25, pattern: "yyyy-mm-dd hh:nn"), "1899-12-29 06:00")
        // 2026-03-08 (day 46,089), 03:30: New York's clocks went forward at 02:00 that night.
        XCTAssertEqual(AIMPSkinScript.Builtin.format(dateTime: 46_089 + 3.5 / 24, pattern: "yyyy-mm-dd hh:nn"), "2026-03-08 03:30")
        let decoded = try AIMPSkinScript.Builtin.decodeTime.call([.number(-1.25)]).outputs
        XCTAssertEqual(decoded[1]?.number, 6)
    }

    // MARK: - Variables and sets

    /// `Inc(X + 1)` is no variable to increment: `X` stays, and the run stops as unsupported.
    func testIncOfAComputedOperandLeavesTheVariable() throws {
        let engine = try AIMPScriptFixtures.engine()
        let program = try AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("Given", "<number text=\"2\"/>"))
          <callstmt><dsgn><node text="Inc"/><expr><dsgn><node text="Given"/></dsgn><op text="+"/><number text="1"/></expr></dsgn></callstmt>
        </compoundstmt></procedure></program>
        """))
        XCTAssertThrowsError(try engine.run(program))
        XCTAssertEqual(engine.state.script.variables["given"], "2")
    }

    /// A range of characters held in a variable keeps every character between its ends.
    func testAStoredCharacterRangeHoldsItsMiddle() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("S", "<set><expr><string text=\"'a'\"/></expr><range/><expr><string text=\"'c'\"/></expr></set>"))
          \(AIMPScriptFixtures.assign("Seen", "<string text=\"'b'\"/><op text=\"in\"/><dsgn><node text=\"S\"/></dsgn>"))
          \(AIMPScriptFixtures.assign("Given", "<string text=\"'d'\"/><op text=\"in\"/><dsgn><node text=\"S\"/></dsgn>"))
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.state.script.variables["seen"], "1")
        XCTAssertEqual(engine.state.script.variables["given"], "0")
    }

}

// MARK: - Names, budgets and formats

extension AIMPSkinScriptTests {
    private static let markSeen = """
    <program><procedure><name text="Execute"/><compoundstmt>
      <assignstmt><dsgn><node text="Seen"/></dsgn><expr><number text="1"/></expr></assignstmt>
    </compoundstmt></procedure></program>
    """

    private static func engine(on skin: AIMPSkin) -> AIMPSkinScript.Engine {
        AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
    }

    /// `mm` is minutes only right after an hour field: after the seconds it is the month again
    /// (Delphi's `FormatDateTime`), and after the minutes too.
    func testMinutesFollowOnlyAnHourField() {
        let value = 46_089 + Double(12 * 60 + 7) / 1_440   // 2026-03-08 12:07
        XCTAssertEqual(AIMPSkinScript.Builtin.format(dateTime: value, pattern: "hh:mm"), "12:07")
        XCTAssertEqual(AIMPSkinScript.Builtin.format(dateTime: value, pattern: "hh:ss mm"), "12:00 03")
        XCTAssertEqual(AIMPSkinScript.Builtin.format(dateTime: value, pattern: "dd.mm.yyyy hh:mm"), "08.03.2026 12:07")
    }

    /// `%-5s` pads on the right, `%5s` on the left; every piece of the output, literal text and `%%`
    /// included, is held to the text limit, and output of exactly the limit is kept.
    func testFormatAlignsLeftAndHoldsAllItWritesToTheTextLimit() throws {
        XCTAssertEqual(try AIMPSkinScript.format("%-5s|", .string("A")), "A    |")
        XCTAssertEqual(try AIMPSkinScript.format("%5s|", .string("A")), "    A|")
        let limit = AIMPSkinScript.Run.textLimit
        XCTAssertEqual(try AIMPSkinScript.format(String(repeating: "a", count: limit - 1) + "%%", .none).utf8.count, limit)
        XCTAssertThrowsError(try AIMPSkinScript.format(String(repeating: "a", count: limit) + "%%", .none))
        XCTAssertThrowsError(try AIMPSkinScript.format(String(repeating: "a", count: limit + 1), .none))
    }

    /// A declaration's initializer may call the host (`ConfigSet`): it is a step, so once the budget
    /// is spent a run of declarations alone stops before it, as a statement would.
    func testADeclarationIsAStepOnTheBudget() throws {
        let declares = try AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/>
          <var><ident text="Kept"/><type text="String"/><init><expr><dsgn><node text="ConfigSet"/>
            <expr><string text="'key'"/></expr><expr><string text="'set'"/></expr></dsgn></expr></init></var>
          <compoundstmt/></procedure></program>
        """))
        let fresh = try AIMPScriptFixtures.engine()
        try fresh.run(declares)
        XCTAssertEqual(fresh.state.script.config["key"], "set", "the initializer runs while there is budget")

        let spent = try AIMPScriptFixtures.engine()
        let runaway = try AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <whilestmt><expr><number text="1"/></expr><compoundstmt/></whilestmt>
        </compoundstmt></procedure></program>
        """))
        XCTAssertThrowsError(try spent.run(runaway))
        XCTAssertThrowsError(try spent.run(declares)) { XCTAssertTrue($0 is AIMPSkinScript.Budget.Spent) }
        XCTAssertNil(spent.state.script.config["key"])
    }

    /// Finding a pin's link reads the set's links, charged to the budget: three `LinkAdd`s of new
    /// pins read 0, 1 and 2 links.
    func testLinkLookupsAreChargedToTheBudget() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("B", "<dsgn><node text=\"TASEBindings\"/><node text=\"Create\"/></dsgn>"))
          \(AIMPScriptFixtures.assign("L", AIMPScriptFixtures.call("B", "LinkAdd", "A")))
          \(AIMPScriptFixtures.assign("L", AIMPScriptFixtures.call("B", "LinkAdd", "C")))
          \(AIMPScriptFixtures.assign("L", AIMPScriptFixtures.call("B", "LinkAdd", "D")))
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.budget.bytes, 6, "each add reads the links so far and its own: 1, 2 and 3 bytes")
    }

    /// The skin's own event handler named as an action (`acPlayerPlay`) is what `Execute` runs: it is
    /// the skin's object of that name, not AIMP's Play; with none, Play is asked for.
    func testExecuteRunsTheSkinsHandlerOfAnActionsName() throws {
        let caller = """
        <program><procedure><name text="Execute"/><compoundstmt>
          <callstmt><dsgn><node text="FindObject"/><expr><string text="'acPlayerPlay'"/></expr><node text="Execute"/></dsgn></callstmt>
        </compoundstmt></procedure></program>
        """
        let own = Self.engine(on: try AIMPScriptFixtures.skin(scripts: ["Caller": caller, "Mark": Self.markSeen], schema: """
        <providers><provider name="acPlayerPlay" class="ScriptableEventHandler"><properties><property name="Script" value="Mark"/></properties></provider></providers>
        """))
        try own.run(XCTUnwrap(own.program("Caller")))
        XCTAssertEqual(own.state.script.variables["seen"], "1")
        XCTAssertEqual(own.actions, [], "not AIMP's Play")

        let plain = Self.engine(on: try AIMPScriptFixtures.skin(scripts: ["Caller": caller]))
        try plain.run(XCTUnwrap(plain.program("Caller")))
        XCTAssertEqual(plain.actions, [.action(.playerPlay)])
    }

    /// A timer bound to the skin's own counter of an action's name (`acMode`) steps that counter,
    /// as a press does, rather than asking for an action of that name.
    func testATimerOnADeclaredCounterOfAnActionsNameStepsIt() throws {
        let skin = try AIMPScriptFixtures.skin(schema: """
        <providers>
          <provider name="acMode" class="LogicalOperatorCounter"><properties><property name="Module" value="3"/></properties></provider>
          <provider name="Tick" class="LogicalOperatorTimer"><properties><property name="Interval" value="10"/><property name="Bindings">
            <link Source="acMode" SourcePin="Position" TargetPin="Action" Expression="Value + 1"/></property></properties></provider>
        </providers>
        """)
        let engine = Self.engine(on: skin)
        engine.fireTimers()
        XCTAssertEqual(engine.state.script["acMode"].counter, 1)
        XCTAssertEqual(engine.actions, [])
    }

    /// A counter key whose step fails (`1 / Value` at 0) moves nothing and runs nothing: its
    /// counter's script does not run at the position it already has.
    func testAFailedCounterStepRunsNothing() throws {
        let skin = try AIMPScriptFixtures.skin(scripts: ["Mark": Self.markSeen], schema: """
        <providers><provider name="Count" class="ScriptableOperatorCounter"><properties><property name="Module" value="4"/>
          <property name="Script" value="Mark"/></properties></provider></providers>
        """)
        let failing = Self.engine(on: skin)
        failing.perform(.stepCounter("Count", by: AIMPSkinStep("1 / Value"), notches: 1))
        XCTAssertEqual(failing.state.script.variables["seen"] ?? "0", "0")
        let stepping = Self.engine(on: skin)
        stepping.perform(.stepCounter("Count", by: AIMPSkinStep("Value + 1"), notches: 1))
        XCTAssertEqual(stepping.state.script.variables["seen"], "1")
        XCTAssertEqual(stepping.state.script["Count"].counter, 1)
    }
}
