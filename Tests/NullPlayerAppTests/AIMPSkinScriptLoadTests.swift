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

    /// A form's script moves the source of a `CurrentValue`-bound counter as the skin loads: the second settle
    /// runs its push on the moved source (what it asks dropped, as its first run's is), rather than taking the
    /// first settle's baseline for its input.
    func testAFormsScriptMovingACurrentValueSourceAtLoadRunsThePush() throws {
        let skin = try Self.skin(scripts: ["Fold": Self.recordsStateAndAsks(""),
                                           AIMPFormRole.mainForm: Self.program(AIMPSkinScriptTests.set("In", "Position", "1"))],
                                 providers: Self.counter("In") + Self.bound("Fold", to: "In", expression: "currentvalue+value"))
        let engine = Self.engine(on: skin)
        engine.loaded()
        XCTAssertEqual(engine.state.script.variables["given"], "1", "the push ran on the source the form's script moved")
    }

    /// A `CurrentValue`-bound counter the load skipped has not had its setup run: its first run on a source
    /// that moves later on an unattended frame is still a setup run, so what it asks of the player is dropped.
    func testTheFirstRunAfterASkippedLoadAsksNothingOfThePlayer() throws {
        let skin = try Self.skin(scripts: ["Fold": Self.recordsStateAndAsks(AIMPSkinScriptTests.set("prvTempo", "Position", "1"))],
                                 providers: Self.counter("In") + Self.bound("Fold", to: "In", expression: "currentvalue+value"))
        let loaded = Self.engine(on: skin)
        loaded.loaded()
        var state = loaded.state
        state.script["In"].counter = 1
        let later = Self.engine(on: skin, state: state)
        later.settle()
        XCTAssertEqual(later.state.script.variables["given"], "1", "it ran on the moved source")
        XCTAssertEqual(later.actions, [], "its first run only sets up")
    }

    /// A `CurrentValue`-bound counter the load skipped does not run on an ordinary frame while its source stands
    /// where the load saw it: the load's baseline is its input until the source moves (Flo 4K's slip rests at 0).
    func testASkippedPushDoesNotRunUntilItsSourceMovesAfterTheLoad() throws {
        let skin = try Self.skin(scripts: ["Fold": Self.recordsStateAndAsks("")],
                                 providers: Self.counter("In") + Self.bound("Fold", to: "In", expression: "currentvalue+1"))
        let loaded = Self.engine(on: skin)
        loaded.loaded()
        let later = Self.engine(on: skin, state: loaded.state)
        later.settle()
        XCTAssertNil(later.state.script.variables["given"], "the source has not moved since the load")
        XCTAssertNil(later.state.script["Fold"].counter, "the counter still stands at its default")
    }

    /// In one settle pass an earlier script writes a later counter; that counter's `CurrentValue` push then adds
    /// to the position the write left it at, not the position the pass began with.
    func testARelativePushAddsToTheCounterAsAnEarlierScriptLeftIt() throws {
        // `Later` has a Module of 8, so the 3 written and the push's 4 are both positions it holds.
        let later = """
        <provider name="Later" class="ScriptableOperatorCounter"><properties><property name="Script" value="Later"/>
          <property name="Module" value="8"/>
          <property name="Bindings"><link Source="Src" SourcePin="Position" TargetPin="Position" Expression="currentvalue+1"/></property></properties></provider>
        """
        let skin = try Self.skin(scripts: ["Earlier": Self.program(AIMPSkinScriptTests.set("Later", "Position", "3")),
                                           "Later": Self.program(Self.marks)],
                                 providers: Self.counter("Src") + Self.counter("Src1") + Self.bound("Earlier", to: "Src1") + later)
        let engine = Self.engine(on: skin)
        engine.settle()
        XCTAssertEqual(engine.state.script["Later"].counter, 4, "3 written in the pass, then the push of 1")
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
    private static func bound(_ script: String, to source: String, expression: String? = nil) -> String {
        """
        <provider name="\(script)" class="ScriptableOperatorCounter"><properties><property name="Script" value="\(script)"/>
          <property name="Module" value="2"/>
          <property name="Bindings"><link Source="\(source)" SourcePin="Position" TargetPin="Position"\(expression.map { " Expression=\"\($0)\"" } ?? "")/></property></properties></provider>
        """
    }

    /// A bound script that records its `State` as `Given`, and asks the player for a tempo.
    private static func recordsStateAndAsks(_ asks: String) -> String {
        """
        <program><procedure><name text="Execute"/>
          <parameters><varparams/><var><ident text="State"/><type text="Integer"/></var></parameters>
          <compoundstmt>\(AIMPSkinScriptTests.assign("Given", "<dsgn><node text=\"State\"/></dsgn>"))\(asks)</compoundstmt>
        </procedure></program>
        """
    }

    private static func skin(scripts: [String: String], providers: String) throws -> AIMPSkin {
        try AIMPSkinScriptTests.skin(scripts: scripts, schema: "<providers>\(providers)</providers>")
    }

    private static func engine(on skin: AIMPSkin, state: AIMPSkinState = AIMPSkinState()) -> AIMPSkinScript.Engine {
        AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: state)
    }
}
