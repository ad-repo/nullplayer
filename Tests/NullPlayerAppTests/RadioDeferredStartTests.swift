import XCTest
@testable import NullPlayer

/// Ownership of a deferred station start (playlist resolve, reconnect). Pure decision, no RadioManager instance.
final class RadioDeferredStartTests: XCTestCase {
    private let station = UUID()

    /// `current` is the station RadioManager holds now; the deferred start is for `station`.
    private func action(current: UUID?, requestEpoch: Int, ownerEpoch: Int, currentPlayEpoch: Int) -> RadioManager.DeferredStartAction {
        RadioManager.deferredStartAction(stationID: station, currentStationID: current, requestEpoch: requestEpoch,
                                         ownerEpoch: ownerEpoch, currentPlayEpoch: currentPlayEpoch)
    }

    func testTheOwningStartProceedsWhileNothingElsePlays() {
        XCTAssertEqual(action(current: station, requestEpoch: 3, ownerEpoch: 3, currentPlayEpoch: 3), .proceed)
    }

    /// Two starts of the same station: the older callback must not stop the newer start.
    func testAnOlderStartOfTheSameStationIsIgnored() {
        XCTAssertEqual(action(current: station, requestEpoch: 3, ownerEpoch: 4, currentPlayEpoch: 4), .ignore)
    }

    /// A non-radio play that supersedes the owning start stops the station.
    func testANonRadioPlayStopsTheOwningStart() {
        XCTAssertEqual(action(current: station, requestEpoch: 3, ownerEpoch: 3, currentPlayEpoch: 5), .stop)
    }

    func testAStationThatHasChangedIsIgnored() {
        XCTAssertEqual(action(current: UUID(), requestEpoch: 3, ownerEpoch: 3, currentPlayEpoch: 3), .ignore)
        XCTAssertEqual(action(current: nil, requestEpoch: 3, ownerEpoch: 3, currentPlayEpoch: 3), .ignore)
    }

    /// A reconnect keeps the station's own epoch, so a play after the disconnect stops it instead of restarting it.
    func testAReconnectAfterANonRadioPlayStopsInsteadOfRestarting() {
        XCTAssertEqual(action(current: station, requestEpoch: 3, ownerEpoch: 3, currentPlayEpoch: 6), .stop)
    }
}
