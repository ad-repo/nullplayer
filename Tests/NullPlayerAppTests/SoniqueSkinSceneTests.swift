import XCTest
@testable import NullPlayer

final class SoniqueSkinSceneTests: XCTestCase {
    /// A 40×30 navigator frame whose 120×60 drawer sits under it at 0,30 and slides 50 px down, with a knob
    /// at 100,5 and sliders 4×20 at 2,2, 5 apart (all in the drawer's own pixels).
    private func navigator(open: Bool) throws -> SoniqueSkinScene {
        SoniqueSkinScene(skin: try Self.navigatorSkin(), state: .init(mode: .navigator, navDrawerOpen: open))
    }

    /// `navigator`'s skin, with a drawer of another shape or slide.
    static func navigatorSkin(drawer: (Int, Int, Int, Int) = (0, 0, 120, 60), slide: Int = 50) throws -> SoniqueSkin {
        try SoniqueSkinLoader.load(data: navigatorSGF(drawer: drawer, slide: slide))
    }

    static func navigatorSGF(drawer: (Int, Int, Int, Int) = (0, 0, 120, 60), slide: Int = 50) -> Data {
        var entries = SoniqueSkinFixture.complete
        entries[0] = ("/skin.ini", Data("""
            [misc locations]\r\nDRAWER_POS_x=0\r\nDRAWER_POS_y=30\r\n[misc values]\r\nMISC_DRAWER_DISTANCE_TOSLIDE=\(slide)\r
            MISC_DRAWER_SLIDER_ARRAY_POS_x=2\r\nMISC_DRAWER_SLIDER_ARRAY_POS_y=2\r\nMISC_DRAWER_SLIDER_SIZE_x=4\r
            MISC_DRAWER_SLIDER_SIZE_y=20\r\nMISC_DRAWER_SLIDER_PITCH=5\r\n
            """.utf8))
        // Nav regions are cut to the nav picture (`SQ0010`), so it is as large as the drawer.
        entries[1] = ("/jpeg/navigator", SoniqueSkinFixture.jpeg(width: 120, height: 60))
        entries += [("/rgn/nav/drawer", SoniqueSkinFixture.region([drawer])),
                    ("/rgn/nav/dknobamp", SoniqueSkinFixture.region([(100, 5, 110, 15)]))]
        return SoniqueSkinFixture.sgf(entries)
    }

    /// The sliders sit at x 2–101, y 2–22 of the drawer, and the 40×30 console hides what is behind it.
    func testADrawerShowsTheEqualizerWhenHalfItsSlidersShow() throws {
        XCTAssertTrue(SoniqueSkin.defaultSkin.drawsEqualizer)
        XCTAssertTrue(try Self.navigatorSkin().drawsEqualizer)
        XCTAssertFalse(try Self.navigatorSkin(drawer: (0, 0, 15, 11)).drawsEqualizer, "shockwave's: no slider on it")
        XCTAssertTrue(try Self.navigatorSkin(drawer: (0, 0, 50, 60)).drawsEqualizer, "10 of 20")
        XCTAssertFalse(try Self.navigatorSkin(drawer: (0, 0, 48, 60)).drawsEqualizer, "9 of 20")
        XCTAssertFalse(try Self.navigatorSkin(drawer: (0, 0, 60, 60), slide: -30).drawsEqualizer, "8 behind the console")
    }

    /// The console is 40×30 with the drawer's origin at 0,30: a speck 60 px to its right is no part of the
    /// player, and the window is the console's alone. One touching its edge stays.
    func testADrawerThatNeverMeetsTheConsoleIsLeftOut() throws {
        let stray = SoniqueSkinScene(skin: try Self.navigatorSkin(drawer: (100, 40, 115, 51)), state: .init(mode: .navigator))
        XCTAssertNil(stray.drawer)
        XCTAssertEqual([stray.width, stray.height], [40, 30])
        XCTAssertEqual(stray.outline, stray.skin.region(SoniqueSkin.Mode.navigator.frame)?.rects)
        XCTAssertNotNil(SoniqueSkinScene(skin: try Self.navigatorSkin(drawer: (0, 0, 15, 11)), state: .init(mode: .navigator)).drawer)
    }

