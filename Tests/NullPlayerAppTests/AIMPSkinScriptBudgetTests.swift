import Foundation
import XCTest
@testable import NullPlayer

/// The script budget one tick or event spends.
final class AIMPSkinScriptBudgetTests: XCTestCase {
    // MARK: - The script budget

    /// A runaway loop stops at the step limit, unbounded recursion at the depth limit, and a later
    /// run on a spent budget stops at once: one tick's script work is bounded, however the skin is
    /// written. Prints the worst case's time, the cost a runaway skin adds to a frame on main.
    @MainActor func testScriptBudgetBoundsATick() throws {
        // An in-memory skin: the budget is the engine's, whatever skin is installed.
        let skin = try AIMPSkinScriptTests.skin()
        let loop = try AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <whilestmt><expr><number text="1"/></expr><compoundstmt/></whilestmt>
        </compoundstmt></procedure></program>
        """)
        let recursion = try AIMPTestProject.node("""
        <program>
          <procedure><name text="F"/><compoundstmt><callstmt><dsgn><node text="F"/></dsgn></callstmt></compoundstmt></procedure>
          <procedure><name text="Execute"/><compoundstmt><callstmt><dsgn><node text="F"/></dsgn></callstmt></compoundstmt></procedure>
        </program>
        """)
        func stop(_ program: AIMPNode, _ budget: AIMPSkinScript.Budget) -> String {
            do {
                let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState(), budget: budget)
                try engine.run(AIMPSkinScript.compile(program))
                return "finished"
            } catch {
                return (error as? AIMPSkinScript.Budget.Spent)?.what ?? "\(error)"
            }
        }

        let budget = AIMPSkinScript.Budget()
        let began = CFAbsoluteTimeGetCurrent()
        XCTAssertEqual(stop(loop, budget), "step budget")
        let spent = (CFAbsoluteTimeGetCurrent() - began) * 1_000
        XCTAssertTrue(budget.isSpent)
        XCTAssertEqual(stop(recursion, budget), "step budget", "a later run on a spent budget stops at once")
        XCTAssertEqual(stop(recursion, AIMPSkinScript.Budget()), "call depth")
        print("AIMP script budget: \(AIMPSkinScript.Budget.stepLimit) steps spent in \(Int(spent)) ms")
    }

    /// A run of `statements` in `Execute` on a fresh budget: what stopped it, and the budget.
    @MainActor private func spend(_ statements: String, skin: AIMPSkin? = nil) throws -> (stop: String, budget: AIMPSkinScript.Budget) {
        let budget = AIMPSkinScript.Budget()
        let engine = AIMPSkinScript.Engine(skin: try skin ?? AIMPSkinScriptTests.skin(), host: AIMPSkinHostState(player: .probe),
                                           state: AIMPSkinState(), budget: budget)
        let program = try AIMPSkinScript.compile(AIMPTestProject.node(
            "<program><procedure><name text=\"Execute\"/><compoundstmt>\(statements)</compoundstmt></procedure></program>"))
        do {
            try engine.run(program)
            return ("finished", budget)
        } catch {
            return ((error as? AIMPSkinScript.Budget.Spent)?.what ?? "\(error)", budget)
        }
    }

    private static func forever(_ body: String) -> String {
        "<whilestmt><expr><number text=\"1\"/></expr><compoundstmt>\(body)</compoundstmt></whilestmt>"
    }

    /// A set's members are charged as it is made and as it is scanned, a literal's and a variable's:
    /// a loop testing a set of 10,000 members spends the budget by members, long before its steps.
    @MainActor func testSetScansAreCharged() throws {
        let members = (0..<10_000).map { "<expr><number text=\"\($0)\"/></expr>" }.joined()
        let test = "<number text=\"9999\"/><op text=\"in\"/>"
        for scan in ["<set>\(members)</set>", "<dsgn><node text=\"S\"/></dsgn>"] {
            let (stop, budget) = try spend(AIMPSkinScriptTests.assign("S", "<set>\(members)</set>")
                + Self.forever(AIMPSkinScriptTests.assign("Seen", test + scan)))
            XCTAssertEqual(stop, "text budget", scan)
            XCTAssertLessThan(budget.steps, 2_000, "spent by members, not steps: \(scan.prefix(5))")
        }
    }

    /// Writing an array's elements is in place: filling one as long as the step budget allows (a
    /// pass is three steps: the loop, its block, the write) takes
    /// well under 0.2 s in a debug build (copying it on each write took 0.6 s), and every element is kept.
    @MainActor func testArrayWritesAreInPlace() throws {
        let count = AIMPSkinScript.Budget.stepLimit / 3 - 10
        let fill = """
        <forstmt><ident text="I"/><expr><number text="1"/></expr><expr><number text="\(count)"/></expr><compoundstmt>
          <assignstmt><dsgn><node text="A"/><node text="["/><expr><dsgn><node text="I"/></dsgn></expr></dsgn>
            <expr><dsgn><node text="I"/></dsgn></expr></assignstmt>
        </compoundstmt></forstmt>
        """ + AIMPSkinScriptTests.assign("Seen", "<dsgn><node text=\"A\"/><node text=\"[\"/><expr><number text=\"\(count)\"/></expr></dsgn>")
        let engine = try AIMPSkinScriptTests.engine()
        let program = try AIMPSkinScript.compile(AIMPTestProject.node(
            "<program><procedure><name text=\"Execute\"/><compoundstmt>\(fill)</compoundstmt></procedure></program>"))
        let began = CFAbsoluteTimeGetCurrent()
        try engine.run(program)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - began, 0.2, "16 ms in place, 620 ms copying, in a debug build")
        XCTAssertEqual(engine.state.script.variables["seen"], "\(count)")
    }

    /// A run's expression depth is the job's, not each run's: a counter a script moves runs its script
    /// where the moving expression stood. Each counter in a chain evaluates a 100-deep expression whose
    /// leftmost term moves the next counter, so each run starts 100 levels below its caller's. Starting
    /// each run from zero reached all ten counters (32 runs of 100 deep); the shared depth stops it
    /// within a few. The refusal is a per-run cap, as the call depth is: it unwinds every move it sits in
    /// (none of the ten counters keeps its move), and it spends no budget, so it is not retried.
    @MainActor func testNestedRunsShareTheExpressionDepth() throws {
        let links = 10
        let terms = ["<dsgn><node text=\"Hop\"/></dsgn>"] + Array(repeating: "<op text=\"+\"/><number text=\"1\"/>", count: 99)
        let sum = AIMPSkinScriptTests.assign("Seen", terms.joined())
        var providers = "", scripts: [String: String] = [:]
        for i in 0..<links {
            providers += "<provider name=\"Cnt\(i)\" class=\"ScriptableOperatorCounter\"><properties><property name=\"Script\" value=\"s\(i)\"/></properties></provider>"
            let hop = i + 1 < links ? AIMPSkinScriptTests.set("Cnt\(i + 1)", "Position", "1") : ""
            scripts["s\(i)"] = """
            <program>
              <procedure><name text="Hop"/><compoundstmt>\(hop)</compoundstmt></procedure>
              <procedure><name text="Execute"/><compoundstmt>\(sum)</compoundstmt></procedure>
            </program>
            """
        }
        let skin = try AIMPSkinScriptTests.skin(scripts: scripts, schema: "<providers>\(providers)</providers>")
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
        let start = AIMPSkinScriptTests.set("Cnt0", "Position", "1")
        let program = try AIMPSkinScript.compile(AIMPTestProject.node(
            "<program><procedure><name text=\"Execute\"/><compoundstmt>\(start)</compoundstmt></procedure></program>"))
        // The refusal reaches the top-level move, which is what stops the run (a tick's job catches it).
        do {
            try engine.run(program)
            XCTFail("the chain should reach the expression depth")
        } catch let spent as AIMPSkinScript.Budget.Spent {
            XCTAssertEqual(spent.what, "expression depth")
        }
        let reached = (0..<links).filter { engine.state.script["Cnt\($0)"].counter == 1 }.count
        XCTAssertEqual(reached, 0, "the refusal unwinds the moves it sits in, Cnt0's included")
        XCTAssertFalse(engine.budget.isSpent, "a depth refusal spends no budget, so the input is not retried on a later tick")
    }

    /// Writing a preamp scans the queue of asks it replaces, charged as text is: a loop of `Execute`s
    /// and preamp writes spends the text budget once the scans add up (about 3,000 iterations), where
    /// uncharged it ran to the step limit, scanning a queue of up to 5,000 asks each time.
    @MainActor func testReplacingAQueuedAskIsCharged() throws {
        let ask = "<callstmt><dsgn><node text=\"FindObject\"/><expr><string text=\"'acPlayerPlay'\"/></expr><node text=\"Execute\"/></dsgn></callstmt>"
        let body = ask + AIMPSkinScriptTests.set("prvEqualizer", "PreampValue", "0.5")
        let (stop, budget) = try spend(Self.forever(body))
        XCTAssertEqual(stop, "text budget")
        XCTAssertLessThan(budget.steps, AIMPSkinScript.Budget.stepLimit)
    }

    /// A `Set('Template')`'s expansion is built only to its limit: a few bytes of `@Lng:k;` name strings
    /// of any length, so 700 of them naming a 4 KB string expand to 2.8 MB, built then refused.
    func testAnExpansionIsBuiltOnlyToItsLimit() {
        let strings = ["k": String(repeating: "x", count: 4_000)]
        let text = String(repeating: "@Lng:k;", count: 700)
        let capped = AIMPSkinLanguage.expanded(text, strings: strings, limit: AIMPSkinTemplate.textLimit)
        XCTAssertGreaterThan(capped.utf8.count, AIMPSkinTemplate.textLimit, "refused by its caller")
        XCTAssertLessThan(capped.utf8.count, 2 * 4_000 + 1, "two strings' worth, not 700")
        XCTAssertEqual(AIMPSkinLanguage.expanded("@Lng:k;", strings: strings, limit: AIMPSkinTemplate.textLimit).utf8.count, 4_000)
    }

    /// One substitution past the limit is cut before it is joined: a 1 MiB string named once is refused
    /// as over the limit without being built whole.
    func testAnOversizedSubstitutionIsCutBeforeItIsJoined() {
        let strings = ["k": String(repeating: "x", count: 1 << 20)]
        let expanded = AIMPSkinLanguage.expanded("@Lng:k;", strings: strings, limit: AIMPSkinTemplate.textLimit)
        XCTAssertGreaterThan(expanded.utf8.count, AIMPSkinTemplate.textLimit, "refused by its caller")
        XCTAssertLessThanOrEqual(expanded.utf8.count, 2 * AIMPSkinTemplate.textLimit + 2, "cut at the limit, not 1 MiB")
    }

    /// A whitespace run past the limit is cut too, and content after it still refuses the expansion; a run
    /// only trailing is trimmed, as before.
    func testAnOversizedWhitespaceRunIsCutBeforeItIsJoined() {
        let strings = ["k": String(repeating: " ", count: 1 << 20)]
        let before = AIMPSkinLanguage.expanded("x@Lng:k;y", strings: strings, limit: AIMPSkinTemplate.textLimit)
        XCTAssertGreaterThan(before.utf8.count, AIMPSkinTemplate.textLimit, "content after the run is over the limit")
        XCTAssertLessThanOrEqual(before.utf8.count, 2 * AIMPSkinTemplate.textLimit + 2, "the run is cut, not built")
        XCTAssertEqual(AIMPSkinLanguage.expanded("x@Lng:k;", strings: strings, limit: AIMPSkinTemplate.textLimit), "x")
    }

    /// The limit counts the expansion as it is kept, trailing whitespace trimmed: `X` and 4,096 spaces
    /// is accepted as `X`, as the caller's `Set('Template')` always had it.
    func testAnExpansionOverTheLimitOnlyInTrailingWhitespaceIsAccepted() {
        let strings = ["k": "X" + String(repeating: " ", count: AIMPSkinTemplate.textLimit)]
        let expanded = AIMPSkinLanguage.expanded("@Lng:k;", strings: strings, limit: AIMPSkinTemplate.textLimit)
        XCTAssertEqual(expanded, "X")
    }

    /// A host call's text in and out is charged as a built-in's is: a loop of `ConfigGet`s each
    /// handing back 4,000 bytes spends the text budget long before its steps.
    @MainActor func testHostCallTextIsCharged() throws {
        let long = String(repeating: "x", count: 4_000)
        let call = "<dsgn><node text=\"ConfigGet\"/><expr><string text=\"'k'\"/></expr><expr><string text=\"'\(long)'\"/></expr></dsgn>"
        let (stop, budget) = try spend(Self.forever(AIMPSkinScriptTests.assign("Where", call)))
        XCTAssertEqual(stop, "text budget")
        XCTAssertLessThan(budget.steps, 2_000)
    }
}
