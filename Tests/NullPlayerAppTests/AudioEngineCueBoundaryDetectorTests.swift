import XCTest
@testable import NullPlayer

final class AudioEngineCueBoundaryDetectorTests: XCTestCase {

    // MARK: - shouldAdvanceCueTrackAtBoundary Pure Logic Tests

    func testShouldAdvanceCueTrackAtBoundaryCrossesBoundaryWithSameFile() {
        // Create tracks from the same cue (same backing file)
        let cueURL = URL(fileURLWithPath: "/tmp/album.cue")
        let backingURL = URL(fileURLWithPath: "/tmp/backing.flac")

        let track1 = Track(
            url: backingURL,
            title: "Track 1",
            cueStartOffset: 0.0,
            cueEndOffset: 120.0,
            cueSourceURL: cueURL
        )

        let track2 = Track(
            url: backingURL,
            title: "Track 2",
            cueStartOffset: 120.0,
            cueEndOffset: 240.0,
            cueSourceURL: cueURL
        )

        let playlist = [track1, track2]
        let currentIndex = 0

        // At the boundary
        let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: currentIndex,
            currentTime: 120.0,  // Reached cue end
            currentTrack: track1,
            playlist: playlist
        )

        XCTAssertEqual(nextIndex, 1)
    }

    func testShouldAdvanceCueTrackAtBoundaryBeforeBoundaryReturnsNil() {
        let cueURL = URL(fileURLWithPath: "/tmp/album.cue")
        let backingURL = URL(fileURLWithPath: "/tmp/backing.flac")

        let track1 = Track(
            url: backingURL,
            title: "Track 1",
            cueStartOffset: 0.0,
            cueEndOffset: 120.0,
            cueSourceURL: cueURL
        )

        let track2 = Track(
            url: backingURL,
            title: "Track 2",
            cueStartOffset: 120.0,
            cueEndOffset: 240.0,
            cueSourceURL: cueURL
        )

        let playlist = [track1, track2]

        // Before the boundary
        let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 0,
            currentTime: 119.9,
            currentTrack: track1,
            playlist: playlist
        )

        XCTAssertNil(nextIndex)
    }

    func testShouldAdvanceCueTrackAtBoundaryLastEntryReturnsNil() {
        let cueURL = URL(fileURLWithPath: "/tmp/album.cue")
        let backingURL = URL(fileURLWithPath: "/tmp/backing.flac")

        let track1 = Track(
            url: backingURL,
            title: "Track 1",
            cueStartOffset: 0.0,
            cueEndOffset: 120.0,
            cueSourceURL: cueURL
        )

        let track2 = Track(
            url: backingURL,
            title: "Track 2 (Last)",
            cueStartOffset: 120.0,
            cueEndOffset: nil,  // Last track has no end offset
            cueSourceURL: cueURL
        )

        let playlist = [track1, track2]

        // At track2's boundary (which is at EOF), currentIndex+1 is out of range
        let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 1,  // Already on last track
            currentTime: 240.0,
            currentTrack: track2,
            playlist: playlist
        )

        XCTAssertNil(nextIndex)  // No next entry
    }

    func testShouldAdvanceCueTrackAtBoundaryCurrentIndexOutOfRangeReturnsNil() {
        let cueURL = URL(fileURLWithPath: "/tmp/album.cue")
        let backingURL = URL(fileURLWithPath: "/tmp/backing.flac")

        let track1 = Track(
            url: backingURL,
            title: "Track 1",
            cueStartOffset: 0.0,
            cueEndOffset: 120.0,
            cueSourceURL: cueURL
        )

        let playlist = [track1]

        // currentIndex+1 >= playlist.count
        let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 0,
            currentTime: 120.0,
            currentTrack: track1,
            playlist: playlist
        )

        XCTAssertNil(nextIndex)  // No room for next
    }

    func testShouldAdvanceCueTrackAtBoundaryNoCueEndOffsetReturnsNil() {
        // Track without cue end offset (not a cue track, or last in cue)
        let normalTrack = Track(url: URL(fileURLWithPath: "/tmp/file.flac"), title: "Normal Track")

        let track2 = Track(
            url: URL(fileURLWithPath: "/tmp/file.flac"),
            title: "Track 2",
            cueSourceURL: nil
        )

        let playlist = [normalTrack, track2]

        let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 0,
            currentTime: 120.0,
            currentTrack: normalTrack,
            playlist: playlist
        )

        XCTAssertNil(nextIndex)  // Current track has no cue end offset
    }

    func testShouldAdvanceCueTrackAtBoundaryDifferentBackingFilesReturnsNil() {
        // Two cue tracks from different backing files
        let cueURL1 = URL(fileURLWithPath: "/tmp/album1.cue")
        let cueURL2 = URL(fileURLWithPath: "/tmp/album2.cue")
        let backingURL1 = URL(fileURLWithPath: "/tmp/backing1.flac")
        let backingURL2 = URL(fileURLWithPath: "/tmp/backing2.flac")

        let track1 = Track(
            url: backingURL1,
            title: "Album1 Track 1",
            cueStartOffset: 0.0,
            cueEndOffset: 120.0,
            cueSourceURL: cueURL1
        )

        let track2 = Track(
            url: backingURL2,
            title: "Album2 Track 1",
            cueStartOffset: 0.0,
            cueEndOffset: 120.0,
            cueSourceURL: cueURL2  // Different source
        )

        let playlist = [track1, track2]

        let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 0,
            currentTime: 120.0,
            currentTrack: track1,
            playlist: playlist
        )

        XCTAssertNil(nextIndex)  // Next track is from a different cue
    }

    /// Rows of one sheet that were moved or removed: the file runs on into another song than the next row's.
    func testShouldAdvanceCueTrackAtBoundaryNextRowStartsElsewhereReturnsNil() {
        let cueURL = URL(fileURLWithPath: "/tmp/album.cue")
        let songs = [(0.0, 120.0), (120.0, 240.0), (240.0, 360.0)].map { start, end in
            Track(url: URL(fileURLWithPath: "/tmp/backing.flac"), title: "\(start)",
                  cueStartOffset: start, cueEndOffset: end, cueSourceURL: cueURL)
        }
        func next(_ rows: [Int], from index: Int) -> Int? {
            AudioEngine.shouldAdvanceCueTrackAtBoundary(
                currentIndex: index, currentTime: 120, currentTrack: songs[rows[index]], playlist: rows.map { songs[$0] })
        }
        XCTAssertEqual((0..<2).map { next([0, 2, 1], from: $0) }, [nil, nil], "moved")
        XCTAssertNil(next([0, 2], from: 0), "removed")
        XCTAssertNil(next([0, 0], from: 0), "twice in the queue")
        XCTAssertEqual(next([2, 0, 1], from: 1), 2, "still neighbours after a move")
    }

    /// One sheet opened twice, by itself (its FILE line names the file) and through an audio file beside it:
    /// the rows share the sheet and its offsets, not the file.
    func testShouldAdvanceCueTrackAtBoundarySameSheetOtherFileReturnsNil() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CueBoundary-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let sheet = folder.appendingPathComponent("album.cue")
        try """
        FILE "album.wav" WAVE
          TRACK 01 AUDIO
            INDEX 01 00:00:00
          TRACK 02 AUDIO
            INDEX 01 02:00:00
        """.write(to: sheet, atomically: true, encoding: .utf8)
        let wav = try XCTUnwrap(AudioEngine.tracksForCueOrSibling(url: sheet))
        let flac = try XCTUnwrap(AudioEngine.tracksForCueOrSibling(url: folder.appendingPathComponent("album.flac")))
        XCTAssertEqual(wav[0].cueSourceURL, flac[1].cueSourceURL)

        func next(_ playlist: [Track]) -> Int? {
            AudioEngine.shouldAdvanceCueTrackAtBoundary(
                currentIndex: 0, currentTime: 120, currentTrack: playlist[0], playlist: playlist)
        }
        XCTAssertNil(next([wav[0], flac[1]]))
        XCTAssertNil(next([flac[0], wav[1]]))
        XCTAssertEqual(next(wav), 1)
        XCTAssertEqual(next(flac), 1)
    }

    func testShouldAdvanceCueTrackAtBoundaryWithoutCueSourceReturnsNil() {
        // Current track is not a cue track (cueSourceURL is nil)
        let track1 = Track(
            url: URL(fileURLWithPath: "/tmp/file.flac"),
            title: "Normal Track",
            cueStartOffset: nil,
            cueEndOffset: nil,
            cueSourceURL: nil  // Not a cue track
        )

        let track2 = Track(
            url: URL(fileURLWithPath: "/tmp/file.flac"),
            title: "Track 2"
        )

        let playlist = [track1, track2]

        let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 0,
            currentTime: 100.0,
            currentTrack: track1,
            playlist: playlist
        )

        XCTAssertNil(nextIndex)  // Current track has no cueSourceURL
    }

    func testShouldAdvanceCueTrackAtBoundaryMultipleBoundaries() {
        // Verify behavior across multiple tracks in a cue
        let cueURL = URL(fileURLWithPath: "/tmp/album.cue")
        let backingURL = URL(fileURLWithPath: "/tmp/backing.flac")

        let track1 = Track(
            url: backingURL,
            title: "Track 1",
            cueStartOffset: 0.0,
            cueEndOffset: 120.0,
            cueSourceURL: cueURL
        )

        let track2 = Track(
            url: backingURL,
            title: "Track 2",
            cueStartOffset: 120.0,
            cueEndOffset: 240.0,
            cueSourceURL: cueURL
        )

        let track3 = Track(
            url: backingURL,
            title: "Track 3",
            cueStartOffset: 240.0,
            cueEndOffset: 360.0,
            cueSourceURL: cueURL
        )

        let playlist = [track1, track2, track3]

        // Cross first boundary
        var nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 0,
            currentTime: 120.0,
            currentTrack: track1,
            playlist: playlist
        )
        XCTAssertEqual(nextIndex, 1)

        // Cross second boundary. currentTime is track-relative (reset to 0 at each advance),
        // and track 2 is 120s long (cueEnd 240 − cueStart 120), so it crosses at 120s — NOT
        // at the absolute cueEnd of 240s.
        nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 1,
            currentTime: 120.0,
            currentTrack: track2,
            playlist: playlist
        )
        XCTAssertEqual(nextIndex, 2)

        // Last track, no third boundary (no next entry, so returns nil regardless of time)
        nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 2,
            currentTime: 120.0,
            currentTrack: track3,
            playlist: playlist
        )
        XCTAssertNil(nextIndex)
    }

    func testShouldAdvanceCueTrackAtBoundaryBoundaryExactMatch() {
        // Test at exact boundary
        let cueURL = URL(fileURLWithPath: "/tmp/album.cue")
        let backingURL = URL(fileURLWithPath: "/tmp/backing.flac")

        let track1 = Track(
            url: backingURL,
            title: "Track 1",
            cueStartOffset: 0.0,
            cueEndOffset: 123.456,
            cueSourceURL: cueURL
        )

        let track2 = Track(
            url: backingURL,
            title: "Track 2",
            cueStartOffset: 123.456,
            cueEndOffset: 240.0,
            cueSourceURL: cueURL
        )

        let playlist = [track1, track2]

        // Exact boundary crossing
        let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 0,
            currentTime: 123.456,
            currentTrack: track1,
            playlist: playlist
        )

        XCTAssertEqual(nextIndex, 1)
    }

    func testShouldAdvanceCueTrackAtBoundaryBoundarySlightlyAfter() {
        // Test just after boundary
        let cueURL = URL(fileURLWithPath: "/tmp/album.cue")
        let backingURL = URL(fileURLWithPath: "/tmp/backing.flac")

        let track1 = Track(
            url: backingURL,
            title: "Track 1",
            cueStartOffset: 0.0,
            cueEndOffset: 120.0,
            cueSourceURL: cueURL
        )

        let track2 = Track(
            url: backingURL,
            title: "Track 2",
            cueStartOffset: 120.0,
            cueEndOffset: 240.0,
            cueSourceURL: cueURL
        )

        let playlist = [track1, track2]

        // Just after boundary
        let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 0,
            currentTime: 120.001,
            currentTrack: track1,
            playlist: playlist
        )

        XCTAssertEqual(nextIndex, 1)
    }

    func testShouldAdvanceCueTrackAtBoundaryCurrentTrackNil() {
        // Edge case: currentTrack is nil
        let track2 = Track(
            url: URL(fileURLWithPath: "/tmp/backing.flac"),
            title: "Track 2"
        )

        let playlist = [track2]

        let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: 0,
            currentTime: 120.0,
            currentTrack: nil,
            playlist: playlist
        )

        XCTAssertNil(nextIndex)  // currentTrack is nil, guard fails
    }
}
