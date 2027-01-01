import XCTest
@testable import NullPlayer

/// A display bound to the playing file's `FileInfo`: its template's text, read as a number when the
/// link has an `Expression` (AIMP 5.40 shows Sony Media Tower's `%IN` through `Value MOD 10000` as 1,
/// where `%IN` alone reads "01").
final class AIMPSkinFileInfoTextTests: XCTestCase {
    private func text(expression: String?, format: String = "%IN", playState: AIMPSkinPlayerSnapshot.PlayState = .playing) throws -> String {
        let shaped = expression.map { #" Expression="\#($0)""# } ?? ""
        let main = """
        <layout><items><item name="Body"><properties><property name="Size" value="120,60"/>
          <property name="Color" value="-1"/></properties><controls>
          <control class="TextDisplay" name="Count"><properties><property name="Bindings">
            <link Source="prvPlayingFileInfo" SourcePin="FileInfo" TargetPin="DisplayValue"\(shaped) TextFormat="\(format)"/>
          </property><property name="PlaceInfo" margins="0,0,0,0" Size="40,20"/></properties></control>
        </controls></item></items></layout>
        """
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)]))
        guard case .control(let control)? = skin.index.byName["Count"] else { XCTFail("no control"); return "" }
        var host = AIMPSkinHostState()
        host.player.playlistIndex = 0
        host.player.playState = playState
        return AIMPSkinDataflow(skin: skin, host: host, state: AIMPSkinState()).displayText(control)
    }

    func testAnExpressionReadsTheTextAsANumber() throws {
        XCTAssertEqual(try text(expression: nil), "01")
        XCTAssertEqual(try text(expression: "Value MOD 10000"), "1")
    }

    /// Stopped, there is no playing file: AIMP 5.40 draws A4 Negative's file line not at all, and
    /// Golden Lady's bit rate and sample rate blank (2026-12-21).
    func testAStoppedPlayerDescribesNoFile() throws {
        XCTAssertEqual(try text(expression: nil, playState: .stopped), "")
        XCTAssertEqual(try text(expression: nil, playState: .paused), "01")
        XCTAssertEqual(try text(expression: nil, format: "I %IN", playState: .stopped), "", "SplashX's %E I %S: its words go too")
        XCTAssertEqual(try text(expression: nil, format: "Main Menu", playState: .stopped), "Main Menu", "no field: words")
        XCTAssertEqual(try text(expression: nil, format: "%Up(Main Menu)", playState: .stopped), "MAIN MENU", "a call names no field: words")
        XCTAssertEqual(try text(expression: nil, format: "50% off", playState: .stopped), "50% off", "a % naming no field is words")
    }

    /// Analogue's track counter under its cover (`INF_TrackIndex`): the playing row's `%Index` over the
    /// playlist's `Count`. AIMP 5.40 shows "1 / 24" on the first of 24; it read "0 / 24".
    @MainActor func testAnaloguesTrackCounterReadsThePlayingRowOfTheList() throws {
        let skin = try AIMPScriptFixtures.skin(schema: """
        <providers><provider name="INF_TrackIndex" class="StringOperatorConcatenator"><properties>
          <property name="Bindings"><link Source="Playlist" SourcePin="Count" TargetPin="Value2"/>
            <link Source="prvPlayingFileInfo" SourcePin="FileInfo" TargetPin="Value1" TextFormat="%Index"/></property>
          <property name="Expression" value="%Value1 / %Value2"/></properties></provider></providers>
        """)
        var host = AIMPSkinHostState()
        host.player.playlist = .init(rows: (1...24).map { .init(title: "Track \($0)", seconds: 120) })
        func counter(row: Int) -> String {
            host.player.playlistIndex = row
            return AIMPSkinDataflow(skin: skin, host: host, state: AIMPSkinState()).concatenatorText("INF_TrackIndex")
        }
        XCTAssertEqual(counter(row: 0), "1 / 24")
        XCTAssertEqual(counter(row: 23), "24 / 24")
    }
}
