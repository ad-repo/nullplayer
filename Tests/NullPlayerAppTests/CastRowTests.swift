import AVFoundation
import XCTest
@testable import NullPlayer

/// Which row a cast plays (#1249): one the device cannot play is passed over, and a cue song is cut to
/// its own stretch of the sheet's file.
final class CastRowTests: XCTestCase {
    private var directory: URL!
    private let sonos = CastDevice(id: "s", name: "Room", type: .sonos, address: "127.0.0.1", port: 1400)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("CastRowTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func track(_ name: String, exists: Bool = true, type: MediaType = .audio) throws -> Track {
        let url = directory.appendingPathComponent(name)
        if exists { try Data([0]).write(to: url) }
        return Track(url: url, title: name, mediaType: type)
    }

    func testRefusals() async throws {
        let plays = await CastManager.refusal(of: try track("a.mp3"), by: sonos)
        XCTAssertNil(plays)
        for refused in [try track("gone.mp3", exists: false), try track("b.ogv", type: .video), try track("c.ape")] {
            let refusal = await CastManager.refusal(of: refused, by: sonos)
            XCTAssertNotNil(refusal, refused.title)
        }
    }

    /// The first row that plays is cast; when none does, the error is about the row asked for.
    @MainActor
    func testPlayableRowPassesOverAndGivesUp() async throws {
        var rest = [try track("gone2.mp3", exists: false), try track("good.mp3")]
        let first = try track("gone1.mp3", exists: false)
        let row = try await CastManager.shared.playableRow(from: first, on: sonos, isCurrent: { true }) { _, _ in rest.removeFirst() }
        XCTAssertEqual(row?.title, "good.mp3")

        do {
            _ = try await CastManager.shared.playableRow(from: first, on: sonos, isCurrent: { true }) { _, _ in nil }
            XCTFail("nothing was playable")
        } catch CastError.nothingPlayable(let reason) {
            XCTAssertTrue(reason.contains("gone1.mp3"), reason)
        }
        let superseded = try await CastManager.shared.playableRow(from: first, on: sonos, isCurrent: { false }) { _, _ in
            XCTFail("a superseded request moved the queue"); return nil
        }
        XCTAssertNil(superseded)
    }

    func testStepsPastARefusedRow() throws {
        let engine = AudioEngine()
        engine.setPlaylistTracks(try ["a.mp3", "b.mp3", "c.mp3"].map { try track($0) })

        // Next and Previous go round the ends, and stop at the row they left.
        engine.moveQueue(to: 2, forward: true)
        XCTAssertEqual(engine.rowAfterRefused(.step(forward: true, from: 1))?.title, "a.mp3")
        XCTAssertNil(engine.rowAfterRefused(.step(forward: true, from: 1)))
        XCTAssertEqual(engine.rowAfterRefused(.step(forward: false, from: 1))?.title, "c.mp3")
        // Playback advancing by itself ends with the queue.
        XCTAssertNil(engine.rowAfterRefused(.advance))
        engine.moveQueue(to: 0, forward: true)
        XCTAssertEqual(engine.rowAfterRefused(.advance)?.title, "b.mp3")
    }

    /// A refused run moves the queue on once per row, and gives up after the last one.
    @MainActor
    func testPassingOverRowsGivesUpAfterTheQueue() throws {
        let engine = AudioEngine()
        engine.setPlaylistTracks(try ["a.mp3", "b.mp3"].map { try track($0) })
        engine.moveQueue(to: 0, forward: true)
        let next = engine.passingOverRows(.advance)
        let refusal = CastError.playbackFailed("test")
        XCTAssertEqual(next(engine.playlist[0], refusal)?.title, "b.mp3")
        XCTAssertNil(next(engine.playlist[1], refusal))
    }

    /// A cast that comes to nothing leaves the queue on the row it was on, whether no row could be played
    /// (a first cast) or the cast failed (here, for want of a session).
    @MainActor
    func testFailedCastPutsTheQueueBack() async throws {
        let engine = AudioEngine()
        engine.setPlaylistTracks(try ["a.ape", "b.ape", "c.mp3", "d.ape"].map { try track($0) })
        engine.currentIndex = 0
        let first = try await engine.playableCurrentRow(engine.playlist[0], on: sonos)
        XCTAssertEqual(first.title, "c.mp3")
        XCTAssertEqual(engine.currentIndex, 2)

        engine.setPlaylistTracks(try ["a.ape", "b.ape"].map { try track($0) })
        engine.restoreQueuePosition(.init(index: 0, track: engine.playlist[0], shuffle: engine.captureShufflePlaybackState()))
        do {
            _ = try await engine.playableCurrentRow(engine.playlist[0], on: sonos)
            XCTFail("nothing was playable")
        } catch CastError.nothingPlayable {}
        XCTAssertEqual(engine.currentIndex, 0)
        XCTAssertEqual(engine.currentTrack?.title, "a.ape")

        let previous = engine.queuePosition
        engine.moveQueue(to: 1, forward: true)
        engine.castRequestedRow("test", previous: previous)
        for _ in 0..<100 where engine.currentIndex != 0 { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(engine.currentIndex, 0)
        XCTAssertEqual(engine.currentTrack?.title, "a.ape")
    }

    /// Three seconds, each its own level: every song's cut holds its own second and nothing else.
    func testCueSongIsCutToItsOwnStretch() async throws {
        let wav = directory.appendingPathComponent("album.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 3 * 44_100))
        buffer.frameLength = 3 * 44_100
        for frame in 0..<(3 * 44_100) {
            for channel in 0..<2 { buffer.floatChannelData![channel][frame] = 0.2 * Float(1 + frame / 44_100) }
        }
        do {
            let file = try AVAudioFile(forWriting: wav, settings: format.settings)
            try file.write(from: buffer)
        }

        for (index, end) in [1.0, 2.0, nil].enumerated() {
            let song = Track(url: wav, title: "Song", cueStartOffset: Double(index), cueEndOffset: end, cueSourceURL: wav)
            let made = try await CueCast.shared.cut(song)
            let cut = try XCTUnwrap(made)
            XCTAssertEqual(cut.duration, 1, accuracy: 0.001)
            let file = try AVAudioFile(forReading: cut.file)
            let read = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 44_100))
            try file.read(into: read)
            for frame in [0, 22_050, 44_099] {
                XCTAssertEqual(read.floatChannelData![0][frame], 0.2 * Float(index + 1), accuracy: 0.001)
            }
        }
        let plain = try await CueCast.shared.cut(Track(url: wav, title: "Whole file"))
        XCTAssertNil(plain)
        await CueCast.shared.removeAll()
    }

    /// The sheet's last song has no end mark; its length is the file's from its start.
    func testLastCueSongIsNotAsLongAsTheFile() {
        let song = Track(url: directory.appendingPathComponent("album.wav"), title: "Last", cueStartOffset: 24, cueSourceURL: directory)
        XCTAssertEqual(song.filling(Track.Format(duration: 32)).duration, 8)
    }
}