    /// A point in skin pixels, as the scene hits canvas pixels.
    private func hit(_ scene: SoniqueSkinScene, _ x: Int, _ y: Int) -> SoniqueSkinControl? {
        scene.hit(x: x - scene.canvas.left, y: y - scene.canvas.top).control
    }

    func testTheOpenDrawerSlidesAndItsDialsAreHit() throws {
        let open = try navigator(open: true)
        XCTAssertEqual(hit(open, 4, 30 + 50 + 12), .eqSlider(0))
        XCTAssertEqual(hit(open, 2 + 3 * 5 + 1, 30 + 50 + 12), .eqSlider(3))
        XCTAssertEqual(hit(open, 105, 30 + 50 + 10), .amp)
        // The tab is a press the window acts on (it toggles the drawer), not chassis; the amp,
        // balance and pitch knobs are chassis (decision record Amendment 4).
        XCTAssertTrue(SoniqueSkinControl.drawerTab.isActionable)
        XCTAssertFalse(SoniqueSkinControl.amp.isActionable)
        XCTAssertFalse(SoniqueSkinControl.pitch.isActionable)
    }

    /// A navigator whose 301×228 display sits at 10,20.
    private func console(_ screen: SoniqueSkinNavScreen) throws -> SoniqueSkinScene {
        SoniqueSkinScene(skin: try Self.consoleSkin(), state: .init(mode: .navigator, navScreen: screen))
    }

    static func consoleSkin() throws -> SoniqueSkin {
        var entries = SoniqueSkinFixture.complete
        entries[1] = ("/jpeg/navigator", SoniqueSkinFixture.jpeg(width: 320, height: 260))
        entries[2] = ("/rgn/nav/frame", SoniqueSkinFixture.region([(0, 0, 320, 260)]))
        entries.append(("/rgn/nav/display", SoniqueSkinFixture.region([(10, 20, 311, 248)])))
        return try SoniqueSkinLoader.load(data: SoniqueSkinFixture.sgf(entries))
    }

    func testTheMenuScreenHitsItsItemsFromTheDisplayCorner() throws {
        let menu = try console(.menu)
        XCTAssertEqual(hit(menu, 10 + 50, 20 + 80), .menu(.visualMode))
        XCTAssertEqual(hit(menu, 10 + 30, 20 + 178), .menu(.setup))
        XCTAssertEqual(hit(menu, 10 + 230, 20 + 47), .menu(.spectrum))
        XCTAssertEqual(hit(menu, 10 + 230, 20 + 142), .menu(.about))
        XCTAssertFalse(menu.balls.contains(.back))
    }

