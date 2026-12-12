import XCTest
@testable import NullPlayer

/// A skin whose deck has the Show Playing and quick search keys while its playlist, with its search
/// box, is a window of its own: the keys reach the window that holds the playlist (`AIMPSkinRuntime`
/// `showPlayingRow(except:)`, `beginPlaylistSearch(except:)`). Pressed on the deck they did nothing.
@MainActor
final class AIMPSkinCrossWindowKeysTests: XCTestCase {
    private func views() throws -> (deck: AIMPSkinMainView, list: AIMPSkinMainView, runtime: AIMPSkinRuntime) {
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", #"<form name="AIMPMainForm"/>"#),
            ("Schema.xml", #"<schema><forms><form name="PlaylistWindow" master="AIMPMainForm"/></forms></schema>"#),
            ("PlaylistWindow.xml", """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="300,300"/></properties>
              <controls>
                <control class="Playlist" name="List" link="Playlist"><properties><property name="PlaceInfo" margins="0,0,0,0" Size="300,250"/></properties></control>
                <control class="SearchEdit" name="Find" link="PlaylistSearch"><properties><property name="PlaceInfo" margins="0,260,0,0" Size="200,20"/></properties></control>
              </controls>
            </item></items></layout>
            """),
        ]))
        var player = AIMPSkinPlayerSnapshot.probe
        player.playlist = .init(rows: (1...40).map { .init(title: "Track \($0)", seconds: 120) })
        player.playlistIndex = 25
        let runtime = AIMPSkinRuntime(skin: skin, player: player)
        runtime.scripts.timing = .inline
        let deck = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        deck.scheduler.timing = .probe(clock: nil)
        deck.runtime = runtime
        let list = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        list.formName = "PlaylistWindow"
        list.scheduler.timing = .probe(clock: nil)
        list.runtime = runtime
        list.renderNow()
        return (deck, list, runtime)
    }

    func testShowPlayingOnTheDeckSelectsThePlayingRowInThePlaylistWindow() throws {
        let (deck, list, runtime) = try views()
        XCTAssertTrue(list.inputFrame?.targets.contains { if case .playlist = $0.kind { true } else { false } } == true,
                      "the playlist window draws the playlist")
        runtime.state.lists.select(3)
        deck.perform(.playlistShowPlayable)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [25], "the playing row, selected in the other window")
    }

    func testQuickSearchOnTheDeckTypesIntoThePlaylistWindowsBox() throws {
        let (deck, list, _) = try views()
        deck.perform(.searchQuick)
        XCTAssertEqual(list.skinState.lists.searchEditing, .playlist, "the playlist window's search box takes the typing")
    }
}
