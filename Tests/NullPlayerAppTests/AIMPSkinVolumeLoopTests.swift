import XCTest
@testable import NullPlayer

/// K-2's two volume sliders (`VolLeft`, `VolRight`) are a loop through the player: `SetSettings`
/// turns them into the volume and balance, `SetSlider` turns those back into the sliders, each
/// holding the other off for 10 ms (`UpdatingSlider`, `UpdatingSettings`).
///
/// In the app, released at some positions, the pair flips between two settings every ~43 ms
/// (row 186): a script reads the volume from the job's player snapshot, from before a change
/// still on its way round. Run inline, as here, nothing is on its way round, so this does not
/// reproduce that flip; it holds that the skin's maths settles over the app's `Float` volume and
/// balance, even with the player taking each change a frame late, and is the harness row 186's
/// fix extends to the scheduler's background timing.
final class AIMPSkinVolumeLoopTests: XCTestCase {
    @MainActor func testK2VolumePairSettles() throws {
        let skin = try AIMPCorpusSkin.load("K-2.acs5")
        // (left, right, the right slider's position a frame before: a drag's last step)
        let pairs: [(Int, Int, Int?)] = [(7, 7, nil), (20, 42, 41), (20, 44, 43), (10, 44, 43), (50, 70, 69), (100, 7, 8), (0, 50, 49)]
        for (left, right, dragFrom) in pairs {
            for lag in [false, true] {
                let seen = Self.settle(skin, left: left, right: right, dragFrom: dragFrom, lag: lag)
                XCTAssertEqual(seen.count, 1, "\(left)/\(right) lag \(lag) moves: \(seen.prefix(6))")
            }
        }
    }

    /// The sliders, volume and balance in each frame after the first second, runs of one collapsed.
    @MainActor private static func settle(_ skin: AIMPSkin, left: Int, right: Int, dragFrom: Int?, lag: Bool) -> [String] {
        var player = AIMPSkinPlayerSnapshot()
        player.volume = 0.5
        player.balance = 0.5
        let runtime = AIMPSkinRuntime(skin: skin, player: player)
        runtime.scripts.timing = .inline
        // As `AIMPSkinAudioEngineHost` stores them: Floats, the balance as −1…1.
        func apply(_ command: AIMPSkinCommand) {
            if case .set(.volume, let v) = command { player.volume = Double(Float(min(1, max(0, v)))) }
            if case .set(.balance, let v) = command { player.balance = (Double(max(-1, min(1, Float(v * 2 - 1)))) + 1) / 2 }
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
            runtime.tick(at: clock)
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
