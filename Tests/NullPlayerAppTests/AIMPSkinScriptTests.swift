import Foundation
import XCTest
@testable import NullPlayer

/// The FastScript interpreter on synthetic programs, written as the syntax tree AIMP compiles
/// (`.fsxml`, `reference/format.md` § *Scripts*), run against a one-form skin built in memory.
@MainActor
final class AIMPSkinScriptTests: XCTestCase {
    // MARK: - Declarations

    /// A bare `&` stays as written, and an entity after it still reads.
    func testABareAmpersandLeavesTheNextEntityDecoded() {
        XCTAssertEqual(AIMPSkinScript.decodeEntities("A & B &lt; C"), "A & B < C")
        XCTAssertEqual(AIMPSkinScript.decodeEntities("&lt;&#62;"), "<>")
        XCTAssertEqual(AIMPSkinScript.decodeEntities("A &"), "A &")
        XCTAssertEqual(AIMPSkinScript.decodeEntities("& &amp;&x & &gt;"), "& &&x & >")
        // A long run of bare `&`s before one `;` reads in one pass, not one search to the `;` each.
        let run = 200_000
        XCTAssertEqual(AIMPSkinScript.decodeEntities(String(repeating: "&", count: run) + "lt;"),
                       String(repeating: "&", count: run - 1) + "<")
    }

