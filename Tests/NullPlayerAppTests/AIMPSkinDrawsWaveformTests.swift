import XCTest
@testable import NullPlayer

/// `AIMPSkinIndex.drawsTrackWaveform`: whether the AIMP window asks for the playing track's waveform.
final class AIMPSkinDrawsWaveformTests: XCTestCase {
    /// A one-form skin whose deck holds `controls`.
    private static func skin(_ controls: String) throws -> AIMPSkin {
        let main = """
        <layout><items><item name="Deck"><properties><property name="Size" value="200,60"/>
          <property name="Color" value="-1"/></properties><controls>\(controls)</controls></item></items></layout>
        """
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)]))
    }

    private static let waveformSlider = """
        <control class="SliderHorizontal" name="Seek"><properties><property name="Bindings">
          <link Source="prvPlayingFileInfo" SourcePin="Waveform" TargetPin="Waveform"/>
          <link Source="prvPlayerState" SourcePin="TrackPosition" TargetPin="DisplayValue1"/></property>
          <property name="PlaceInfo" anchors="1,1,1,1" margins="0,0,0,0" Size="180,20"/></properties></control>
        """

    /// A slider bound to the track's waveform, nested in a panel's controls (as DEFIX Hi-End's is).
    func testNestedWaveformSliderCounts() throws {
        let panel = """
            <control class="Panel" name="Box"><properties><property name="PlaceInfo" anchors="1,1,1,1" margins="0,0,0,0" Size="200,40"/></properties>
              <controls>\(Self.waveformSlider)</controls></control>
            """
        XCTAssertTrue(try Self.skin(panel).index.drawsTrackWaveform)
    }

    /// A plain seek slider with no waveform binding asks for none.
    func testNoWaveformBindingDoesNotCount() throws {
        let plain = """
            <control class="SliderHorizontal" name="Seek"><properties><property name="Bindings">
              <link Source="prvPlayerState" SourcePin="TrackPosition" TargetPin="DisplayValue"/></property>
              <property name="PlaceInfo" anchors="1,1,1,1" margins="0,0,0,0" Size="180,20"/></properties></control>
            """
        XCTAssertFalse(try Self.skin(plain).index.drawsTrackWaveform)
    }

    /// The real skin, where installed.
    func testDEFIXHiEnd() throws {
        XCTAssertTrue(try AIMPCorpusSkin.load("DEFIX Hi-End.acs4").index.drawsTrackWaveform)
    }
}
