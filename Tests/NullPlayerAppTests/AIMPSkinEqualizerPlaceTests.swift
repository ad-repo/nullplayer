import XCTest
@testable import NullPlayer

/// A skin that holds the equalizer's band sliders draws the equalizer itself, in a window of its own
/// (ZEN's `EquaForm`) or in the deck: NullPlayer's Equalizer window never opens beside it.
@MainActor
final class AIMPSkinEqualizerPlaceTests: XCTestCase {
    private static let slider = #"<controls><control class="SliderVertical" name="Band"><properties><property name="Bindings"><link Source="prvEqualizer" SourcePin="Band1" TargetPin="Action"/></property></properties></control></controls>"#
    private static let curve = #"<controls><control class="EqualizerDisplay" name="Curve"/></controls>"#
    private static let plainDeck = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item></items></layout>"#

    private func skin(main: String = plainDeck, form: String? = nil) throws -> AIMPSkin {
        let forms = form == nil ? "" : #"<form name="EquaForm" master="AIMPMainForm"><properties><property name="InitialVisible" value="False"/></properties></form>"#
        var entries = [("AIMPMainForm.xml", main), ("Schema.xml", "<schema><forms>\(forms)</forms></schema>")]
        if let form { entries.append(("EquaForm.xml", #"<layout><items><item name="Bands"><properties><property name="Size" value="80,30"/></properties>\#(form)</item></items></layout>"#)) }
        return try AIMPSkinLoader.load(data: AIMPTestProject.data(entries))
    }

    private func controller(_ skin: AIMPSkin) throws -> AIMPSkinMainWindowController {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.lastPathComponent))
        addTeardownBlock { defaults.removePersistentDomain(forName: folder.lastPathComponent) }
        let controller = AIMPSkinMainWindowController(importer: AIMPSkinImporter(directoryURL: folder, defaults: defaults),
                                                      store: AIMPSkinStore(defaults: defaults), loader: nil)
        controller.present((skin, folder.appendingPathComponent("Test.acs5")), error: nil)
        return controller
    }

    func testAWindowOfBandSlidersIsTheEqualizer() throws {
        let controller = try controller(skin(form: Self.slider))
        defer { controller.prepareForUITeardown() }
        XCTAssertTrue(controller.drawsSurface(.equalizer))
        XCTAssertTrue(controller.toggleClosesSurface(.equalizer))
        XCTAssertFalse(controller.isShowingSurface(.equalizer))
        for shown in [true, false] {
            controller.revealSurface(.equalizer, toggle: true, restoredFrame: nil)
            controller.forms.materializedAuxiliaryWindows.forEach { $0.makeUnseen() }
            XCTAssertEqual(controller.isShowingSurface(.equalizer), shown)
        }
    }

    /// On a page of the deck: opened by turning to it, never closed, as a `.wmz` skin's.
    func testBandSlidersOnADeckPageAreTheEqualizer() throws {
        let deck = """
        <layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
          <items><item class="LayoutContainer" name="Playing"/><item class="LayoutContainer" name="EQ">\(Self.slider)</item></items></item></items></layout>
        """
        let controller = try controller(skin(main: deck))
        defer { controller.prepareForUITeardown() }
        XCTAssertTrue(controller.drawsSurface(.equalizer))
        XCTAssertFalse(controller.toggleClosesSurface(.equalizer))
        XCTAssertFalse(controller.isShowingSurface(.equalizer), "on its other page")
        for _ in 0..<2 {
            controller.revealSurface(.equalizer, toggle: true, restoredFrame: nil)
            XCTAssertTrue(controller.isShowingSurface(.equalizer))
        }
    }

    /// On a page gated by an item nothing shows and no counter turns: the page never opens, so NullPlayer's serves.
    func testBandSlidersOnAPageNoCounterCanTurnOnAreNoEqualizer() throws {
        let deck = """
        <layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
          <items><item class="LayoutContainer" name="Playing"/><item class="LayoutContainer" name="EQ"><properties><property name="Bindings"><link Source="Gate" SourcePin="Visibility" TargetPin="Visibility"/></property></properties>\(Self.slider)</item></items></item>
          <item name="Gate"><properties><property name="InitialVisible" value="False"/></properties></item></items></layout>
        """
        let controller = try controller(skin(main: deck))
        defer { controller.prepareForUITeardown() }
        XCTAssertFalse(controller.drawsSurface(.equalizer))
    }

    /// On a page whose own binding reads a counter, the group having no `ActivePage` (Kubeba, Mizizi Twiga V3):
    /// the counter turns it, so what else reads the counter follows.
    func testBandSlidersOnAPageItsGatesCounterTurnsOnAreTheEqualizer() throws {
        func page(_ name: String, at position: Int, _ body: String = "") -> String {
            #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Bindings"><link Expression="Value = \#(position)" Source="Switch" SourcePin="Position" TargetPin="Visibility"/></property></properties>\#(body)</item>"#
        }
        let deck = """
        <layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
          <items>\(page("Cover", at: 0))\(page("Vis", at: 1))\(page("EQ", at: 2, Self.slider))</items></item></items></layout>
        """
        let schema = #"<schema><forms/><providers><provider class="LogicalOperatorCounter" name="Switch"><properties><property name="Module" value="3"/></properties></provider></providers></schema>"#
        let controller = try controller(AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", deck), ("Schema.xml", schema)])))
        defer { controller.prepareForUITeardown() }
        XCTAssertTrue(controller.drawsSurface(.equalizer))
        XCTAssertFalse(controller.isShowingSurface(.equalizer))
        controller.revealSurface(.equalizer, toggle: true, restoredFrame: nil)
        let landed = expectation(description: "the counter's turn landed")
        controller.runtime?.whenCountersLand { landed.fulfill() }
        wait(for: [landed], timeout: 10)
        XCTAssertTrue(controller.isShowingSurface(.equalizer))
        XCTAssertEqual(controller.runtime?.flow.value("Switch", "Position"), 2)
    }

    /// Two nested pages each turned by one counter, at positions the route cannot both hold: each passes alone,
    /// so the route must be refused as a whole, or the later turn hides the ancestor page.
    func testNestedPagesNeedingDifferentPositionsOfOneCounterAreNoEqualizer() throws {
        func page(_ name: String, at position: Int, _ body: String = "") -> String {
            #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Bindings"><link Expression="Value = \#(position)" Source="Switch" SourcePin="Position" TargetPin="Visibility"/></property></properties>\#(body)</item>"#
        }
        let inner = #"<item class="LayoutTabbedGroup" name="Inner"><properties><property name="Alignment" value="laClient"/></properties><items>\#(page("Plain", at: 0))\#(page("EQ", at: 2, Self.slider))</items></item>"#
        let deck = """
        <layout><items><item class="LayoutTabbedGroup" name="Outer"><properties><property name="Alignment" value="laClient"/></properties>
          <items>\(page("Cover", at: 0))\(page("Vis", at: 1, "<items>\(inner)</items>"))</items></item></items></layout>
        """
        let schema = #"<schema><forms/><providers><provider class="LogicalOperatorCounter" name="Switch"><properties><property name="Module" value="3"/></properties></provider></providers></schema>"#
        let controller = try controller(AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", deck), ("Schema.xml", schema)])))
        defer { controller.prepareForUITeardown() }
        XCTAssertFalse(controller.drawsSurface(.equalizer), "no one position of the counter opens both pages")
    }

    /// The same gated page in a window of its own is still the skin's: the window opens, and its keys turn it (Alchemy).
    func testAGatedPageInItsOwnWindowIsStillTheEqualizer() throws {
        let pages = """
        <items><item class="LayoutTabbedGroup" name="Pages"><items><item class="LayoutContainer" name="About"/>
          <item class="LayoutContainer" name="EQ"><properties><property name="Bindings"><link Source="Gate" SourcePin="Visibility" TargetPin="Visibility"/></property></properties>\(Self.slider)</item></items></item>
          <item name="Gate"><properties><property name="InitialVisible" value="False"/></properties></item></items>
        """
        let controller = try controller(skin(form: pages))
        defer { controller.prepareForUITeardown() }
        XCTAssertTrue(controller.drawsSurface(.equalizer))
    }

    func testACurveAloneLeavesNullPlayersEqualizer() throws {
        let controller = try controller(skin(form: Self.curve))
        defer { controller.prepareForUITeardown() }
        XCTAssertFalse(controller.drawsSurface(.equalizer), "its bands cannot be moved")
    }

    /// A band slider in a panel the skin hides until a key shows it: the panel is on the way to the sliders, so
    /// the page's equalizer shows it, and turning to the page reveals it.
    func testAHiddenPanelOnADeckPageIsRevealedWithIt() throws {
        let panel = #"<controls><control class="Panel" name="Holder"><properties><property name="InitialVisible" value="False"/></properties>\#(Self.slider)</control></controls>"#
        let deck = """
        <layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
          <items><item class="LayoutContainer" name="Playing"/><item class="LayoutContainer" name="EQ">\(panel)</item></items></item></items></layout>
        """
        let deckSkin = try skin(main: deck)
        guard case .equalizer(let place) = AIMPSkinSurfaceSource(.equalizer, flow: AIMPSkinDataflow(skin: deckSkin, host: .init(), state: .init())) else {
            return XCTFail("the deck's sliders are the equalizer")
        }
        XCTAssertEqual(place.path.last, "Holder")
        XCTAssertEqual(place.reveal(AIMPSkinDataflow(skin: deckSkin, host: .init(), state: .init())).changes.map(\.name), ["Holder"])
        let controller = try controller(deckSkin)
        defer { controller.prepareForUITeardown() }
        controller.revealSurface(.equalizer, toggle: true, restoredFrame: nil)
        XCTAssertTrue(controller.isShowingSurface(.equalizer))
    }

    /// A counter that selects a page whose own gate stays shut turns nothing on: the page never shows, so
    /// NullPlayer's equalizer serves.
    func testACounterThatSelectsAGatedPageIsNoEqualizer() throws {
        let screens = """
        <layout><items><item class="LayoutTabbedGroup" name="Screens"><properties><property name="Alignment" value="laClient"/>
          <property name="Bindings"><link Source="Playing" SourcePin="Position" TargetPin="ActivePage"/></property></properties>
          <items><item class="LayoutContainer" name="NowPlaying"/><item class="LayoutContainer" name="EQ"><properties><property name="Bindings"><link Source="Gate" SourcePin="Visibility" TargetPin="Visibility"/></property></properties>\(Self.slider)</item></items></item>
          <item name="Gate"><properties><property name="InitialVisible" value="False"/></properties></item></items></layout>
        """
        let schema = #"<providers><provider name="Playing" class="ScriptableOperatorCounter"><properties><property name="Module" value="2"/></properties></provider></providers>"#
        let controller = try controller(AIMPScriptFixtures.skin(form: screens, schema: schema))
        defer { controller.prepareForUITeardown() }
        XCTAssertFalse(controller.drawsSurface(.equalizer), "the counter reaches the page, its gate does not open")
    }

    /// A band-slider form docked in the deck is open-only, as the deck's own are: a toggle does not put it away.
    func testADockedEqualizerFormIsOpenOnly() throws {
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item><item class="LayoutDockSite" name="EqualizerSite"><properties><property name="ControlName" value="EqualizerFrame"/></properties></item></items></layout>"#
        let eq = #"<layout><items><item name="Bands"><properties><property name="Size" value="80,30"/></properties>\#(Self.slider)</item></items></layout>"#
        let schema = #"<schema><forms/></schema>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("EqualizerFrame.xml", eq)]))
        let controller = try controller(skin)
        defer { controller.prepareForUITeardown() }
        XCTAssertTrue(controller.drawsSurface(.equalizer))
        XCTAssertFalse(controller.toggleClosesSurface(.equalizer))
    }

    /// A skin switch with the equalizer open turns the incoming skin's own equalizer page on, rather than leaving it
    /// shut for the fallback to close NullPlayer's window.
    func testASkinSwitchOpensTheIncomingEqualizerPage() throws {
        let controller = try controller(skin(form: Self.slider))
        defer { controller.prepareForUITeardown() }
        controller.revealSurface(.equalizer, toggle: true, restoredFrame: nil)
        controller.forms.materializedAuxiliaryWindows.forEach { $0.makeUnseen() }
        XCTAssertTrue(controller.isShowingSurface(.equalizer))

        let deck = """
        <layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
          <items><item class="LayoutContainer" name="Playing"/><item class="LayoutContainer" name="EQ">\(Self.slider)</item></items></item></items></layout>
        """
        let incoming = try skin(main: deck)
        controller.present((incoming, FileManager.default.temporaryDirectory.appendingPathComponent("Incoming.acs5")), error: nil)
        XCTAssertTrue(controller.isShowingSurface(.equalizer), "the incoming page is on")
    }

    /// A band-slider form docked on the deck's second page is drawn only while that page shows: it is not the
    /// equalizer until the page turns to it, and the equalizer's toggle turns the page.
    func testADockedEqualizerFormOnADeckPageIsShownWithItsPage() throws {
        let main = """
        <layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
          <items><item class="LayoutContainer" name="Playing"/><item class="LayoutContainer" name="EQ"><items><item class="LayoutDockSite" name="EqualizerSite"><properties><property name="ControlName" value="EqualizerFrame"/></properties></item></items></item></items></item></items></layout>
        """
        let eq = #"<layout><items><item name="Bands"><properties><property name="Size" value="80,30"/></properties>\#(Self.slider)</item></items></layout>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", #"<schema><forms/></schema>"#), ("EqualizerFrame.xml", eq)]))
        let controller = try controller(skin)
        defer { controller.prepareForUITeardown() }
        XCTAssertTrue(controller.drawsSurface(.equalizer))
        XCTAssertFalse(controller.isShowingSurface(.equalizer), "its page is not on")
        controller.revealSurface(.equalizer, toggle: true, restoredFrame: nil)
        XCTAssertTrue(controller.isShowingSurface(.equalizer))
    }

    /// A panel a script hides as the skin loads (`InitialVisible` False in its restyled properties) hides its sliders,
    /// so the placement is not shown: the check reads the control as layout draws it.
    func testAPanelAScriptHidesHidesItsSliders() throws {
        let panel = #"<controls><control class="Panel" name="Holder">\#(Self.slider)</control></controls>"#
        let deckSkin = try skin(main: #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties>\#(panel)</item></items></layout>"#)
        var state = AIMPSkinState()
        state.script["Holder"].properties["InitialVisible"] = "False"
        let flow = AIMPSkinDataflow(skin: deckSkin, host: .init(), state: state)
        guard case .equalizer(let place) = AIMPSkinSurfaceSource(.equalizer, flow: flow) else {
            return XCTFail("the deck's sliders are the equalizer")
        }
        XCTAssertEqual(place.path.last, "Holder")
        XCTAssertFalse(place.isShown(flow))
    }

    /// A band-slider form docked on a deck page that is not on screen is no open equalizer: a skin switch does not
    /// carry it, so the incoming skin's equalizer page stays shut.
    func testASkinSwitchDoesNotCarryAnOutgoingDockedEqualizerForm() throws {
        let main = """
        <layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
          <items><item class="LayoutContainer" name="Playing"/><item class="LayoutContainer" name="EQ"><items><item class="LayoutDockSite" name="EqualizerSite"><properties><property name="ControlName" value="EqualizerFrame"/></properties></item></items></item></items></item></items></layout>
        """
        let eq = #"<layout><items><item name="Bands"><properties><property name="Size" value="80,30"/></properties>\#(Self.slider)</item></items></layout>"#
        let outgoing = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", #"<schema><forms/></schema>"#), ("EqualizerFrame.xml", eq)]))
        let controller = try controller(outgoing)
        defer { controller.prepareForUITeardown() }
        XCTAssertFalse(controller.isShowingSurface(.equalizer), "its page is not on")

        let deck = """
        <layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
          <items><item class="LayoutContainer" name="Playing"/><item class="LayoutContainer" name="EQ">\(Self.slider)</item></items></item></items></layout>
        """
        controller.present((try skin(main: deck), FileManager.default.temporaryDirectory.appendingPathComponent("Incoming.acs5")), error: nil)
        XCTAssertFalse(controller.isShowingSurface(.equalizer), "an outgoing deck equalizer is not carried")
    }
}
