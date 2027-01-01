import AppKit
import XCTest
@testable import NullPlayer

/// The shared playlist / library / equaliser route (`SkinSurfaceRouter`): each family's router must
/// answer exactly what its old family-specific route answered in `WindowManager`.
@MainActor
final class SkinSurfaceRoutingTests: XCTestCase {

    // MARK: - `.wal`

    /// What the coordinator asked of its environment.
    private final class WALCalls {
        var visible: [String: Bool] = [:]
        var revealed: [WinampModernComponentKind] = []
        var concealed: [WinampModernComponentKind] = []
        var classic: [(WinampModernComponentKind, Bool)] = []
    }

    private func walCoordinator(_ catalog: WinampModernSurfaceCatalog, windows: [String: NSWindow] = [:],
                                pageShown: @escaping () -> Bool = { false },
                                calls: WALCalls) -> WinampModernSurfaceCoordinator {
        WinampModernSurfaceCoordinator(catalog: catalog, environment: .init(
            revealEmbedded: { kind, _, _ in calls.revealed.append(kind); return true },
            concealEmbedded: { calls.concealed.append($0) },
            isMainWindowVisible: { true },
            showsEmbedded: { _ in pageShown() },
            showsEmbeddedEqualizer: { false },
            window: { windows[$0] },
            setVisible: { id, visible in
                calls.visible[id] = visible
                if visible { windows[id]?.orderFront(nil) } else { windows[id]?.orderOut(nil) }
            },
            closeCarriedOver: { _ in },
            classicFallback: { kind, show in calls.classic.append((kind, show)) },
            redraw: {}))
    }

    /// A declared and a synthesized container: the router opens the skin's window, gives it the
    /// restored frame, toggles it, and answers visibility from it; the surface it does not own is
    /// NullPlayer's, and the router never reaches the classic provider for it.
    func testWALContainerSurfacesRouteThroughTheirWindows() throws {
        let playlistWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                                      styleMask: [.borderless], backing: .buffered, defer: true)
        defer { playlistWindow.orderOut(nil) }
        let catalog = WinampModernSurfaceCatalog(playlist: .declaredContainer(id: "Pledit"),
                                                 equalizer: .classicFallback(reason: "none"),
                                                 library: .synthesizedContainer(id: "nullplayer.library"),
                                                 video: .classicFallback(reason: "none"),
                                                 visualization: .classicFallback(reason: "none"))
        let calls = WALCalls()
        let router: SkinSurfaceRouter = walCoordinator(catalog, windows: ["Pledit": playlistWindow], calls: calls)

        XCTAssertTrue(router.drawsSurface(.playlist))
        XCTAssertTrue(router.drawsSurface(.library))
        XCTAssertFalse(router.drawsSurface(.equalizer), "a classic fallback is NullPlayer's window")
        XCTAssertFalse(router.drawsSurface(.video), "video keeps `.wal`'s own path")
        XCTAssertTrue(router.toggleClosesSurface(.playlist))
        XCTAssertFalse(router.isShowingSurface(.playlist))

        let restored = NSRect(x: 40, y: 60, width: 300, height: 200)
        router.revealSurface(.playlist, toggle: false, restoredFrame: restored)
        XCTAssertEqual(calls.visible["Pledit"], true)
        XCTAssertEqual(playlistWindow.frame, restored, "a skin-owned window keeps its saved geometry")
        XCTAssertTrue(router.isShowingSurface(.playlist))

        router.revealSurface(.playlist, toggle: true, restoredFrame: nil)
        XCTAssertEqual(calls.visible["Pledit"], false, "a toggle of an open container window closes it")
        XCTAssertFalse(router.isShowingSurface(.playlist))

