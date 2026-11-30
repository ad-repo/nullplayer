import XCTest
@testable import NullPlayer

/// A Plex stream is queued before its duration is known, and its waveform can be worked out only once
/// it is (`WaveformCacheService`). The AIMP skin window loads a track's waveform once per track id, so
/// it tries again when what the waveform is keyed on changes under the same id (`WaveformSource`):
/// DEFIX Hi-End's waveform seek bar stayed black for a Plex track NullPlayer's own waveform window drew.
final class AIMPSkinWaveformSourceTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("np-aimp-waveform-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func plexTrack() -> Track {
        Track(url: URL(string: "http://server/library/parts/1/file.mp3")!, title: "Circle", artist: "Edie Brickell",
              album: "Shooting Rubberbands at the Stars", plexRatingKey: "42", plexServerId: "srv1")
    }

    func testAPlexTrackGivenItsDurationIsANewWaveformSource() {
        let queued = plexTrack()
        let filled = queued.filling(Track.Format(duration: 193, bitrate: 224, sampleRate: 44_100, channels: 2))
        XCTAssertEqual(queued.id, filled.id)
        XCTAssertNotEqual(WaveformSource(queued), WaveformSource(filled))
        // Nothing the waveform is keyed on changed: no second load.
        XCTAssertEqual(WaveformSource(filled), WaveformSource(filled.filling(Track.Format(duration: 200))))
    }

    func testTheServiceHasAWaveformOnlyOnceTheDurationIsKnown() async {
        let service = WaveformCacheService(cacheDirectoryURL: directory) { url in
            WaveformSnapshot(sourcePath: url.absoluteString, duration: 193, samples: [1, 2, 3], state: .ready, message: nil,
                             cacheKey: nil, allowsSeeking: true, isStreaming: true)
        }
        let queued = plexTrack()
        let early = await service.loadSnapshot(for: queued)
        XCTAssertNotEqual(early.state, .ready)
        let filled = queued.filling(Track.Format(duration: 193, bitrate: 224, sampleRate: 44_100, channels: 2))
        let late = await service.loadSnapshot(for: filled)
        XCTAssertEqual(late.state, .ready)
        XCTAssertFalse(late.samples.isEmpty)
    }
}
