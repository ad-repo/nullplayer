import AVFoundation
import XCTest
@testable import NullPlayer

/// Shuffle by Album plays runs of neighbouring rows with one album name whole and in queue order.
final class AudioEngineShuffleByAlbumTests: XCTestCase {
    /// Rows 0-2 an album, 3 and 4 songs without one, 5-6 and 8-9 two albums of one name, 7 between them.
    private let albums: [String?] = ["A", "A", "A", nil, nil, "Greatest Hits", "Greatest Hits", "B", "Greatest Hits", "Greatest Hits"]
    private let runs: Set<[Int]> = [[0, 1, 2], [3], [4], [5, 6], [7], [8, 9]]

    override func setUp() {
        let saved = UserDefaults.standard.object(forKey: "shuffleByAlbum")
        UserDefaults.standard.set(true, forKey: "shuffleByAlbum")
        addTeardownBlock { UserDefaults.standard.set(saved, forKey: "shuffleByAlbum") }
    }

    func testAlbumsStayWholeAndInOrderWhileTheirOrderIsRandom() {
        var firstAlbums: Set<Int> = []
        let engine = makeEngine()
        for _ in 0..<60 {
            engine.rebuildShufflePlaybackOrder(anchoredAt: nil)
            let order = engine.upcomingIndices
            XCTAssertEqual(Set(split(order)), runs)
            XCTAssertEqual(order.count, albums.count)
            firstAlbums.insert(order[0])
        }
        XCTAssertGreaterThan(firstAlbums.count, 1)
    }

    func testPickingASongPlaysTheRestOfItsAlbumFirst() {
        let engine = makeEngine()
        for _ in 0..<20 {
            engine.debugSelectTrackForShuffleTesting(1)
            XCTAssertEqual(engine.upcomingIndices.first, 2)
            XCTAssertEqual(Set(engine.upcomingIndices), Set(2..<10), "row 0 is behind, as in an unshuffled queue")
            XCTAssertEqual(engine.previousShuffleIndexForManualNavigation(), 0)
        }
    }

    func testRepeatStartsTheNextRoundWithAnotherAlbum() throws {
        let engine = makeEngine()
        engine.repeatEnabled = true
        for _ in 0..<60 {
            engine.debugStartShuffleCycleForTesting(at: 0)
            for _ in 1..<albums.count { _ = engine.debugAdvanceShuffleIndexForPlayback() }
            let last = engine.currentIndex
            let next = try XCTUnwrap(engine.debugAdvanceShuffleIndexForPlayback())
            XCTAssertFalse(engine.shuffleRun(around: last).contains(next))
            XCTAssertEqual(Set(split([next] + engine.upcomingIndices)), runs)
        }
    }

    func testAnAlbumPlayedNowStartsWithItsFirstSong() {
        let engine = makeEngine()
        for _ in 0..<20 {
            XCTAssertEqual(engine.debugStartPreferredShuffleCycleForTesting([5, 6]), 5)
            XCTAssertEqual(engine.upcomingIndices.first, 6)
        }
    }

    func testTurningItOffAndOnRedrawsTheOrderFromTheCurrentSong() {
        let engine = makeEngine()
        engine.debugSelectTrackForShuffleTesting(1)

        engine.shuffleByAlbum = false
        XCTAssertEqual(engine.currentIndex, 1)
        XCTAssertEqual(Set(engine.upcomingIndices), Set(0..<10).subtracting([1]), "a shuffle of songs")

        engine.shuffleByAlbum = true
        XCTAssertEqual(engine.upcomingIndices.first, 2)
    }

