import XCTest
@testable import NullPlayer

/// The skin's lyrics displays (`prvPlayingFileInfo.LiveLyrics`, `LiveLyricsCurrentLine`) show
/// NullPlayer's lyrics: Chroma's whole text through its `%v` template and its no-lyrics panel at
/// `NOT Value`, Soot's current line.
final class AIMPSkinLiveLyricsTests: XCTestCase {
    private static let main = """
    <layout><items><item name="Body"><properties><property name="Size" value="120,60"/>
      <property name="Color" value="-1"/></properties><controls>
      <control class="TextDisplayEx" name="All"><properties><property name="Bindings">
        <link Source="prvPlayingFileInfo" SourcePin="LiveLyrics" TargetPin="DisplayValue"/>
      </property><property name="Template" value="[B]%v[/B]"/><property name="PlaceInfo" margins="0,0,0,0" Size="40,20"/></properties></control>
      <control class="TextDisplayEx" name="Line"><properties><property name="Bindings">
        <link Source="prvPlayingFileInfo" SourcePin="LiveLyricsCurrentLine" TargetPin="DisplayValue"/>
      </property><property name="PlaceInfo" margins="0,0,0,0" Size="40,20"/></properties></control>
      <control class="Panel" name="NoLyrics"><properties><property name="Bindings">
        <link Expression="NOT Value" Source="prvPlayingFileInfo" SourcePin="LiveLyrics" TargetPin="Visibility"/>
      </property><property name="PlaceInfo" margins="0,0,0,0" Size="40,20"/></properties></control>
    </controls></item></items></layout>
    """

    func testDisplaysShowTheLyricsAndThePanelHidesWithThem() throws {
        let skin = try AIMPSkinLoader.load(data: AIMPSkinFormWindowMaterializerTests.project([("AIMPMainForm.xml", Self.main)]))
        XCTAssertTrue(skin.index.showsLiveLyrics)
        guard case .control(let all)? = skin.index.byName["All"], case .control(let line)? = skin.index.byName["Line"],
              case .control(let panel)? = skin.index.byName["NoLyrics"] else {
            return XCTFail("no displays")
        }
        var host = AIMPSkinHostState()
        var flow = AIMPSkinDataflow(skin: skin, host: host, state: AIMPSkinState())
        XCTAssertEqual(flow.displayText(line), "")
        XCTAssertTrue(flow.isShown(panel), "no lyrics: the skin's panel says so")

        host.player.lyrics = "First\nSecond"
        host.player.lyricsLine = "Second"
        flow = AIMPSkinDataflow(skin: skin, host: host, state: AIMPSkinState())
        XCTAssertTrue(flow.displayText(all).contains("First\nSecond"), flow.displayText(all))
        XCTAssertEqual(flow.displayText(line), "Second")
        XCTAssertFalse(flow.isShown(panel))
    }

    func testALyricsDisplayShowsAllTheTextPastATemplateLimit() throws {
        let skin = try AIMPSkinLoader.load(data: AIMPSkinFormWindowMaterializerTests.project([("AIMPMainForm.xml", Self.main)]))
        guard case .control(let all)? = skin.index.byName["All"] else { return XCTFail("no display") }
        var host = AIMPSkinHostState()
        let long = String(repeating: "a", count: AIMPSkinTemplate.textLimit + 1)
        host.player.lyrics = long
        let flow = AIMPSkinDataflow(skin: skin, host: host, state: AIMPSkinState())
        XCTAssertTrue(flow.displayText(all).contains(long), "a lyrics display's %v is the whole text, not cut to a text's limit")
    }

    func testAnItemsVisibilityReadingTheLyricsAlsoLooksThemUp() throws {
        let skin = try AIMPSkinLoader.load(data: AIMPSkinFormWindowMaterializerTests.project([
            ("AIMPMainForm.xml", #"<layout><items><item name="Body"><properties><property name="Size" value="120,60"/></properties><items><item name="Gate"><properties><property name="Size" value="10,10"/><property name="Bindings"><link Source="prvPlayingFileInfo" SourcePin="LiveLyrics" TargetPin="Visibility"/></property></properties></item></items></item></items></layout>"#),
        ]))
        XCTAssertTrue(skin.index.showsLiveLyrics)
    }

    func testASkinWithNoLyricsDisplayHasNoneLookedUp() throws {
        let skin = try AIMPSkinLoader.load(data: AIMPSkinFormWindowMaterializerTests.project([
            ("AIMPMainForm.xml", #"<layout><items><item name="Body"><properties><property name="Size" value="120,60"/></properties></item></items></layout>"#),
        ]))
        XCTAssertFalse(skin.index.showsLiveLyrics)
    }
}
