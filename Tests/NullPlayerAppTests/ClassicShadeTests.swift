import AppKit
import XCTest
@testable import NullPlayer

/// Windowshade mode: the Classic main window, equalizer and playlist rolled up into 14px strips.
@MainActor
final class ClassicShadeTests: XCTestCase {
    private typealias Shade = SkinElements.Windowshade

    // MARK: - Geometry

    /// Every button answers on its own glyph, at the places skins' sheets draw them.
    func testButtonsAreWhereTheArtDrawsThem() {
        let main: [(CGFloat, Shade.Control)] = [(10, .menu), (170, .previous), (180, .play), (189, .pause), (201, .stop),
                                                (208, .next), (218, .eject), (234, .position), (248, .minimize), (258, .shade), (268, .close)]
        for (x, control) in main {
            XCTAssertEqual(Shade.control(at: NSPoint(x: x, y: 7), of: .main, width: 275), control)
        }
        XCTAssertNil(Shade.control(at: NSPoint(x: 100, y: 7), of: .main, width: 275), "the rest drags the window")
        XCTAssertEqual(Shade.control(at: NSPoint(x: 110, y: 7), of: .equalizer, width: 275), .volume)
        XCTAssertEqual(Shade.control(at: NSPoint(x: 185, y: 7), of: .equalizer, width: 275), .balance)
        XCTAssertEqual(Shade.control(at: NSPoint(x: 383, y: 7), of: .playlist, width: 400), .shade)
        XCTAssertEqual(Shade.control(at: NSPoint(x: 393, y: 7), of: .playlist, width: 400), .close)
    }

    func testAThumbStandsUnderThePointerThatPutItThere() {
        let track = Shade.Equalizer.volume
        for x in stride(from: track.minX + 2, to: track.maxX - 2, by: 5) {
            XCTAssertEqual(Shade.thumbRect(in: track, value: Shade.value(at: x, in: track)).midX, x, accuracy: 0.6)
        }
        XCTAssertEqual(Shade.value(at: 0, in: track), 0)
        XCTAssertEqual(Shade.value(at: 999, in: track), 1)
        XCTAssertEqual(Shade.thumb(Shade.Main.positionThumbs, value: 1), Shade.Main.positionThumbs[2])
    }

    func testALongTitleIsCutToTheStrip() {
        XCTAssertEqual(SkinRenderer.truncated("1. Song", toFit: 100), "1. Song")
        XCTAssertEqual(SkinRenderer.truncated("1. A Longer Song", toFit: 50), "1. A Lo...")
        XCTAssertEqual(SkinRenderer.truncated("1. Song", toFit: -5), "")
    }

    /// The bundled Silver skin leaves its strip blank, a gradient from top to bottom, and is given plain buttons.
    func testAStripWithNoButtonsPaintedOnIsTold() {
        func sheet(_ draw: () -> Void) -> NSImage {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 60, pixelsHigh: 10, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            draw()
            NSGraphicsContext.restoreGraphicsState()
            let image = NSImage(size: NSSize(width: 60, height: 10))
            image.addRepresentation(rep)
            return image
        }
        let shaded = {
            for y in 0..<10 {
                NSColor(deviceWhite: 0.6 + CGFloat(y) * 0.04, alpha: 1).setFill()
                NSRect(x: 0, y: y, width: 60, height: 1).fill()
            }
        }
        let all = NSRect(x: 0, y: 0, width: 60, height: 10)
        let blank = SkinRenderer.field(of: sheet(shaded), in: all)
        XCTAssertFalse(blank.hasDetail)
        XCTAssertGreaterThan(blank.brightness, 0.5, "so its buttons are dark")
        XCTAssertTrue(SkinRenderer.field(of: sheet { shaded(); NSColor.black.setFill(); NSRect(x: 20, y: 3, width: 4, height: 4).fill() }, in: all).hasDetail)
    }

    // MARK: - Windows

    private let wm = WindowManager.shared

    private func openStack() throws -> (main: NSWindow, eq: NSWindow, playlist: NSWindow) {
        wm.showMainWindow()
        let main = try XCTUnwrap(wm.mainWindowController?.window)
        main.setFrameTopLeftPoint(NSPoint(x: 300, y: 900))
        wm.showEqualizer()
        wm.showPlaylist()
        return (main, try XCTUnwrap(wm.equalizerWindowController?.window), try XCTUnwrap(wm.playlistWindowController?.window))
    }

