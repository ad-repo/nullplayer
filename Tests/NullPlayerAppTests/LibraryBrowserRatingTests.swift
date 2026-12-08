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
}
