import XCTest
@testable import NullPlayer

final class PlaylistDropTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("PlaylistDropTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testADropOfNothingPlayableIsRefused() throws {
        let text = folder.appendingPathComponent("notes.txt")
        try Data().write(to: text)
        XCTAssertFalse(PlaylistDrop.gather([text]) { _ in XCTFail("nothing to deliver") })
    }

    /// A cue sheet and the audio beside it, dropped together, add the album once; a plain audio file
    /// is one track; anything else is left to the folder search.
    func testACueSheetAndItsAudioNameTheAlbumOnce() throws {
        let audio = folder.appendingPathComponent("album.flac")
        try Data().write(to: audio)
        let cue = folder.appendingPathComponent("album.cue")
        try """
        FILE "album.flac" WAVE
        TRACK 01 AUDIO
            TITLE "One"
            INDEX 01 00:00:00
        TRACK 02 AUDIO
            TITLE "Two"
            INDEX 01 01:00:00
        """.write(to: cue, atomically: true, encoding: .utf8)
        let single = folder.appendingPathComponent("single.mp3")
        try Data().write(to: single)

        let tracks = PlaylistDrop.namedTracks([cue, audio, single, folder.appendingPathComponent("notes.txt")])
        XCTAssertEqual(tracks.map(\.title), ["One", "Two", "single"])
    }

    /// Cue sheets alone are taken, read off the main thread and delivered on it after the drop
    /// returns, and not at all when they name no tracks.
    func testCueSheetsAloneAreDeliveredLaterAndOnlyWithTracks() throws {
        try Data().write(to: folder.appendingPathComponent("album.flac"))
        let cue = folder.appendingPathComponent("album.cue")
        try "FILE \"album.flac\" WAVE\nTRACK 01 AUDIO\n    TITLE \"One\"\n    INDEX 01 00:00:00\n"
            .write(to: cue, atomically: true, encoding: .utf8)
        let empty = folder.appendingPathComponent("empty.cue")
        try "".write(to: empty, atomically: true, encoding: .utf8)
        var delivered: [[Track]] = []
        var emptyDeliveries = 0
        XCTAssertTrue(PlaylistDrop.gather([empty]) { _ in emptyDeliveries += 1 })
        let one = expectation(description: "the sheet's track")
        XCTAssertTrue(PlaylistDrop.gather([cue]) {
            XCTAssertTrue(Thread.isMainThread)
            delivered.append($0)
            one.fulfill()
        })
        XCTAssertTrue(delivered.isEmpty, "nothing is delivered before the drop returns")
        wait(for: [one], timeout: 5)
        // The empty sheet was dropped first, so its read finished first on the serial reading queue and its
        // delivery decision reached the main queue before this one: nothing to wait for.
        XCTAssertEqual(emptyDeliveries, 0, "an empty sheet delivers nothing")
        XCTAssertEqual(delivered.map { $0.map(\.title) }, [["One"]])
    }

    /// Drops of cue sheets alone are delivered in the order they were dropped, so a window that
    /// replaces its queue with each ends on the last drop's tracks.
    func testCueSheetsAloneAreDeliveredInDropOrder() throws {
        try Data().write(to: folder.appendingPathComponent("album.flac"))
        var sheets: [URL] = []
        for index in 0..<8 {
            let cue = folder.appendingPathComponent("album\(index).cue")
            // The first sheets are the longest to read, so out of order they would land last.
            let tracks = (0..<(8 - index) * 50).map { "TRACK \($0 + 1) AUDIO\n    TITLE \"S\(index)\"\n    INDEX 01 00:00:00\n" }
            try ("FILE \"album.flac\" WAVE\n" + tracks.joined()).write(to: cue, atomically: true, encoding: .utf8)
            sheets.append(cue)
        }
        var order: [String] = []
        let all = expectation(description: "every drop")
        all.expectedFulfillmentCount = sheets.count
        for sheet in sheets {
            XCTAssertTrue(PlaylistDrop.gather([sheet]) {
                order.append($0.first?.title ?? "")
                all.fulfill()
            })
        }
        wait(for: [all], timeout: 10)
        XCTAssertEqual(order, (0..<8).map { "S\($0)" })
    }

    /// A named file and a folder holding it and one more: delivered once, on the main thread, the
    /// named track first and the folder's other track after it, the named one not added twice.
    /// The folder is given by its real path, as a Finder drop's are: the search reports what it
    /// finds under the real path (`/private/var/...`, not the temporary folder's `/var/...`).
    /// `resolvingSymlinksInPath()` drops `/private` again, so `realpath` it is.
    func testAMixedDropDeliversTheNamedTrackFirstAndOnce() throws {
        let real = try XCTUnwrap(realpath(self.folder.path, nil))
        defer { free(real) }
        let folder = URL(fileURLWithPath: String(cString: real), isDirectory: true)
        let named = folder.appendingPathComponent("b.mp3")
        let other = folder.appendingPathComponent("a.mp3")
        try Data([0]).write(to: named)
        try Data([0]).write(to: other)
        let urls = [named, folder]
        let delivered = expectation(description: "delivered")
        var calls: [[URL]] = []
        _ = PlaylistDrop.gather(urls) { tracks in
            XCTAssertTrue(Thread.isMainThread)
            calls.append(tracks.map(\.url))
            delivered.fulfill()
        }
        wait(for: [delivered], timeout: 5)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(calls, [[named, other]])
    }
}
