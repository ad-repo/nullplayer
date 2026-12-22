import XCTest
@testable import NullPlayer

/// A `TabControl` whose `Action` is a tabbed group's `Pages`, as AIMP 5.40 draws Bliss_AIO's main
/// tabs: a tab per page from the row's start, captioned by the page's `DisplayName` (through the
/// language strings), each its caption's width plus `TextOffsetsActive` either side, at its picture's
/// height, the shown page's lit; a click on a tab shows its page.
final class AIMPSkinPageTabsTests: XCTestCase {
    /// The skin: a `TabControl` over `Views`' three pages, `flip` the control's extra properties.
    @MainActor private func tabSkin(flip: String = "") throws -> AIMPSkin {
        let page = { (name: String, caption: String) in
            #"<item class="LayoutContainer" name="\#(name)"><properties><property name="DisplayName" value="\#(caption)"/></properties></item>"#
        }
        let lng = try XCTUnwrap("[Skin]\r\n5=Now Playing\r\n".data(using: .utf16LittleEndian).map { Data([0xFF, 0xFE]) + $0 })
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="400,100"/></properties>
          <items><item class="LayoutTabbedGroup" name="Views"><properties><property name="Alignment" value="laClient"/></properties>
            <items>\(page("Main", "@Lng:5;"))\(page("List", "Playlist"))\(page("Lib", "Music Library"))</items></item></items>
          <controls><control class="TabControl" name="Tabs"><properties><property name="Bindings">
            <link Source="Views" SourcePin="Pages" TargetPin="Action"/></property>
            <property name="PlaceInfo" margins="10,0,0,0" Size="390,35"/>\(flip)
            <property name="TabsOptions"><property name="Skin" value="Tab"/><property name="AutoSizeMaxWidth" value="200"/>
              <property name="TextOffsetsActive" value="16,16,16,16"/></property></properties></control></controls>
        </item></items></layout>
        """, entries: [], files: [("Tab.img", AIMPTestProject.picture(10, 70, frames: 2)), ("English.lng", lng)])
        return skin
    }

    @MainActor func testATabPerPageCaptionedByItsDisplayNameTheShownOneLitAndEachClickable() throws {
        let skin = try tabSkin()
        guard case .control(let control)? = skin.index.byName["Tabs"] else { return XCTFail("no tab control") }
        guard case .pageTabs(_, let group) = control.kind else { return XCTFail("not page tabs") }
        XCTAssertEqual(group, "Views")

        var state = AIMPSkinState()
        state.script["Views"].activePage = 1
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state)
        let tree = try XCTUnwrap(AIMPSkinLayout(flow: flow).tree(size: CGSize(width: 400, height: 100)))
        func find(_ item: AIMPSkinLayout.Item) -> AIMPSkinLayout.Control? {
            item.controls.first { $0.control.name == "Tabs" } ?? item.items.lazy.compactMap(find).first
        }
        guard case .pageTabs(_, let tabs)? = find(tree.root)?.look else { return XCTFail("no page tabs drawn") }
        XCTAssertEqual(tabs.map(\.caption), ["Now Playing", "Playlist", "Music Library"])
        XCTAssertEqual(tabs.map(\.lit), [false, true, false])
        let widths = tabs.map { (AIMPSkinText.width($0.caption, font: $0.font, shelf: skin.fontShelf) + 32).rounded(.up) }
        XCTAssertEqual(tabs.map(\.rect.width), widths)
        XCTAssertEqual(tabs.map(\.rect.height), [35, 35, 35])
        XCTAssertEqual(tabs.first?.rect.minX, 10)
        XCTAssertEqual(zip(tabs, tabs.dropFirst()).map { $0.rect.maxX == $1.rect.minX }, [true, true])

        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 400, height: 100), form: nil,
                                                         host: AIMPSkinHostState(), state: state))
        let targets = frame.targets.filter { $0.name == "Tabs" }
        XCTAssertEqual(targets.map(\.kind), (0..<3).map { .page(group: "Views", step: AIMPSkinStep(String($0))) })
        XCTAssertEqual(targets.map(\.rect.width), widths)
    }

    /// A flipped control draws its tabs mirrored about its rect (`AIMPSkinPainter.mirrored`), so each
    /// tab's click lies where it is drawn: page 0, drawn at the control's right end, clicks there.
    @MainActor func testAFlippedControlsTabsClickWhereTheyAreDrawn() throws {
        let skin = try tabSkin(flip: #"<property name="FlipHorizontally" value="True"/>"#)
        var state = AIMPSkinState()
        state.script["Views"].activePage = 1
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 400, height: 100), form: nil,
                                                         host: AIMPSkinHostState(), state: state))
        let targets = frame.targets.filter { $0.name == "Tabs" }
        let first = try XCTUnwrap(targets.first { $0.kind == .page(group: "Views", step: AIMPSkinStep("0")) })
        let last = try XCTUnwrap(targets.first { $0.kind == .page(group: "Views", step: AIMPSkinStep("2")) })
        XCTAssertEqual(first.rect.maxX, 400, "page 0 is drawn at the control's right end")
        XCTAssertLessThan(last.rect.maxX, first.rect.minX, "the last page is drawn left of the first")
    }
}
