import AppKit
import XCTest
@testable import NullPlayer

/// The main window's letters, Space and Return (`MainWindowKeys`) in the two families whose skins have
/// keys of their own: `.wal` and `.wmz` skins get them once the skin has refused them.
@MainActor
final class SkinPlayerKeysTests: XCTestCase {
    private func key(_ characters: String, _ code: UInt16 = 200, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                         context: nil, characters: characters, charactersIgnoringModifiers: characters,
                         isARepeat: false, keyCode: code)!
    }

    func testEveryKeyHasItsCommand() {
        let commands: [(String, MainWindowKeys.Command)] = [
            ("z", .transport(.previous)), ("x", .transport(.play)), ("c", .transport(.pause)),
            ("v", .transport(.stop)), ("b", .transport(.next)), ("s", .transport(.shuffle)),
            ("r", .transport(.repeat)), ("l", .library), ("e", .equalizer), ("p", .playlist)]
        for (letter, command) in commands { XCTAssertEqual(MainWindowKeys.command(for: key(letter)), command, letter) }
        XCTAssertEqual(MainWindowKeys.command(for: key(" ", 49)), .transport(.playPause))
        XCTAssertEqual(MainWindowKeys.command(for: key("\r", 36)), .transport(.stopPlaying), "a film too, where V is the song's")
        XCTAssertNil(MainWindowKeys.command(for: key("b", 11, .command)))
        XCTAssertNil(MainWindowKeys.command(for: key("q")))
    }

    // MARK: - .wal

    func testAWalSkinTakesThePlayerKeys() throws {
        let host = WinampModernStubHost()
        let view = try walView(host: host)
        for letter in ["z", "x", "c", "v", "b"] { view.keyDown(with: key(letter)) }
        XCTAssertEqual(host.transport, ["previous", "play", "pause", "stop", "next"])
        host.transport = []
        view.keyDown(with: key(" ", 49))
        host.playbackState = .playing
        view.keyDown(with: key(" ", 49))
        view.keyDown(with: key("\r", 36))
        XCTAssertEqual(host.transport, ["play", "pause", "stop"])
        view.keyDown(with: key("s"))
        view.keyDown(with: key("r"))
        XCTAssertTrue(host.shuffleEnabled && host.repeatEnabled)
    }

    /// A chord is a menu's, and a letter typed into the skin's search box is text.
    func testAWalSkinsSearchBoxAndChordsKeepTheirKeys() throws {
        let host = WinampModernStubHost()
        let view = try walView(host: host)
        view.keyDown(with: key("b", 11, .control))
        let edit = try XCTUnwrap(view.renderer.layout.children.first)
        view.focusEdit(edit)
        view.keyDown(with: key("b"))
        view.keyDown(with: key("\r", 36))
        XCTAssertEqual(host.transport, [])
        XCTAssertEqual(edit.attributes["text"], "b")
    }

    /// Return in a playlist plays the selection in every other family, so it never stops the song in a
    /// skin's playlist window, one just opened with P included: no row has been clicked in it yet.
    func testReturnInAWalPlaylistWindowIsNotStop() throws {
        let host = WinampModernStubHost()
        let view = try walView(host: host, playlist: true)
        let window = self.window(showing: view)
        XCTAssertTrue(window.firstResponder === view)
        view.keyDown(with: key("\r", 36))
        XCTAssertEqual(host.transport, [])
        view.keyDown(with: key("b"))
        view.keyDown(with: key("v"))
        XCTAssertEqual(host.transport, ["next", "stop"], "every other key is the player's")
    }

    /// A player window with the playlist in it stops with Return until a row there is clicked.
    func testReturnAfterAClickOnAWalPlaylistRowIsNotStop() throws {
        let host = WinampModernStubHost(), queue = OneSongQueue()
        let view = try walView(host: host, playlist: true, componentHost: queue)
        view.isPlayerView = true
        let window = self.window(showing: view)
        view.keyDown(with: key("\r", 36))
        XCTAssertEqual(host.transport, ["stop"])
        let row = try XCTUnwrap((20..<40).map { CGPoint(x: 10, y: CGFloat($0)) }.first { view.playlistRow(at: $0) == 0 })
        // The view's y runs up from the bottom.
        let point = NSPoint(x: row.x, y: view.bounds.height - row.y)
        view.mouseDown(with: try mouse(.leftMouseDown, point, in: window))
        view.mouseUp(with: try mouse(.leftMouseUp, point, in: window))
        view.keyDown(with: key("\r", 36))
        XCTAssertEqual(host.transport, ["stop"], "the row's now")
        view.keyDown(with: key(" ", 49))
        XCTAssertEqual(host.transport, ["stop", "play"])
    }

    /// One `.wal` skin replaced by another in the same window: no click is needed before a key works.
    func testTheNextWalSkinInAWindowTakesTheKeyboard() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 40), styleMask: .borderless,
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        for _ in 0..<2 {
            let view = try walView(host: WinampModernStubHost())
            window.contentView = view
            XCTAssertTrue(window.firstResponder === view)
        }
    }

    /// A playlist open in one `.wal` skin's window is carried to NullPlayer's by the next, which draws none.
    /// Opened as the key window, it swallowed the player's keys.
    func testAPlaylistCarriedToAWalSkinWithoutOneLeavesThePlayerTheKeyboard() throws {
        let manager = WindowManager.shared
        try XCTSkipIf(manager.mainWindowController != nil, "another test left its windows open")
        let mode = manager.uiMode
        manager.uiMode = .winampModern
        defer {
            manager.teardownModeDependentWindows()
            manager.uiMode = mode
        }
        manager.showMainWindow(reveal: false)
        let controller = try XCTUnwrap(manager.mainWindowController as? WinampModernMainWindowController)
        let player = #"<container id="main"><layout id="normal" w="100" h="100"/></container>"#
        let playlist = """
        <container id="pl" component="guid:pl" default_visible="1"><layout id="normal" w="100" h="100">
          <windowholder id="holder" hold="guid:pl" x="0" y="0" w="100" h="100"/></layout></container>
        """
        controller.loadSkin(at: try walArchive(player + playlist))
        // The skin selected on this Mac came up first, and its closed playlist is carried over.
        manager.showPlaylist()
        XCTAssertTrue(manager.isPlaylistVisible)
        XCTAssertNil(manager.nativeWindow(for: .playlist), "the skin's own")

        let window = controller.window
        defer { controller.window = window }
        let counting = KeyCountingWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless,
                                         backing: .buffered, defer: true)
        counting.isReleasedWhenClosed = false
        controller.window = counting
        controller.loadSkin(at: try walArchive(player))
        XCTAssertEqual(manager.nativeWindow(for: .playlist)?.isVisible, true, "carried to NullPlayer's window")
        XCTAssertEqual(counting.asked, 1)
    }

    // MARK: - .wmz

    func testAWMPSkinSendsThePlayerKeysToItsHost() throws {
        let view = WMPMainView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        var asked: [WMPTransportAction] = []
        view.onAction = { action, _ in asked.append(action) }
        try present(in: view)
        // The skin's own handler goes first, and keeps B only.
        view.onKeyEvent = { _, _, _, code in code == 66 }
        for letter in ["b", "z", "s", "r"] { view.keyDown(with: key(letter)) }
        view.keyDown(with: key(" ", 49))
        var playing = WMPHostSnapshot()
        playing.state = .playing
        view.refreshHostState(playing)
        view.keyDown(with: key(" ", 49))
        view.keyDown(with: key("\r", 36))
        XCTAssertEqual(asked, [.previous, .toggleShuffle, .toggleRepeat, .play, .pause, .stop])
    }

    /// A click leaves the focus on a control, but Space and Return after it are still the player's: Space
    /// after Next skipped again, and after the volume did nothing. A button Tab reached takes them, until
    /// the next click; a slider never does.
    func testAWMPControlTakesSpaceOnlyWhereTabReachedIt() throws {
        let view = WMPMainView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        var asked: [WMPTransportAction] = []
        let window = self.window(showing: view)
        try present(in: view, hits: [hit(1, "button", .next, x: 0), hit(2, "slider", .volume, x: 10)])
        var playable = WMPHostSnapshot()
        playable.state = .playing
        playable.playlistCount = 3
        view.refreshHostState(playable)
        view.onAction = { action, _ in asked.append(action) }
        func click(x: CGFloat) throws {
            view.mouseDown(with: try mouse(.leftMouseDown, NSPoint(x: x, y: 10), in: window))
            view.mouseUp(with: try mouse(.leftMouseUp, NSPoint(x: x, y: 10), in: window))
        }
        func press(_ character: String, _ code: UInt16) -> [WMPTransportAction] {
            asked = []
            view.keyDown(with: key(character, code))
            return asked
        }
        try click(x: 5)
        XCTAssertEqual(asked, [.next])
        XCTAssertEqual(press(" ", 49), [.pause])
        XCTAssertEqual(press("\r", 36), [.stop])
        try click(x: 15)
        XCTAssertEqual(press(" ", 49), [.pause], "after the volume slider")

        XCTAssertEqual(press("\t", 48), [], "Tab, from the slider round to the button")
        XCTAssertEqual(press(" ", 49), [.next])
        XCTAssertEqual(press("\t", 48), [])
        XCTAssertEqual(press(" ", 49), [.pause], "a slider Tab reached")
        XCTAssertEqual(press("\t", 48), [])
        XCTAssertEqual(press("\r", 36), [.next])
        try click(x: 5)
        XCTAssertEqual(press(" ", 49), [.pause], "a click on the button Tab had reached")
    }

    /// The hotkey handler most `.wmz` skins hang on their view compares z x c v b, l and f: those stay the
    /// skin's, and the keys it ignores are the player's.
    func testAWMPKeyHandlerKeepsOnlyThePlayerKeysItCompares() {
        let script = """
        function viewHotKeys() { switch(event.keyCode) {
            case 66: case 98: player.controls.next(); break;
            case 115: openFile(); break;
            case 90: player.controls.previous(); break; } }
        function openFile() {}
        function characterKeys() { if (event.keyCode == 98) player.controls.next(); }
        function volKey(event) { if (event.keyCode == 38) vol.value += 5; }
        """
        let scan = WMPKeyHandlerScan(sources: [script])
        func keeps(_ code: Int, _ handler: String = "viewHotKeys();", event: String = "keydown") -> Bool {
            scan.claims(code, event: event, handlers: [handler])
        }
        XCTAssertTrue(keeps(66) && keeps(90), "B and Z")
        XCTAssertFalse(keeps(66, "characterKeys();"), "98 is never what the script is handed")
        for code in [13, 32, 83, 82, 69] { XCTAssertFalse(keeps(code), "\(code) is ignored by the skin; 115 is F4, not S") }
        XCTAssertFalse(keeps(66, "volKey(event)"), "a slider's arrow handler")
        XCTAssertTrue(keeps(38, "volKey(event)"))
        XCTAssertTrue(keeps(71), "G is no player key, so any handler keeps it")
        XCTAssertTrue(keeps(13, event: "keyup"), "only a press is the player's")
        XCTAssertTrue(keeps(66, "ED_value.onEditBoxKeyDownED();"), "code the scan cannot follow")
        XCTAssertTrue(keeps(66, "notDefinedAnywhere();"))
        // A press carries two events' handlers: one that never reads the key keeps it from the pair.
        XCTAssertFalse(scan.claims(83, event: "keydown", handlers: ["viewHotKeys();", "volKey(event)"]))
        XCTAssertTrue(scan.claims(83, event: "keydown", handlers: ["viewHotKeys();", "openFile();"]))
    }

    /// A `.wmz` skin opens a held playlist or equalizer once it has loaded; the player keeps the keyboard.
    func testWindowsOpenedAfterASkinLoadsLeaveThePlayerTheKeyboard() {
        let player = KeyCountingWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        player.isReleasedWhenClosed = false
        var opened = 0
        SkinSurfaceOpens.perform([], beside: player)
        XCTAssertEqual(player.asked, 0, "nothing opened, nothing taken")
        SkinSurfaceOpens.perform([{ opened += 1 }, { opened += 1; XCTAssertEqual(player.asked, 0) }], beside: player)
        XCTAssertEqual([opened, player.asked], [2, 1])
    }

    /// A library being typed in keeps the keyboard when a skin switch opens other windows; one the switch
    /// closed leaves it to the player.
    func testWindowsASkinSwitchOpensGiveTheKeyboardBackToTheWindowThatHadIt() {
        let windows = (0..<2).map { _ in
            KeyCountingWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        }
        windows.forEach { $0.isReleasedWhenClosed = false }
        let (player, library) = (windows[0], windows[1])
        SkinSurfaceOpens.perform([{}], beside: player, keyboardFrom: library)
        XCTAssertEqual([player.asked, library.asked], [0, 1])
        SkinSurfaceOpens.perform([{ library.shown = false }], beside: player, keyboardFrom: library)
        XCTAssertEqual([player.asked, library.asked], [1, 1], "the switch closed it")
    }

    // MARK: - Fixtures

    /// The `.wal` file of a skin with these containers.
    private func walArchive(_ containers: String) throws -> URL {
        try makeWinampModernSkin(xml: "<WasabiXML>\(containers)</WasabiXML>").archive.sourceURL
    }

    /// A `.wal` window with a search box, and a playlist under it where `playlist` asks.
    private func walView(host: WinampModernStubHost, playlist: Bool = false,
                         componentHost: WinampModernComponentHost? = nil) throws -> WinampModernMainView {
        let list = playlist ? #"<component id="list" param="guid:pl" x="0" y="20" w="100" h="80"/>"# : ""
        let loaded = try makeWinampModernSkin(xml: """
        <WasabiXML><container id="main"><layout id="normal" w="100" h="100">
          <edit id="search" x="0" y="0" w="50" h="20"/>\(list)
        </layout></container></WasabiXML>
        """)
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: host)
        renderer.componentHost = componentHost
        let scripts = try WinampModernScriptRuntime(loadedSkin: loaded, host: host)
        let view = WinampModernMainView(renderer: renderer, scripts: scripts, host: host, componentHost: componentHost)
        addTeardownBlock { @MainActor in view.teardown(); scripts.teardown(); renderer.teardown() }
        return view
    }

    private func window(showing view: NSView) -> NSWindow {
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        return window
    }

    private func mouse(_ type: NSEvent.EventType, _ point: NSPoint, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                         clickCount: 1, pressure: 1))
    }

    private func hit(_ id: Int, _ kind: String, _ action: WMPTransportAction, x: Double) -> WMPHitMetadata {
        WMPHitMetadata(stableID: id, nodeID: "node\(id)", kind: kind, frame: WMPRect(x: x, y: 0, width: 10, height: 20),
                       clipRect: nil, zIndex: 0, documentOrder: id, action: action, sticky: false, enabled: true,
                       mappingImage: nil, mappingTargets: [])
    }

    private func present(in view: WMPMainView, hits: [WMPHitMetadata] = []) throws {
        let size = WMPSize(width: 20, height: 20)
        view.present(try image(), scene: WMPScene(
            viewID: "main", canvasSize: size, resizeLimits: .init(minimum: size, maximum: size), commands: [], hits: hits,
            geometries: [:], unresolved: [], diagnostics: [], dirtyBounds: nil,
            metrics: .init(resolvedNodeCount: 0, unresolvedNodeCount: 0, visibleBounds: nil), wasBuiltOnMainThread: true))
    }

    private func image() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try XCTUnwrap(context.makeImage())
    }
}

/// A player window on screen, as the code under test sees it, that counts how often it is handed the keyboard.
final class KeyCountingWindow: NSWindow {
    var asked = 0
    var shown = true
    override var isVisible: Bool { shown }
    override func makeKey() { asked += 1 }
}

/// A queue of one song, for the skin's own playlist to draw.
private final class OneSongQueue: WinampModernComponentHost {
    func playlistSnapshot() -> WinampModernPlaylistSnapshot {
        WinampModernPlaylistSnapshot(rows: [WinampModernPlaylistRow(title: "Song", duration: 100, isCurrent: false)],
                                     currentIndex: -1, selectedIndex: -1)
    }
    func playlistSelect(row: Int) {}
    func playlistPlay(row: Int) {}
    func playlistRemove(row: Int) {}
    func equalizerSnapshot() -> WinampModernEQSnapshot { .flat }
    func equalizerSetBandGainDB(_ band: Int, gainDB: Float) {}
    func equalizerSetPreampDB(_ gainDB: Float) {}
    func equalizerSetEnabled(_ enabled: Bool) {}
    func equalizerSetAuto(_ enabled: Bool) {}
    func equalizerApplyPreset(named name: String) {}
    func toggleClassicWindow(for kind: WinampModernComponentKind) {}
}