    private func withClassicWindows(_ body: () throws -> Void) throws {
        try XCTSkipIf(wm.mainWindowController != nil, "another test left its windows open")
        let mode = wm.uiMode, level = wm.uiScaleLevel
        wm.uiMode = .classic
        wm.uiScaleLevel = .p100
        defer {
            wm.classicFullHeights = [:]
            wm.uiScaleLevel = level
            wm.teardownModeDependentWindows()
            wm.uiMode = mode
        }
        try body()
    }

    /// Rolling up holds the title bar where it is, the windows docked below follow, UI Size keeps the strips
    /// strips, and rolling down puts everything back.
    func testDockedWindowsFollowAStripAndComeBack() throws {
        try withClassicWindows {
            let (main, eq, playlist) = try openStack()
            let full = [main, eq, playlist].map(\.frame)
            func assertStacked(_ message: String) {
                XCTAssertEqual(main.frame.maxY, full[0].maxY, accuracy: 1, message)
                XCTAssertEqual(eq.frame.maxY, main.frame.minY, accuracy: 1, message)
                XCTAssertEqual(playlist.frame.maxY, eq.frame.minY, accuracy: 1, message)
            }
            for kind in ClassicShadeWindow.allCases {
                wm.setRolledUp(true, kind)
                assertStacked("\(kind) up")
            }
            for window in [main, eq, playlist] {
                XCTAssertEqual(window.frame.height, 17.5, accuracy: 0.6)
                XCTAssertTrue(window.contentView is ClassicShadeView)
            }
            wm.uiScaleLevel = .p200
            assertStacked("200%")
            XCTAssertEqual(playlist.frame.height, 35, accuracy: 0.6)
            wm.uiScaleLevel = .p100

            // Ending a drag runs the stack repair, which grew a short main window to its full height.
            wm.windowWillStartDragging(main, fromTitleBar: true)
            wm.windowDidFinishDragging(main)
            assertStacked("a drag")

            for kind in ClassicShadeWindow.allCases { wm.setRolledUp(false, kind) }
            assertStacked("down")
            for (window, frame) in zip([main, eq, playlist], full) {
                XCTAssertEqual(window.frame.height, frame.height, accuracy: 1)
                XCTAssertFalse(window.contentView is ClassicShadeView)
            }
        }
    }

    /// The next launch: the windows are made anew, and come up rolled up.
    func testStripsComeBackAfterARestart() throws {
        try withClassicWindows {
            let before = try openStack()
            ClassicShadeWindow.allCases.forEach { wm.setRolledUp(true, $0) }
            let frames = [before.main, before.eq, before.playlist].map(\.frame)
            var state = AppStateManager.AppState.fixture()
            state.rolledUpWindows = wm.rolledUpWindowsForSaving
            let restored = try JSONDecoder().decode(AppStateManager.AppState.self, from: JSONEncoder().encode(state))

            wm.teardownModeDependentWindows()
            wm.classicFullHeights = [:]
            wm.showMainWindow()
            wm.restoreRolledUpWindows(restored.rolledUpWindows)
            wm.mainWindowController?.window?.setFrame(frames[0], display: false)
            wm.showEqualizer(at: frames[1])
            wm.showPlaylist(at: frames[2])

            let after = [wm.mainWindowController?.window, wm.equalizerWindowController?.window, wm.playlistWindowController?.window]
            XCTAssertEqual(after.map { $0?.frame }, frames)
            for window in after { XCTAssertTrue(window?.contentView is ClassicShadeView) }
            wm.setRolledUp(false, .main)
            XCTAssertEqual(after[0]?.frame.height ?? 0, Skin.mainWindowSize.height, accuracy: 1)
        }
    }

    func testAnOlderSessionHasNothingRolledUp() throws {
        let data = try JSONEncoder().encode(AppStateManager.AppState.fixture())
        XCTAssertNil(try JSONDecoder().decode(AppStateManager.AppState.self, from: data).rolledUpWindows)
    }
}
