import XCTest
@testable import NullPlayer

/// `AIMPSkinIndex.drawsTrackWaveform`: whether the AIMP window asks for the playing track's waveform.
final class AIMPSkinDrawsWaveformTests: XCTestCase {
    /// DEFIX Hi-End's waveform seek slider sits inside a panel's controls.
    func testNestedWaveformSliderCounts() throws {
        XCTAssertTrue(try AIMPCorpusSkin.load("DEFIX Hi-End.acs4").index.drawsTrackWaveform)
    }
}
