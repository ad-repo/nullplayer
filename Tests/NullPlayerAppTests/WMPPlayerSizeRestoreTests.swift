import XCTest
@testable import NullPlayer

/// A Media Player skin's player comes back at the size and place it was left, at any UI Size and
/// however many times: each launch here is a new controller over the same skins folder and defaults,
/// given the frame the one before it had at quit.
@MainActor
final class WMPPlayerSizeRestoreTests: XCTestCase {
    /// Whether the skin finishes loading before UI Size goes on, 0.1 s after the frame, or after it; or
    /// had already loaded once, at its own size, when the frame came, as it often has in the app.
    private enum LoadOrder: CaseIterable { case skinFirst, scaleFirst, skinBeforeFrame }

    /// Odd sizes, which no level but 100% and 200% turns into whole points.
    private let authored = NSSize(width: 361, height: 115)
    private let levels: [CGFloat] = [0.9, 1.1, 1.5]
    private var directory: URL!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        directory = try WMPSkinTestSupport.temporaryDirectory()
        let suite = "WMPPlayerSizeRestoreTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let terminate = WMPMainWindowController.terminateApplication
        WMPMainWindowController.terminateApplication = {}
        addTeardownBlock { @MainActor in
            WMPMainWindowController.terminateApplication = terminate
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }

    func testAPlayerReopensAsItWasLeft() async throws {
        for resizable in [false, true] {
            let skin = resizable ? "Resizable" : "Fixed"
            try await install(skin, size: authored, resizable: resizable)
            for scale in levels {
                for order in LoadOrder.allCases {
                    let what = "\(skin) at \(scale), \(order)"
                    var player = try await launch(skin, scale: scale, order: order, saved: nil)
                    if resizable {
                        // The user drags it out.
                        let window = try XCTUnwrap(player.window)
                        window.setFrame(NSRect(x: 200, y: 301, width: 487, height: 233), display: true)
                        try await settle()
                    }
                    let canvas = try XCTUnwrap(player.mainWindowSize(atScale: 1))
                    let left = try XCTUnwrap(player.window).frame
                    if !resizable { XCTAssertEqual(canvas, authored, what) }
                    for round in 1...4 {
                        // The skin's own close button every other time.
                        let saved = try quit(player, closingThePlayer: round.isMultiple(of: 2))
                        player = try await launch(skin, scale: scale, order: order, saved: saved)
                        let frame = try XCTUnwrap(player.window).frame
                        XCTAssertEqual(player.mainWindowSize(atScale: 1), canvas, "\(what), round \(round)")
                        XCTAssertEqual(sceneSize(player), canvas, "\(what), round \(round): the picture")
                        XCTAssertEqual(NSPoint(x: frame.minX, y: frame.maxY), NSPoint(x: left.minX, y: left.maxY),
                                       "\(what), round \(round): the top-left")
                        XCTAssertEqual(frame.size, left.size, "\(what), round \(round)")
                    }
                    _ = try quit(player, closingThePlayer: false)
                }
            }
        }
    }

    /// A panel comes back to the same top-left and size, also where UI Size gives it half a point.
    func testAPanelReopensWhereItWasLeft() async throws {
        try await install("Panels", size: authored, resizable: false, panel: NSSize(width: 101, height: 65))
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let topLeft = CGPoint(x: screen.minX + 200, y: screen.maxY - 200)
        for scale in levels {
            for order in LoadOrder.allCases {
                SkinWindowStore(defaults: defaults, keys: .wmp).setOrigin(topLeft, skin: "Panels", window: "panel")
                var sizes = Set<String>()
                for round in 1...3 {
                    let player = try await launch("Panels", scale: scale, order: order, saved: nil)
                    let frame = try XCTUnwrap(player.materializedAuxiliaryWindows.first).frame
                    XCTAssertEqual(CGPoint(x: frame.minX, y: frame.maxY), topLeft, "\(scale), \(order), round \(round)")
                    sizes.insert(NSStringFromSize(frame.size))
                    _ = try quit(player, closingThePlayer: round == 2)
                }
                XCTAssertEqual(sizes.count, 1, "\(scale), \(order): \(sizes)")
            }
        }
    }

    /// What an older build left behind: a fixed player saved larger at every launch.
    func testAFixedPlayerIgnoresAnEnlargedSavedFrame() async throws {
        try await install("Fixed", size: authored, resizable: false)
        for scale in [1, 1.5] as [CGFloat] {
            for order in LoadOrder.allCases {
                WMPViewFrameStore(defaults: defaults).setSize(WMPSize(width: 812, height: 259), skin: "Fixed", view: "main")
                let player = try await launch("Fixed", scale: scale, order: order,
                                              saved: NSRect(x: 100, y: 100, width: 1218, height: 388))
                XCTAssertEqual(player.mainWindowSize(atScale: 1), authored, "\(scale), \(order)")
                _ = try quit(player, closingThePlayer: false)
            }
        }
    }

