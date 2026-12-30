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
            ("z", .previous), ("x", .play), ("c", .pause), ("v", .stop), ("b", .next), ("s", .shuffle),
            ("r", .repeat), ("l", .library), ("e", .equalizer), ("p", .playlist)]
        for (letter, command) in commands { XCTAssertEqual(MainWindowKeys.command(for: key(letter)), command, letter) }
        XCTAssertEqual(MainWindowKeys.command(for: key(" ", 49)), .playPause)
        XCTAssertEqual(MainWindowKeys.command(for: key("\r", 36)), .stop)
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

    /// Return in a playlist plays the selection in every other family, so it never stops the song here.
    func testReturnAfterAClickInAWalPlaylistIsNotStop() throws {
        let host = WinampModernStubHost()
        let view = try walView(host: host)
        XCTAssertFalse(view.playerKeyHandled(key("\r", 36), playlistHasFocus: true))
        XCTAssertTrue(view.playerKeyHandled(key("b"), playlistHasFocus: true))
        XCTAssertEqual(host.transport, ["next"])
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

    // MARK: - .wmz

    func testAWMPSkinSendsThePlayerKeysToItsHost() throws {
        let view = WMPMainView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        var asked: [WMPTransportAction] = []
        view.onAction = { action, _ in asked.append(action) }
        let size = WMPSize(width: 20, height: 20)
        view.present(try image(), scene: WMPScene(
            viewID: "main", canvasSize: size, resizeLimits: .init(minimum: size, maximum: size), commands: [], hits: [],
            geometries: [:], unresolved: [], diagnostics: [], dirtyBounds: nil,
            metrics: .init(resolvedNodeCount: 0, unresolvedNodeCount: 0, visibleBounds: nil), wasBuiltOnMainThread: true))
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

    /// The hotkey handler most `.wmz` skins hang on their view compares z x c v b, l and f: those stay the
    /// skin's, and the keys it ignores are the player's.
    func testAWMPKeyHandlerKeepsOnlyThePlayerKeysItCompares() {
        let script = """
        function viewHotKeys() { switch(event.keyCode) {
            case 98: player.controls.next(); break;
            case 90: player.controls.previous(); break; } }
        function volKey(event) { if (event.keyCode == 38) vol.value += 5; }
        """
        func keeps(_ code: Int, _ handler: String = "viewHotKeys();", event: String = "keydown") -> Bool {
            WMPKeyHandlerScan.handlers([handler], claim: code, event: event, in: [script])
        }
        XCTAssertTrue(keeps(66), "B, compared as its character")
        XCTAssertTrue(keeps(90), "Z, compared as its virtual key")
        for code in [13, 32, 83, 82, 69] { XCTAssertFalse(keeps(code), "\(code) is ignored by the skin") }
        XCTAssertFalse(keeps(66, "volKey(event)"), "a slider's arrow handler")
        XCTAssertTrue(keeps(38, "volKey(event)"))
        XCTAssertTrue(keeps(71), "G is no player key, so any handler keeps it")
        XCTAssertTrue(keeps(13, event: "keyup"), "only a press is the player's")
        XCTAssertTrue(keeps(66, "ED_value.onEditBoxKeyDownED();"), "code the scan cannot follow")
        XCTAssertTrue(keeps(66, "notDefinedAnywhere();"))
    }

    /// A `.wmz` or AIMP skin reopens the library once it has loaded; the player keeps the keyboard.
    func testWindowsOpenedAfterASkinLoadsLeaveThePlayerTheKeyboard() {
        final class Player: NSWindow {
            var asked = 0
            override var isVisible: Bool { true }
            override func makeKey() { asked += 1 }
        }
        let player = Player(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        player.isReleasedWhenClosed = false
        var opened = 0
        SkinSurfaceOpens.perform([], beside: player)
        XCTAssertEqual(player.asked, 0, "nothing opened, nothing taken")
        SkinSurfaceOpens.perform([{ opened += 1 }, { opened += 1; XCTAssertEqual(player.asked, 0) }], beside: player)
        XCTAssertEqual([opened, player.asked], [2, 1])
    }

    // MARK: - Fixtures

    private func walView(host: WinampModernStubHost) throws -> WinampModernMainView {
        let loaded = try makeWinampModernSkin(xml: """
        <WasabiXML><container id="main"><layout id="normal" w="100" h="40">
          <edit id="search" x="0" y="0" w="50" h="20"/>
        </layout></container></WasabiXML>
        """)
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: host)
        let scripts = try WinampModernScriptRuntime(loadedSkin: loaded, host: host)
        let view = WinampModernMainView(renderer: renderer, scripts: scripts, host: host, componentHost: nil)
        addTeardownBlock { @MainActor in view.teardown(); scripts.teardown(); renderer.teardown() }
        return view
    }

    private func image() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try XCTUnwrap(context.makeImage())
    }
}
