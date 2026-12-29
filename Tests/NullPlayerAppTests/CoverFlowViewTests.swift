import AppKit
import XCTest
@testable import NullPlayer

@MainActor
final class CoverFlowViewTests: XCTestCase {
    private func items(count: Int) -> [LibraryArtItem] {
        (0..<count).map { index in
            LibraryArtItem(id: "item-\(index)", title: "Item \(index)", subtitle: "",
                           cachedArtwork: { nil }, art: nil)
        }
    }

    /// W261: the stacked side covers sit past the view's width, so the view must clip them or they
    /// draw over the host window's borders.
    func testCarouselClipsToItsOwnBounds() {
        XCTAssertEqual(CoverFlowView().layer?.masksToBounds, true)
    }

    func testDiscreteVerticalWheelMovesCarousel() throws {
        let view = CoverFlowView()
        view.setItems(items(count: 20))

        var centeredIndex: Int?
        view.onCenterChanged = { centeredIndex = $0 }

        let cgEvent = try XCTUnwrap(
            CGEvent(
                scrollWheelEvent2Source: nil,
                units: .line,
                wheelCount: 1,
                wheel1: -1,
                wheel2: 0,
                wheel3: 0
            )
        )
        let event = try XCTUnwrap(NSEvent(cgEvent: cgEvent))

        view.scrollWheel(with: event)

        XCTAssertEqual(centeredIndex, 1)
    }

    func testApproachingEndRequestsOnlyOncePerLoadedItemCount() {
        let view = CoverFlowView()
        view.setItems(items(count: 40))

        var requestCount = 0
        view.onApproachingEnd = { requestCount += 1 }

        view.setCenterIndex(30, animated: false)
        view.setCenterIndex(31, animated: false)
        XCTAssertEqual(requestCount, 1)

        view.setItems(items(count: 60))
        view.setCenterIndex(50, animated: false)
        XCTAssertEqual(requestCount, 2)
    }

    /// A YouTube video's cover has its thumbnail's 16:9 shape, so the picture is never cropped or spilled
    /// past the cover; ‹ Back beside it stays square.
    func testWideArtGetsAWideCover() throws {
        let view = CoverFlowView()
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        var video = items(count: 1)[0]
        video.artAspect = LibraryArtItem.videoAspect
        view.setItems([.back, video])
        view.setCenterIndex(1, animated: false)
        view.layout()

        let covers = try XCTUnwrap(view.layer?.sublayers?.first { !($0 is CATextLayer) }?.sublayers)
        let shapes = covers.map { $0.bounds.width / $0.bounds.height }.sorted()
        XCTAssertEqual(shapes.count, 2)
        XCTAssertEqual(shapes[0], 1, accuracy: 0.001)
        XCTAssertEqual(shapes[1], LibraryArtItem.videoAspect, accuracy: 0.001)
        XCTAssertLessThan(covers.map(\.bounds.width).max()!, view.bounds.width)
    }

    /// A YouTube video's art is fitted whole into its 16:9 cover, never cropped; square art still fills.
    func testWideArtIsFittedWholeNotCropped() throws {
        let art = NSImage(size: NSSize(width: 16, height: 9), flipped: false) { _ in true }
        let video = LibraryArtItem(id: "video", title: "Video", subtitle: "", cachedArtwork: { art }, art: nil,
                                   artAspect: LibraryArtItem.videoAspect)
        let square = LibraryArtItem(id: "square", title: "Square", subtitle: "", cachedArtwork: { art }, art: nil)
        XCTAssertEqual(video.artGravity, .resizeAspect)
        XCTAssertEqual(square.artGravity, .resizeAspectFill)

        let view = CoverFlowView()
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        view.setItems([video])
        view.setCenterIndex(0, animated: false)
        view.layout()

        let covers = try XCTUnwrap(view.layer?.sublayers?.first { !($0 is CATextLayer) }?.sublayers)
        XCTAssertEqual(covers.map(\.contentsGravity), [.resizeAspect])
    }

    /// A rebuild that only changes the busy state keeps the art; another source for the item loads again.
    func testRebuildKeepsTheArtOfAnItemWithTheSameSource() async {
        let art = NSImage(size: NSSize(width: 16, height: 9), flipped: false) { _ in true }
        var loads: [String] = []
        func item(key: String, busy: LibraryArtBusy? = nil) -> LibraryArtItem {
            let source = LibraryRowThumbnails.Source.item(key: key, server: nil, owner: self) { @MainActor in
                loads.append(key)
                return art
            }
            return LibraryArtItem(id: "video", title: "Video", subtitle: "", cachedArtwork: { nil }, art: source, busy: busy)
        }
        let view = CoverFlowView()
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        func show(_ item: LibraryArtItem) async {
            view.setItems([item])
            view.layout()
            try? await Task.sleep(for: .milliseconds(100))
        }
        await show(item(key: "a"))
        await show(item(key: "a", busy: .indeterminate))
        XCTAssertEqual(loads, ["a"])
        await show(item(key: "b"))
        XCTAssertEqual(loads, ["a", "b"])
    }

    func testBelowCoverLabelPlacementMovesTitleAboveBottomBand() throws {
        let view = CoverFlowView()
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        view.setItems(items(count: 1))
        view.layout()

        let titleLayer = try XCTUnwrap(
            view.layer?.sublayers?.compactMap { $0 as? CATextLayer }
                .first(where: { ($0.string as? String) == "Item 0" })
        )
        let bottomBandY = titleLayer.frame.minY

        view.labelPlacement = .belowCenteredCover
        view.layout()

        XCTAssertGreaterThan(titleLayer.frame.minY, bottomBandY + 20)
    }
}
