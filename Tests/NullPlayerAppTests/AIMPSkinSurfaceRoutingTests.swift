import XCTest
@testable import NullPlayer

/// An AIMP skin's own playlist and library as the shared surface route sees them
/// (`SkinSurfaceRouter`): the skin draws those it has forms for, in a window or docked in the deck;
/// a show waits for the first skin; a skin switch carries whether each is open. Skins are
/// synthesized; nothing launches the app.
@MainActor
final class AIMPSkinSurfaceRoutingTests: XCTestCase {

    func testASkinDrawsTheListsItHasItsOwnOf() throws {
        let folder = try temporaryFolder()
        let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
        defer { controller.prepareForUITeardown() }
        for surface in SkinSurface.allCases {
            XCTAssertFalse(controller.drawsSurface(surface), "the unskinned panel draws none: \(surface)")
        }
        XCTAssertFalse(controller.deferUntilSkinLoads(.playlist) { XCTFail("held") }, "the panel is up")

        let url = folder.appendingPathComponent("Own Playlist.acs5")
        controller.present((try AIMPSkinLoader.load(data: AIMPTestProject.skinWithOwnPlaylist()), url), error: nil)
        XCTAssertTrue(controller.drawsSurface(.playlist))
        XCTAssertFalse(controller.drawsSurface(.library))
        XCTAssertFalse(controller.drawsSurface(.equalizer), "no band sliders: NullPlayer's EQ serves")

        controller.revealSurface(.playlist, toggle: true, restoredFrame: nil)
        controller.forms.materializedAuxiliaryWindows.forEach { $0.makeUnseen() }
        XCTAssertTrue(controller.isShowingSurface(.playlist))
        controller.revealSurface(.playlist, toggle: false, restoredFrame: nil)
        controller.forms.materializedAuxiliaryWindows.forEach { $0.makeUnseen() }
        XCTAssertTrue(controller.isShowingSurface(.playlist), "a show leaves it open")
        controller.revealSurface(.playlist, toggle: true, restoredFrame: nil)
        controller.forms.materializedAuxiliaryWindows.forEach { $0.makeUnseen() }
        XCTAssertFalse(controller.isShowingSurface(.playlist))
    }

    /// A playlist docked in the deck (Telos, Soot) is the skin's too: the route shows and hides it in
    /// place, and it never gets a window.
    func testADockedPlaylistIsRoutedInPlace() throws {
        let folder = try temporaryFolder()
        let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
        defer { controller.prepareForUITeardown() }
        let url = folder.appendingPathComponent("Docked Playlist.acs5")
        controller.present((try AIMPSkinLoader.load(data: AIMPTestProject.skinWithOwnPlaylist(docked: true)), url), error: nil)
        XCTAssertTrue(controller.drawsSurface(.playlist))
        controller.revealSurface(.playlist, toggle: false, restoredFrame: nil)
        controller.forms.materializedAuxiliaryWindows.forEach { $0.makeUnseen() }
        XCTAssertTrue(controller.isShowingSurface(.playlist))
        controller.revealSurface(.playlist, toggle: true, restoredFrame: nil)
        controller.forms.materializedAuxiliaryWindows.forEach { $0.makeUnseen() }
        XCTAssertFalse(controller.isShowingSurface(.playlist))
        XCTAssertTrue(controller.managedSkinWindows.isEmpty)
    }

    /// A playlist manager key shows or hides a playlist in a window of its own, and leaves one the deck shows be:
    /// CyberLink PowerPlayer's hid the list with the bar the key is on (#1299). A docked one hidden, it shows.
    func testAPlaylistManagerKeyLeavesADockedPlaylistBe() throws {
        let folder = try temporaryFolder()
        for (docked, visible, asks) in [(true, true, false), (true, false, true), (false, true, true)] {
            let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
            defer { controller.prepareForUITeardown() }
            controller.present((try AIMPSkinLoader.load(data: AIMPTestProject.skinWithOwnPlaylist(docked: docked)),
                                folder.appendingPathComponent("Own \(docked) \(visible).acs5")), error: nil)
            controller.runtime?.state.script["PlaylistWindow"].visible = visible
            try assertPlaylistManagerKey(controller, asks: asks, "docked \(docked), visible \(visible)")
        }
    }

