import XCTest
@testable import NullPlayer

/// A load replaced by a newer one never reports back, even when its work fails after the replace:
/// its error would put the fallback skin over the newer skin (AIMP archive A48).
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

    func testALoadThatFailsOnItsOwnIsReported() async {
        let task = SkinLoadTask()
        let failed = expectation(description: "failed")
        task.run({ () async throws -> Int in throw Broken() }, done: { _ in }, failed: { _ in failed.fulfill() })
        await fulfillment(of: [failed], timeout: 2)
    }
}