    /// The console hides the tab and the sliders behind it, so a click there is the console's: the menu
    /// screen's audio controls, or its blank. Below the console the same tab and sliders are hit.
    func testTheDrawerIsNotHitBehindTheConsole() throws {
        var entries = SoniqueSkinFixture.complete
        entries[0] = ("/skin.ini", Data("""
            [misc locations]\r\nDRAWER_POS_x=0\r\nDRAWER_POS_y=100\r\n[misc values]\r\nMISC_DRAWER_DISTANCE_TOSLIDE=20\r
            MISC_DRAWER_SLIDER_ARRAY_POS_x=20\r\nMISC_DRAWER_SLIDER_ARRAY_POS_y=0\r\nMISC_DRAWER_SLIDER_SIZE_x=4\r
            MISC_DRAWER_SLIDER_SIZE_y=180\r\nMISC_DRAWER_SLIDER_PITCH=5\r\n
            """.utf8))
        entries[1] = ("/jpeg/navigator", SoniqueSkinFixture.jpeg(width: 320, height: 260))
        entries[2] = ("/rgn/nav/frame", SoniqueSkinFixture.region([(0, 0, 320, 260)]))
        entries += [("/rgn/nav/display", SoniqueSkinFixture.region([(10, 20, 311, 248)])),
                    ("/rgn/nav/drawer", SoniqueSkinFixture.region([(0, 0, 320, 180)])),
                    ("/rgn/nav/drawertop", SoniqueSkinFixture.region([(120, 0, 320, 180)]))]
        let skin = try SoniqueSkinLoader.load(data: SoniqueSkinFixture.sgf(entries))
        for open in [false, true] {
            let scene = SoniqueSkinScene(skin: skin, state: .init(mode: .navigator, navDrawerOpen: open))
            let audio = try XCTUnwrap(scene.menuEntries.first { $0.item == .audio }?.hit)
            let x = (audio.left + audio.right) / 2, y = (audio.top + audio.bottom) / 2
            XCTAssertTrue(try XCTUnwrap(scene.drawerPart("/rgn/nav/drawertop")).contains(x, y), "the tab lies under it")
            XCTAssertEqual(hit(scene, x, y), .menu(.audio))
            XCTAssertNil(hit(scene, 22, 255), "a slider behind the console")
            XCTAssertEqual(hit(scene, 200, 270), .drawerTab)
            XCTAssertEqual(hit(scene, 22, 270), open ? .eqSlider(0) : nil)
        }
    }

    /// The display is 301×228 at 10,20: the graph's first line is 25 px in and 30 down, 13 px to the next, and
    /// 100 px tall; the on/off box and the presets' row stand on its bottom, at y 248.
    func testTheAudioScreenIsHitWhereItIsDrawn() throws {
        let screen = try console(.audio)
        XCTAssertNil(screen.menuEntries.first)
        XCTAssertTrue(screen.balls.contains(.back))
        XCTAssertEqual(hit(screen, 35, 100), .eqPoint(0))
        XCTAssertEqual(hit(screen, 35 + 6, 100), .eqPoint(0), "the nearer line")
        XCTAssertEqual(hit(screen, 35 + 7, 100), .eqPoint(1))
        XCTAssertEqual(hit(screen, 35 + 19 * 13 + 5, 48), .eqPoint(19), "just outside still takes the end line")
        XCTAssertNil(hit(screen, 35, 165), "below the graph")
        XCTAssertEqual(hit(screen, 40, 183), .audio(.enabled))
        XCTAssertEqual(hit(screen, 40, 198), .audio(.tension))
        XCTAssertEqual(hit(screen, 45, 230), .audio(.presets))
        XCTAssertEqual(hit(screen, 100, 230), .audio(.reset))
        XCTAssertEqual(hit(screen, 150, 230), .audio(.presetName))
        XCTAssertEqual(hit(screen, 213, 226), .audio(.previousPreset))
        XCTAssertEqual(hit(screen, 226, 226), .audio(.nextPreset))
        for other in [SoniqueSkinNavScreen.menu, .visualMode, .blank] {
            let scene = try console(other)
            XCTAssertNil(scene.equalizerGraph)
            XCTAssertTrue(scene.audioScreenHits.isEmpty)
        }
    }

