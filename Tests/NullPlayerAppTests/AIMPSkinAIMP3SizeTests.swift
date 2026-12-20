import XCTest
@testable import NullPlayer

/// How an AIMP 3.0 skin's layout sizes its window, as AIMP 5.40 opens it: the items' own limits
/// count, the playlist frame's floating caption does not, and the list gets no room of its own.
final class AIMPSkinAIMP3SizeTests: XCTestCase {
    /// `MinSize`, `MaxSize` and the resize flags read into the item's layout, as AIMP's conversion
    /// writes them as AIMP 4 properties.
    func testAnItemsLimitsReadIntoItsLayout() {
        var shape = AIMPSkinAIMP3.Shape(frame: { _ in nil }, images: [:], objects: [], activeTab: nil, playlist: [:])
        let panel = shape.item(AIMPSkinAIMP3.Layout(AIMPNode.element("item", [
            "Class": "TAIMPLayoutContainerItem", "Name": "Container1", "MinSize": "176,301", "MaxSize": "741,0",
            "AllowResizeByHeight": "0", "AutoSize": "1"])))
        XCTAssertEqual(panel.layout.sizeMinimal, CGSize(width: 176, height: 301))
        XCTAssertEqual(panel.layout.sizeMaximal, CGSize(width: 741, height: 0))
        XCTAssertTrue(panel.layout.fixedHeight)
        XCTAssertFalse(panel.layout.fixedWidth)
        XCTAssertTrue(panel.layout.autoSize)
        let bar = shape.item(AIMPSkinAIMP3.Layout(name: "Bar"))
        XCTAssertNil(bar.layout.sizeMinimal)
        XCTAssertNil(bar.layout.sizeMaximal)
        XCTAssertFalse(bar.layout.fixedHeight)
    }

    /// Experience's cover panel says `MinSize="176,301"`: AIMP 5.40 opens the skin 579 tall.
    func testExperienceOpensWithRoomForItsCoverPanel() throws {
        let skin = try AIMPCorpusSkin.load("185-Experience_v1.82.acs3")
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin), CGSize(width: 741, height: 579))
    }

    /// NGuvu's playlist caption (`PlsTopDock`) shows only while the frame floats; its bars' 295-px
    /// `MinSize` under the 230-px deck: AIMP 5.40 opens 568 tall.
    func testNGuvuOpensWithoutItsFloatingCaption() throws {
        let skin = try AIMPCorpusSkin.load("352-NGuvu_v2.2_Vert.Tabs_Layout.acs3")
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin), CGSize(width: 454, height: 568))
    }

    /// `PlsLBrdr` and `PlsRBrdr` frame the list down each side, the scroll bar inside the right one,
    /// as AIMP 5.40 draws them (row 152).
    func testTheListAndItsScrollBarSitBetweenItsBorders() throws {
        let skin = try AIMPSkinTestFixtures.skin(pictures: ["PlsLBrdr", "PlsRBrdr", "PlaylistScroll"])
        func margins(_ name: String) throws -> [Int]? {
            guard case .control(let control)? = skin.index.byName[name] else { throw AIMPSkinTestFixtures.Missing(name: name) }
            return control.placement?.margins
        }
        XCTAssertEqual(try margins("Playlist"), [8, 0, 16, 0])
        XCTAssertEqual(try margins("PlaylistScroll"), [0, 0, 8, 0])
        XCTAssertEqual(try margins("PlsLBrdr"), [0, 0, 0, 0])
        XCTAssertEqual(try margins("PlsRBrdr"), [0, 0, 0, 0])
    }

    /// An AIMP 3.0 list is no shorter than its tallest border (row 152). The synthetic deck's other
    /// parts take 24 px and its list body 30, so a 40-px border opens it 64 tall and a 90-px one 114.
    func testTheListIsNoShorterThanItsBorders() throws {
        let plain = try AIMPSkinTestFixtures.skin(pictures: ["PlsLBrdr", "PlsRBrdr"],
                                                  pictureSizes: ["PlsLBrdr": (9, 40), "PlsRBrdr": (10, 40)])
        let tall = try AIMPSkinTestFixtures.skin(pictures: ["PlsLBrdr", "PlsRBrdr"],
                                                 pictureSizes: ["PlsLBrdr": (9, 40), "PlsRBrdr": (10, 90)])
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(plain)?.height, 64)
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(tall)?.height, 114)
    }

    /// The same rule on the corpus (ad-repo/nullplayer#1048): AIMP 5.40 opens A simple series (38-px
    /// borders) 184 tall and CLN White (150-px) 403. Skips where those skins are not installed.
    func testTheListIsNoShorterThanItsBordersInTheCorpus() throws {
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(try AIMPCorpusSkin.load("A simple series.acs3")), CGSize(width: 350, height: 184))
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(try AIMPCorpusSkin.load("CLN White v1.0.acs3")), CGSize(width: 360, height: 403))
    }

    /// Bloom's list takes no room: AIMP 5.40 opens its deck, tab row, playlist bar and transport, 282 tall.
    func testBloomOpensWithNoListRoom() throws {
        let skin = try AIMPCorpusSkin.load("401-Bloom.acs3")
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin), CGSize(width: 500, height: 282))
    }
}
