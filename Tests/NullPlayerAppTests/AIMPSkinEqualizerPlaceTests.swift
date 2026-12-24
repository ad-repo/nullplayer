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
}