    /// The screen is cut to the display, so what sticks out of a narrow or notched one is not hit: the
    /// skin's own button and the blank console keep the click.
    func testTheAudioScreenIsNotHitOutsideTheDisplay() throws {
        var entries = SoniqueSkinFixture.complete
        entries[1] = ("/jpeg/navigator", SoniqueSkinFixture.jpeg(width: 320, height: 260))
        entries[2] = ("/rgn/nav/frame", SoniqueSkinFixture.region([(0, 0, 320, 260)]))
        // 200 px wide at the top, and nothing left of x 70 at the bottom, where a button is.
        entries += [("/rgn/nav/display", SoniqueSkinFixture.region([(10, 20, 210, 200), (70, 200, 311, 248)])),
                    ("/rgn/nav/shuffle", SoniqueSkinFixture.region([(30, 220, 60, 240)]))]
        let skin = try SoniqueSkinLoader.load(data: SoniqueSkinFixture.sgf(entries))
        let screen = SoniqueSkinScene(skin: skin, state: .init(mode: .navigator, navScreen: .audio))
        XCTAssertEqual(hit(screen, 35 + 13 * 12, 100), .eqPoint(12))
        XCTAssertNil(hit(screen, 35 + 13 * 15, 100), "the graph past the display's edge")
        XCTAssertEqual(hit(screen, 45, 230), .shuffle, "the button, not the unseen presets label")
        XCTAssertNil(hit(screen, 64, 230))
        XCTAssertEqual(hit(screen, 75, 230), .audio(.presets))
    }

    /// The graph's top is full, its bottom empty and its middle line half, as the drawer's sliders read.
    func testTheCurveIsSetWhereItIsPressed() throws {
        let screen = try console(.audio)
        XCTAssertEqual(screen.equalizerValue(.eqPoint(3), atY: 50), 1)
        XCTAssertEqual(screen.equalizerValue(.eqPoint(3), atY: 100), 0.5)
        XCTAssertEqual(screen.equalizerValue(.eqPoint(3), atY: 150), 0)
        XCTAssertNil(screen.equalizerValue(.play, atY: 100))
        XCTAssertNil(try console(.menu).equalizerValue(.eqPoint(3), atY: 100))
        // The drawer: track 4×20 at y 82 open.
        let drawer = try navigator(open: true), handle = drawer.skin.settings.drawerSliders.handleHeight
        XCTAssertEqual(drawer.equalizerValue(.eqSlider(0), atY: 82 + handle / 2), 1)
        // A point reads its slider, so a press on it is a drag, not a command.
        XCTAssertEqual(screen.state.host.dial(.eqPoint(19)), 0.5)
    }

    /// The curve passes through every slider's value and is held to the graph, past which Sonique's formula
    /// would swing beside a step.
    func testTheCurveNeverLeavesTheGraph() throws {
        var state = SoniqueSkinScene.State(mode: .navigator, navScreen: .audio)
        let flat = [Double](repeating: 0.5, count: 20)
        let zigzag: [Double] = (0..<20).map { $0.isMultiple(of: 2) ? 1 : 0 }
        let step: [Double] = (0..<20).map { $0 < 10 ? 1 : 0 }
        let rising: [Double] = (0..<20).map { Double($0) / 19 }
        for eq in [flat, zigzag, step, rising] {
            state.host.eq = eq
            let scene = SoniqueSkinScene(skin: try console(.audio).skin, state: state)
            let graph = try XCTUnwrap(scene.equalizerGraph), path = scene.equalizerCurve(in: graph), box = path.boundingBoxOfPath
            XCTAssertEqual(box.minX, CGFloat(graph.left) + 0.5)
            XCTAssertEqual(box.maxX, CGFloat(graph.right) + 0.5)
            XCTAssertGreaterThanOrEqual(box.minY, CGFloat(graph.top) + 0.5)
            XCTAssertLessThanOrEqual(box.maxY, CGFloat(graph.bottom) + 0.5)
            var ends: [CGPoint] = []
            path.applyWithBlock { ends.append($0.pointee.points[$0.pointee.type == .moveToPoint ? 0 : 2]) }
            XCTAssertEqual(ends.map(\.y), eq.map { CGFloat(graph.top) + 0.5 + 100 * CGFloat(1 - $0) })
        }
    }