    func testAlbumSkipsInAnUnshuffledQueue() {
        let engine = makeEngine()
        engine.shuffleEnabled = false
        func after(_ step: () -> Void, from index: Int) -> Int {
            engine.debugSelectTrackForShuffleTesting(index)
            step()
            return engine.currentIndex
        }
        XCTAssertEqual([0, 1, 2, 3, 5, 7, 9].map { after(engine.nextAlbum, from: $0) }, [3, 3, 3, 4, 7, 8, 0])
        XCTAssertEqual([2, 1, 3, 4, 6, 5, 7, 0].map { after(engine.previousAlbum, from: $0) }, [0, 0, 0, 3, 5, 4, 5, 8])
    }

    func testAlbumSkipsFollowTheAlbumShuffleAndKeepItsOrder() {
        let engine = makeEngine()
        engine.debugSelectTrackForShuffleTesting(1)
        let order = [0, 1] + engine.upcomingIndices
        let starts = split(order).map { $0[0] }

        var visited = [0]
        for _ in 1..<starts.count { engine.nextAlbum(); visited.append(engine.currentIndex) }
        XCTAssertEqual(visited, starts, "each album once, in the order already drawn")

        for start in starts.dropLast().reversed() {
            engine.previousAlbum()
            XCTAssertEqual(engine.currentIndex, start)
        }
        engine.nextAlbum()
        XCTAssertEqual(engine.upcomingIndices, Array(order.drop { $0 != starts[1] }.dropFirst()))
    }

    func testNextAlbumFromTheLastAlbumDrawsAnotherRound() {
        let engine = makeEngine()
        for _ in 0..<20 {
            engine.debugSelectTrackForShuffleTesting(1)
            for _ in 1..<runs.count { engine.nextAlbum() }
            let last = engine.shuffleRun(around: engine.currentIndex)
            engine.nextAlbum()
            XCTAssertFalse(last.contains(engine.currentIndex))
            XCTAssertEqual(engine.upcomingIndices.count + 1, albums.count)
        }
    }

    /// A shuffle of songs has no albums to skip.
    func testAlbumSkipsAreNextAndPreviousInAShuffleOfSongs() throws {
        let engine = makeEngine()
        engine.shuffleByAlbum = false
        engine.debugSelectTrackForShuffleTesting(1)
        let next = try XCTUnwrap(engine.upcomingIndices.first)
        engine.nextAlbum()
        XCTAssertEqual(engine.currentIndex, next)
        engine.previousAlbum()
        XCTAssertEqual(engine.currentIndex, 1)
    }

    /// A cue sheet's album is one audio file. Its songs follow each other at their marks; without that,
    /// the first plays on to the end of the file and the second starts over from its mark.
    @MainActor
    func testACueSheetsSongsFollowEachOtherInsideTheFile() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        let silence = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441_000))
        silence.frameLength = 441_000
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: silence)

        let engine = AudioEngine()
        let marks: [TimeInterval] = [0, 0.5, 1]
        engine.setPlaylistTracks(marks.enumerated().map { index, mark in
            Track(url: url, title: "Song \(index)", album: "Cue", cueStartOffset: mark,
                  cueEndOffset: index + 1 < marks.count ? marks[index + 1] : nil, cueSourceURL: url)
        })
        engine.shuffleEnabled = true
        engine.playTrack(at: 0)
        defer { engine.stop() }

        for _ in 0..<60 where engine.currentIndex < 2 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(engine.currentIndex, 2)
        XCTAssertEqual(engine.upcomingIndices, [])
    }

    private func makeEngine() -> AudioEngine {
        let engine = AudioEngine()
        engine.setPlaylistTracks(albums.enumerated().map { index, album in
            Track(url: URL(string: "about:blank")!, title: "Track \(index)", album: album)
        })
        engine.shuffleEnabled = true
        return engine
    }

    /// `order` cut where a row does not follow the one before it, or starts another run.
    private func split(_ order: [Int]) -> [[Int]] {
        let starts = Set(runs.map { $0[0] })
        return order.reduce(into: []) { parts, index in
            if let last = parts.last?.last, last + 1 == index, !starts.contains(index) {
                parts[parts.count - 1].append(index)
            } else {
                parts.append([index])
            }
        }
    }
}
