import AppKit
import XCTest
@testable import NullPlayer

/// `AIMPSkinAudioEngineHost`: what the skin reads of the player, and where its actions go.
@MainActor
final class AIMPSkinAudioEngineHostTests: XCTestCase {
    /// Two snapshots of an unchanged player are equal, so the runtime skips the second
    /// (`AIMPSkinRuntime.update(player:)`): the date for `%DC` is the day, not the instant, which
    /// made every snapshot new and ran a frame for each.
    func testAnUnchangedPlayerSnapshotsEqual() {
        _ = NSApplication.shared
        let host = AIMPSkinAudioEngineHost(engine: AudioEngine()) {}
        defer { host.stop() }
        // The clock moves each second: taken within one second, nothing else moved.
        var equal = false
        for _ in 0..<3 where !equal {
            let first = host.snapshot(), second = host.snapshot()
            equal = first.timeOfDay != second.timeOfDay || first == second
            if first.timeOfDay == second.timeOfDay { XCTAssertEqual(first, second) }
        }
        XCTAssertNotNil(host.snapshot().today, "the day is still there for %DC")
    }

    /// While a video plays, the skin's transport keys act on it, as NullPlayer's own windows' do;
    /// nothing else is the video's.
    func testTheTransportKeysAreTheVideosWhileOnePlays() {
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerPlay), .play)
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerPlayPause), .pause)
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerPause), .pause)
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerStop), .stop)
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerPrevTrack), .previous)
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerNextTrack), .next)
        XCTAssertNil(AIMPSkinAudioEngineHost.videoTransport(.playerVolumeUp))
        XCTAssertNil(AIMPSkinAudioEngineHost.videoTransport(.playerSeekForward))
    }

    /// The skin's EQ key switches the equalizer as NullPlayer's EQ window's ON key does
    /// (`AudioEngine.switchEQ(on:)`), so that window hears it; switched from that window (or a menu),
    /// the skin hears it at once, stopped or not.
    func testTheEqualizerKeyAndTheEQWindowSwitchTheSameWay() {
        _ = NSApplication.shared
        let engine = AudioEngine()
        engine.setEQEnabled(false)
        var refreshed = 0
        let host = AIMPSkinAudioEngineHost(engine: engine) { refreshed += 1 }
        defer { host.stop() }

        let announced = expectation(forNotification: .equalizerSwitched, object: engine)
        host.perform(.action(.equalizerSwitch), window: nil)
        wait(for: [announced], timeout: 2)
        XCTAssertTrue(engine.isEQEnabled())
        XCTAssertTrue(host.snapshot().eqEnabled, "the key's State reads it")

        let before = refreshed
        engine.switchEQ(on: false)
        let heard = expectation(description: "the skin refreshes")
        DispatchQueue.main.async { heard.fulfill() }
        wait(for: [heard], timeout: 2)
        XCTAssertGreaterThan(refreshed, before, "switched elsewhere, the skin refreshes")
        XCTAssertFalse(host.snapshot().eqEnabled)

        // Another engine's switch is not this skin's.
        let other = AudioEngine()
        let settled = refreshed
        other.switchEQ(on: true)
        let after = expectation(description: "a turn later")
        DispatchQueue.main.async { after.fulfill() }
        wait(for: [after], timeout: 2)
        XCTAssertEqual(refreshed, settled)
    }
}
