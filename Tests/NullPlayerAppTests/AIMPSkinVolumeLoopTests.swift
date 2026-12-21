import XCTest
@testable import NullPlayer

/// K-2's two volume sliders (`VolLeft`, `VolRight`) are a loop through the player: `SetSettings`
/// turns them into the volume and balance, `SetSlider` turns those back into the sliders, each
/// holding the other off for 10 ms (`UpdatingSlider`, `UpdatingSettings`).
///
/// Run inline, it holds that the skin's maths settles over the app's `Float` volume and balance,
/// even with the player taking each change a frame late. Run on the background timing, as the app
/// runs it, each tick is asked while the last may still be out: a request that read the player as
/// it was asked read a volume from before what the last outcome set, and the pair flipped between
/// two settings every frame after a drag (row 186). It goes out with the player as it stands now.
final class AIMPSkinVolumeLoopTests: XCTestCase {
    @MainActor func testK2VolumePairSettles() throws {
        let skin = try AIMPCorpusSkin.load("K-2.acs5")
        // (left, right, the right slider's position a frame before: a drag's last step)
        let pairs: [(Int, Int, Int?)] = [(7, 7, nil), (20, 42, 41), (20, 44, 43), (10, 44, 43), (50, 70, 69), (100, 7, 8), (0, 50, 49)]
        for (left, right, dragFrom) in pairs {
            for lag in [false, true] {
                let seen = Self.settle(skin, left: left, right: right, dragFrom: dragFrom, lag: lag, timing: .inline)
                XCTAssertEqual(seen.count, 1, "\(left)/\(right) lag \(lag) moves: \(seen.prefix(6))")
            }
            let seen = Self.settle(skin, left: left, right: right, dragFrom: dragFrom, lag: false, timing: .background)
            XCTAssertEqual(seen.count, 1, "\(left)/\(right) in the background moves: \(seen.prefix(6))")
        }
    }

    /// The sliders, volume and balance in each frame after the first second, runs of one collapsed.
    @MainActor private static func settle(_ skin: AIMPSkin, left: Int, right: Int, dragFrom: Int?, lag: Bool,
                                          timing: AIMPSkinScriptScheduler.Timing) -> [String] {
        var player = AIMPSkinPlayerSnapshot()
        player.volume = 0.5
        player.balance = 0.5
        let runtime = AIMPSkinRuntime(skin: skin, player: player)
        runtime.scripts.timing = timing
        let background = timing == .background
        // As `AIMPSkinAudioEngineHost` stores them: Floats, the balance as −1…1. In the background the
        // runtime reads the player back at once, as the window controller's `refreshHostState` does.
        func apply(_ command: AIMPSkinCommand) {
            if case .set(.volume, let v) = command { player.volume = Double(Float(min(1, max(0, v)))) }
            if case .set(.balance, let v) = command { player.balance = (Double(max(-1, min(1, Float(v * 2 - 1)))) + 1) / 2 }
            if background { runtime.update(player: player) }
        }
        var queued: [AIMPSkinCommand] = []
        runtime.onAction = { command in if lag { queued.append(command) } else { apply(command) } }
        runtime.start()
        var clock = 1.0
        func frame() {
            clock += 1.0 / 60
            let due = queued
            queued = []
            due.forEach(apply)
            runtime.update(player: player)
            guard background else { return runtime.tick(at: clock) }
            // On the app's clock, the outcomes landing as the main run loop turns, so a tick is
            // asked while the last may still be out (the skin's 10-ms timers run on that clock). Turned
            // for 4 ms, the stale read no longer flipped the pair: 8 ms fails without row 186's fix.
            runtime.tick()
            RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 120))
        }
        frame()
        runtime.setCounter("VolLeft", to: left)
        if let dragFrom {
            runtime.setCounter("VolRight", to: dragFrom)
            frame()
        }
        runtime.setCounter("VolRight", to: right)
        var seen: [String] = []
        for n in 0..<180 {
            frame()
            guard n >= 60 else { continue }
            let l = AIMPSkinFormat.integer(runtime.flow.value("VolLeft", "Position"))
            let r = AIMPSkinFormat.integer(runtime.flow.value("VolRight", "Position"))
            let now = "\(l)/\(r) v\(String(format: "%.4f", player.volume)) b\(String(format: "%.4f", player.balance))"
            if seen.last != now { seen.append(now) }
        }
        runtime.stop()
        return seen
    }
}