    /// `var X: T = value` starts at its value, and a parameter left out takes its default.
    func testInitializersAndParameterDefaults() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program>
          <function><name text="Tries"/>
            <parameters><var><ident text="Name"/><type text="String"/></var>
              <var><ident text="Count"/><type text="Integer"/><init><expr><number text="5"/></expr></init></var></parameters>
            <compoundstmt><assignstmt><dsgn><node text="Result"/></dsgn><expr><dsgn><node text="Count"/></dsgn></expr></assignstmt></compoundstmt>
          </function>
          <procedure><name text="Execute"/>
            <var><ident text="Normalize"/><type text="Boolean"/><init><expr><dsgn><node text="True"/></dsgn></expr></init></var>
            <var><ident text="Plain"/><type text="Integer"/></var>
            <compoundstmt>
              <assignstmt><dsgn><node text="Defaulted"/></dsgn>
                <expr><dsgn><node text="Tries"/><expr><string text="'a'"/></expr></dsgn></expr></assignstmt>
              <assignstmt><dsgn><node text="Given"/></dsgn>
                <expr><dsgn><node text="Tries"/><expr><string text="'a'"/></expr><expr><number text="2"/></expr></dsgn></expr></assignstmt>
              <assignstmt><dsgn><node text="Seen"/></dsgn>
                <expr><dsgn><node text="Normalize"/></dsgn><op text="+"/><dsgn><node text="Plain"/></dsgn></expr></assignstmt>
            </compoundstmt>
          </procedure>
        </program>
        """)
        XCTAssertEqual(engine.state.script.variables["defaulted"], "5")
        XCTAssertEqual(engine.state.script.variables["given"], "2")
        XCTAssertEqual(engine.state.script.variables["seen"], "1", "True plus an uninitialised Integer")
    }

    /// Operators bind as Pascal's do, left to right within a level, a unary one to the operand after it.
    func testExpressionsCompileByPrecedence() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <assignstmt><dsgn><node text="Seen"/></dsgn>
            <expr><number text="10"/><op text="-"/><number text="2"/><op text="*"/><number text="3"/><op text="-"/>
              <op text="unminus"/><number text="1"/></expr></assignstmt>
          <assignstmt><dsgn><node text="Given"/></dsgn>
            <expr><op text="not"/><number text="0"/><op text="="/><number text="1"/></expr></assignstmt>
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.state.script.variables["seen"], "5", "10 - 2 * 3 - -1")
        XCTAssertEqual(engine.state.script.variables["given"], "1", "(not 0) = 1")
    }

    /// A tree the compiler does not take is a load-time finding, not a run that stops.
    func testAMalformedTreeDoesNotCompile() throws {
        let unknown = try AIMPTestProject.node("<program><compoundstmt><gotostmt/></compoundstmt></program>")
        XCTAssertThrowsError(try AIMPSkinScript.compile(unknown))
        let dangling = try AIMPTestProject.node("""
        <program><compoundstmt><assignstmt><dsgn><node text="X"/></dsgn><expr><number text="1"/><op text="+"/></expr></assignstmt>
        </compoundstmt></program>
        """)
        XCTAssertThrowsError(try AIMPSkinScript.compile(dangling))
    }

    // MARK: - Entry points

    /// A counter's script gets its state as its `var` parameter, whatever the parameter is called,
    /// and what the script leaves there is the counter's new position.
    func testACounterStateParameterMayHaveAnyName() throws {
        let program = try AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/>
          <parameters><varparams/><var><ident text="ALayout"/><type text="Integer"/></var></parameters>
          <compoundstmt><assignstmt><dsgn><node text="ALayout"/></dsgn>
            <expr><dsgn><node text="ALayout"/></dsgn><op text="+"/><number text="1"/></expr></assignstmt></compoundstmt>
        </procedure></program>
        """))
        XCTAssertEqual(try AIMPScriptFixtures.engine().run(program, statePosition: 2), 3)
    }

    /// The counter's position binds its `State` parameter even where the schema declares a variable
    /// of the same name: the variable does not stand in for the position.
    func testACounterStateParameterShadowsASchemaVariable() throws {
        let program = try AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/>
          <parameters><varparams/><var><ident text="Seen"/><type text="Integer"/></var></parameters>
          <compoundstmt><assignstmt><dsgn><node text="Seen"/></dsgn>
            <expr><dsgn><node text="Seen"/></dsgn><op text="+"/><number text="1"/></expr></assignstmt></compoundstmt>
        </procedure></program>
        """))
        XCTAssertEqual(try AIMPScriptFixtures.engine().run(program, statePosition: 4), 5)
    }

    /// A routine's `var` parameter writes its last value back to the variable passed for it; a value
    /// parameter does not.
    func testAVarParameterWritesBack() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program>
          <procedure><name text="Bump"/>
            <parameters><varparams/><var><ident text="N"/><type text="Integer"/></var></parameters>
            <compoundstmt><assignstmt><dsgn><node text="N"/></dsgn>
              <expr><dsgn><node text="N"/></dsgn><op text="+"/><number text="1"/></expr></assignstmt></compoundstmt>
          </procedure>
          <procedure><name text="Copy"/>
            <parameters><var><ident text="N"/><type text="Integer"/></var></parameters>
            <compoundstmt><assignstmt><dsgn><node text="N"/></dsgn><expr><number text="9"/></expr></assignstmt></compoundstmt>
          </procedure>
          <procedure><name text="Execute"/><compoundstmt>
            <assignstmt><dsgn><node text="Given"/></dsgn><expr><number text="2"/></expr></assignstmt>
            <callstmt><dsgn><node text="Bump"/><expr><dsgn><node text="Given"/></dsgn></expr></dsgn></callstmt>
            <assignstmt><dsgn><node text="Seen"/></dsgn><expr><number text="4"/></expr></assignstmt>
            <callstmt><dsgn><node text="Copy"/><expr><dsgn><node text="Seen"/></dsgn></expr></dsgn></callstmt>
          </compoundstmt></procedure>
        </program>
        """)
        XCTAssertEqual(engine.state.script.variables["given"], "3")
        XCTAssertEqual(engine.state.script.variables["seen"], "4")
    }

    /// A `var` parameter's write survives a routine that then raises: the caller's `except` sees it.
    func testAVarParameterWriteSurvivesARaise() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program>
          <procedure><name text="Change"/>
            <parameters><varparams/><var><ident text="N"/><type text="Integer"/></var></parameters>
            <compoundstmt>
              <assignstmt><dsgn><node text="N"/></dsgn><expr><number text="3"/></expr></assignstmt>
              <assignstmt><dsgn><node text="N"/></dsgn><expr><number text="1"/><op text="div"/><number text="0"/></expr></assignstmt>
            </compoundstmt>
          </procedure>
          <procedure><name text="Execute"/><compoundstmt>
            <assignstmt><dsgn><node text="Given"/></dsgn><expr><number text="1"/></expr></assignstmt>
            <trystmt>
              <callstmt><dsgn><node text="Change"/><expr><dsgn><node text="Given"/></dsgn></expr></dsgn></callstmt>
              <exceptstmt><assignstmt><dsgn><node text="Seen"/></dsgn><expr><number text="1"/></expr></assignstmt></exceptstmt>
            </trystmt>
          </compoundstmt></procedure>
        </program>
        """)
        XCTAssertEqual(engine.state.script.variables["seen"], "1", "the raise was caught")
        XCTAssertEqual(engine.state.script.variables["given"], "3", "the write before it stands")
    }

    /// A negative precision is none, not a crash: `Format('%.-1s', ['abc'])` is `abc`.
    func testANegativeFormatPrecisionIsNone() throws {
        XCTAssertEqual(try AIMPSkinScript.format("%.-1s", .string("abc")), "abc")
    }

    /// Delphi's clock is the local civil time: 03:00 local is an eighth of the local day, whatever the
    /// time zone.
    func testTheDelphiClockReadsLocalCivilTime() throws {
        let local = try XCTUnwrap(DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 11, day: 24, hour: 3).date)
        let value = AIMPSkinScript.Builtin.dateTime(local)
        XCTAssertEqual(value - value.rounded(.down), 0.125, accuracy: 0.000_01)
        XCTAssertEqual(value.rounded(.down), 46_350, "2026-11-24 is day 46,350 from 1899-12-30")
        XCTAssertEqual(AIMPSkinScript.Builtin.format(dateTime: value, pattern: "yyyy-mm-dd hh:nn"), "2026-11-24 03:00")
    }

    /// A unit with no `Execute` runs its own `begin … end.` block and finishes.
    func testAProgramWithoutExecuteRunsItsBlock() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program><compoundstmt>
          <assignstmt><dsgn><node text="Seen"/></dsgn><expr><number text="1"/></expr></assignstmt>
        </compoundstmt><types/></program>
        """)
        XCTAssertEqual(engine.state.script.variables["seen"], "1")
    }

    /// A program's own `var Data` is its own, initializer and all, not the event's visual object.
    func testAProgramLevelVarNamedDataIsTheProgramsOwn() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program>
          <var><ident text="Data"/><type text="Integer"/><init><expr><number text="5"/></expr></init></var>
          <compoundstmt>
            <assignstmt><dsgn><node text="Seen"/></dsgn><expr><dsgn><node text="Data"/></dsgn></expr></assignstmt>
          </compoundstmt><types/>
        </program>
        """)
        XCTAssertEqual(engine.state.script.variables["seen"], "5")
    }

    /// A skin's `except` does not hide what the interpreter cannot do: the run stops, after its
    /// `finally`, and the gap shows.
    func testUnsupportedPassesThroughExcept() throws {
        let program = try AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <trystmt>
            <callstmt><dsgn><node text="NoSuchCall"/></dsgn></callstmt>
            <exceptstmt><assignstmt><dsgn><node text="Given"/></dsgn><expr><number text="1"/></expr></assignstmt></exceptstmt>
            <finallystmt><assignstmt><dsgn><node text="Seen"/></dsgn><expr><number text="1"/></expr></assignstmt></finallystmt>
          </trystmt>
        </compoundstmt></procedure></program>
        """))
        let engine = try AIMPScriptFixtures.engine()
        XCTAssertThrowsError(try engine.run(program)) { XCTAssertTrue($0 is AIMPSkinScript.Unsupported) }
        XCTAssertEqual(engine.state.script.variables["seen"], "1", "the cleanup ran")
        XCTAssertNil(engine.state.script.variables["given"], "the handler did not")
    }

    // MARK: - Operators

    /// Script arithmetic answers as a binding's `Expression` does: one operator core
    /// (`AIMPSkinExpression.Operator.apply`). `and`, `or`, `xor` are bitwise on whole numbers, as
    /// Pascal's on integers, and so logical on 0 and 1.
    func testOperatorsAnswerAsBindingsDo() throws {
        let cases: [(Double, String, Double)] = [
            (6, "xor", 3), (6, "and", 3), (4, "or", 1), (1, "xor", 1), (1, "and", 0), (7, "div", 2), (7, "mod", 3),
            (-7, "mod", 3), (7, "/", 2), (1, "shl", 3), (16, "shr", 2), (2, "=", 2), (2, "<>", 3), (2, "<=", 1),
        ]
        for (left, op, right) in cases {
            let engine = try AIMPScriptFixtures.run("""
            <program><procedure><name text="Execute"/><compoundstmt>
              <assignstmt><dsgn><node text="Seen"/></dsgn>
                <expr><number text="\(left)"/><op text="\(op.replacingOccurrences(of: "<", with: "&lt;"))"/><number text="\(right)"/></expr></assignstmt>
            </compoundstmt></procedure></program>
            """)
            let binding = try XCTUnwrap(AIMPSkinExpression("value1 \(op) value2")?.evaluate(variables: ["value1": left, "value2": right]))
            XCTAssertEqual(engine.state.script.variables["seen"], AIMPSkinScript.Value.number(binding).string, "\(left) \(op) \(right)")
        }
        XCTAssertEqual(AIMPSkinExpression("6 and 3")?.evaluate(value: 0), 2, "bitwise, not logical")
    }

    /// A zero divisor raises, as Delphi's `EDivByZero` does: the skin's `except` catches it, and the
    /// assignment it stopped does not happen. Uncaught, it ends the run, keeping what ran before it.
    /// A binding's expression gives nil (`AIMPSkinModelTests`).
    func testDivisionByZeroRaisesWhatExceptCatches() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <trystmt>
            <assignstmt><dsgn><node text="Seen"/></dsgn><expr><number text="1"/><op text="div"/><number text="0"/></expr></assignstmt>
            <exceptstmt><assignstmt><dsgn><node text="Given"/></dsgn><expr><number text="1"/></expr></assignstmt></exceptstmt>
          </trystmt>
          <assignstmt><dsgn><node text="Defaulted"/></dsgn><expr><number text="1"/></expr></assignstmt>
          <assignstmt><dsgn><node text="Where"/></dsgn><expr><number text="0"/><op text="/"/><number text="0"/></expr></assignstmt>
          <assignstmt><dsgn><node text="Defaulted"/></dsgn><expr><number text="2"/></expr></assignstmt>
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.state.script.variables["given"], "1", "the handler ran")
        XCTAssertNil(engine.state.script.variables["seen"], "no value assigned")
        XCTAssertEqual(engine.state.script.variables["defaulted"], "1", "uncaught: the run ended there, what it did kept")
        XCTAssertNil(engine.state.script.variables["where"])
    }

    /// Comparisons are numeric when a number meets a number, or text that reads as one; text
    /// against text compares as text, as Delphi's variants do.
    func testComparisonsMeetNumbersAsNumbers() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <assignstmt><dsgn><node text="Seen"/></dsgn><expr><string text="'1.0'"/><op text="="/><number text="1"/></expr></assignstmt>
          <assignstmt><dsgn><node text="Given"/></dsgn><expr><string text="'10'"/><op text="&lt;"/><string text="'9'"/></expr></assignstmt>
          <assignstmt><dsgn><node text="Defaulted"/></dsgn><expr><string text="'a'"/><op text="="/><number text="0"/></expr></assignstmt>
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.state.script.variables["seen"], "1", "'1.0' = 1")
        XCTAssertEqual(engine.state.script.variables["given"], "1", "'10' < '9' as text")
        XCTAssertEqual(engine.state.script.variables["defaulted"], "0", "text that is no number is not 0")
    }

}