        router.revealSurface(.library, toggle: false, restoredFrame: restored)
        XCTAssertEqual(calls.visible["nullplayer.library"], true)
        XCTAssertTrue(calls.classic.isEmpty)
        XCTAssertFalse(router.deferUntilSkinLoads(.playlist) { XCTFail("`.wal` never defers") })
    }

    /// An embedded page is revealed inside the player, never fed a frame, and a toggle of a page the
    /// skin shows asks the skin to put it away (B350).
    func testWALEmbeddedSurfaceRevealsInsideThePlayer() throws {
        let catalog = WinampModernSurfaceCatalog(playlist: .embedded(containerID: WasabiObjectID(rawValue: 1)),
                                                 equalizer: .classicFallback(reason: "none"),
                                                 library: .classicFallback(reason: "none"),
                                                 video: .classicFallback(reason: "none"),
                                                 visualization: .classicFallback(reason: "none"))
        let calls = WALCalls()
        var pageShown = false
        let router: SkinSurfaceRouter = walCoordinator(catalog, pageShown: { pageShown }, calls: calls)

        router.revealSurface(.playlist, toggle: false, restoredFrame: NSRect(x: 1, y: 2, width: 3, height: 4))
        XCTAssertEqual(calls.revealed, [.playlist])
        XCTAssertTrue(calls.visible.isEmpty, "an embedded surface has no window")
        XCTAssertFalse(router.isShowingSurface(.playlist))

        pageShown = true
        XCTAssertTrue(router.isShowingSurface(.playlist))
        router.revealSurface(.playlist, toggle: true, restoredFrame: nil)
        XCTAssertEqual(calls.concealed, [.playlist])
        XCTAssertFalse(router.drawsSurface(.library))
    }

    // MARK: - `.wmz`

    private func wmpController(wms: String, filename: String) async throws
        -> (WMPMainWindowController, () -> Void) {
        let root = try WMPSkinTestSupport.temporaryDirectory()
        let suite = "SkinSurfaceRoutingTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let importer = WMPSkinImporter(directoryURL: root, defaults: defaults)
        let source = try WMPSkinTestSupport.makeArchive([WMPTestArchiveEntry("skin.wms", data: Data(wms.utf8))],
                                                        filename: filename)
        _ = try await importer.importSkin(from: source)
        let controller = WMPMainWindowController(importer: importer)
        return (controller, {
            controller.prepareForUITeardown()
            controller.window?.close()
            defaults.removePersistentDomain(forName: suite)
        })
    }

    private func waitUntil(_ condition: @MainActor @escaping () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition() {
            if ContinuousClock.now >= deadline { XCTFail("Timed out waiting for controller state"); return }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// A skin with a playlist view and no equaliser or video: the router draws the playlist only,
    /// never the library; a toggle of a shown playlist is a reveal (nothing to close), which the
    /// router says so the View menu leaves the item inert; and an open asked for during the launch
    /// hold is replayed once, when the skin has loaded.
    func testWMPRouterAnswersFromTheSkinsDeclaredSurfaces() async throws {
        let (controller, cleanup) = try await wmpController(wms: """
        <THEME>
          <VIEW id="main" width="120" height="80">
            <SUBVIEW left="0" top="0" width="120" height="80" backgroundColor="#224466"/>
          </VIEW>
          <VIEW id="playlist" width="140" height="90">
            <PLAYLIST id="rows" left="0" top="0" width="140" height="70"/>
          </VIEW>
        </THEME>
        """, filename: "SurfaceRouting.wmz")
        defer { cleanup() }
        let router = WMPSkinSurfaceRouter(controller: controller)

        var replays = 0
        XCTAssertTrue(router.deferUntilSkinLoads(.playlist) { replays += 1 }, "held until the skin says")
        try await waitUntil { controller.selectedViewID == "main" }
        try await waitUntil { replays == 1 }
        XCTAssertFalse(router.deferUntilSkinLoads(.playlist) { XCTFail("no hold once loaded") })

        XCTAssertTrue(router.drawsSurface(.playlist))
        XCTAssertFalse(router.drawsSurface(.equalizer), "no `<EQUALIZERSETTINGS>`: NullPlayer's EQ")
        XCTAssertFalse(router.drawsSurface(.library))
        XCTAssertFalse(router.drawsSurface(.video), "no `<VIDEO>`: NullPlayer's video window")
        XCTAssertFalse(router.toggleClosesSurface(.playlist))
        XCTAssertFalse(router.isShowingSurface(.playlist))

        router.revealSurface(.playlist, toggle: true, restoredFrame: nil)
        try await waitUntil { controller.openViewIDs == ["main", "playlist"] }
        XCTAssertTrue(router.isShowingSurface(.playlist))
        router.revealSurface(.playlist, toggle: true, restoredFrame: nil)
        XCTAssertEqual(controller.openViewIDs, ["main", "playlist"], "a toggle never closes the skin's panel")
        XCTAssertEqual(replays, 1)
    }

    // MARK: - Sonique

    /// The audio enhancement screen and the drawer are the equaliser in every skin: a toggle goes to the
    /// navigator and opens them, a second toggle closes it, and a show (the restore path) never changes the mode the user
    /// left. The playlist and the library are NullPlayer's.
    func testSoniqueRoutesTheEqualizerToItsOwnScreen() throws {
        let saved = UserDefaults.standard.object(forKey: SoniqueSkinMainWindowController.modeKey)
        defer { UserDefaults.standard.set(saved, forKey: SoniqueSkinMainWindowController.modeKey) }
        let controller = SoniqueSkinMainWindowController()
        defer { controller.prepareForUITeardown(); controller.window?.close() }
        let router: SkinSurfaceRouter = controller

        XCTAssertTrue(router.drawsSurface(.equalizer))
        XCTAssertFalse(router.drawsSurface(.playlist))
        XCTAssertFalse(router.drawsSurface(.library))

        controller.mode = .small
        router.revealSurface(.equalizer, toggle: false, restoredFrame: nil)
        XCTAssertEqual(controller.mode, .small, "a show keeps the mode")
        XCTAssertFalse(router.isShowingSurface(.equalizer))

        router.revealSurface(.equalizer, toggle: true, restoredFrame: nil)
        XCTAssertEqual(controller.mode, .navigator)
        XCTAssertTrue(router.isShowingSurface(.equalizer))
        router.revealSurface(.equalizer, toggle: true, restoredFrame: nil)
        XCTAssertFalse(router.isShowingSurface(.equalizer))
        XCTAssertFalse(router.deferUntilSkinLoads(.equalizer) { XCTFail("Sonique never defers") })
    }

    /// A skin whose drawer is a few pixels (shockwave's) still has the equaliser, on its screen, and
    /// NullPlayer's window stays shut. Going back to the menu with the drawer left out counts as open only
    /// where the sliders are seen on it.
    func testASoniqueSkinWithoutADrawerHasTheEqualizerOnItsScreen() throws {
        let saved = UserDefaults.standard.object(forKey: SoniqueSkinMainWindowController.modeKey)
        defer { UserDefaults.standard.set(saved, forKey: SoniqueSkinMainWindowController.modeKey) }
        let controller = SoniqueSkinMainWindowController()
        defer { controller.prepareForUITeardown(); controller.window?.close() }
        controller.skinLoad.cancel()
        controller.mode = .navigator
        let view = try XCTUnwrap(controller.window?.contentView as? SoniqueSkinMainView)
        let tiny = try SoniqueSkinSceneTests.navigatorSkin(drawer: (0, 0, 15, 11))

        for skin in [tiny, SoniqueSkin.defaultSkin] {
            controller.present((skin, URL(fileURLWithPath: "/skin.sgf")), error: nil)
            XCTAssertTrue(controller.drawsSurface(.equalizer))
            XCTAssertFalse(controller.isEqualizerShowing)
            view.onCommand?(.menu(.audio))
            XCTAssertEqual(view.state.navScreen, .audio)
            XCTAssertTrue(view.state.navDrawerOpen)
            XCTAssertTrue(controller.isEqualizerShowing)

            view.onCommand?(.ball(.back))
            XCTAssertEqual(view.state.navScreen, .menu)
            XCTAssertFalse(view.state.navDrawerOpen, "the drawer goes in with the screen")
            controller.revealEqualizer(toggle: true)
            XCTAssertEqual(view.state.navScreen, .audio)
            // The drawer's own tab moves the drawer alone.
            view.onCommand?(.drawerTab)
            XCTAssertEqual(view.state.navScreen, .audio)
            XCTAssertFalse(view.state.navDrawerOpen)
            controller.revealEqualizer(toggle: true)
            XCTAssertFalse(controller.isEqualizerShowing)
            XCTAssertEqual(view.state.navScreen, .menu)
            XCTAssertFalse(view.state.navDrawerOpen)
        }

        // A show with the drawer already out, and closing it, leave another screen up.
        view.state.navScreen = .visualMode
        view.state.navDrawerOpen = true
        controller.revealEqualizer(toggle: false)
        XCTAssertEqual(view.state.navScreen, .visualMode)
        controller.revealEqualizer(toggle: true)
        XCTAssertEqual(view.state.navScreen, .visualMode)
        XCTAssertFalse(view.state.navDrawerOpen)
    }

    /// With nothing playing, a change of the equaliser from elsewhere (an MCP client, say) still shows.
    func testSoniquesAudioScreenFollowsTheEqualizerWhileStopped() throws {
        let engine = WindowManager.shared.audioEngine, wasOn = engine.isEQEnabled()
        defer { engine.setEQEnabled(wasOn) }
        let controller = SoniqueSkinMainWindowController()
        defer { controller.prepareForUITeardown(); controller.window?.close() }
        let view = try XCTUnwrap(controller.window?.contentView as? SoniqueSkinMainView)
        for on in [true, false] {
            engine.setEQEnabled(on)
            XCTAssertEqual(view.state.host.eqEnabled, on)
        }
    }

    /// A drag of the curve or of a drawer slider, through the window: neighbours follow while *spline tension*
    /// is on, a drag back undoes them, and the box is remembered.
    func testSoniquesSplineTensionThroughADrag() throws {
        let key = SoniqueSkinMainWindowController.splineTensionKey, modeKey = SoniqueSkinMainWindowController.modeKey
        let saved = [key, modeKey].map { ($0, UserDefaults.standard.object(forKey: $0)) }
        let engine = WindowManager.shared.audioEngine, bands = (0..<engine.eqConfiguration.bandCount).map(engine.getEQBand)
        defer {
            saved.forEach { UserDefaults.standard.set($0.1, forKey: $0.0) }
            bands.enumerated().forEach { engine.setEQBand($0.offset, gain: $0.element) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        let controller = SoniqueSkinMainWindowController()
        defer { controller.prepareForUITeardown(); controller.window?.close() }
        controller.skinLoad.cancel()
        controller.mode = .navigator
        let view = try XCTUnwrap(controller.window?.contentView as? SoniqueSkinMainView), window = try XCTUnwrap(controller.window)
        XCTAssertTrue(view.state.splineTension)
        controller.present((try SoniqueSkinSceneTests.consoleSkin(), URL(fileURLWithPath: "/skin.sgf")), error: nil)
        view.onCommand?(.menu(.audio))
        EQPreset.flat.apply(to: engine)
        let scene = try XCTUnwrap(view.scene), graph = try XCTUnwrap(scene.equalizerGraph)
        func event(_ type: NSEvent.EventType, _ line: Int, _ y: Int) throws -> NSEvent {
            let scale = view.bounds.width / CGFloat(scene.width)
            let at = NSPoint(x: (CGFloat(graph.left + line * 13 - scene.canvas.left) + 0.5) * scale, y: (CGFloat(y - scene.canvas.top) + 0.5) * scale)
            return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(at, to: nil), modifierFlags: [], timestamp: 0,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        let middle = (graph.top + graph.bottom) / 2
        for tension in [true, false] {
            XCTAssertEqual(view.state.splineTension, tension)
            view.mouseDown(with: try event(.leftMouseDown, 2, middle))
            view.mouseDragged(with: try event(.leftMouseDragged, 2, graph.top))
            XCTAssertEqual(view.state.host.eq[2], 1, accuracy: 0.001)
            XCTAssertEqual(view.state.host.eq[4], tension ? 0.5 + 0.5 * 4 / 9 : 0.5, accuracy: 0.001)
            view.mouseDragged(with: try event(.leftMouseDragged, 2, middle))
            view.mouseUp(with: try event(.leftMouseUp, 2, middle))
            XCTAssertEqual(view.state.host.eq[4], 0.5, accuracy: 0.001)
            view.onCommand?(.audio(.tension))
        }
        view.onCommand?(.audio(.tension))
        XCTAssertEqual(UserDefaults.standard.object(forKey: key) as? Bool, false)
    }

    /// The screen's items on the engine: the box, the curve, the arrows round the presets and reset.
    func testSoniquesAudioScreenSetsTheEqualizer() throws {
        let engine = AudioEngine(), presets = EQPreset.allPresets
        EQPreset.flat.apply(to: engine)
        XCTAssertEqual(SoniqueSkinAudioEngineHost.snapshot(engine, blinkersLit: false).eqPreset, "Flat")
        SoniqueSkinAudioEngineHost.stepEQPreset(by: -1, engine)
        XCTAssertEqual(engine.matchingEQPreset()?.name, presets.last?.name)
        SoniqueSkinAudioEngineHost.stepEQPreset(by: 1, engine)
        XCTAssertEqual(engine.matchingEQPreset()?.name, "Flat")

        for (step, lands) in [(1, presets.first), (-1, presets.last)] {
            var curve = SoniqueSkinAudioEngineHost.snapshot(engine, blinkersLit: false).eq
            curve[4] = 1.4
            SoniqueSkinAudioEngineHost.setEqualizer(curve, moved: 4, engine)
            let state = SoniqueSkinAudioEngineHost.snapshot(engine, blinkersLit: false)
            XCTAssertEqual(state.eq[4], 1, accuracy: 0.001)
            XCTAssertEqual(state.eqPreset, "Custom")
            SoniqueSkinAudioEngineHost.stepEQPreset(by: step, engine)
            XCTAssertEqual(engine.matchingEQPreset()?.name, lands?.name)
        }

        engine.setEQEnabled(false)
        SoniqueSkinAudioEngineHost.stepEQPreset(by: 1, engine)
        XCTAssertTrue(engine.isEQEnabled(), "a preset picked is heard")
        for on in [true, false] {
            engine.setEQEnabled(on)
            XCTAssertEqual(SoniqueSkinAudioEngineHost.snapshot(engine, blinkersLit: false).eqEnabled, on)
        }
    }
}
