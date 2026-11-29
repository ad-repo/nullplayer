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
}
