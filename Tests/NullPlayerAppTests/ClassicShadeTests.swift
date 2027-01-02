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
        let main: [(CGFloat, Shade.Control)] = [(10, .button(.menu)), (170, .button(.previous)), (180, .button(.play)), (189, .button(.pause)), (201, .button(.stop)),
                                                (208, .button(.next)), (218, .button(.eject)), (234, .position), (242.5, .position), (248, .button(.minimize)), (258, .button(.shade)), (268, .button(.close))]
        for (x, control) in main {
            XCTAssertEqual(Shade.control(at: NSPoint(x: x, y: 7), of: .main, width: 275), control)
        }
        XCTAssertNil(Shade.control(at: NSPoint(x: 100, y: 7), of: .main, width: 275), "the rest drags the window")
        XCTAssertEqual(Shade.control(at: NSPoint(x: 110, y: 7), of: .equalizer, width: 275), .volume)
        XCTAssertEqual(Shade.control(at: NSPoint(x: 185, y: 7), of: .equalizer, width: 275), .balance)
        XCTAssertEqual(Shade.control(at: NSPoint(x: 383, y: 7), of: .playlist, width: 400), .button(.shade))
        XCTAssertEqual(Shade.control(at: NSPoint(x: 393, y: 7), of: .playlist, width: 400), .button(.close))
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
        XCTAssertEqual(SkinRenderer.truncated("1. Song", toFit: 100), "1. SONG")
        XCTAssertEqual(SkinRenderer.truncated("1. A Longer Song", toFit: 50), "1. A LO...")
        XCTAssertEqual(SkinRenderer.truncated("1. Song", toFit: -5), "")
        XCTAssertEqual(SkinRenderer.truncated("1. Straße", toFit: 50), "1. STRASSE")
        XCTAssertEqual(SkinRenderer.truncated("1. Straßen", toFit: 50), "1. STRA...", "drawn in capitals, where it is longer")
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
            wm.audioEngine.currentTrackStorage = nil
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
            XCTAssertEqual(playlist.frame.height, 35, accuracy: 1)
            wm.uiScaleLevel = .p100

            // Ending a drag runs the stack repair, which grew a short main window to its full height.
            wm.windowWillStartDragging(main, fromTitleBar: true)
            wm.windowDidFinishDragging(main)
            assertStacked("a drag")

            for kind in ClassicShadeWindow.allCases { wm.setRolledUp(false, kind) }
            assertStacked("down")
            // Bottom up as well: a window two below the one that rolls down has to follow too.
            for kind in ClassicShadeWindow.allCases { wm.setRolledUp(true, kind) }
            for kind in ClassicShadeWindow.allCases.reversed() {
                wm.setRolledUp(false, kind)
                assertStacked("\(kind) down")
            }
            for (window, frame) in zip([main, eq, playlist], full) {
                XCTAssertEqual(window.frame.height, frame.height, accuracy: 1)
                XCTAssertFalse(window.contentView is ClassicShadeView)
            }
        }
    }

    /// The next launch: the windows are made anew, and come up rolled up.
    /// A UI Size change gives the main window and equalizer their standard shape, so one whose edges had been
    /// dragged must not go back to its old height; the playlist's strip has the height it is drawn at.
    func testAWindowWithDraggedEdgesKeepsItsShape() throws {
        try withClassicWindows {
            let (main, eq, playlist) = try openStack()
            let standard = main.frame.size
            main.setFrame(NSRect(origin: main.frame.origin, size: NSSize(width: standard.width * 2, height: standard.height * 2)),
                          display: false)
            wm.setRolledUp(true, .playlist)
            XCTAssertEqual(playlist.frame.height, 35, accuracy: 1)
            XCTAssertEqual(wm.shadedHeight(.playlist, full: 200), 35, accuracy: 0.6)

            wm.setRolledUp(true, .main)
            wm.uiScaleLevel = .p150
            wm.setRolledUp(false, .main)
            XCTAssertEqual(main.frame.width, standard.width * 1.5, accuracy: 1)
            XCTAssertEqual(main.frame.height, standard.height * 1.5, accuracy: 1)
            XCTAssertEqual(eq.frame.maxY, main.frame.minY, accuracy: 1)
        }
    }

    /// The rows are out of sight, so a Delete meant for nothing in particular must not remove one.
    func testThePlaylistStripLeavesItsRowsAlone() throws {
        final class KeyView: NSView {
            var keys: [UInt16] = []
            override func keyDown(with event: NSEvent) { keys.append(event.keyCode) }
        }
        for (kind, passed) in [(ClassicShadeWindow.playlist, [UInt16(7)]), (.main, [7, 51, 117])] {
            let full = KeyView(), strip = ClassicShadeView(kind: kind, fullView: full) { _ in }
            for code: UInt16 in [7, 51, 117] {
                strip.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                                   windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                                                   isARepeat: false, keyCode: code)))
            }
            XCTAssertEqual(full.keys, passed, "\(kind)")
        }
    }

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

    /// The stack repair a drag ends with reaches further than a strip is high: it pulled the equalizer docked
    /// under a rolled-up playlist over it, and swapped the two rolled up.
    func testTheRepairLeavesWhatIsDockedUnderAStrip() throws {
        try withClassicWindows {
            let (main, eq, playlist) = try openStack()
            wm.isSnappingWindow = true
            playlist.setFrameTopLeftPoint(NSPoint(x: main.frame.minX, y: main.frame.minY))
            eq.setFrameTopLeftPoint(NSPoint(x: main.frame.minX, y: playlist.frame.minY))
            wm.isSnappingWindow = false
            for kind in [ClassicShadeWindow.playlist, .equalizer] {
                wm.setRolledUp(true, kind)
                wm.windowWillStartDragging(main, fromTitleBar: true)
                wm.windowDidFinishDragging(main)
                XCTAssertEqual(playlist.frame.maxY, main.frame.minY, accuracy: 1, "\(kind) up")
                XCTAssertEqual(eq.frame.maxY, playlist.frame.minY, accuracy: 1, "\(kind) up")
            }
        }
        // A strip's own small gap is still closed.
        let main = NSRect(x: 0, y: 500, width: 344, height: 145)
        let strip = NSRect(x: 0, y: 500 - 5 - 17.5, width: 344, height: 17.5)
        let repaired = AppStateManager.repairClassicCenterStackFrames(mainFrame: main, frames: [.playlist: strip], scale: 1, stripHeight: 17.5)
        XCTAssertEqual(repaired.frames[.playlist]?.maxY, main.minY)
    }

    // MARK: - The strips' own behaviour

    private func controller(_ kind: ClassicShadeWindow) throws -> ClassicShadeController {
        let controller: Any? = switch kind {
        case .main: wm.mainWindowController
        case .equalizer: wm.equalizerWindowController
        case .playlist: wm.playlistWindowController
        }
        return try XCTUnwrap(controller as? ClassicShadeController)
    }

    private func controls(_ strip: ClassicShadeView) throws -> [NSAccessibilityElement] {
        try XCTUnwrap(strip.accessibilityChildren() as? [NSAccessibilityElement])
    }

    /// Gives the engine a song with a length and nothing to play.
    private func playASong(lasting seconds: TimeInterval) {
        wm.audioEngine.currentTrackStorage = Track(url: URL(fileURLWithPath: "/nonexistent.wav"), title: "Song", duration: seconds,
                                            cueStartOffset: 0, cueEndOffset: seconds)
    }

    private func seekValue(_ strip: ClassicShadeView) throws -> Double {
        let slider = try controls(strip).first { $0.accessibilityLabel() == "Seek" }
        return try XCTUnwrap(slider?.accessibilityValue() as? NSNumber).doubleValue
    }

    private func mouse(_ type: NSEvent.EventType, at x: CGFloat, on strip: ClassicShadeView) throws -> NSEvent {
        let window = try XCTUnwrap(strip.window)
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x * strip.bounds.width / Shade.width, y: 8), modifierFlags: [],
                                                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                clickCount: 1, pressure: 1))
    }

    /// The engine goes on reporting the time from before a seek for a moment, which threw the thumb back.
    func testATimeFromBeforeASeekDoesNotMoveTheThumbBack() throws {
        try withClassicWindows {
            _ = try openStack()
            wm.setRolledUp(true, .main)
            let strip = try controller(.main).shadeView
            playASong(lasting: 100)
            strip.updateTime(current: 10, duration: 100)
            XCTAssertEqual(try seekValue(strip), 0.1, accuracy: 0.001)

            strip.mouseDown(with: try mouse(.leftMouseDown, at: 238, on: strip))
            strip.mouseUp(with: try mouse(.leftMouseUp, at: 238, on: strip))
            let sought = try seekValue(strip)
            XCTAssertGreaterThan(sought, 0.5)
            strip.updateTime(current: 11, duration: 100)
            XCTAssertEqual(try seekValue(strip), sought, "a stale time")
            Thread.sleep(forTimeInterval: 0.35)
            strip.updateTime(current: 80, duration: 100)
            XCTAssertEqual(try seekValue(strip), 0.8, accuracy: 0.001)

            strip.mouseDown(with: try mouse(.leftMouseDown, at: 238, on: strip))
            strip.mouseUp(with: try mouse(.leftMouseUp, at: 238, on: strip))
            wm.mainWindowController?.clearVideoTrackInfo()
            XCTAssertEqual(try seekValue(strip), 0, "a video that ends right after a seek is cleared")
        }
    }

    /// A song that starts during the drag and has no known length can't be sought in: no time is made up from the old one.
    func testADragOverASongOfUnknownLengthSeeksNothing() throws {
        try withClassicWindows {
            _ = try openStack()
            wm.setRolledUp(true, .main)
            let strip = try controller(.main).shadeView
            strip.updateTime(current: 10, duration: 100)
            strip.mouseDown(with: try mouse(.leftMouseDown, at: 238, on: strip))
            XCTAssertGreaterThan(try seekValue(strip), 0.5)
            XCTAssertEqual(wm.audioEngine.duration, 0, "nothing with a length plays")
            strip.mouseUp(with: try mouse(.leftMouseUp, at: 238, on: strip))
            XCTAssertEqual(try seekValue(strip), 0)
            strip.updateTime(current: 1, duration: 200)
            XCTAssertEqual(try seekValue(strip), 0.005, accuracy: 0.0001, "the next time is not held back as after a seek")
        }
    }

    /// Paused, no more levels come, so the bars there are stay, on the way up as on the way down.
    func testTheBarsStayThroughRollingUpAndDown() throws {
        let defaults = UserDefaults.standard, key = MainWindowVisMode.classicDefaultsKey
        let saved = defaults.object(forKey: key)
        defer { defaults.set(saved, forKey: key) }
        // With the mode Off a strip has no bars to keep.
        defaults.set(MainWindowVisMode.spectrum.rawValue, forKey: key)
        try withClassicWindows {
            _ = try openStack()
            wm.audioEngine.state = .paused
            defer { wm.audioEngine.state = .stopped }
            let main = try XCTUnwrap(wm.mainWindowController), view = try XCTUnwrap(controller(.main).fullView as? MainWindowView)
            main.updateSpectrum(Array(repeating: 0.9, count: 75))
            wm.setRolledUp(true, .main)
            let strip = try controller(.main).shadeView
            func picture() throws -> CFData { try XCTUnwrap(strip.displayedPicture()?.dataProvider?.data) }
            let paused = try picture()
            main.updateSpectrum(Array(repeating: 0, count: 75))
            XCTAssertNotEqual(paused, try picture(), "the strip showed the bars from before")
            main.updateSpectrum(Array(repeating: 0.2, count: 75))
            wm.setRolledUp(false, .main)
            XCTAssertEqual(view.spectrumLevels, Array(repeating: 0.2, count: 75))
        }
    }

    /// Search Skins pictures the main window as the shown skin's preview; a strip is no picture of a skin.
    func testAStripIsNotSavedAsTheSkinsPreview() async throws {
        try XCTSkipIf(wm.mainWindowController != nil, "another test left its windows open")
        let mode = wm.uiMode
        wm.uiMode = .classic
        wm.showMainWindow()
        let skin = SkinCatalog.LocalSkin(mode: .classic, row: NSMenuItem(title: "Windowshade test \(UUID().uuidString)", action: nil, keyEquivalent: ""),
                                         classicFile: nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("\(skin.previewKey).png")
        defer {
            try? FileManager.default.removeItem(at: folder)
            wm.classicFullHeights = [:]
            wm.teardownModeDependentWindows()
            wm.uiMode = mode
        }
        wm.setRolledUp(true, .main)
        await SkinPreviewStore.saveShownSkin(of: skin, in: folder)
        XCTAssertNil(SkinPreviewStore.cached(key: skin.previewKey))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))

        wm.setRolledUp(false, .main)
        await SkinPreviewStore.saveShownSkin(of: skin, in: folder)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "at full height it is")
    }

    /// The strip is told the time in Classic whether it shows or not, so a time that is no number must not trap.
    func testATimeThatIsNoNumberIsIgnored() throws {
        try withClassicWindows {
            _ = try openStack()
            wm.setRolledUp(true, .main)
            let strip = try controller(.main).shadeView
            strip.updateTime(current: 10, duration: 100)
            for time in [TimeInterval.nan, .infinity, -.infinity] {
                strip.updateTime(current: time, duration: 100)
                XCTAssertEqual(try seekValue(strip), 0.1, accuracy: 0.001)
            }
            strip.updateTime(current: 10, duration: .infinity)
            XCTAssertEqual(try seekValue(strip), 0, "nothing to seek in")
        }
    }

    func testTheStripsControlsAreAccessible() throws {
        try withClassicWindows {
            _ = try openStack()
            let labels = [
                ["Close", "Roll Down", "Minimize", "Visualizations", "Previous", "Play", "Pause", "Stop", "Next", "Open File", "Seek"],
                ["Close", "Roll Down", "Volume", "Balance"],
                ["Close", "Roll Down"],
            ]
            for (kind, labels) in zip(ClassicShadeWindow.allCases, labels) {
                wm.setRolledUp(true, kind)
                let strip = try controller(kind).shadeView, window = try XCTUnwrap(strip.window)
                let elements = try controls(strip)
                XCTAssertEqual(elements.map { $0.accessibilityLabel() }, labels)
                XCTAssertEqual(Set(elements.compactMap { $0.accessibilityIdentifier() }).count, elements.count)
                for element in elements {
                    XCTAssertTrue(window.frame.insetBy(dx: -1, dy: -1).contains(element.accessibilityFrame()), element.accessibilityLabel() ?? "")
                }
            }
        }
    }

    /// A screen reader presses the buttons and steps the sliders, with the element it was handed first.
    func testAScreenReaderWorksTheStripsControls() throws {
        try withClassicWindows {
            _ = try openStack()
            let engine = wm.audioEngine, volume = engine.volume, balance = engine.balance
            defer { (engine.volume, engine.balance) = (volume, balance) }
            @MainActor func control(_ label: String, of kind: ClassicShadeWindow) throws -> NSAccessibilityElement {
                let elements = try controls(controller(kind).shadeView)
                return try XCTUnwrap(elements.first { $0.accessibilityLabel() == label })
            }
            func value(_ element: NSAccessibilityElement) throws -> Double {
                try XCTUnwrap(element.accessibilityValue() as? NSNumber).doubleValue
            }
            ClassicShadeWindow.allCases.forEach { wm.setRolledUp(true, $0) }

            let volumeSlider = try control("Volume", of: .equalizer), balanceSlider = try control("Balance", of: .equalizer)
            (engine.volume, engine.balance) = (0.5, 0)
            XCTAssertTrue(volumeSlider.accessibilityPerformIncrement())
            XCTAssertEqual(try value(volumeSlider), 0.55, accuracy: 0.001)
            XCTAssertTrue(volumeSlider.accessibilityPerformDecrement())
            XCTAssertTrue(balanceSlider.accessibilityPerformDecrement())
            XCTAssertEqual(engine.volume, 0.5, accuracy: 0.001)
            XCTAssertEqual(try value(balanceSlider), 0.45, accuracy: 0.001)

            playASong(lasting: 100)
            let strip = try controller(.main).shadeView, seek = try control("Seek", of: .main)
            strip.updateTime(current: 10, duration: 100)
            XCTAssertTrue(seek.accessibilityPerformIncrement())
            XCTAssertEqual(try value(seek), 0.15, accuracy: 0.001)
            XCTAssertFalse(seek.accessibilityPerformPress(), "a slider has no press")

            for kind in ClassicShadeWindow.allCases {
                XCTAssertTrue(try control("Roll Down", of: kind).accessibilityPerformPress())
                XCTAssertFalse(wm.isRolledUp(kind))
            }
        }
        var pressed: [ButtonType] = []
        let strip = ClassicShadeView(kind: .main, fullView: NSView()) { pressed.append($0) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 275, height: 14), styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = strip
        for element in try controls(strip) where !["Roll Down", "Seek"].contains(element.accessibilityLabel()) {
            XCTAssertTrue(element.accessibilityPerformPress())
        }
        XCTAssertEqual(pressed, [.close, .minimize, .menu, .previous, .play, .pause, .stop, .next, .eject])
    }

    /// Right-clicking a strip opens the menu its full window has.
    func testAStripHasItsFullWindowsMenu() throws {
        let shared = SourcePlaylistMenu.shared
        SourcePlaylistMenu.shared = SourcePlaylistMenu(playlists: SourcePlaylists(engine: wm.audioEngine, list: { _ in [] }))
        defer { SourcePlaylistMenu.shared = shared }
        try withClassicWindows {
            _ = try openStack()
            ClassicShadeWindow.allCases.forEach { wm.setRolledUp(true, $0) }
            for kind in ClassicShadeWindow.allCases {
                let strip = try controller(kind).shadeView, full = try controller(kind).fullView
                let event = try mouse(.rightMouseDown, at: 100, on: strip)
                XCTAssertEqual(strip.menu(for: event)?.items.map(\.title), full.menu(for: event)?.items.map(\.title), "\(kind)")
            }
            let playlist = try controller(.playlist).shadeView
            XCTAssertEqual(playlist.menu(for: try mouse(.rightMouseDown, at: 100, on: playlist))?.items.first?.title, "Play")
        }
    }

    /// Each strip has art for a window in front and one behind.
    func testTheMainStripIsRedrawnWhenItsWindowGainsOrLosesKey() throws {
        try withClassicWindows {
            let main = try openStack().main
            wm.setRolledUp(true, .main)
            let layer = try XCTUnwrap(controller(.main).shadeView.layer)
            for name in [NSWindow.didResignKeyNotification, NSWindow.didBecomeKeyNotification] {
                layer.displayIfNeeded()
                XCTAssertFalse(layer.needsDisplay())
                NotificationCenter.default.post(name: name, object: main)
                XCTAssertTrue(layer.needsDisplay(), name.rawValue)
            }
        }
    }

    /// A strip's art is looked at once for each state, not at every draw.
    func testAStripsArtIsLookedAtOnce() {
        final class Sheet: NSImage {
            var looks = 0
            override func cgImage(forProposedRect rect: UnsafeMutablePointer<NSRect>?, context: NSGraphicsContext?,
                                  hints: [NSImageRep.HintKey: Any]?) -> CGImage? {
                looks += 1
                return super.cgImage(forProposedRect: rect, context: context, hints: hints)
            }
        }
        let sheet = Sheet(size: NSSize(width: 275, height: 60), flipped: false) { NSColor.white.setFill(); $0.fill(); return true }
        for strip in [Shade.Equalizer.active, Shade.Equalizer.inactive, Shade.Equalizer.active, Shade.Equalizer.inactive] {
            XCTAssertGreaterThan(SkinRenderer.stripField(of: sheet, strip: strip, controls: strip).brightness, 0.9)
        }
        XCTAssertEqual(sheet.looks, 2)
    }

    /// #1305: the tiles of the rolled-up playlist meet on whole device pixels, whatever the UI Size and the display.
    func testThePlaylistStripHasNoSeams() throws {
        let art: [UInt8] = [90, 85, 130, 255]
        let sheet = try WMPSkinTestSupport.image(premultipliedRGBA: (0..<280 * 186).flatMap { _ in art }, width: 280, height: 186)
        let skin = Skin(main: nil, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil, posbar: nil,
                        shufrep: nil, text: nil, titlebar: nil, volume: nil, balance: nil, eqmain: nil, eqEx: nil,
                        pledit: NSImage(cgImage: sheet, size: NSSize(width: 280, height: 186)), gen: nil, genFont: nil,
                        libraryWindow: nil, nullPlayerLogo: nil, playlistColors: .default, visColors: [], regions: nil, cursors: [:])
        for zoom in [1, 1.25, 1.24, 1.375, 1.5625, 1.875, 2.5] as [CGFloat] {
            for backing in [1, 2] as [CGFloat] {
                let scale = zoom * backing, width = Int(400 * scale), height = Int((Shade.height * scale).rounded())
                let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.translateBy(x: 0, y: CGFloat(height))
                context.scaleBy(x: scale, y: -CGFloat(height) / Shade.height)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                SkinRenderer(skin: skin).drawWindowshade(.playlist, state: .init(), width: CGFloat(width) / scale, in: context)
                NSGraphicsContext.restoreGraphicsState()
                let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
                // Across every join, up to the corner's buttons.
                let seams = (0..<width - Int(45 * scale)).filter { x in
                    [0, height / 2, height - 1].contains { y in (0..<4).contains { abs(Int(bytes[(y * width + x) * 4 + $0]) - Int(art[$0])) > 1 } }
                }
                XCTAssertEqual(seams, [], "at \(zoom), \(backing)x")
            }
        }
    }

    func testAnOlderSessionHasNothingRolledUp() throws {
        let data = try JSONEncoder().encode(AppStateManager.AppState.fixture())
        XCTAssertNil(try JSONDecoder().decode(AppStateManager.AppState.self, from: data).rolledUpWindows)
    }
}
