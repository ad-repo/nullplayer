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
        for refused in [try track("gone.mp3", exists: false), try track("b.ogv", type: .video), try track("c.ape"),
                        try track("damaged.opus")] {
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

    /// A Play Now's traversal past a refused row stops at its last inserted row: the queue after it is not cast.
    @MainActor
    func testPlayNowPassesOverOnlyItsOwnRows() throws {
        let engine = AudioEngine()
        engine.setPlaylistTracks(try ["a.mp3", "x.mp3", "b.mp3"].map { try track($0) })

        engine.currentIndex = 1
        XCTAssertNil(engine.rowAfterRefused(.within(1..<2)))
        XCTAssertEqual(engine.currentIndex, 1)

        engine.currentIndex = 0
        XCTAssertEqual(engine.rowAfterRefused(.within(0..<2))?.title, "x.mp3")
        XCTAssertEqual(engine.currentIndex, 1)
    }

    /// Under shuffle every row of the Play Now is tried, wherever the order starts, and no other.
    @MainActor
    func testShuffledPlayNowTriesAllItsRows() throws {
        let engine = AudioEngine()
        engine.setPlaylistTracks(try ["a.mp3", "x.mp3", "y.mp3", "z.mp3", "b.mp3"].map { try track($0) })
        let shuffled = engine.shuffleEnabled, byAlbum = engine.shuffleByAlbum
        defer { engine.shuffleEnabled = shuffled; engine.shuffleByAlbum = byAlbum }
        engine.shuffleEnabled = true
        for _ in 0..<20 {
            engine.currentIndex = try XCTUnwrap(engine.startShufflePlaybackCycle(preferredIndices: [1, 2, 3]))
            var tried = [engine.currentIndex]
            while engine.rowAfterRefused(.within(1..<4)) != nil { tried.append(engine.currentIndex) }
            XCTAssertEqual(tried.sorted(), [1, 2, 3])
        }
    }

    /// Repeat with no row selected, as a refused load leaves the queue, starts at the top.
    func testRepeatWithNoRowSelected() throws {
        let engine = AudioEngine()
        engine.setPlaylistTracks(try ["a.mp3", "b.mp3"].map { try track($0) })
        let repeats = engine.repeatEnabled
        defer { engine.repeatEnabled = repeats }
        engine.repeatEnabled = true
        engine.currentIndex = -1
        XCTAssertEqual(engine.castIndexAfterFinish(), 0)
        engine.currentIndex = 1
        XCTAssertEqual(engine.castIndexAfterFinish(), 1)
    }

    /// The CLI's Repeat All: a cast goes back to the top of the queue, and still gives up when every row is refused.
    func testRepeatedCastQueueStartsAgain() throws {
        let engine = AudioEngine()
        engine.setPlaylistTracks(try ["a.mp3", "b.mp3"].map { try track($0) })
        let shuffled = engine.shuffleEnabled, repeats = engine.repeatEnabled
        defer { engine.shuffleEnabled = shuffled; engine.repeatEnabled = repeats }
        engine.shuffleEnabled = false
        engine.repeatEnabled = false
        engine.currentIndex = 1
        XCTAssertNil(engine.castIndexAfterFinish())
        engine.repeatsCastQueue = true
        XCTAssertEqual(engine.castIndexAfterFinish(), 0)

        engine.shuffleEnabled = true
        for _ in 0..<5 { engine.currentIndex = try XCTUnwrap(engine.castIndexAfterFinish()) }

        engine.shuffleEnabled = false
        let refusal = CastError.playbackFailed("refused")
        let next = MainActor.assumeIsolated { engine.passingOverRows(.advance) }
        MainActor.assumeIsolated {
            // The rest of one cycle, then a new one: the queue gives up on the fourth refusal.
            XCTAssertNotNil(next(engine.playlist[0], refusal))
            XCTAssertNotNil(next(engine.playlist[1], refusal))
            XCTAssertNotNil(next(engine.playlist[0], refusal))
            XCTAssertNil(next(engine.playlist[1], refusal))
        }
    }

    /// Repeat All under shuffle: the refusal that ends the cycle restarts the shuffle, and the new order can
    /// put the refused row first again. The playable row is still reached, not given up on at the second refusal.
    @MainActor
    func testRepeatAllShuffleReachesThePlayableRowAfterARestart() throws {
        let engine = AudioEngine()
        engine.setPlaylistTracks(try ["good.mp3", "bad.opus"].map { try track($0) })
        let shuffled = engine.shuffleEnabled, repeats = engine.repeatsCastQueue
        defer { engine.shuffleEnabled = shuffled; engine.repeatsCastQueue = repeats }
        engine.shuffleEnabled = true
        engine.repeatsCastQueue = true
        let refusal = CastError.playbackFailed("test")
        for _ in 0..<30 {
            // The cycle is [good, bad]; good has played and bad is the next row the device refuses.
            engine.currentIndex = try XCTUnwrap(engine.startShufflePlaybackCycle(preferredIndices: [0]))
            var row = try XCTUnwrap(engine.rowAfterRefused(.advance))
            let next = engine.passingOverRows(.advance)
            var landed: Track?
            for _ in 0..<3 {
                guard let found = next(row, refusal) else { break }
                landed = found
                if found.title == "good.mp3" { break }
                row = found
            }
            XCTAssertEqual(landed?.title, "good.mp3")
        }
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

    /// The limit is the queue as it is at each refusal: rows can go while the files are looked for.
    @MainActor
    func testPassingOverRowsGivesUpAfterAQueueThatGotShorter() throws {
        let engine = AudioEngine()
        engine.setPlaylistTracks(try ["a.mp3", "b.mp3", "c.mp3", "d.mp3"].map { try track($0) })
        engine.moveQueue(to: 0, forward: true)
        let next = engine.passingOverRows(.step(forward: true, from: 3))
        let refusal = CastError.playbackFailed("test")
        XCTAssertEqual(next(engine.playlist[0], refusal)?.title, "b.mp3")
        engine.removeTrack(at: 3)
        engine.removeTrack(at: 2)
        // Two rows left: the limit is four refusals, so the traversal goes on to the rows not yet refused.
        XCTAssertNotNil(next(engine.playlist[1], refusal))
        XCTAssertNotNil(next(engine.playlist[0], refusal))
        XCTAssertNil(next(engine.playlist[1], refusal))
    }

    /// The first cast to a Plex player, with no session yet, also looks through all of the next round.
    @MainActor
    func testAFirstCastFindsTheOnlySongOnPlexInTheNextRound() async throws {
        let player = CastDevice(id: "p", name: "Player", type: .plexPlayer, address: "127.0.0.1", port: 32500)
        let song = Track(url: URL(string: "http://192.0.2.2:32400/1.flac")!, title: "song", plexRatingKey: "1", plexServerId: "server1")
        let playlist = [song] + (1...40).map { Track(url: directory.appendingPathComponent("\($0).flac"), title: "\($0)") }
        let engine = AudioEngine()
        engine.setPlaylistTracks(playlist)
        let shuffled = engine.shuffleEnabled, repeats = engine.repeatEnabled
        defer { engine.shuffleEnabled = shuffled; engine.repeatEnabled = repeats }
        engine.shuffleEnabled = true
        engine.repeatEnabled = true
        for _ in 1...10 {
            engine.currentIndex = 1
            engine.adoptShuffleOrder(Array(playlist.indices), at: 1)
            let playable = try await engine.playableCurrentRow(playlist[1], on: player)
            XCTAssertEqual(playable.title, "song")
        }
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

    /// Three seconds, each its own level: the file a cue sheet's songs are cut from.
    private func writeStepWav() throws -> URL {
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
        return wav
    }

    /// Every song's cut holds its own second and nothing else.
    func testCueSongIsCutToItsOwnStretch() async throws {
        let wav = try writeStepWav()

        for (index, end) in [1.0, 2.0, nil].enumerated() {
            let song = Track(url: wav, title: "Song", cueStartOffset: Double(index), cueEndOffset: end, cueSourceURL: wav)
            let made = try await CueCast.shared.cut(song, for: .sonos)
            let cut = try XCTUnwrap(made)
            XCTAssertEqual(cut.duration, 1, accuracy: 0.001)
            let file = try AVAudioFile(forReading: cut.file)
            let read = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 44_100))
            try file.read(into: read)
            for frame in [0, 22_050, 44_099] {
                XCTAssertEqual(read.floatChannelData![0][frame], 0.2 * Float(index + 1), accuracy: 0.001)
            }
        }
        let plain = try await CueCast.shared.cut(Track(url: wav, title: "Whole file"), for: .sonos)
        XCTAssertNil(plain)
        await CueCast.shared.removeAll()
    }

    /// Sonos has no Opus decoder: a local Opus file is cast as a FLAC of the whole of it, and one on a server,
    /// which nothing here converts, is refused.
    func testOpusOnSonos() async throws {
        let opus = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Audio/tone.opus")
        let local = Track(url: opus, title: "Local")
        let refusal = await CastManager.refusal(of: local, by: sonos)
        XCTAssertNil(refusal)
        let made = try await CueCast.shared.cut(local, for: .sonos)
        let cut = try XCTUnwrap(made)
        XCTAssertEqual(cut.file.pathExtension, "flac")
        XCTAssertEqual(cut.duration, 0.537, accuracy: 0.01)
        await CueCast.shared.discard(cut)
        // A Chromecast plays Opus itself.
        let chromecast = try await CueCast.shared.cut(local, for: .chromecast)
        XCTAssertNil(chromecast)

        for (url, type) in [("http://server.test/file.opus", nil), ("http://server.test/stream", "audio/opus"), ("http://server.test/file.ogg", "audio/opus")] {
            let remote = Track(url: try XCTUnwrap(URL(string: url)), title: "Remote", sampleRate: 48_000, contentType: type)
            XCTAssertFalse(CastManager.isSonosCompatible(remote), url)
        }
    }

    /// A cut a receiver refused is discarded and never evicts the cuts it took: the device still plays one.
    func testRefusedCueCutDoesNotEvictTakenCuts() async throws {
        let wav = try writeStepWav()
        await CueCast.shared.removeAll()
        func cut(_ index: Int) async throws -> CueCast.Cut {
            let song = Track(url: wav, title: "Song \(index)", cueStartOffset: Double(index),
                             cueEndOffset: Double(index + 1), cueSourceURL: wav)
            let made = try await CueCast.shared.cut(song, for: .sonos)
            return try XCTUnwrap(made)
        }
        func exists(_ cut: CueCast.Cut) -> Bool { FileManager.default.fileExists(atPath: cut.file.path) }

        let first = try await cut(0)
        await CueCast.shared.accept(first)
        let second = try await cut(1)
        await CueCast.shared.accept(second)
        let refused = try await cut(2)
        await CueCast.shared.discard(refused)
        XCTAssertFalse(exists(refused))
        XCTAssertTrue(exists(first))
        XCTAssertTrue(exists(second))

        // A third taken cut retires the first: only the last two taken are kept.
        let third = try await cut(0)
        await CueCast.shared.accept(third)
        XCTAssertFalse(exists(first))
        XCTAssertTrue(exists(second))
        XCTAssertTrue(exists(third))
        await CueCast.shared.removeAll()
    }

    /// A teardown ends the cuts a receiver took, but not the cut prepared for the load that caused it: a cue
    /// song cast over a video session is cut before the teardown runs.
    func testRemoveAllKeepsAPreparedCut() async throws {
        let wav = try writeStepWav()
        await CueCast.shared.removeAll()
        let takenSong = Track(url: wav, title: "Taken", cueStartOffset: 0, cueEndOffset: 1, cueSourceURL: wav)
        let takenMade = try await CueCast.shared.cut(takenSong, for: .sonos)
        let taken = try XCTUnwrap(takenMade)
        await CueCast.shared.accept(taken)
        let preparedSong = Track(url: wav, title: "Prepared", cueStartOffset: 1, cueEndOffset: 2, cueSourceURL: wav)
        let preparedMade = try await CueCast.shared.cut(preparedSong, for: .sonos)
        let prepared = try XCTUnwrap(preparedMade)

        await CueCast.shared.removeAll()

        XCTAssertFalse(FileManager.default.fileExists(atPath: taken.file.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: prepared.file.path))
        await CueCast.shared.discard(prepared)
    }

    /// The sheet's last song has no end mark; its length is the file's from its start.
    func testLastCueSongIsNotAsLongAsTheFile() {
        let song = Track(url: directory.appendingPathComponent("album.wav"), title: "Last", cueStartOffset: 24, cueSourceURL: directory)
        XCTAssertEqual(song.filling(Track.Format(duration: 32)).duration, 8)
    }
}
