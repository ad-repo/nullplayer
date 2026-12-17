import XCTest
@testable import NullPlayer

/// Kenwood KX-4520's MONITOR key: its display mode shows peak markers that fall back slowly, and
/// sets how fast its level meters rise.
@MainActor
final class AIMPSkinPeakHoldTests: XCTestCase {
    private func playing(level: Double, at clock: Double) -> AIMPSkinHostState {
        var host = AIMPSkinHostState(player: .probe)
        host.player.playState = .playing
        host.feedback.clock = clock
        host.feedback.levelL = level
        host.feedback.levelR = level
        return host
    }

    /// One window frame at `clock`, as the window runs it.
    private func frame(_ skin: AIMPSkin, _ state: AIMPSkinState, level: Double, at clock: Double) -> AIMPSkinState {
        let engine = AIMPSkinScript.Engine(skin: skin, host: playing(level: level, at: clock), state: state)
        engine.frame()
        return engine.state
    }

    /// The marker rises with the level, holds there a while, then falls back at its own pace, a
    /// frame each 100 ms, so it stands above a level that dropped. Its hold timer is looked up as
    /// `HoldTimeleft_Counter`, declared `HoldTimeLeft_Counter`: AIMP 5.40's `FindObject` finds a name
    /// in any case (Himera 1.1's `'L_Low'`, measured), so the left marker holds as the right one does.
    func testThePeakMarkerHoldsThenFallsBackAboveTheLevel() throws {
        let skin = try AIMPCorpusSkin.load("Kenwood_KX-4520.acs5")
        var state = AIMPSkinState()
        state.script["DisplayMode_Counter"].counter = 1
        var clock = 0.0
        func run(_ frames: Int, level: Double) {
            for _ in 0..<frames {
                clock += 1.0 / 30
                state = frame(skin, state, level: level, at: clock)
            }
        }
        run(3, level: 0.9)
        let peak = try XCTUnwrap(state.animation["PeakHold_L"].frame)
        XCTAssertGreaterThan(peak, 4)
        run(9, level: 0.05)
        XCTAssertEqual(state.animation["PeakHold_L"].frame, peak, "held")
        run(60, level: 0.05)
        let falling = try XCTUnwrap(state.animation["PeakHold_L"].frame)
        XCTAssertLessThan(falling, peak, "falling once the hold is over")
        run(90, level: 0.05)
        XCTAssertLessThan(state.animation["PeakHold_L"].frame ?? 0, falling, "still falling")
    }

    func testMonitorSetsTheMetersRiseSpeed() throws {
        let skin = try AIMPCorpusSkin.load("Kenwood_KX-4520.acs5")
        var state = AIMPSkinState()
        for (position, speed) in [(1, "70"), (0, "20")] {
            let engine = AIMPSkinScript.Engine(skin: skin, host: playing(level: 0.5, at: 1), state: state)
            try engine.movingCounter("DisplayMode_Counter", to: position)
            state = engine.state
            XCTAssertEqual(state.script["Level_L"].properties["ReactionSpeedLevelUp"], speed)
        }
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: playing(level: 0.5, at: 1), state: state))
        guard case .control(let level)? = skin.index.byName["Level_L"] else { return XCTFail("no Level_L") }
        XCTAssertEqual(frame.gauges[level.id]?.up, 20)
    }
}
