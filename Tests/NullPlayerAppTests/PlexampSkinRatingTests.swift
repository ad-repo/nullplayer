import XCTest
@testable import NullPlayer

final class PlexampSkinRatingTests: XCTestCase {
    func testRateStepsAStarAndClearsAfterFive() {
        XCTAssertEqual(PlexampSkinRating.stepped(nil), 2)
        XCTAssertEqual(PlexampSkinRating.stepped(6), 8)
        XCTAssertNil(PlexampSkinRating.stepped(10))
    }

    func testRateNSetsOrClears() {
        XCTAssertEqual(PlexampSkinRating.set(6, current: 2), 6)
        XCTAssertNil(PlexampSkinRating.set(6, current: 6), "already n clears it")
        XCTAssertEqual(PlexampSkinRating.input(nil), -1)
        XCTAssertEqual(PlexampSkinRating.input(8), 8)
    }

    /// Every form a key's `action` takes, and what NullPlayer has nothing for.
    func testAKeysActionIsReadOnce() throws {
        let read: [(String, PlexampAction?)] = [
            ("toggle", .toggle), ("prev", .previous), ("skipBack", .skipBack), ("cast", .outputs), ("speakers", .outputs),
            ("play", .playEntry(7)), ("rate", .stepRating(.track)), ("rateAlbum", .stepRating(.album)), ("rateArtist", .stepRating(.artist)), ("rateAlbum:8", .setRating(8, .album)), ("showAlbum", .showAlbum), ("showArtist", .showArtist), ("showPlayingFrom", .showPlayingFrom), ("rate:6", .setRating(6, .track)), ("rate:x", nil),
            ("flip:vizOn", .flip("vizOn")), ("set:tab=2", .set("tab", 2)), ("set:tab", nil), ("cycle:mode=3", .cycle("mode", 3)),
            ("dj", nil), ("", nil), ("other:thing", nil),
        ]
        for (text, action) in read { XCTAssertEqual(PlexampAction(key: text, queueIndex: 7), action, text) }

        let m = try PlexampSkinProgram.makeMachine(program: "state float mode = 2.0; state float on;", library: nil, settings: [], published: [])
        XCTAssertTrue(m.change(.cycle("mode", 3)))
        XCTAssertEqual(m["mode"], .float(0), "round again from the last")
        XCTAssertTrue(m.change(.flip("on")))
        XCTAssertEqual(m["on"], .float(1))
        XCTAssertFalse(m.change(.next), "the player's")
        XCTAssertFalse(m.change(.flip("absent")), "no such variable")
        XCTAssertEqual(m.kept, ["mode": 0, "on": 1])
        XCTAssertTrue(m.change(.set("mode", .nan)))
        XCTAssertEqual(m.kept["mode"], 0, "never a NaN")
    }

    /// The playing album's and artist's: read once per track, shown at once, written in order and put back when that fails.
    @MainActor
    func testAnAlbumsRatingIsSteppedOnlyOnceItIsKnown() async throws {
        let owners = PlexampSkinOwners()
        owners.isRead = true
        owners.find = { _ in
            .init(facts: .init(discs: [1, 1, 2], year: 1987, duration: 600, albums: 4), rated: [.album: ({ _ in throw URLError(.notConnectedToInternet) }, 6)])
        }
        XCTAssertFalse(owners.rate(.album, PlexampSkinRating.stepped), "not known yet")
        let found = expectation(description: "found")
        owners.follow(Track(url: URL(fileURLWithPath: "/a.mp3"), title: "a"), onChange: { found.fulfill() })
        await fulfillment(of: [found], timeout: 5)
        let m = try PlexampSkinProgram.makeMachine(program: "", library: nil, settings: [], published: [])
        func read(_ head: String, _ name: String) -> Double { owners.setInputs(m); return PlexampBuiltins.member(m.inputs[head], name).number }
        XCTAssertEqual(["discs", "tracks", "year", "duration", "rating"].map { read("album", $0) }, [2, 3, 1987, 600, 6])
        XCTAssertEqual(["albums", "rating"].map { read("artist", $0) }, [4, -1])
        XCTAssertFalse(owners.rate(.artist, PlexampSkinRating.stepped), "the artist's couldn't be read")
        XCTAssertTrue(owners.rate(.album, PlexampSkinRating.stepped))
        XCTAssertEqual(read("album", "rating"), 8)
        for _ in 0..<200 where read("album", "rating") == 8 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(read("album", "rating"), 6, "put back: the source didn't take it")
        XCTAssertFalse(PlexampSkinOwners.isReachable(Track(url: URL(string: "http://plexamp-test.invalid/a")!, title: "a", plexRatingKey: "42", plexServerId: "another")))
    }

    /// A failed write is put back on the album even when the next track of it has come before the write failed.
    @MainActor
    func testAFailedAlbumRatingIsPutBackWhenTheTrackHasMovedOnWithinTheAlbum() async throws {
        let owners = PlexampSkinOwners()
        owners.isRead = true
        let first = Track(url: URL(fileURLWithPath: "/1.mp3"), title: "1", artist: "A", album: "B")
        let second = Track(url: URL(fileURLWithPath: "/2.mp3"), title: "2", artist: "A", album: "B")
        owners.find = { track in
            guard track.id == first.id else { throw URLError(.notConnectedToInternet) }
            return .init(rated: [.album: ({ _ in throw URLError(.notConnectedToInternet) }, 6)])
        }
        let shown = expectation(description: "first found")
        owners.follow(first, onChange: { shown.fulfill() })
        await fulfillment(of: [shown], timeout: 5)
        XCTAssertTrue(owners.rate(.album, { _ in 8 }))
        owners.follow(second, onChange: nil)
        for _ in 0..<200 where owners.found.rated[.album]?.rating != 6 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(owners.found.rated[.album]?.rating, 6, "put back on the album the write was for")
    }
}
