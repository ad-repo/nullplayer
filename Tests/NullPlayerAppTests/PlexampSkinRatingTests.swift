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
            ("play", .playEntry(7)), ("rate", .stepRating(.track)), ("rateAlbum", .stepRating(.album)), ("rateArtist", .stepRating(.artist)), ("rateAlbum:8", .setRating(8, .album)), ("showAlbum", .showAlbum), ("showArtist", .showArtist), ("rate:6", .setRating(6, .track)), ("rate:x", nil),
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
        for _ in 0..<200 where shownAlbumRating(owners) != 6 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(shownAlbumRating(owners), 6, "put back on the album the write was for")
    }

    /// Two writes that both fail put back the rating the server last confirmed, not the one the last press showed.
    @MainActor
    func testTwoFailedRatingWritesPutBackTheConfirmedRating() async throws {
        let owners = PlexampSkinOwners()
        owners.isRead = true
        owners.find = { _ in .init(rated: [.album: ({ _ in throw URLError(.notConnectedToInternet) }, 6)]) }
        let landed = expectation(description: "found")
        owners.follow(Track(url: URL(fileURLWithPath: "/a.mp3"), title: "a", artist: "A", album: "B"), onChange: { landed.fulfill() })
        await fulfillment(of: [landed], timeout: 5)
        XCTAssertTrue(owners.rate(.album, { _ in 8 }))
        XCTAssertTrue(owners.rate(.album, { $0.map { $0 + 2 } }))
        XCTAssertEqual(shownAlbumRating(owners), 10)
        for _ in 0..<200 where shownAlbumRating(owners) != 6 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(shownAlbumRating(owners), 6, "the last confirmed rating, once both have failed")
    }

    /// The next track of an album keeps what is shown, but writes to it only once its own lookup has landed: until then its writes
    /// would go to the last track's source, which may be another album of the same names.
    @MainActor
    func testANextTrackWritesOnlyOnceItsOwnOwnersAreKnown() async throws {
        let owners = PlexampSkinOwners()
        owners.isRead = true
        var written: [Int?] = []
        let first = Track(url: URL(fileURLWithPath: "/1.mp3"), title: "1", artist: "A", album: "B")
        let second = Track(url: URL(string: "http://plexamp-test.invalid/2")!, title: "2", artist: "A", album: "B")
        owners.find = { track in
            guard track.id == first.id else { throw URLError(.notConnectedToInternet) }
            return .init(rated: [.album: ({ written.append($0) }, 6)])
        }
        let landed = expectation(description: "first found")
        owners.follow(first, onChange: { landed.fulfill() })
        await fulfillment(of: [landed], timeout: 5)
        owners.follow(second, onChange: nil)
        XCTAssertFalse(owners.rate(.album, { _ in 8 }), "the next track's own album isn't known yet")
        XCTAssertEqual(shownAlbumRating(owners), 6, "and what is shown stays")
        XCTAssertEqual(written.count, 0)
    }

    /// A lookup started before a rating was set can land after the write began: the listener's rating is the one shown then.
    @MainActor
    func testALookupThatLandsDuringAWriteKeepsTheRatingSet() async throws {
        let owners = PlexampSkinOwners()
        owners.isRead = true
        let first = Track(url: URL(fileURLWithPath: "/1.mp3"), title: "1", artist: "A", album: "B")
        let second = Track(url: URL(fileURLWithPath: "/2.mp3"), title: "2", artist: "A", album: "B")
        owners.find = { _ in .init(rated: [.album: ({ _ in try await Task.sleep(nanoseconds: 200_000_000) }, 6)]) }
        let landed = expectation(description: "first found")
        owners.follow(first, onChange: { landed.fulfill() })
        await fulfillment(of: [landed], timeout: 5)
        XCTAssertTrue(owners.rate(.album, { _ in 8 }))
        let again = expectation(description: "second found")
        owners.follow(second, onChange: { again.fulfill() })
        await fulfillment(of: [again], timeout: 5)
        XCTAssertEqual(shownAlbumRating(owners), 8, "the lookup says 6, which the server had before the write")
        for _ in 0..<200 where owners.found.rated[.album]?.rating != 8 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(owners.found.rated[.album]?.rating, 8, "and once saved, the server's rating is 8")
    }

    /// A rating key goes only to the server its item came from: one queued before a server switch is refused, not sent on.
    @MainActor
    func testAWriteForAnotherServersItemIsRefused() async throws {
        typealias O = PlexampSkinOwners
        for item in [O.stand(plex: "42", server: "another"), O.stand(subsonic: "42", server: "another"), O.stand(jellyfin: "42", server: "another"), O.stand(emby: "42", server: "another")] {
            XCTAssertFalse(O.isReachable(item))
            do {
                try await O.write(item)(8)
                XCTFail("sent to a server the item didn't come from")
            } catch {}
        }
    }

    /// The next song's lookup read the rating before the save, and lands after it.
    @MainActor
    func testALookupThatLandsAfterASaveKeepsTheRatingSaved() async throws {
        let owners = PlexampSkinOwners()
        owners.isRead = true
        let first = Track(url: URL(fileURLWithPath: "/1.mp3"), title: "1", artist: "A", album: "B")
        let second = Track(url: URL(fileURLWithPath: "/2.mp3"), title: "2", artist: "A", album: "B")
        owners.find = { track in
            if track.title == "2" { try await Task.sleep(nanoseconds: 300_000_000) }
            return .init(rated: [.album: ({ _ in try await Task.sleep(nanoseconds: 50_000_000) }, 6)])
        }
        let landed = expectation(description: "first found")
        owners.follow(first, onChange: { landed.fulfill() })
        await fulfillment(of: [landed], timeout: 5)
        XCTAssertTrue(owners.rate(.album, { _ in 8 }))
        let again = expectation(description: "second found")
        owners.follow(second, onChange: { again.fulfill() })
        await fulfillment(of: [again], timeout: 5)
        XCTAssertEqual(shownAlbumRating(owners), 8, "the save landed first; the lookup's 6 is older")
    }

    /// A save sent for one server's album lands after a track of another server with the same names has begun: the rating
    /// shown is that server's, and the save leaves it alone.
    @MainActor
    func testASaveOfAnotherServersAlbumDoesNotReplaceTheOneShown() async throws {
        let owners = PlexampSkinOwners()
        owners.isRead = true
        let first = Track(url: URL(fileURLWithPath: "/1.mp3"), title: "1", artist: "A", album: "B", plexRatingKey: "1")
        let second = Track(url: URL(fileURLWithPath: "/2.mp3"), title: "2", artist: "A", album: "B", plexRatingKey: "2", plexServerId: "other")
        owners.find = { track in
            if track.title == "2" { return .init(rated: [.album: ({ _ in }, 2)]) }
            return .init(rated: [.album: ({ _ in try await Task.sleep(nanoseconds: 200_000_000) }, 6)])
        }
        let landed = expectation(description: "first found")
        owners.follow(first, onChange: { landed.fulfill() })
        await fulfillment(of: [landed], timeout: 5)
        XCTAssertTrue(owners.rate(.album, { _ in 8 }))
        let again = expectation(description: "second found")
        owners.follow(second, onChange: { again.fulfill() })
        await fulfillment(of: [again], timeout: 5)
        XCTAssertEqual(shownAlbumRating(owners), 2, "the other server's rating is shown, not the save of the first server")
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(owners.found.rated[.album]?.rating, 2, "and the first server's save, answered later, does not replace it")
    }

    /// A skin reads the playing album or artist where its text says so, spaced or given by a part's `with`.
    func testASkinReadsTheOwnersItAsksAbout() throws {
        func reads(_ root: String, parts: String = "{}") throws -> Bool {
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(#"{ "name": "o", "parts": \#(parts), "root": \#(root) }"#.utf8)) as? [String: Any])
            return try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/o.json"), name: "o", json: json)).readsOwners
        }
        XCTAssertFalse(try reads(#"{ "type": "box" }"#))
        XCTAssertTrue(try reads(#"{ "type": "text", "text": "=album.tracks" }"#))
        XCTAssertTrue(try reads(#"{ "type": "text", "text": "=album . tracks" }"#), "the lexer takes spaces")
        XCTAssertTrue(try reads(#"{ "type": "rating", "for": "album" }"#))
        let part = #"{ "rate": { "type": "rating", "for": "$who" } }"#
        XCTAssertTrue(try reads(#"{ "type": "box", "children": [ { "use": "rate", "with": { "who": "artist" } } ] }"#, parts: part))
        XCTAssertFalse(try reads(#"{ "type": "box", "children": [ { "use": "rate", "with": { "who": "track" } } ] }"#, parts: part))
        // A part's `when` that asks about the album once its `with` fills it in: the raw text names no album.
        XCTAssertTrue(try reads(#"{ "type": "box", "children": [ { "use": "gate", "with": { "who": "album" } } ] }"#,
                                parts: #"{ "gate": { "type": "box", "when": "=$who.tracks > 0" } }"#))
    }

    /// The album's rating as a skin reads it: the listener's while one is waiting to be answered, else the server's.
    @MainActor
    private func shownAlbumRating(_ owners: PlexampSkinOwners) -> Double {
        guard let m = try? PlexampSkinProgram.makeMachine(program: "", library: nil, settings: [], published: []) else { return .nan }
        owners.setInputs(m)
        return PlexampBuiltins.member(m.inputs["album"], "rating").number
    }
}
