import XCTest
@testable import NullPlayer

/// A load replaced by a newer one never reports back, even when its work fails after the replace:
/// its error would put the fallback skin over the newer skin (AIMP archive A48).
/// They share `SkinLoadingOverlay.shared` and assume no other hold is up, so they run serially.
@MainActor
final class SkinLoadTaskTests: XCTestCase {
    private struct Broken: Error {}

    func testASupersededLoadThatFailsIsNotReported() async {
        let task = SkinLoadTask()
        let (released, release) = AsyncStream<Void>.makeStream()
        let newerDone = expectation(description: "the newer load finishes")
        let olderThrew = expectation(description: "the superseded load's work throws")
        let olderReported = expectation(description: "the superseded load reports")
        olderReported.isInverted = true

        task.run({ () async throws -> Int in
            for await _ in released { break }  // holds until the newer load has run, ignoring the cancel
            olderThrew.fulfill()
            throw Broken()
        }, done: { _ in olderReported.fulfill() }, failed: { _ in olderReported.fulfill() })
        task.run({ 2 }, done: { _ in newerDone.fulfill() }, failed: { _ in XCTFail("the newer load failed") })

        await fulfillment(of: [newerDone], timeout: 2)
        release.yield()
        await fulfillment(of: [olderThrew], timeout: 2)
        // Its catch runs on the main actor right after the throw; half a second is ample.
        await fulfillment(of: [olderReported], timeout: 0.5)
    }

    // MARK: The loader (AIMP's loads)

    private var overlay: SkinLoadingOverlay { .shared }

    func testTheLoaderShowsWhileALoadRunsAndGoesWhenItIsDone() async {
        XCTAssertFalse(overlay.isShowing)
        let task = SkinLoadTask(showsLoaderForAtMost: 30)
        let (released, release) = AsyncStream<Void>.makeStream()
        let done = expectation(description: "done")
        task.run({ () async -> Int in
            for await _ in released { break }
            return 1
        }, done: { _ in XCTAssertTrue(self.overlay.isShowing, "up while the load presents"); done.fulfill() },
                 failed: { _ in XCTFail("failed") })
        XCTAssertTrue(overlay.isShowing)
        release.yield()
        await fulfillment(of: [done], timeout: 2)
        XCTAssertFalse(overlay.isShowing)
    }

    func testANewerLoadKeepsTheLoaderUpUntilItIsDone() async {
        let task = SkinLoadTask(showsLoaderForAtMost: 30)
        let (released, release) = AsyncStream<Void>.makeStream()
        let newerDone = expectation(description: "newer done")
        let olderEnded = expectation(description: "older load ended")
        // Superseded at once, so its sleep ends by cancellation; the end of its work is the event to wait for.
        task.run({ () async -> Int in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            olderEnded.fulfill()
            return 1
        }, done: { _ in }, failed: { _ in })
        task.run({ () async -> Int in
            for await _ in released { break }
            return 2
        }, done: { _ in newerDone.fulfill() }, failed: { _ in })
        // The superseded load's end is the event that must not take the newer one's loader down.
        await fulfillment(of: [olderEnded], timeout: 2)
        XCTAssertTrue(overlay.isShowing, "the superseded load's end does not take the newer one's loader")
        release.yield()
        await fulfillment(of: [newerDone], timeout: 2)
        XCTAssertFalse(overlay.isShowing)
    }

    func testCancellingALoadTakesTheLoaderDown() {
        let task = SkinLoadTask(showsLoaderForAtMost: 30)
        task.run({ () async -> Int in try? await Task.sleep(nanoseconds: 5_000_000_000); return 1 }, done: { _ in }, failed: { _ in })
        XCTAssertTrue(overlay.isShowing)
        task.cancel()
        XCTAssertFalse(overlay.isShowing)
    }

    func testALoadWithNoLoaderShowsNone() {
        let task = SkinLoadTask()
        task.run({ () async -> Int in try? await Task.sleep(nanoseconds: 5_000_000_000); return 1 }, done: { _ in }, failed: { _ in })
        XCTAssertFalse(overlay.isShowing)
        task.cancel()
    }

    func testAHoldReleasesItselfAfterItsLimitAndOnlyOnce() async {
        let hold = overlay.hold(atMost: 0.1)
        XCTAssertTrue(overlay.isShowing)
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertFalse(overlay.isShowing, "released by its limit")
        let other = overlay.hold()
        hold.release()
        XCTAssertTrue(overlay.isShowing, "a second release of a released hold takes nothing from another")
        other.release()
        XCTAssertFalse(overlay.isShowing)
    }

    func testALoadThatFailsOnItsOwnIsReported() async {
        let task = SkinLoadTask()
        let failed = expectation(description: "failed")
        task.run({ () async throws -> Int in throw Broken() }, done: { _ in }, failed: { _ in failed.fulfill() })
        await fulfillment(of: [failed], timeout: 2)
    }
}