    /// *Spline tension* against real Sonique (k2, read off its graph, whose 100 px are the whole range): a
    /// slider dragged to the top from level, then one five along dragged to the bottom over that curve.
    func testSplineTensionPullsTheNeighboursAsSoniqueDoes() {
        let level = [Double](repeating: 0.5, count: 20)
        let px = { (values: [Double]) in values.map { ($0 - 0.5) * 100 } }
        func assertClose(_ values: [Double], _ measured: [Double], from first: Int, line: UInt = #line) {
            for (offset, want) in measured.enumerated() { XCTAssertEqual(px(values)[first + offset], want, accuracy: 1.5, line: line) }
        }
        let up = SoniqueSkinScene.equalizer(from: level, moving: 10, to: 1, tension: true)
        assertClose(up, [0, 0.5, 2, 6.5, 13.5, 23, 36, 50, 34.5, 22, 12.5, 6, 2, 0.5, 0], from: 3)
        let down = SoniqueSkinScene.equalizer(from: up, moving: 15, to: 0, tension: true)
        assertClose(down, [47, 25, 4, -15.5, -33, -49, -34, -21.5, -11.5], from: 10)
        // Half way up, at the end of the row, and past the top, which stops at it.
        assertClose(SoniqueSkinScene.equalizer(from: level, moving: 10, to: 0.8, tension: true), [30, 21.5, 13.5, 8, 3.5, 1.5], from: 10)
        assertClose(SoniqueSkinScene.equalizer(from: level, moving: 0, to: 1.7, tension: true), [50, 34.5, 22, 12.5, 6, 2, 0.5, 0], from: 0)
        // Off, the slider moves alone.
        var alone = level
        alone[10] = 1
        XCTAssertEqual(SoniqueSkinScene.equalizer(from: level, moving: 10, to: 1, tension: false), alone)
    }

    func testAnotherScreenHasNoMenuItemsAndABackBall() throws {
        let screen = try console(.visualMode)
        XCTAssertNil(hit(screen, 10 + 50, 20 + 80))
        XCTAssertEqual(screen.balls.first, .back)
        let back = try XCTUnwrap(screen.ballRects.first?.1), next = try XCTUnwrap(screen.ballRects.dropFirst().first?.1)
        XCTAssertEqual(next.left - back.left, 12)
    }

    func testTheClosedDrawerHasNoDialsAndTheWindowKeepsRoomToOpen() throws {
        let closed = try navigator(open: false), open = try navigator(open: true)
        XCTAssertNil(hit(closed, 4, 30 + 12))
        XCTAssertNil(hit(closed, 105, 30 + 10))
        XCTAssertEqual(closed.canvas, open.canvas)
        XCTAssertEqual(closed.canvas.bottom, 30 + 50 + 60)
    }

    /// The shuttle seeks (issue #1059): a knob drag from where the track is. While held its strip
    /// shows the drag's value; on release the scene is back at rest. With no length it has no value.
    func testTheShuttleTurnsWhileHeldAndRestsOnRelease() throws {
        XCTAssertNil(SoniqueSkinHostState().dial(.shuttle))
        let host = SoniqueSkinHostState(songProgress: 0.5, duration: 200)
        XCTAssertEqual(host.dial(.shuttle), 0.5)
        let pixels = { (pressed: SoniqueSkinControl?, turn: Double?) throws -> Data in
            let state = SoniqueSkinScene.State(mode: .mid, host: host, pressed: pressed, shuttleTurn: turn)
            return try XCTUnwrap(SoniqueSkinRenderer.render(SoniqueSkinScene(skin: .defaultSkin, state: state))?
                .dataProvider?.data as Data?)
        }
        XCTAssertNotEqual(try pixels(.shuttle, 0.5), try pixels(nil, nil))
        XCTAssertNotEqual(try pixels(.shuttle, 0.5), try pixels(.shuttle, 0.75))
        XCTAssertEqual(try pixels(nil, nil), try pixels(.volume, nil))
    }

