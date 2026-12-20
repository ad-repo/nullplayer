import Foundation
import XCTest
@testable import NullPlayer

/// `CurrentValue` in a link's `Expression`: the target's own value, as AIMP 5.40 reads it (row 130).
final class AIMPSkinCurrentValueTests: XCTestCase {
    private func link(_ expression: String) -> AIMPSkinLink {
        AIMPSkinLink(source: "Src", pin: "Position", target: "Position", expression: expression, names: .init())
    }

    /// The expression takes the target's value from `current`; without one it reads nothing, and
    /// the link passes its source's value on unshaped (the defect row 130 recorded).
    func testCurrentValueIsTheTargetsOwnValue() {
        XCTAssertEqual(link("currentvalue+1").shaped(0, current: 30), 31)
        XCTAssertEqual(link("CurrentValue + 1").shaped(0, current: 30), 31, "names ignore case")
        XCTAssertEqual(link("currentvalue+value").shaped(4, current: 10), 14)
        XCTAssertEqual(link("currentvalue+1").shaped(0), 0, "no target value: the source's value, unshaped")
        XCTAssertEqual(link("If(Value=0,0,CurrentValue)").shaped(0, current: 5), 0)
        XCTAssertEqual(link("If(Value=0,0,CurrentValue)").shaped(1, current: 5), 5, "a hold keeps the target's value")
    }

    /// The flag the dataflow's counter read and the engine's load run both key on.
    func testReadsCurrentValueIsStoredFromTheExpression() {
        XCTAssertTrue(link("currentvalue+1").readsCurrentValue)
        XCTAssertFalse(link("value+1").readsCurrentValue)
        XCTAssertFalse(link("").readsCurrentValue, "no expression reads nothing")
    }

    /// Flo 4K's slip button pushes its slip counter: `Position` ← `SlipBtnCounter.Position` shaped by
    /// `currentvalue+1`. Held at 30 (the slip's end), the push gives 31, not the 0 it pushed before.
    func testFloSlipPushReadsTheCounterItPushes() throws {
        let skin = try AIMPCorpusSkin.load("-Flo-4K.acs5")
        let provider = try XCTUnwrap(skin.index.providers["SlipScriptableCounter"])
        let binding = try XCTUnwrap(provider.bindings["Position"])
        var state = AIMPSkinState()
        state.script["SlipScriptableCounter"].counter = 30
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state)
        XCTAssertEqual(flow.value(of: binding, owner: "SlipScriptableCounter"), 31)
        XCTAssertEqual(flow.value(of: binding), 0, "the link alone, with no counter to read, passes the source's 0")
    }

    /// As the skin loads, a counter whose push reads its own position stands at its default until its
    /// source moves: Flo 4K's slip rests at 0 (a push of CurrentValue + 1 read 1 and slipped the bar out).
    func testSlipCounterStandsAtItsDefaultUntilItsSourceMoves() throws {
        let skin = try AIMPCorpusSkin.load("-Flo-4K.acs5")
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        XCTAssertEqual(flow.value("SlipScriptableCounter", "Position"), 0)
    }

    /// A tape counter's reverse (Pioneer RT-707 and RT-909: `currentvalue+value` on its `Position`)
    /// adds the source to the counter as it stands.
    func testTapeCounterAddsTheSourceToItsOwnPosition() throws {
        let skin = try AIMPCorpusSkin.load("Pioneer_RT-707.acs5")
        let provider = try XCTUnwrap(skin.index.providers["AutomataReverse"])
        let binding = try XCTUnwrap(provider.bindings["Position"])
        var state = AIMPSkinState()
        state.script["AutomataReverse"].counter = 7
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state)
        let source = flow.value(of: binding, owner: nil)
        XCTAssertEqual(flow.value(of: binding, owner: "AutomataReverse"), 7 + source)
    }
}
