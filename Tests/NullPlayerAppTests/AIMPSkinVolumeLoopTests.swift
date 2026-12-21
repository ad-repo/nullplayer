import XCTest
@testable import NullPlayer

/// K-2's two volume sliders (`VolLeft`, `VolRight`) are a loop through the player: `SetSettings`
/// turns them into the volume and balance, `SetSlider` turns those back into the sliders, each
/// holding the other off for 10 ms (`UpdatingSlider`, `UpdatingSettings`).
///
/// The skin's maths must settle over the app's `Float` volume and balance, on either timing: inline,
/// with the player taking each change at once or a frame late; and in the background, as the app
/// runs it, where each tick is asked while the last may still be out. A request must read the player
/// as it goes out, or a volume from before the last change feeds back and the pair flips every frame.
final class AIMPSkinVolumeLoopTests: XCTestCase {
    /// A set reads back as the host stores it: the balance scaled to −1…1 in a `Float` before it
    /// is halved back, so the player's next snapshot agrees with what the script saw at once.
    func testReadBackMatchesWhatTheHostStores() {
        var player = AIMPSkinPlayerSnapshot()
        player.readBack(.set(.balance, 0.7))
        XCTAssertEqual(player.balance, (Double(Float(0.7 * 2 - 1)) + 1) / 2, accuracy: 1e-12)
        player.readBack(.set(.volume, 0.3))
        XCTAssertEqual(player.volume, Double(Float(0.3)), accuracy: 1e-12)
    }

    /// A volume set ends the mute the batch started with, as the host clears its held mute on any
    /// volume set: a later script must not see the new volume with the mute still on.
    func testAVolumeSetEndsAHeldMuteInTheSnapshot() {
        var player = AIMPSkinPlayerSnapshot()
        player.muted = true
        player.readBack(.set(.volume, 0.8))
        XCTAssertFalse(player.muted)
    }

    /// How the test runs the scripts: inline, with the player taking each command at once or a frame
    /// late (`lag`), or on the background timing the app uses.
    private enum Timing {
        case inline(lag: Bool)
        case background
    }

    @MainActor func testK2VolumePairSettles() throws {
        let skin = try AIMPCorpusSkin.load("K-2.acs5")
        // (left, right, the right slider's position a frame before: a drag's last step)
        let pairs: [(Int, Int, Int?)] = [(7, 7, nil), (20, 42, 41), (20, 44, 43), (10, 44, 43), (50, 70, 69), (100, 7, 8), (0, 50, 49)]
        for (left, right, dragFrom) in pairs {
            for lag in [false, true] {
                let seen = Self.settle(skin, left: left, right: right, dragFrom: dragFrom, timing: .inline(lag: lag))
                XCTAssertEqual(seen.count, 1, "\(left)/\(right) lag \(lag) moves: \(seen.prefix(6))")
            }
            let seen = Self.settle(skin, left: left, right: right, dragFrom: dragFrom, timing: .background)
            XCTAssertEqual(seen.count, 1, "\(left)/\(right) in the background moves: \(seen.prefix(6))")
        }
    }

    /// The sliders, volume and balance in each frame after the first second, runs of one collapsed.
    @MainActor private static func settle(_ skin: AIMPSkin, left: Int, right: Int, dragFrom: Int?, timing: Timing) -> [String] {
        var player = AIMPSkinPlayerSnapshot()
        player.volume = 0.5
        player.balance = 0.5
        let runtime = AIMPSkinRuntime(skin: skin, player: player)
        // As `AIMPSkinAudioEngineHost` stores them: Floats, the balance as −1…1.
        func apply(_ command: AIMPSkinCommand) {
            if case .set(.volume, let v) = command { player.volume = Double(Float(min(1, max(0, v)))) }
            if case .set(.balance, let v) = command { player.balance = (Double(max(-1, min(1, Float(v * 2 - 1)))) + 1) / 2 }
        }
        var queued: [AIMPSkinCommand] = []
        switch timing {
        case .inline(let lag):
            runtime.scripts.timing = .inline
            runtime.onAction = { command in if lag { queued.append(command) } else { apply(command) } }
        case .background:
            // The window controller's `refreshHostState` reads the player back as each command lands.
            runtime.scripts.timing = .background
            // Weak: `runtime` owns `onAction`, so a strong capture would be a cycle that outlives the test.
            runtime.onAction = { [weak runtime] command in
                apply(command)
                runtime?.update(player: player)
            }
        }
        runtime.start()
        var clock = 1.0
        func frame() {
            clock += 1.0 / 60
            let due = queued
            queued = []
            due.forEach(apply)
            runtime.update(player: player)
            switch timing {
            case .inline:
                runtime.tick(at: clock)
            case .background:
                // Outcomes land as the main run loop turns, so the next tick is often asked while the
                // last is still out. Turned for 4 ms, a player read as the request was asked no longer
                // flipped the pair, so the test stopped catching it; 8 ms does.
                runtime.tick()
                RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 120))
            }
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
        // The drag reached the player: `SetSettings` sets the volume to the louder slider. Nothing
        // landing would leave the frames unchanged too, and pass for settled.
        XCTAssertEqual(player.volume, Double(Float(Double(max(left, right)) / 100)), accuracy: 1e-6,
                       "\(left)/\(right) \(timing): the drag never reached the player; frames \(seen.prefix(4))")
        runtime.stop()
        return seen
    }
}
