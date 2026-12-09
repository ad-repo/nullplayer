import XCTest
import NullPlayerCore
@testable import NullPlayer

/// A row's stars, on the album screen and in the Rating column, round a 0–10 rating as
/// `TrackRatingService` does, so a 9 (Plex's four and a half stars) shows 5 everywhere.
@MainActor
final class LibraryBrowserRatingTests: XCTestCase {
    func testNineOutOfTenShowsFiveStars() {
        let track = PlexTrack(id: "t", key: "/t", title: "T", parentTitle: nil, grandparentTitle: nil, parentKey: nil,
                              grandparentKey: nil, summary: nil, duration: 0, index: nil, parentIndex: nil, thumb: nil,
                              media: [], addedAt: nil, updatedAt: nil, genre: nil, parentYear: nil, ratingCount: nil,
                              userRating: 9)
        let item = LibraryBrowserItem(id: "t", title: "T", info: nil, indentLevel: 0, hasChildren: false,
                                      type: .track(track))
        let actions = LibraryBrowserActions(
            model: LibraryBrowserModel(keyPrefix: "RatingTests"),
            host: .init(view: { NSView() }, presentLinkSheet: {}, ratingStarColor: { .yellow }, busyChanged: {}))

        XCTAssertEqual(actions.rating(for: item)?.stars, 5)
        XCTAssertEqual(item.columnValue(for: .rating), "★★★★★")
    }

    /// A rated album or song is read again from the cache on the next rebuild, so the rating must reach it.
    func testSubsonicRatingReachesItsCachedLists() throws {
        func album(_ id: String, rating: Int?) -> NullPlayer.SubsonicAlbum {
            NullPlayer.SubsonicAlbum(id: id, name: id, artist: nil, artistId: nil, year: nil, genre: nil, coverArt: nil,
                          songCount: 0, duration: 0, created: nil, starred: nil, playCount: nil, userRating: rating)
        }
        var cache = ServerMusicCache<SubsonicManager>()
        cache.albums = [album("a", rating: 2), album("b", rating: nil)]
        cache.artistAlbums = ["artist": [album("a", rating: 2)]]
        let song = try JSONDecoder().decode(NullPlayer.SongDTO.self, from: Data(#"{"id":"s","title":"S","duration":1}"#.utf8)).toSong()
        cache.albumSongs = ["a": [song]]
        cache.playlistTracks = ["p": [song]]

        cache.setRating("a", stars: 4)
        cache.setRating("s", stars: 3)

        XCTAssertEqual(cache.albums.map(\.userRating), [4, nil])
        XCTAssertEqual(cache.artistAlbums["artist"]?.first?.userRating, 4)
        XCTAssertEqual(cache.albumSongs["a"]?.first?.userRating, 3)
        XCTAssertEqual(cache.playlistTracks["p"]?.first?.userRating, 3)
    }
}
