import XCTest
@testable import NullPlayer

/// A load replaced by a newer one never reports back, even when its work fails after the replace:
/// its error would put the fallback skin over the newer skin (AIMP backlog row 25).
@MainActor
final class SkinLoadTaskTests: XCTestCase {
    private struct Broken: Error {}

    func testASupersededLoadThatFailsIsNotReported() async {
        let task = SkinLoadTask()
        var reported: [String] = []
        let newerDone = expectation(description: "the newer load finishes")

        task.run({
            try? await Task.sleep(nanoseconds: 200_000_000)  // ignores the cancel, as a parser would
            throw Broken()
        }, done: { (_: Int) in reported.append("old done") }, failed: { _ in reported.append("old failed") })
        task.run({ 2 }, done: { _ in reported.append("new done"); newerDone.fulfill() },
                 failed: { _ in reported.append("new failed") })

        await fulfillment(of: [newerDone], timeout: 2)
        try? await Task.sleep(nanoseconds: 400_000_000)  // past the old load's throw
        XCTAssertEqual(reported, ["new done"])
    }

    func testALoadThatFailsOnItsOwnIsReported() async {
        let task = SkinLoadTask()
        let failed = expectation(description: "failed")
        task.run({ () async throws -> Int in throw Broken() }, done: { _ in }, failed: { _ in failed.fulfill() })
        await fulfillment(of: [failed], timeout: 2)
    }
}
