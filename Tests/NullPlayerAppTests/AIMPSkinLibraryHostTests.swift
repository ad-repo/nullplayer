import XCTest
@testable import NullPlayer

/// The skin's library lists are NullPlayer's library browser (`AIMPSkinLibraryHost`): one area over
/// the tree and table, the browser mounted there at the view's scale, taking the clicks, in the
/// lists' colours, and gone with the skin. Skins are synthesized.
@MainActor
final class AIMPSkinLibraryHostTests: XCTestCase {
    func testTheBrowserFillsTheListsAreaAndTakesItsClicks() throws {
        let (window, view, host) = try make()
        defer { host.teardown(); window.orderOut(nil) }

        let browser = try XCTUnwrap(host.browserView, "mounted once the lists were drawn")
        XCTAssertTrue(browser.superview === view)
        // The tree (0,0 80x100) and the table (80,0 120x100) as one area, cut to the 360x96 the form
        // shows, at the view's scale of 2.
        XCTAssertEqual(view.displaySize, CGSize(width: 360, height: 96))
        XCTAssertEqual(browser.frame, NSRect(x: 0, y: 0, width: 400, height: 192))
        XCTAssertTrue(view.hitTest(NSPoint(x: 100, y: 100))?.isDescendant(of: browser) == true, "the browser takes its clicks")
        XCTAssertFalse(view.hitTest(NSPoint(x: 500, y: 100))?.isDescendant(of: browser) == true, "beside the lists is the skin's")

        view.setFrameSize(NSSize(width: 360, height: 96))
        XCTAssertEqual(browser.frame, NSRect(x: 0, y: 0, width: 200, height: 96), "follows the view's size")

        host.teardown()
        XCTAssertNil(host.browserView)
        XCTAssertNil(browser.superview, "gone with the skin")
    }

    func testTheBrowserWearsTheListsColours() throws {
        let (window, view, host) = try make()
        defer { host.teardown(); window.orderOut(nil) }
        let colours = try XCTUnwrap(view.drawnFrame?.targets.lazy.compactMap { target -> AIMPSkinControl.Library? in
            if case .libraryArea(let colours) = target.kind { return colours } else { return nil }
        }.first)
        XCTAssertEqual(colours.fill, 0xFF10_2030)
        let fallback = AIMPSkinMainWindowController.unskinnedSurfaceStyle
        let style = AIMPSkinLibraryHost.style(colours, over: fallback)
        XCTAssertEqual(style.background.usingColorSpace(.sRGB)?.redComponent ?? 0, CGFloat(0x10) / 255, accuracy: 0.01)
        XCTAssertEqual(style.selectionBackground.usingColorSpace(.sRGB)?.blueComponent ?? 0, CGFloat(0x80) / 255, accuracy: 0.01)
        let unstyled = AIMPSkinLibraryHost.style(AIMPSkinControl.Library([:], dialect: .modern), over: fallback)
        XCTAssertEqual(unstyled.background, fallback.background, "a skin naming no colours wears AIMP mode's own")
    }

