import XCTest
@testable import NullPlayer

/// A form NullPlayer keeps a window for, held by an undocked dock site (A4's visualization key): the
/// key opens NullPlayer's window and lights while that window is open, whatever the form's name.
final class AIMPSkinStandInTests: XCTestCase {
    private static func skin(form: String) throws -> AIMPSkin {
        let site = #"<item class="LayoutDockSite" name="FormSite"><properties><property name="ControlName" value="\#(form)"/><property name="InitialDocked" value="False"/></properties></item>"#
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item>\#(site)</items></layout>"#
        let body = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,80"/></properties></item></items><controls><control class="Button" name="Open"/></controls></layout>"#
        // Listed by no `Schema.xml` entry: a form the site holds is the skin's dock-only form, not a window of its own.
        let schema = #"<schema><forms/></schema>"#
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("\(form).xml", body)]))
    }

    private static let cases: [(form: String, opens: AIMPAction, flag: AIMPFormRole.OpenFlag)] = [
        ("VisualizationForm", .visualizationShow, .visualization),
        ("EqualizerFrame", .equalizerShow, .equalizer),
        ("PlaylistFrame", .playlistShow, .playlist),
        ("LyricsFrame", .lyricsShow, .lyrics),
    ]

    @MainActor
    func testUndockedStandInOpensNullPlayersWindowAndLightsWithIt() throws {
        for item in Self.cases {
            let skin = try Self.skin(form: item.form)
            let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
            var asked: [AIMPSkinCommand] = []
            runtime.onAction = { asked.append($0) }
            runtime.toggle(item.form)
            XCTAssertEqual(asked, [.action(item.opens)], item.form)

            var host = AIMPSkinHostState(player: .probe)
            XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: host, state: runtime.state).value(item.form, "Visible"), 0, item.form)
            switch item.flag {
            case .playlist: host.player.playlistVisible = true
            case .library: host.player.libraryVisible = true
            case .equalizer: host.player.equalizerVisible = true
            case .visualization: host.player.visualizationVisible = true
            case .lyrics: host.player.lyricsVisible = true
            }
            XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: host, state: runtime.state).value(item.form, "Visible"), 1, item.form)
        }
    }

    /// A script's `Visible` on an undocked stand-in does not light its key apart from NullPlayer's window:
    /// the window is what the key shows and toggles.
    func testAScriptsVisibleDoesNotOverrideTheStandIn() throws {
        let form = "VisualizationForm"
        let skin = try Self.skin(form: form)
        var state = AIMPSkinState()
        state.script[form].visible = true
        var host = AIMPSkinHostState(player: .probe)
        XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: host, state: state).value(form, "Visible"), 0,
                       "the window is closed, whatever the script set")
        host.player.visualizationVisible = true
        XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: host, state: state).value(form, "Visible"), 1)
    }

    func testDockedFormIsNotAStandIn() throws {
        let form = "VisualizationForm"
        let skin = try Self.skin(form: form)
        var state = AIMPSkinState()
        state.script[form].docked = true
        XCTAssertNil(AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: .probe), state: state).standIn(for: form),
                     "docked: the deck's to show and hide")
    }
}