    /// Picking a skin opens it at its own size, and that is then the size on record, also when the
    /// window was that size already and nothing resized it.
    func testAPickedSkinReopensAtTheSizeItOpenedAt() async throws {
        let size = WMPMainWindowController.unskinnedSize
        try await install("Same", size: size, resizable: true)
        WMPViewFrameStore(defaults: defaults).setSize(WMPSize(width: 700, height: 500), skin: "Same", view: "main")
        var player = try await launch("Same", scale: 1, order: .skinFirst, saved: nil)
        XCTAssertEqual(player.window?.frame.size, size)
        player = try await launch("Same", scale: 1, order: .skinFirst, saved: quit(player, closingThePlayer: false))
        XCTAssertEqual(player.window?.frame.size, size)
        _ = try quit(player, closingThePlayer: false)
    }

    // MARK: - Fixtures

    /// The timer changes the scene on every tick, so the skin is laid out by script transactions too.
    private func install(_ name: String, size: NSSize, resizable: Bool, panel: NSSize? = nil) async throws {
        let width = Int(size.width), height = Int(size.height)
        let panelView = panel.map {
            """
            <VIEW id="panel" width="\(Int($0.width))" height="\(Int($0.height))">
              <SUBVIEW left="0" top="0" width="50" height="50" backgroundColor="#112233"/>
            </VIEW>
            """
        } ?? ""
        let source = try WMPSkinTestSupport.makeArchive([WMPTestArchiveEntry("skin.wms", data: Data("""
        <THEME>
          <VIEW id="main" width="\(width)" height="\(height)" \(resizable ? "resizable=\"true\" minWidth=\"100\" minHeight=\"50\"" : "")
                timerInterval="20" onTimer="JScript:pane.left = 1 - pane.left;"
                \(panel == nil ? "" : "onLoad=\"JScript:theme.openView('panel');\"")>
            <SUBVIEW id="pane" left="0" top="0" width="50" height="50" backgroundColor="#224466"/>
          </VIEW>
          \(panelView)
        </THEME>
        """.utf8))], filename: "\(name).wmz")
        _ = try await WMPSkinImporter(directoryURL: directory, defaults: defaults).importSkin(from: source)
    }

    /// What `AppStateManager` and `WindowManager.applyDoubleSize` do with a new controller.
    private func launch(_ skin: String, scale: CGFloat, order: LoadOrder,
                        saved: NSRect?) async throws -> WMPMainWindowController {
        let importer = WMPSkinImporter(directoryURL: directory, defaults: defaults)
        let controller = WMPMainWindowController(importer: importer)
        if order == .skinBeforeFrame { try await loaded(controller) }
        if let saved { controller.restoreFrame(saved, skinName: skin, viewID: importer.selectedViewID) }
        if order == .skinFirst { try await loaded(controller) }
        controller.applyUIScale(scale)
        let window = try XCTUnwrap(controller.window), size = try XCTUnwrap(controller.mainWindowSize(atScale: scale))
        window.setFrame(NSRect(x: window.frame.minX, y: window.frame.maxY - size.height,
                               width: size.width, height: size.height), display: true)
        try await loaded(controller)
        try await settle()
        return controller
    }

    /// The frame a session saves: read after the close button has done its work, as at termination.
    private func quit(_ controller: WMPMainWindowController, closingThePlayer: Bool) throws -> NSRect {
        let window = try XCTUnwrap(controller.window)
        if closingThePlayer { XCTAssertTrue(controller.windowShouldClose(window)) }
        let frame = window.frame
        controller.prepareForUITeardown()
        window.close()
        return frame
    }

    private func sceneSize(_ controller: WMPMainWindowController) -> NSSize? {
        guard let view = controller.window?.contentView as? WMPMainView,
              let scene = Mirror(reflecting: view).descendant("scene") as? WMPScene else { return nil }
        return NSSize(width: scene.canvasSize.width, height: scene.canvasSize.height)
    }

    private func loaded(_ controller: WMPMainWindowController) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while controller.selectedViewID == nil {
            if ContinuousClock.now >= deadline { XCTFail("the skin did not load"); return }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Several of the skin's timer ticks, each laying the scene out again.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(120)) }
}
