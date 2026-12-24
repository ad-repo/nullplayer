import XCTest
@testable import NullPlayer

final class UpdateCheckerTests: XCTestCase {
    private func release(_ tag: String, assets: String = #"[{"name":"NullPlayer.dmg","browser_download_url":"https://example.com/NullPlayer.dmg"},{"name":"NullPlayer-Intel.dmg","browser_download_url":"https://example.com/NullPlayer-Intel.dmg"}]"#) -> Data {
        Data(#"{"tag_name":"\#(tag)","assets":\#(assets)}"#.utf8)
    }

    func testIsNewerComparesVersionComponentsNumerically() {
        XCTAssertTrue(UpdateChecker.isNewer("0.34.10", than: "0.34.9"))
        XCTAssertTrue(UpdateChecker.isNewer("0.35.0", than: "0.34.2"))
        XCTAssertTrue(UpdateChecker.isNewer("v1.0", than: "0.34.2"))
        XCTAssertFalse(UpdateChecker.isNewer("0.34.2", than: "0.34.2"))
        XCTAssertFalse(UpdateChecker.isNewer("0.34.1", than: "0.34.2"))
    }

    func testNewerReleaseOffersItsStableDMG() {
        XCTAssertEqual(UpdateChecker.outcome(data: release("0.35.0"), statusCode: 200, current: "0.34.2", asset: "NullPlayer.dmg"),
                       .available(tag: "0.35.0", dmg: URL(string: "https://example.com/NullPlayer.dmg")!))
    }

    func testSameReleaseIsUpToDateEvenWithoutAssets() {
        XCTAssertEqual(UpdateChecker.outcome(data: release("0.34.2", assets: "[]"), statusCode: 200, current: "0.34.2", asset: "NullPlayer.dmg"),
                       .upToDate)
    }

    func testFailures() {
        XCTAssertEqual(UpdateChecker.outcome(data: Data(#"{"message":"API rate limit exceeded"}"#.utf8),
                                             statusCode: 403, current: "0.34.2", asset: "NullPlayer.dmg"),
                       .failed("GitHub answered with HTTP 403."))
        XCTAssertEqual(UpdateChecker.outcome(data: Data("nope".utf8), statusCode: 200, current: "0.34.2", asset: "NullPlayer.dmg"),
                       .failed("GitHub's reply could not be read."))
        XCTAssertEqual(UpdateChecker.outcome(data: release("0.35.0", assets: "[]"), statusCode: 200, current: "0.34.2", asset: "NullPlayer.dmg"),
                       .failed("Release 0.35.0 has no NullPlayer.dmg."))
    }

    /// The compiled build must ask for its own DMG. The other tests pass the name in, so only this one
    /// fails if `assetName` picks the wrong architecture.
    func testCompiledBuildAsksForItsOwnDMG() {
        #if arch(x86_64)
        XCTAssertEqual(UpdateChecker.assetName, "NullPlayer-Intel.dmg")
        #else
        XCTAssertEqual(UpdateChecker.assetName, "NullPlayer.dmg")
        #endif
    }

    func testEachArchitectureGetsItsOwnDMG() {
        XCTAssertEqual(UpdateChecker.outcome(data: release("0.35.0"), statusCode: 200, current: "0.34.2", asset: "NullPlayer-Intel.dmg"),
                       .available(tag: "0.35.0", dmg: URL(string: "https://example.com/NullPlayer-Intel.dmg")!))
    }

    func testIntelBuildNeverFallsBackToTheAppleSiliconDMG() {
        let onlyArm = release("0.35.0", assets: #"[{"name":"NullPlayer.dmg","browser_download_url":"https://example.com/NullPlayer.dmg"}]"#)
        XCTAssertEqual(UpdateChecker.outcome(data: onlyArm, statusCode: 200, current: "0.34.2", asset: "NullPlayer-Intel.dmg"),
                       .failed("Release 0.35.0 has no NullPlayer-Intel.dmg."))
    }
}
