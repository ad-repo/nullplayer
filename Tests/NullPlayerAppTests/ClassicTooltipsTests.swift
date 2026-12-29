import XCTest
@testable import NullPlayer

/// Classic skins' tooltips: every control has one, where it is drawn and clicked at any size.
@MainActor
final class ClassicTooltipsTests: XCTestCase {
    typealias Editor = SkinElements.Playlist.Editor

    private func assertApart(_ areas: [ClassicTooltips.Area], file: StaticString = #filePath, line: UInt = #line) {
        for (i, a) in areas.enumerated() {
            XCTAssertFalse(a.text().isEmpty, file: file, line: line)
            for b in areas[(i + 1)...] {
                XCTAssertFalse(a.rect.intersects(b.rect), "\(a.text()) overlaps \(b.text())", file: file, line: line)
            }
        }
    }

    func testEveryMainWindowControlHasATooltipOfItsOwn() {
        let areas = ClassicTooltips.mainWindowAreas
        // All but the resize grip, which overlaps the logo.
        XCTAssertEqual(areas.count, RegionManager.shared.mainWindowRegions.count - 1)
        XCTAssertEqual(Set(areas.map { $0.text() }).count, areas.count)
        assertApart(areas)
    }

    func testTheEqualizersTooltips() {
        let view = EQView(frame: NSRect(origin: .zero, size: Skin.baseEQSize))
        let areas = view.tooltipAreas
        XCTAssertEqual(areas.count, 15)
        XCTAssertTrue(areas[5].text().hasPrefix("60 Hz: "), areas[5].text())
        XCTAssertTrue(areas[14].text().hasPrefix("16 kHz: "), areas[14].text())
        assertApart(areas)
    }

    func testThePlaylistsTooltipsFollowItsStyleAndLeaveTheRowsAlone() {
        for size in [NSSize(width: 275, height: 116), NSSize(width: 500, height: 300)] {
            let winamp = ClassicTooltips.playlistAreas(size: size, closeWidth: Editor.closeWidth, winampStyle: true)
            XCTAssertEqual(winamp.count, Editor.Control.allCases.count + 1)
            assertApart(winamp)
            let rows = NSRect(x: 12, y: 20, width: size.width - 12 - Editor.rightBorder, height: size.height - 20 - Editor.barHeight)
            XCTAssertFalse(winamp.contains { $0.rect.intersects(rows) })
            XCTAssertEqual(ClassicTooltips.playlistAreas(size: size, closeWidth: 20, winampStyle: false).map { $0.text() }, ["Close"])
        }
    }

    func testValues() {
        XCTAssertEqual(ClassicTooltips.volume(0.6), "Volume: 60%")
        XCTAssertEqual(ClassicTooltips.balance(0.001), "Balance: Center")
        XCTAssertEqual(ClassicTooltips.balance(-0.3), "Balance: 30% Left")
        XCTAssertEqual(ClassicTooltips.balance(1), "Balance: 100% Right")
        XCTAssertEqual(ClassicTooltips.position(83, of: 3700), "Position: 1:23 / 1:01:40")
        XCTAssertEqual(ClassicTooltips.position(83, of: 0), "Position")
        XCTAssertEqual(ClassicTooltips.gain("Preamp", -0.04), "Preamp: 0 dB")
        XCTAssertEqual(ClassicTooltips.gain("1 kHz", 3.25), "1 kHz: +3.3 dB")
        XCTAssertEqual(ClassicTooltips.gain("1 kHz", -12), "1 kHz: -12.0 dB")
    }

    /// The area AppKit gets is the one the click lands in, at any size and shape of the window.
    func testAreasSitOverTheControlsAtAnySize() {
        let play = RegionManager.shared.hitRect(for: .play)!
        for size in [Skin.baseMainSize, NSSize(width: 550, height: 232), NSSize(width: 700, height: 232)] {
            let view = MainWindowView(frame: NSRect(origin: .zero, size: size))
            let rect = ClassicTooltips.viewRect(play, of: Skin.baseMainSize, in: view.bounds)
            let scale = min(size.width / 275, size.height / 116)
            XCTAssertEqual(rect.width, play.width * scale, accuracy: 0.01)
            XCTAssertEqual(rect.minX, (size.width - 275 * scale) / 2 + play.minX * scale, accuracy: 0.01)
            XCTAssertEqual(rect.maxY, size.height - play.minY * scale, accuracy: 0.01)
        }
    }

    /// A resize moves the tooltips; a layout that moves nothing keeps them, or none would ever show.
    func testAViewPlacesItsTooltipsAgainOnlyWhenTheyMove() {
        final class CountingView: NSView {
            var added = 0, removed = 0
            override func addToolTip(_ rect: NSRect, owner: Any, userData: UnsafeMutableRawPointer?) -> NSView.ToolTipTag {
                added += 1
                return super.addToolTip(rect, owner: owner, userData: userData)
            }
            override func removeToolTip(_ tag: NSView.ToolTipTag) {
                removed += 1
                super.removeToolTip(tag)
            }
        }
        let view = CountingView(frame: NSRect(origin: .zero, size: Skin.baseMainSize))
        let tooltips = ClassicTooltips(), areas = ClassicTooltips.mainWindowAreas
        for _ in 0..<3 { tooltips.place(areas, of: Skin.baseMainSize, on: view) }
        XCTAssertEqual([view.added, view.removed], [areas.count, 0])
        view.setFrameSize(NSSize(width: 550, height: 232))
        tooltips.place(areas, of: Skin.baseMainSize, on: view)
        XCTAssertEqual([view.added, view.removed], [areas.count * 2, areas.count])
    }
}
