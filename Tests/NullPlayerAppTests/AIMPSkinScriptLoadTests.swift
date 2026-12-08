import XCTest
@testable import NullPlayer

/// The scripts a skin runs as it is shown (`AIMPSkinScript.Engine.loaded`): the bound scripts on
/// where their inputs stand, the forms' scripts, `OnLoaded`, then the bound scripts those moved.
@MainActor
final class AIMPSkinScriptLoadTests: XCTestCase {
    /// What a form's script writes as the skin loads holds over what a bound script wrote, and the
    /// bound script did run (ad-repo/nullplayer#928); the next frame leaves it, its input unmoved.
    func testAFormsScriptAtLoadHoldsOverABoundScript() throws {
        let skin = try Self.skin(scripts: ["Fold": Self.program(Self.writes("bound") + Self.marks), AIMPFormRole.mainForm: Self.program(Self.writes("form"))],
                                 providers: Self.counter("In") + Self.bound("Fold", to: "In"))
        let engine = Self.engine(on: skin)
        engine.loaded()
        XCTAssertEqual(engine.state.script.variables["seen"], "1", "the bound script ran as the skin loaded")
        XCTAssertEqual(engine.state.script.variables["where"], "form")
        let next = Self.engine(on: skin, state: engine.state)
        next.settle()
        XCTAssertEqual(next.state.script.variables["where"], "form")
    }

    /// A bound script whose input a form's script moves as the skin loads runs again on it there,
    /// and that run only sets the skin up, as its first did: what it asks of the player is dropped.
    func testABoundScriptAFormsScriptMovesAtLoadRunsAgainAskingNothing() throws {
        let follow = """
        <program><procedure><name text="Execute"/>
          <parameters><varparams/><var><ident text="State"/><type text="Integer"/></var></parameters>
          <compoundstmt>\(AIMPSkinScriptTests.assign("Given", "<dsgn><node text=\"State\"/></dsgn>"))\(AIMPSkinScriptTests.set("prvTempo", "Position", "1"))</compoundstmt>
        </procedure></program>
        """
        let skin = try Self.skin(scripts: ["Follow": follow, AIMPFormRole.mainForm: Self.program(AIMPSkinScriptTests.set("In", "Position", "1"))],
                                 providers: Self.counter("In") + Self.bound("Follow", to: "In"))
        let engine = Self.engine(on: skin)
        engine.loaded()
        XCTAssertEqual(engine.state.script.variables["given"], "1", "it ran again on where the form's script moved its input")
        XCTAssertEqual(engine.actions, [])
    }

    /// A bound script that spends the budget as the skin loads leaves the forms' scripts theirs:
    /// they run only then, while what the first settle left unrun runs on a later tick.
    func testABoundScriptSpendingTheBudgetAtLoadLeavesTheFormsScriptsTheirs() throws {
        let runaway = Self.program("<whilestmt><expr><number text=\"1\"/></expr><compoundstmt>" + Self.marks + "</compoundstmt></whilestmt>")
        let skin = try Self.skin(scripts: ["Spin": runaway, AIMPFormRole.mainForm: Self.program(Self.writes("form"))],
                                 providers: Self.counter("In") + Self.bound("Spin", to: "In"))
        let engine = Self.engine(on: skin)
        engine.loaded()
        XCTAssertEqual(engine.state.script.variables["where"], "form")
    }

    /// A bound script a limit stops as the skin loads, on the input a form's script moved, is put
    /// back as never run: on a later tick it still only sets the skin up, what it asks dropped.
    func testABoundScriptStoppedAtLoadIsPutBackAsNeverRun() throws {
        // Done at once on 0, it spins on 1 until the budget stops it.
        let spinsOnOne = """
        <program><procedure><name text="Execute"/>
          <parameters><varparams/><var><ident text="State"/><type text="Integer"/></var></parameters>
          <compoundstmt><whilestmt><expr><dsgn><node text="State"/></dsgn><op text="="/><number text="1"/></expr>
            <compoundstmt>\(Self.marks)</compoundstmt></whilestmt></compoundstmt>
        </procedure></program>
        """
        let skin = try Self.skin(scripts: ["Spin": spinsOnOne, AIMPFormRole.mainForm: Self.program(AIMPSkinScriptTests.set("In", "Position", "1"))],
                                 providers: Self.counter("In") + Self.bound("Spin", to: "In"))
        let engine = Self.engine(on: skin)
        engine.loaded()
        XCTAssertNil(engine.state.animation["Spin"].scriptInputs, "not put back on 0, where its first run left it")
    }

    // MARK: - Helpers

    private static var marks: String { AIMPSkinScriptTests.assign("Seen", "<number text=\"1\"/>") }

    private static func writes(_ value: String) -> String { AIMPSkinScriptTests.assign("Where", "<string text=\"'\(value)'\"/>") }

    private static func program(_ statements: String) -> String {
        "<program><procedure><name text=\"Execute\"/><compoundstmt>\(statements)</compoundstmt></procedure></program>"
    }

    private static func counter(_ name: String) -> String {
        "<provider name=\"\(name)\" class=\"LogicalOperatorCounter\"><properties><property name=\"Module\" value=\"2\"/></properties></provider>"
    }

    /// A scripted counter running `script` (its own name), its position bound to `source`'s.
    private static func bound(_ script: String, to source: String) -> String {
        """
        <provider name="\(script)" class="ScriptableOperatorCounter"><properties><property name="Script" value="\(script)"/>
          <property name="Module" value="2"/>
          <property name="Bindings"><link Source="\(source)" SourcePin="Position" TargetPin="Position"/></property></properties></provider>
        """
    }

    private static func skin(scripts: [String: String], providers: String) throws -> AIMPSkin {
        try AIMPSkinScriptTests.skin(scripts: scripts, schema: "<providers>\(providers)</providers>")
    }

    private static func engine(on skin: AIMPSkin, state: AIMPSkinState = AIMPSkinState()) -> AIMPSkinScript.Engine {
        AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: state)
    }
}
