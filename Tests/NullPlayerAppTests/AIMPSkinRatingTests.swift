import XCTest
@testable import NullPlayer

/// A `Rating` control: five stars of its picture `IndentBetweenFrames` apart, in every AIMP format.
final class AIMPSkinRatingTests: XCTestCase {
    /// MESS v1.1's 38-px stars at -10 in its 150-px strip, and hm Touch's 12-px stars at 0 in 60: five
    /// each, where AIMP 5.40 draws them.
    func testStarsAreFiveAcrossTheirIndentApart() {
        let mess = AIMPSkinPainter.ratingCells(star: CGSize(width: 38, height: 27), indent: -10,
                                               in: CGRect(x: 42, y: 257, width: 150, height: 27))
        XCTAssertEqual(mess.map(\.minX), [42, 70, 98, 126, 154])
        XCTAssertEqual(mess.last?.maxX, 192, "the last star ends at the strip's end")
        let hm = AIMPSkinPainter.ratingCells(star: CGSize(width: 12, height: 12), indent: 0,
                                             in: CGRect(x: 0, y: 0, width: 60, height: 12))
        XCTAssertEqual(hm.map(\.minX), [0, 12, 24, 36, 48])
    }

    /// Never more than five, however wide the strip; fewer where five do not fit; one at least.
    func testStarsAreFiveAtMostAndOneAtLeast() {
        let star = CGSize(width: 12, height: 12)
        XCTAssertEqual(AIMPSkinPainter.ratingCells(star: star, indent: 0, in: CGRect(x: 0, y: 0, width: 200, height: 12)).count, 5)
        XCTAssertEqual(AIMPSkinPainter.ratingCells(star: star, indent: 0, in: CGRect(x: 0, y: 0, width: 40, height: 12)).count, 3)
        XCTAssertEqual(AIMPSkinPainter.ratingCells(star: star, indent: 0, in: CGRect(x: 0, y: 0, width: 5, height: 12)).count, 1)
        // A deep overlap still draws five (not 113 a pixel apart); one past the star's width stacks
        // the five in place.
        XCTAssertEqual(AIMPSkinPainter.ratingCells(star: CGSize(width: 38, height: 27), indent: -37,
                                                   in: CGRect(x: 0, y: 0, width: 150, height: 27)).count, 5)
        XCTAssertEqual(Set(AIMPSkinPainter.ratingCells(star: star, indent: -20,
                                                       in: CGRect(x: 0, y: 0, width: 60, height: 12)).map(\.minX)), [0])
    }

    /// An AIMP 4/5 `Rating` reads its `IndentBetweenFrames`, as the AIMP 3.0 reader reads
    /// `IndentBetweenDigits` into it.
    @MainActor func testAMarkupRatingReadsItsIndent() throws {
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="150,27"/></properties>
          <controls><control class="Rating" name="Stars"><properties>
            <property name="Skin" value="Stars"/><property name="IndentBetweenFrames" value="-10"/>
            <property name="PlaceInfo" margins="0,0,0,0" Size="150,27"/></properties></control></controls>
        </item></items></layout>
        """, files: [("Stars.img", AIMPTestProject.picture(38, 54, frames: 2))])
        guard case .control(let stars)? = skin.index.byName["Stars"] else { return XCTFail("no Stars") }
        guard case .rating(_, indent: -10) = stars.kind else { return XCTFail("a \(stars.kind), not a rating 10 px over") }
    }
}
