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
        XCTAssertEqual(areas.count, 16)
        XCTAssertTrue(areas[6].text().hasPrefix("60 Hz: "), areas[6].text())
        XCTAssertTrue(areas[15].text().hasPrefix("16 kHz: "), areas[15].text())
        assertApart(areas)
    }

    func testThePlaylistsTooltipsFollowItsStyleAndLeaveTheRowsAlone() {
        for size in [NSSize(width: 275, height: 116), NSSize(width: 500, height: 300)] {
            let winamp = ClassicTooltips.playlistAreas(size: size, closeWidth: Editor.closeWidth, winampStyle: true)
            XCTAssertEqual(winamp.count, Editor.Control.allCases.count + 2)
            assertApart(winamp)
            let rows = NSRect(x: 12, y: 20, width: size.width - 12 - Editor.rightBorder, height: size.height - 20 - Editor.barHeight)
            XCTAssertFalse(winamp.contains { $0.rect.intersects(rows) })
            XCTAssertEqual(ClassicTooltips.playlistAreas(size: size, closeWidth: 20, winampStyle: false).map { $0.text() }, ["Close"])
        }
    }

    /// The strips' controls have the texts of the full windows', and the roll-up button's says the opposite.
    func testTheWindowshadeStripsTooltips() {
        for (window, width, count) in [(ClassicShadeWindow.main, CGFloat(275), 11), (.equalizer, 275, 4), (.playlist, 400, 2)] {
            let areas = ClassicTooltips.shadeAreas(of: window, width: width)
            XCTAssertEqual(areas.count, count, "\(window)")
            XCTAssertEqual(areas.count, SkinElements.Windowshade.controls(of: window, width: width).count)
            XCTAssertTrue(areas.contains { $0.text() == "Roll Down" })
            assertApart(areas)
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

    /// The areas AppKit gets are the ones the clicks land in, by each view's own click conversion, at
    /// several sizes and shapes of the window.
    func testAreasSitWhereTheClicksLand() {
        for size in [NSSize(width: 275, height: 116), NSSize(width: 550, height: 232), NSSize(width: 700, height: 232),
                     NSSize(width: 344, height: 400)] {
            let main = MainWindowView(frame: NSRect(origin: .zero, size: size))
            for area in ClassicTooltips.mainWindowAreas {
                check(area, main.exactViewRect(forSkinRect: area.rect), height: 116, main.convertToOriginalCoordinates)
            }
            let equalizer = EQView(frame: NSRect(origin: .zero, size: size))
            for area in equalizer.tooltipAreas {
                check(area, equalizer.viewRect(area.rect), height: 116, equalizer.convertToOriginalCoordinates)
            }
        }
    }

    private func check(_ area: ClassicTooltips.Area, _ rect: NSRect, height: CGFloat, _ click: (NSPoint) -> NSPoint) {
        for corner in [NSPoint(x: rect.minX, y: rect.maxY), NSPoint(x: rect.maxX, y: rect.minY)] {
            let point = click(corner), top = corner.y == rect.maxY
            XCTAssertEqual(point.x, top ? area.rect.minX : area.rect.maxX, accuracy: 0.01, area.text())
            XCTAssertEqual(height - point.y, top ? area.rect.minY : area.rect.maxY, accuracy: 0.01, area.text())
        }
    }

    /// The playlist's too, down to a window shorter than the skin's 116 at the main window's scale.
    func testThePlaylistPlacesItsTooltipsWhereTheClicksLand() {
        let originalMode = WindowManager.shared.uiMode
        WindowManager.shared.uiMode = .classic
        defer { WindowManager.shared.uiMode = originalMode }
        for size in [NSSize(width: 344, height: 145), NSSize(width: 700, height: 500), NSSize(width: 344, height: 100)] {
            let view = PlaylistView(frame: NSRect(origin: .zero, size: size))
            for area in ClassicTooltips.playlistAreas(size: view.effectiveWindowSize, closeWidth: 12, winampStyle: true) {
                let rect = view.viewRect(area.rect)
                let corner = view.convertToSkinCoordinates(NSPoint(x: rect.minX, y: rect.maxY))
                XCTAssertEqual(corner.x, area.rect.minX, accuracy: 0.01, area.text())
                XCTAssertEqual(corner.y, area.rect.minY, accuracy: 0.01, area.text())
            }
        }
    }

    func testTheTransportSaysWhatItDoesToAVideo() {
        XCTAssertEqual(ClassicTooltips.text(for: .previous, video: false), "Previous (Z)")
        XCTAssertEqual(ClassicTooltips.text(for: .previous, video: true), "Back 10 Seconds (Z)")
        XCTAssertEqual(ClassicTooltips.text(for: .play, video: true), "Play/Pause (X)")
        XCTAssertEqual(ClassicTooltips.text(for: .next, video: true), "Forward 10 Seconds (B)")
    }

    /// Areas that move are placed again; a layout that moves nothing keeps them, or none would ever show.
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
        for _ in 0..<3 { tooltips.place(areas, on: view) { $0 } }
        XCTAssertEqual([view.added, view.removed], [areas.count, 0])
        tooltips.place(areas, on: view) { $0.offsetBy(dx: 1, dy: 0) }
        XCTAssertEqual([view.added, view.removed], [areas.count * 2, areas.count])
    }
}
