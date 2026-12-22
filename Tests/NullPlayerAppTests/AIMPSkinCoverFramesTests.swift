import XCTest
@testable import NullPlayer

/// An `.acs3` cover display naming neither its cover nor its mask frame takes AIMP 3's, as AIMP
/// 5.40's own `.acs5` conversion writes them: cover 2, mask 3 shaping the artwork only (row 114).
final class AIMPSkinCoverFramesTests: XCTestCase {
    private let plain = AIMPControlClass.Cover(coverFrame: nil, blur: nil)

    func testAnUndeclaredCoverTakesTheFramesThePictureHas() {
        // Ayon Player Black's three frames: "Album Art", clear, the gloss.
        let three = plain.aimp3Defaults(frames: 3, mask: nil)
        XCTAssertEqual(three.cover.coverFrame, 2)
        XCTAssertNil(three.mask)
        XCTAssertFalse(three.cover.maskOnly)
        let four = plain.aimp3Defaults(frames: 4, mask: nil)
        XCTAssertEqual(four.cover.coverFrame, 2)
        XCTAssertEqual(four.mask, 3)
        XCTAssertTrue(four.cover.maskOnly, "MaskMode 1: the mask shapes the artwork")
        // A frame past the last would draw the last: one frame is the "no cover" picture alone.
        XCTAssertNil(plain.aimp3Defaults(frames: 1, mask: nil).cover.coverFrame)
    }

    func testADeclaredFrameIsKept() {
        let declared = AIMPControlClass.Cover(coverFrame: 1, blur: nil).aimp3Defaults(frames: 4, mask: nil)
        XCTAssertEqual(declared.cover.coverFrame, 1)
        XCTAssertNil(declared.mask)
        XCTAssertEqual(plain.aimp3Defaults(frames: 4, mask: 0).mask, 0, "a skin's own mask stands")
    }

    /// Only an `.acs3` file reads them so: 4X (`.acs3`) does, FUi (`.acs4`) and A4 (`.acs5`) do not.
    func testOnlyAnACS3TakesAIMP3sCoverFrames() throws {
        let fourX = try AIMPCorpusSkin.load("4X.acs3"), fui = try AIMPCorpusSkin.load("FUi.acs4")
        let a4 = try AIMPCorpusSkin.load("A4.acs5")
        XCTAssertTrue(fourX.index.dialect.aimp3CoverFrames)
        XCTAssertFalse(fui.index.dialect.aimp3CoverFrames)
        XCTAssertFalse(a4.index.dialect.aimp3CoverFrames)
    }

    /// An AIMP 3.0 cover object carries its own picture, so its cover frame reaches the painter:
    /// Comfortable New AIO's vignette box (frame 2 of `CoverArtClone1`) around its triangle.
    func testAnAIMP3CoverCarriesItsPicture() throws {
        let skin = try AIMPCorpusSkin.load("Comfortable New AIO v1.8.acs3")
        guard case .control(let cover)? = skin.index.byName["CoverArtClone1"], case .coverArt = cover.kind else {
            return XCTFail("no cover display")
        }
        XCTAssertEqual(cover.picture, "CoverArtClone1")
        XCTAssertNil(skin.index.byName["CoverArtClone1Back"], "no backing display under it")
    }
}