    /// A shuttle turned to its share of the track seeks to that time; with no length there is none.
    @MainActor
    func testTheShuttleSeeksToItsShareOfTheTrack() {
        XCTAssertEqual(SoniqueSkinAudioEngineHost.seekTime(for: 0.25, duration: 200), 50)
        XCTAssertEqual(SoniqueSkinAudioEngineHost.seekTime(for: 1, duration: 200), 200)
        XCTAssertNil(SoniqueSkinAudioEngineHost.seekTime(for: 0.5, duration: 0))
    }

    /// A track change while the shuttle is held lets go of it, so its turn never seeks the next track.
    func testATrackChangeLetsGoOfAHeldShuttle() {
        var old = SoniqueSkinScene.State(mode: .mid, host: SoniqueSkinHostState(duration: 200), pressed: .shuttle, shuttleTurn: 0.5)
        old.host.trackNumber = 1
        var next = old
        next.host.trackNumber = 2
        next.settle(after: old)
        XCTAssertNil(next.pressed)
        XCTAssertNil(next.shuttleTurn)
    }

    /// A different track at the same playlist index (the current track removed, its successor loaded
    /// into the same slot) is still a new track, so a held shuttle lets go of it.
    func testAReplacementAtTheSameIndexLetsGoOfAHeldShuttle() {
        var old = SoniqueSkinScene.State(mode: .mid, host: SoniqueSkinHostState(duration: 200), pressed: .shuttle, shuttleTurn: 0.5)
        old.host.trackNumber = 1
        old.host.trackID = UUID()
        var next = old
        next.host.trackID = UUID()
        next.settle(after: old)
        XCTAssertNil(next.pressed)
        XCTAssertNil(next.shuttleTurn)
    }

    /// Every key the renderer builds at run time (`NAV_` + a lit state, a knob's `_width`, a ball's
    /// `MSM_` position) is read through `SoniqueSkinSettings.int`, which traps on an unknown one. The
    /// oracle sweep draws only the stopped state, so this draws every press in every play state.
    func testEveryPressInEveryStateRenders() {
        let skin = SoniqueSkin.defaultSkin
        let controls: [SoniqueSkinControl] = [.play, .pause, .prev, .next, .eject, .repeatButton, .shuffle, .volume,
                                              .up, .down, .navButton, .vis, .songInfo, .shuttle, .drawerTab,
                                              .amp, .balance, .pitch, .eqSlider(0)]
            + SoniqueSkinControl.Ball.allCases.map { .ball($0) } + SoniqueSkinMenu.Item.allCases.map { .menu($0) }
        for mode in SoniqueSkin.Mode.allCases {
            for state in [SoniqueSkinHostState.PlayState.stopped, .playing, .paused] {
                let host = SoniqueSkinHostState(playState: state, shuffle: true, repeatAll: true, title: "title",
                                                blinkersLit: true)
                for pressed in controls {
                    for screen in [SoniqueSkinNavScreen.menu, .visualMode] {
                        let scene = SoniqueSkinScene(skin: skin, state: .init(mode: mode, host: host, pressed: pressed, smallDrawer: .top,
                                                                                   navDrawerOpen: true, navScreen: screen))
                        XCTAssertNotNil(SoniqueSkinRenderer.render(scene), "\(mode) \(state) \(pressed)")
                    }
                }
            }
        }
    }

    func testEveryColourKeyHasADefault() {
        let settings = SoniqueSkin.defaultSkin.settings
        for key in SoniqueColour.allCases { _ = settings.colour(key) }
    }

    /// The scene and renderer read these with no fallback, so a key without a default traps.
    func testEveryTypedKeyHasADefault() {
        let settings = SoniqueSkinSettings(INIFile(""))
        for state in SoniqueLitState.allCases {
            _ = settings.origin(state)
            _ = settings.origin(state, navigator: true)
        }
        for strip in SoniqueKnobStrip.allCases { _ = settings.frames(strip) }
        _ = (settings.drawerSliders, settings.midBallOrigins, settings.navBallInset, settings.midListRingIsWholeTurn)
    }
}
