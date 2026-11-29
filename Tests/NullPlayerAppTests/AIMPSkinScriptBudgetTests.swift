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
}