    /// PowerPlayer's list is the deck's own, on the main form with no dock site, so the key always leaves it be.
    /// A deck list behind a site (`PlaylistFrame`) is the deck's while the site shows it: hidden, the key shows it.
    func testAPlaylistManagerKeyLeavesADeckListBe() throws {
        let folder = try temporaryFolder()
        let powerPlayer = #"<layout><items><item class="LayoutContainer" name="Deck"><controls><control name="List" link="Playlist"/></controls></item></items></layout>"#
        let sited = #"<layout><items><item class="LayoutContainer" name="PlaylistFrame"><controls><control name="List" link="Playlist"/></controls></item></items></layout>"#
        for (main, site, visible, asks) in [(powerPlayer, nil, true, false), (sited, "PlaylistFrame", true, false), (sited, "PlaylistFrame", false, true)] {
            let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
            defer { controller.prepareForUITeardown() }
            controller.present((try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)])),
                                folder.appendingPathComponent("Deck \(site ?? "none") \(visible).acs5")), error: nil)
            if let site { controller.runtime?.setVisible([], decks: [(site: site, pages: [], visible: visible)]) }
            XCTAssertTrue(controller.drawsSurface(.playlist))
            try assertPlaylistManagerKey(controller, asks: asks, "site \(site ?? "none"), visible \(visible)")
        }
    }

    /// Performs the playlist manager key through the view the controller answers, and checks what it asked the player.
    private func assertPlaylistManagerKey(_ controller: AIMPSkinMainWindowController, asks: Bool, _ message: String) throws {
        let runtime = try XCTUnwrap(controller.runtime)
        var asked: [AIMPSkinCommand] = []
        runtime.onAction = { asked.append($0) }
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        view.delegate = controller
        view.runtime = runtime
        view.perform(try XCTUnwrap(AIMPAction("acPlaylistManager")), at: .zero)
        XCTAssertEqual(asked, asks ? [.action(.mainShowPlaylist)] : [], message)
    }

    /// A dock site reads visible only while it holds its form, docked and shown, as the layout
    /// draws it: Telos's `DockingState` counter watches its sites' `Visibility` to re-arrange its
    /// columns, so a playlist opened from the menu has to move it.
    func testADockSiteIsVisibleOnlyWhileItsFormShows() throws {
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPTestProject.skinWithOwnPlaylist(docked: true)), player: .probe)
        runtime.state.script["PlaylistWindow"].visible = false
        XCTAssertEqual(runtime.flow.value("Site", "Visibility"), 0)
        runtime.state.script["PlaylistWindow"].visible = true
        XCTAssertEqual(runtime.flow.value("Site", "Visibility"), 1)
        runtime.state.script["PlaylistWindow"].docked = false
        XCTAssertEqual(runtime.flow.value("Site", "Visibility"), 0, "undocked, the form is in its own window")
    }

    /// A launch restores the playlist before the selected skin has loaded: the show waits for it,
    /// then runs once, after the skin is up. So does the equalizer.
    func testAListShowWaitsForTheFirstSkin() throws {
        let folder = try temporaryFolder()
        let importer = self.importer(folder)
        try AIMPTestProject.skinWithOwnPlaylist().write(to: folder.appendingPathComponent("Own Playlist.acs5"))
        importer.selection.select("Own Playlist")
        let controller = AIMPSkinMainWindowController(importer: importer, store: store(), loader: nil)
        defer { controller.prepareForUITeardown() }

        var opened: [Bool] = []
        XCTAssertTrue(controller.deferUntilSkinLoads(.equalizer) {})
        XCTAssertTrue(controller.deferUntilSkinLoads(.playlist) { opened.append(controller.drawsSurface(.playlist)) })
        XCTAssertEqual(opened, [])

        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !opened.isEmpty }, object: nil)
        wait(for: [loaded], timeout: 10)
        XCTAssertEqual(opened, [true], "replayed once, with the skin's own playlist to route to")
        XCTAssertFalse(controller.deferUntilSkinLoads(.playlist) { XCTFail("held") })
    }

    /// A skin switch neither opens nor closes the skin's own playlist; its window is the skin's,
    /// made only once wanted (the deck here is never on screen), and gone with it.
    func testASkinSwitchCarriesWhetherItsOwnPlaylistIsOpen() throws {
        let folder = try temporaryFolder()
        let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
        defer { controller.prepareForUITeardown() }
        let url = folder.appendingPathComponent("Own Playlist.acs5")
        func switchSkin() throws { controller.present((try AIMPSkinLoader.load(data: AIMPTestProject.skinWithOwnPlaylist()), url), error: nil) }

        // The carry reads the routed answer, which is `WindowManager`'s for its main window: here the
        // controller is not it, so the first skin starts closed, as NullPlayer's playlist is.
        try switchSkin()
        XCTAssertFalse(controller.isShowingSurface(.playlist), "the first skin carries NullPlayer's closed playlist")
        XCTAssertEqual(controller.managedSkinWindows.count, 0, "not wanted yet")

        controller.present(nil, error: nil)
        XCTAssertFalse(controller.drawsSurface(.playlist))
        XCTAssertEqual(controller.managedSkinWindows.count, 0, "gone with the skin")
    }

    /// A playlist docked in the deck is part of it: a skin switch with NullPlayer's playlist closed
    /// leaves it as AIMP starts it, shown (FLAT DARK's playlist page, which the carry closed onto its
    /// "Restore" placeholder; Bliss Compact Dark's list).
    func testASkinSwitchLeavesADockedPlaylistAsTheSkinStartsIt() throws {
        let folder = try temporaryFolder()
        let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
        defer { controller.prepareForUITeardown() }
        let url = folder.appendingPathComponent("Docked Playlist.acs5")
        XCTAssertFalse(WindowManager.shared.isPlaylistVisible, "NullPlayer's playlist is closed")
        controller.present((try AIMPSkinLoader.load(data: AIMPTestProject.skinWithOwnPlaylist(docked: true)), url), error: nil)
        XCTAssertTrue(controller.isShowingSurface(.playlist))
    }

    /// A counter turn a skin switch or a library handoff sends is not a press: its counter's script may not ask for
    /// what only a press may (`AIMPSkinRuntime.send`). A press's turn may.
    func testAnAutomaticCounterTurnMayNotAskForWhatOnlyAPressMay() throws {
        let screens = """
        <layout><items><item class="LayoutTabbedGroup" name="Screens"><properties><property name="Alignment" value="laClient"/>
          <property name="Bindings"><link Source="Playing" SourcePin="Position" TargetPin="ActivePage"/></property></properties>
          <items><item class="LayoutContainer" name="NowPlaying"/><item class="LayoutContainer" name="Browse"/></items></item></items></layout>
        """
        let quit = """
        <program><procedure><name text="Execute"/><compoundstmt>
          <callstmt><dsgn><node text="FindObject"/><expr><string text="'acMainExit'"/></expr><node text="Execute"/></dsgn></callstmt>
        </compoundstmt></procedure></program>
        """
        let schema = #"<providers><provider name="Playing" class="ScriptableOperatorCounter"><properties><property name="Script" value="Quit"/><property name="Module" value="2"/></properties></provider></providers>"#
        let skin = try AIMPScriptFixtures.skin(form: screens, scripts: ["Quit": quit], schema: schema)

        let automatic = AIMPSkinRuntime(skin: skin, player: .probe)
        automatic.scripts.timing = .inline
        var asked: [AIMPSkinCommand] = []
        automatic.onAction = { asked.append($0) }
        automatic.setVisible([], decks: [(site: "Browse", pages: [], visible: true)])
        XCTAssertEqual(automatic.flow.activePage("Screens"), 1, "the counter turned the group")
        XCTAssertEqual(asked, [], "not a press: the quit is not asked")

        let pressed = AIMPSkinRuntime(skin: skin, player: .probe)
        pressed.scripts.timing = .inline
        var pressAsked: [AIMPSkinCommand] = []
        pressed.onAction = { pressAsked.append($0) }
        pressed.setCounter("Playing", to: 1)
        XCTAssertEqual(pressAsked, [.action(.mainExit)], "a press may ask")
    }

    /// A library form docked in the deck is handed over as its lists are: a script undocks it, and NullPlayer's
    /// window is the return that is pending, as it is for lists moved out of the deck.
    func testADockedLibraryFormIsHandedToTheDeckAndReturnsWhenUndocked() throws {
        let folder = try temporaryFolder()
        let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
        defer { controller.prepareForUITeardown() }
        controller.present((try AIMPSkinLibraryFormTests.skin(site: ""), folder.appendingPathComponent("Docked.acs5")), error: nil)
        let runtime = try XCTUnwrap(controller.runtime)
        let presented = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !controller.deferUntilSkinLoads(.library, {}) }, object: nil)
        wait(for: [presented], timeout: 10)
        XCTAssertTrue(controller.drawsSurface(.library), "docked at the start: the deck's")
        controller.revealSurface(.library, toggle: false, restoredFrame: nil)
        runtime.state.script["MusicLibraryFrame"].docked = false
        XCTAssertFalse(controller.drawsSurface(.library))
        XCTAssertTrue(controller.deferUntilSkinLoads(.library) {}, "undocked: NullPlayer's window is pending")
    }

    /// A library the user has open in the deck, its lists just moved out by a script: NullPlayer's window is the
    /// return that is pending (`followLibraryLists`).
    private func libraryPendingItsReturn(_ controller: AIMPSkinMainWindowController, folder: URL) throws {
        controller.present((try AIMPSkinLibraryFormTests.movedListsSkin(), folder.appendingPathComponent("Moved.acs5")), error: nil)
        let runtime = try XCTUnwrap(controller.runtime)
        let presented = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !controller.deferUntilSkinLoads(.library, {}) }, object: nil)
        wait(for: [presented], timeout: 10)
        runtime.state.script["Lists"].parent = "Host"
        controller.revealSurface(.library, toggle: false, restoredFrame: nil)
        runtime.state.script["Lists"].parent = "Home"
        XCTAssertTrue(controller.deferUntilSkinLoads(.library) {}, "the return is pending")
    }

    /// A skin switch in the time a library takes to come back from the deck carries it: the library the user
    /// opened is not lost to the switch.
    func testASkinSwitchCarriesALibraryOnItsWayBackFromTheDeck() throws {
        let folder = try temporaryFolder()
        let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
        defer { controller.prepareForUITeardown() }
        defer { WindowManager.shared.nativeWindow(for: .library)?.orderOut(nil) }
        try libraryPendingItsReturn(controller, folder: folder)
        controller.present(nil, error: nil)
        XCTAssertTrue(WindowManager.shared.isPlexBrowserVisible, "carried to NullPlayer's window")
    }

    /// NullPlayer's library, opened by a skin switch or by the skin's lists leaving the deck, leaves the keyboard
    /// on the player: opened as the key window, it swallowed the player's keys.
    func testALibraryTheSkinBringsUpLeavesThePlayerTheKeyboard() throws {
        for switches in [true, false] {
            let folder = try temporaryFolder()
            let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
            defer { controller.prepareForUITeardown() }
            defer { WindowManager.shared.nativeWindow(for: .library)?.orderOut(nil) }
            try libraryPendingItsReturn(controller, folder: folder)
            let player = KeyCountingWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless,
                                           backing: .buffered, defer: true)
            player.isReleasedWhenClosed = false
            let window = controller.window
            controller.window = player
            defer { controller.window = window }
            if switches { controller.present(nil, error: nil) }
            let opened = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in WindowManager.shared.isPlexBrowserVisible }, object: nil)
            wait(for: [opened], timeout: 10)
            // Once for the library, and once for the open `libraryPendingItsReturn` left held.
            XCTAssertEqual(player.asked, 2, switches ? "a skin switch" : "the lists left the deck")
        }
    }

    /// The browse mode the deck's library had goes with it across the switch, to NullPlayer's window.
    func testASkinSwitchCarriesTheDecksBrowseModeToTheNativeLibrary() throws {
        let folder = try temporaryFolder()
        let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
        defer { controller.prepareForUITeardown() }
        defer { WindowManager.shared.nativeWindow(for: .library)?.orderOut(nil) }
        try libraryPendingItsReturn(controller, folder: folder)
        controller.libraryHost.browseModeRawValue = LibraryBrowseMode.history.rawValue
        controller.present(nil, error: nil)
        XCTAssertEqual(WindowManager.shared.plexBrowserBrowseMode, LibraryBrowseMode.history.rawValue)
    }

    // MARK: - Helpers

    /// A fresh folder for this test's skins, removed when it ends.
    /// A library the user opened in the deck, its lists just moved out by a script: what a restored session asks of
    /// the library waits until it has settled (narrow Soot's saved browse mode was lost, with no browser to take it).
    func testALibraryLeavingTheDeckHoldsWhatIsAskedOfIt() throws {
        let folder = try temporaryFolder()
        let controller = AIMPSkinMainWindowController(importer: importer(folder), store: store(), loader: nil)
        defer { controller.prepareForUITeardown() }
        controller.present((try AIMPSkinLibraryFormTests.movedListsSkin(), folder.appendingPathComponent("Moved.acs5")), error: nil)
        let runtime = try XCTUnwrap(controller.runtime)
        let presented = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !controller.deferUntilSkinLoads(.library, {}) }, object: nil)
        wait(for: [presented], timeout: 10)
        runtime.state.script["Lists"].parent = "Host"
        controller.revealSurface(.library, toggle: false, restoredFrame: nil)
        XCTAssertTrue(controller.drawsSurface(.library))
        var ran = false
        runtime.state.script["Lists"].parent = "Home"
        XCTAssertTrue(controller.deferUntilSkinLoads(.library) { ran = true }, "on its way to NullPlayer's window")
        XCTAssertFalse(controller.deferUntilSkinLoads(.playlist) {}, "the playlist is not")
        XCTAssertFalse(ran)
        runtime.state.script["Lists"].parent = "Host"
        XCTAssertTrue(ran, "back in the deck before the move: asked of the deck's")
        XCTAssertFalse(controller.deferUntilSkinLoads(.library) {})
    }

    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("aimp-own-windows-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func store() -> AIMPSkinStore {
        AIMPSkinStore(defaults: scopedDefaults())
    }

    private func importer(_ folder: URL) -> AIMPSkinImporter {
        AIMPSkinImporter(directoryURL: folder, defaults: scopedDefaults())
    }

}
