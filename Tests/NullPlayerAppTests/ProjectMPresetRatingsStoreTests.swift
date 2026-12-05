import XCTest
@testable import NullPlayer

final class ProjectMPresetRatingsStoreTests: XCTestCase {
    private var dbURL: URL!

    override func setUp() {
        super.setUp()
        dbURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("ratings.db")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dbURL.deletingLastPathComponent())
        super.tearDown()
    }

    /// Reads come from memory at once; the database gets the write and a fresh store (the next
    /// launch) loads it back. A rating cleared and a favorite removed stay gone.
    func testWritesShowAtOnceAndSurviveAReload() {
        let store = ProjectMPresetRatingsStore(databaseURL: dbURL)
        store.setRating(4, forPresetPath: "/p/a.milk", presetName: "a")
        store.setRating(7, forPresetPath: "/p/b.milk", presetName: "b")
        store.setFavorite(true, forPresetPath: "/p/a.milk", presetName: "a")
        store.setFavorite(true, forPresetPath: "/p/c.milk", presetName: "c")
        store.setFavorite(false, forPresetPath: "/p/c.milk", presetName: "c")
        XCTAssertEqual(store.rating(forPresetPath: "/p/a.milk"), 4)
        XCTAssertEqual(store.rating(forPresetPath: "/p/b.milk"), 5)  // clamped
        store.waitForPendingWrites()

        let relaunched = ProjectMPresetRatingsStore(databaseURL: dbURL)
        relaunched.waitForPendingWrites()  // the load
        XCTAssertEqual(relaunched.ratings(forPresetPaths: ["/p/a.milk", "/p/b.milk", "/p/x.milk"]),
                       ["/p/a.milk": 4, "/p/b.milk": 5])
        XCTAssertEqual(relaunched.favoritePresetPaths(forPresetPaths: ["/p/a.milk", "/p/c.milk"]), ["/p/a.milk"])

        relaunched.setRating(0, forPresetPath: "/p/a.milk", presetName: "a")
        relaunched.waitForPendingWrites()
        let again = ProjectMPresetRatingsStore(databaseURL: dbURL)
        again.waitForPendingWrites()
        XCTAssertEqual(again.rating(forPresetPath: "/p/a.milk"), 0)
        XCTAssertTrue(again.isFavorite(forPresetPath: "/p/a.milk"))
    }
}