    /// A list's rows in Delphi's `clNone` ($1FFFFFFF) are none: Bliss Dark SMod's tree, which AIMP 5.40
    /// shows as the dark pane behind it; read as a 12% white, it let the grouping key and status line
    /// show through. Its table's rows alternate `RowColor1` (36, 36, 36) and, in `clNone`, the pane
    /// (38, 38, 38); the browser, which covers both lists, wears the larger one's `RowColor1`.
    func testAClearListFillReachesTheBrowserAsThePaneOpaque() throws {
        let skin = try AIMPCorpusSkin.load("Bliss Dark SMod.acs4")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState()))
        let written = try XCTUnwrap(frame.targets.lazy.compactMap { target -> AIMPSkinControl.Library? in
            if case .libraryArea(let colours) = target.kind { return colours } else { return nil }
        }.first)
        XCTAssertEqual(written.sources.fill, .argb(0), "clNone: clear")
        XCTAssertNil(written.fill, "so no fill drawn")
        let shown = try XCTUnwrap(AIMPSkinFrameScheduler.Feedback(frame, index: skin.index).libraryArea?.colours.fill)
        XCTAssertEqual(shown, 0xFF24_2424, "the table's RowColor1 (36, 36, 36), every other row in AIMP 5.40")
    }

    /// A script changing the table's row spacing reaches the browser, though the area stays put.
    func testARowSpacingChangeReachesTheBrowserWithoutAResize() throws {
        let (window, view, host) = try make()
        defer { host.teardown(); window.orderOut(nil) }
        let browser = try XCTUnwrap(host.browserView as? ClassicLibraryBrowserView)
        XCTAssertEqual(browser.embeddedRowPadding, 0)
        view.skinState.script["MLTable"].properties["Style.RowContentOffsets.Top"] = "8"
        view.skinState.script["MLTable"].properties["Style.RowContentOffsets.Bottom"] = "8"
        view.renderNow()
        XCTAssertEqual(browser.embeddedRowPadding, 12)
    }

    /// The view holding the browser stops showing lists while another on screen still shows them:
    /// that one takes it, as the controller wires `onGiveUp`.
    func testAViewWhoseListsGoGivesTheBrowserToAnotherShowingThem() throws {
        let (window, view, host) = try make()
        defer { host.teardown(); window.orderOut(nil) }
        let other = SkinnedBorderlessWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless],
                                            backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        defer { other.orderOut(nil) }
        let otherView = AIMPSkinMainView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        other.contentView = otherView
        other.orderInUnseen()
        var otherArea: NSRect? = NSRect(x: 0, y: 0, width: 50, height: 50)
        host.onGiveUp = { host.libraryArea(otherArea, colours: nil, in: otherView) }
        // The other view reported first; the deck's report took the browser after it.
        host.libraryArea(otherArea, colours: nil, in: otherView)
        view.reportLibraryArea()
        XCTAssertTrue(host.browserView?.superview === view)
        host.libraryArea(nil, colours: nil, in: view)
        XCTAssertTrue(host.browserView?.superview === otherView, "taken by the view still showing lists")
        otherArea = nil
        host.libraryArea(nil, colours: nil, in: otherView)
        XCTAssertNil(host.browserView?.superview, "no view shows lists")
    }

    /// The browse mode the session restores, or History sets, before the skin's lists are on screen
    /// waits for the browser and is its mode once it is made (`WindowManager.plexBrowserBrowseMode`
    /// sends it here while the skin draws its library); with no browser it went nowhere.
    func testABrowseModeSetBeforeTheBrowserIsItsMode() throws {
        let history = LibraryBrowseMode.history.rawValue
        let (window, _, host) = try make { host in
            XCTAssertNil(host.browseModeRawValue)
            host.browseModeRawValue = history
            XCTAssertNil(host.browserView, "no browser yet")
            XCTAssertEqual(host.browseModeRawValue, history)
        }
        defer { host.teardown(); window.orderOut(nil) }
        let browser = try XCTUnwrap(host.browserView as? ClassicLibraryBrowserView)
        XCTAssertEqual(browser.model.browseMode, .history)
        host.browseModeRawValue = LibraryBrowseMode.albums.rawValue
        XCTAssertEqual(browser.model.browseMode, .albums, "and the browser's own once made")
    }

    // MARK: - Helpers

    /// The views' delegates, held for the test (a view holds its delegate weakly).
    private var delegates: [LibraryAreaDelegate] = []

    /// Hands a view's library lists to `host`, as the window controller does; asks nothing else.
    private final class LibraryAreaDelegate: AIMPSkinMainViewDelegate {
        let host: AIMPSkinLibraryHost
        let playlistCommands = AIMPSkinPlaylistMenuTarget()

        init(host: AIMPSkinLibraryHost) { self.host = host }

        func skinView(_ view: AIMPSkinMainView, didMoveLibraryArea rect: NSRect?, colours: AIMPSkinControl.Library?) {
            host.libraryArea(rect, colours: colours, in: view)
        }
        func companionMenuItems() -> [NSMenuItem] { [] }
        func menu(for popup: AIMPSkinPopup, clickedRow: Int?, at point: NSPoint?, from view: AIMPSkinMainView) -> NSMenu? { nil }
        func skinViewDidChangeDisplaySize(_ view: AIMPSkinMainView, fromDockingFrame oldDocking: NSRect?, shown oldShown: CGRect) {}
        func skinViewDidChangeContent(_ view: AIMPSkinMainView) {}
        func skinView(_ view: AIMPSkinMainView, pointerIsInside inside: Bool) {}
    }

    private func make(beforeMounting: (AIMPSkinLibraryHost) -> Void = { _ in }) throws -> (NSWindow, AIMPSkinMainView, AIMPSkinLibraryHost) {
        let window = SkinnedBorderlessWindow(contentRect: NSRect(x: 300, y: 300, width: 400, height: 240),
                                             styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = AIMPSkinMainView(frame: NSRect(x: 0, y: 0, width: 400, height: 240))
        window.contentView = view
        // Ordered in, so its view is on screen to the host.
        window.orderInUnseen()
        let host = AIMPSkinLibraryHost(fallbackStyle: AIMPSkinMainWindowController.unskinnedSurfaceStyle)
        let delegate = LibraryAreaDelegate(host: host)
        delegates.append(delegate)
        view.delegate = delegate
        view.uiScale = 2
        view.scheduler.timing = .probe(clock: nil)
        beforeMounting(host)
        let runtime = AIMPSkinRuntime(skin: try Self.skin(), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        // Sized as the window controller fits it: the form at the UI scale.
        view.setFrameSize(NSSize(width: view.displaySize.width * 2, height: view.displaySize.height * 2))
        return (window, view, host)
    }

    /// A main form with a library tree and table side by side, 200x100, in the skin's list colours.
    static func skin() throws -> AIMPSkin {
        let style = """
        <property name="StyleContent"><property name="RowColor1" value="4279246896"/>
          <property name="RowColorSelected" value="4278190208"/><property name="RowColorText" value="4294967295"/></property>
        """
        let main = """
        <layout><items><item name="Face"><properties><property name="Size" value="200,120"/><property name="Color" value="-1"/></properties>
          <controls>
            <control link="MLGroupingTree"><properties><property name="PlaceInfo" anchors="1,1,0,0" margins="0,0,0,0" Size="80,100"/>\(style)</properties></control>
            <control link="MLTable"><properties><property name="PlaceInfo" anchors="1,1,0,0" margins="80,0,0,0" Size="120,100"/>\(style)</properties></control>
          </controls></item></items></layout>
        """
        return try AIMPSkinLoader.load(data: AIMPSkinFormWindowMaterializerTests.project([("AIMPMainForm.xml", main)]))
    }
}
