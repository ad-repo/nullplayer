import XCTest
@testable import NullPlayer

/// AIMP's Mini Player is the skin's `TrayControl` form, which `Schema.xml` lists with no `master`
/// (ad-repo/nullplayer#1050): it loads as a form of its own, hidden until the deck's Minimize shows
/// it, its keys wired. Before, it was never opened and its keys were inert.
@MainActor
final class AIMPSkinMiniPlayerTests: XCTestCase {
    private func skin() throws -> AIMPSkin {
        let key = { (name: String, pin: String, x: Int) in
            """
            <control class="Button" name="\(name)"><properties><property name="Bindings"><link Source="TrayControl" SourcePin="\(pin)" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="\(x),0,0,0" Size="20,20"/></properties></control>
            """
        }
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", #"<form name="AIMPMainForm"/>"#),
            ("Schema.xml", #"<schema><forms><form name="TrayControl"/><form name="TrayControlFlow"/></forms></schema>"#),
            ("TrayControl.xml", """
            <layout><items><item class="LayoutContainer" name="TC">
              <properties><property name="SizeMinimal" value="100,20"/></properties>
              <controls>\(key("Main", "RestoreFromTray", 0))\(key("Top", "StayOnTop", 30))\(key("Tray", "MinimizedToTray", 60))</controls>
            </item></items></layout>
            """),
            ("TrayControlFlow.xml", #"<layout><items><item class="LayoutContainer" name="Flow"/></items></layout>"#),
        ]))
    }

    func testTheTrayControlFormIsAHiddenMiniPlayer() throws {
        let skin = try skin()
        let mini = try XCTUnwrap(skin.miniPlayer, "TrayControl, with no master, opens")
        XCTAssertEqual(mini.title, "Mini Player")
        XCTAssertFalse(mini.initiallyVisible, "it shows only in the deck's place")
        XCTAssertFalse(skin.companions.contains { $0.name == "TrayControlFlow" }, "the tray's other panel stays unopened")
    }

    /// The Mini Player's children (`master="TrayControl"`) load beside it, whatever their name says,
    /// out of the context menu's forms; its `PinChildren` key pins them, lit by the shared setting, and
    /// its `Active` reads lit while it shows.
    func testTheMiniPlayersChildrenAndPin() throws {
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", #"<form name="AIMPMainForm"/>"#),
            ("Schema.xml", #"<schema><forms><form name="TrayControl"/><form name="TrayControlFlow" master="TrayControl"/></forms></schema>"#),
            ("TrayControl.xml", """
            <layout><items><item class="LayoutContainer" name="TC">
              <properties><property name="SizeMinimal" value="100,20"/></properties>
              <controls><control class="Switch" name="Pin"><properties><property name="Bindings">
                <link Source="TrayControl" SourcePin="PinChildren" TargetPin="Action"/><link Source="TrayControl" SourcePin="PinChildren" TargetPin="State"/>
              </property><property name="PlaceInfo" margins="0,0,0,0" Size="20,20"/></properties></control></controls>
            </item></items></layout>
            """),
            ("TrayControlFlow.xml", #"<layout><items><item class="LayoutContainer" name="Flow"/></items></layout>"#),
        ]))
        let flow = try XCTUnwrap(skin.companions.first { $0.name == "TrayControlFlow" }, "the tray's bar opens as the Mini Player's child")
        XCTAssertEqual(flow.master, AIMPFormRole.miniPlayerForm)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 20), form: "TrayControl"))
        guard case .action(.miniPlayerPinChildren) = try XCTUnwrap(frame.targets.first { $0.name == "Pin" }).kind else {
            return XCTFail("PinChildren pins the bar")
        }
        let names = skin.index.names
        XCTAssertEqual(AIMPSkinSource("TrayControl", "PinChildren", names: names), .player(.miniPlayerPinned))
        XCTAssertEqual(AIMPSkinSource("TrayControl", "Active", names: names), .value(1))
    }

    /// The Mini Player's window opens only while the deck is hidden, in the screen's bottom-right
    /// corner (AIMP 5.40 on Red House); its bar only while asked (the pointer over it, or pinned), on
    /// its top edge as `Placement` 1 says; the deck's own forms go with the deck.
    /// A 100x40 deck with a 40x30 speaker beside it, a hidden 80x30 Mini Player and its 80x10 bar on
    /// its top edge, each drawn in one colour.
    private func deckWithMiniPlayer() throws -> AIMPSkin {
        let block = { (name: String, w: Int, h: Int) in
            #"<layout><items><item name="\#(name)"><properties><property name="Size" value="\#(w),\#(h)"/><property name="Color" value="-1"/></properties></item></items></layout>"#
        }
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", block("Deck", 100, 40)),
            ("Schema.xml", """
            <schema><forms><form name="Speaker" master="AIMPMainForm"><properties><property name="Placement" value="0" margins="0,0,0,0"/></properties></form>
              <form name="TrayControl"/><form name="TrayControlFlow" master="TrayControl"><properties><property name="Placement" value="1" margins="0,0,0,0"/></properties></form></forms></schema>
            """),
            ("Speaker.xml", block("Cabinet", 40, 30)), ("TrayControl.xml", block("Remote", 80, 30)), ("TrayControlFlow.xml", block("Bar", 80, 10)),
        ]))
    }

    func testTheMiniPlayerStandsInTheDecksPlaceWithItsBar() throws {
        let skin = try deckWithMiniPlayer()
        let deck = SkinnedBorderlessWindow(contentRect: NSRect(x: 800, y: 400, width: 100, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        deck.isReleasedWhenClosed = false
        let deckView = AIMPSkinMainView()
        deck.contentView = AIMPSkinWindowContent(skin: deckView)
        deck.orderInUnseen()
        defer { deck.orderOut(nil) }
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe, records: AIMPSkinStore(defaults: scopedDefaults()).skin("Test"))
        runtime.scripts.timing = .inline
        deckView.runtime = runtime
        let forms = AIMPSkinFormWindowMaterializer()
        forms.rebuild(runtime: runtime, scale: deckView.uiScale, delegate: nil)
        defer { forms.teardown() }
        let measured = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated { ["Speaker", "TrayControl", "TrayControlFlow"].allSatisfy(forms.hasContent) && deckView.hasMeasured }
        }, object: nil)
        wait(for: [measured], timeout: 10)
        func update(children: Bool = false) {
            forms.update(runtime.flow, deck: deck, miniPlayerChildren: children)
            forms.materializedAuxiliaryWindows.forEach { $0.makeUnseen() }
        }
        XCTAssertEqual(forms.menuItems(runtime.flow) { _, _ in }.map(\.title), ["Speakers", "Mini Player"], "its bar is no menu entry")

        update(children: true)
        XCTAssertNil(forms.window(for: AIMPFormRole.miniPlayerForm), "hidden, it has no window")
        XCTAssertEqual(forms.window(for: "Speaker")?.isVisible, true)

        runtime.setVisible(AIMPFormRole.miniPlayerForm, true)
        update()
        XCTAssertNil(forms.window(for: AIMPFormRole.miniPlayerForm), "not while the deck shows")
        deck.orderOut(nil)
        update()
        let mini = try XCTUnwrap(forms.window(for: AIMPFormRole.miniPlayerForm))
        XCTAssertTrue(mini.isVisible)
        XCTAssertEqual(forms.window(for: "Speaker")?.isVisible, false, "the deck's forms go with it")
        XCTAssertNil(forms.window(for: "TrayControlFlow"), "its bar waits for the pointer")
        let screen = try XCTUnwrap((deck.screen ?? NSScreen.main)?.visibleFrame)
        let miniFrame = WindowManager.shared.dockingFrame(of: mini)
        XCTAssertEqual(miniFrame.maxX, screen.maxX, accuracy: 0.5, "by the tray: the screen's right edge")
        XCTAssertEqual(miniFrame.minY, screen.minY, accuracy: 0.5, "and its foot")

        update(children: true)
        let bar = try XCTUnwrap(forms.window(for: "TrayControlFlow"))
        XCTAssertTrue(bar.isVisible)
        XCTAssertEqual(WindowManager.shared.dockingFrame(of: bar).minY, miniFrame.maxY, accuracy: 0.5, "on its top edge")
        update()
        XCTAssertFalse(bar.isVisible)
    }

    /// A drag of its right edge widens the Mini Player's window and leaves its height, which its page locks
    /// (AIMP 5.40 drags Analogue's 239 to 539 wide, 127 tall throughout; #1161).
    func testADragOfItsEdgeWidensTheMiniPlayer() throws {
        let form = #"<layout><items><item class="LayoutContainer" name="Bar"><properties><property name="Alignment" value="laClient"/><property name="AllowResizeByHeight" value="False"/><property name="SizeMinimal" value="100,50"/><property name="Color" value="-1"/></properties></item></items></layout>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", #"<form name="AIMPMainForm"/>"#), ("TrayControl.xml", form),
            ("Schema.xml", #"<schema><forms><form name="TrayControl"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms></schema>"#)]))
        let view = AIMPSkinMainView()
        view.formName = AIMPFormRole.miniPlayerForm
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        let natural = view.sizing.canvas
        XCTAssertEqual(natural, CGSize(width: 100, height: 50))
        // The pointer cannot be moved here: the drag starts 150 left and 80 above where it is.
        let pointer = NSEvent.mouseLocation
        view.sizing.drag = (NSPoint(x: pointer.x - 150, y: pointer.y + 80), natural, true, true)
        view.resize()
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 250, height: 50))
        XCTAssertEqual(view.displaySize, CGSize(width: 250, height: 50), "what the window shows follows")
        view.endResize()
        XCTAssertEqual(view.displaySize, CGSize(width: 250, height: 50), "and holds as the drag ends")
    }

    /// The sizing band is at the visible edge of a short bar in a tall soft shadow, though the lowest
    /// line it is looked for along passes under the bar (Analogue's Mini Player, #1161).
    func testTheSizingBandOfAShortBarIsAtItsVisibleEdge() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 360, height: 96))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist()), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        var frame = try XCTUnwrap(view.drawnFrame)
        let width = frame.image.width, height = frame.image.height, scale = CGFloat(width) / 360
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        // From the top (CoreGraphics counts from the bottom): the bar is rows 20 to 60 of 96, 26 in from the right.
        context.fill(CGRect(x: 26 * scale, y: 36 * scale, width: 308 * scale, height: 40 * scale))
        frame.alpha = AIMPAlphaMask(context.makeImage())
        view.drawnFrame = frame
        view.refreshSizingBounds()
        XCTAssertEqual(view.sizingBounds.size, NSSize(width: 334, height: 60))
    }

    /// A skin that fails to load while the Mini Player shows leaves none to show: the deck comes back
    /// rather than staying hidden with no window of the player on screen.
    func testADeckHiddenForTheMiniPlayerComesBackWhenTheSkinGoes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("aimp-mini-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let controller = AIMPSkinMainWindowController(importer: AIMPSkinImporter(directoryURL: folder, defaults: scopedDefaults()),
                                                      store: AIMPSkinStore(defaults: scopedDefaults()), loader: nil)
        defer {
            controller.prepareForUITeardown()
            controller.window?.orderOut(nil)
        }
        controller.present((try deckWithMiniPlayer(), folder.appendingPathComponent("Mini.acs5")), error: nil)
        let measured = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated { controller.forms.hasContent(AIMPFormRole.miniPlayerForm) }
        }, object: nil)
        wait(for: [measured], timeout: 10)
        XCTAssertTrue(controller.showMiniPlayer())
        XCTAssertTrue(controller.deckHiddenForMiniPlayer)

        controller.present(nil, error: CocoaError(.fileReadCorruptFile))
        XCTAssertFalse(controller.deckHiddenForMiniPlayer, "no skin, no Mini Player: the deck is back")
        XCTAssertEqual(controller.window?.isVisible, true)
    }

    /// A window the Mini Player holds that is shown again, by whatever path, leaves the held set, so the
    /// deck's return does not order it front after the user hides it; a window still held stays.
    func testAWindowTheUserShowsWhileHeldIsNotBroughtBackWithTheDeck() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("aimp-mini-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let controller = AIMPSkinMainWindowController(importer: AIMPSkinImporter(directoryURL: folder, defaults: scopedDefaults()),
                                                      store: AIMPSkinStore(defaults: scopedDefaults()), loader: nil)
        defer { controller.window?.orderOut(nil) }
        let shownAgain = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: true)
        let stillHeld = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: true)
        controller.hiddenWithDeck = [shownAgain, stillHeld]
        shownAgain.orderFront(nil)
        try XCTSkipUnless(shownAgain.isVisible, "no window server to show a window in this run")

        // The window server tells a shown window by its occlusion change; a test process gets none, so
        // it is posted here, for the shown window and for the one still ordered out.
        for window in [shownAgain, stillHeld] {
            NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        XCTAssertEqual(controller.hiddenWithDeck.count, 1)
        XCTAssertTrue(controller.hiddenWithDeck.first === stillHeld)
        shownAgain.orderOut(nil)
    }

    /// `MinimizedToTray` brings the deck back as `RestoreFromTray` does: AIMP 5.40 restores 7themes'
    /// deck on its Mini Player's `TCButtonRestore`, bound to it (row 161).
    func testTheMiniPlayersKeysRestoreKeepOnTopAndMinimize() throws {
        let skin = try skin()
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 20), form: "TrayControl"))
        func kind(_ name: String) throws -> AIMPSkinTarget.Kind { try XCTUnwrap(frame.targets.first { $0.name == name }).kind }
        guard case .toggle(item: "TrayControl") = try kind("Main") else { return XCTFail("RestoreFromTray hides it: \(try kind("Main"))") }
        guard case .action(.mainStayOnTop) = try kind("Top") else { return XCTFail("StayOnTop: \(try kind("Top"))") }
        guard case .toggle(item: "TrayControl") = try kind("Tray") else { return XCTFail("MinimizedToTray restores the deck: \(try kind("Tray"))") }
    }

    /// AIMP reads pin names without regard to case (`AIMPSkinSource`), so a skin spelling the Mini
    /// Player's keys in lower case works as the canonical spelling does, on the key and its state.
    func testTheMiniPlayersKeysMatchPinNamesWithoutCase() throws {
        let key = { (name: String, pin: String, x: Int) in
            """
            <control class="Button" name="\(name)"><properties><property name="Bindings"><link Source="TrayControl" SourcePin="\(pin)" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="\(x),0,0,0" Size="20,20"/></properties></control>
            """
        }
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", #"<form name="AIMPMainForm"/>"#),
            ("Schema.xml", #"<schema><forms><form name="TrayControl"/><form name="TrayControlFlow" master="TrayControl"/></forms></schema>"#),
            ("TrayControl.xml", """
            <layout><items><item class="LayoutContainer" name="TC">
              <properties><property name="SizeMinimal" value="100,20"/></properties>
              <controls>\(key("Main", "restorefromtray", 0))\(key("Top", "stayontop", 30))\(key("Tray", "minimizedtotray", 60))\(key("Pin", "pinchildren", 90))</controls>
            </item></items></layout>
            """),
            ("TrayControlFlow.xml", #"<layout><items><item class="LayoutContainer" name="Flow"/></items></layout>"#),
        ]))
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 20), form: "TrayControl"))
        func kind(_ name: String) throws -> AIMPSkinTarget.Kind { try XCTUnwrap(frame.targets.first { $0.name == name }).kind }
        guard case .toggle(item: "TrayControl") = try kind("Main") else { return XCTFail("restorefromtray hides it: \(try kind("Main"))") }
        guard case .action(.mainStayOnTop) = try kind("Top") else { return XCTFail("stayontop: \(try kind("Top"))") }
        guard case .toggle(item: "TrayControl") = try kind("Tray") else { return XCTFail("minimizedtotray: \(try kind("Tray"))") }
        guard case .action(.miniPlayerPinChildren) = try kind("Pin") else { return XCTFail("pinchildren pins the bar: \(try kind("Pin"))") }
        let names = skin.index.names
        XCTAssertEqual(AIMPSkinSource("TrayControl", "pinchildren", names: names), .player(.miniPlayerPinned))
        XCTAssertEqual(AIMPSkinSource("TrayControl", "stayontop", names: names), .player(.stayOnTop))
        XCTAssertEqual(AIMPSkinSource("TrayControl", "active", names: names), .value(1))
    }

    /// Only a companion's key toggles it: a Mini Player source the skin does not list as a companion
    /// must not turn on either restore key (the `where` guards each pattern of the case).
    func testTheMiniPlayersRestoreKeysToggleOnlyACompanion() throws {
        for pin in ["restorefromtray", "minimizedtotray"] {
            let node = try AIMPTestProject.node(#"<control><properties><property name="Bindings"><link Source="TrayControl" SourcePin="\#(pin)" TargetPin="Action"/></property></properties></control>"#)
            let bindings = AIMPSkinBindings(node, names: .init())
            if case .toggle? = AIMPSkinControl.Input.press(bindings, handlers: .init(), index: AIMPSkinIndex(names: .init())) {
                XCTFail("\(pin) toggles a source that is no companion")
            }
        }
    }
}
