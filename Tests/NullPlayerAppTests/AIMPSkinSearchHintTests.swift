import XCTest
@testable import NullPlayer

/// An empty `SearchEdit` shows AIMP's "Quick search" hint in its `HintTextColor`, aligned as its
/// `TextAlign` says (Urania, centred), and shows none where that colour is transparent (Soot, Liada).
final class AIMPSkinSearchHintTests: XCTestCase {
    private func look(hintColour: String) throws -> AIMPSkinLayout.Look? {
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="300,300"/></properties>
              <controls>
                <control class="SearchEdit" name="Find"><properties>
                  <property name="Bindings"><link Source="Playlist" SourcePin="QuickSearch" TargetPin="Action"/></property>
                  <property name="Font" value="Segoe UI,15395562,17,0"/>
                  \(hintColour)
                  <property name="TextAlign" value="taCenter"/>
                  <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                </properties></control>
              </controls>
            </item></items></layout>
            """),
        ]))
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: .init()))
        let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 300, height: 300)))
        func find(_ item: AIMPSkinLayout.Item) -> AIMPSkinLayout.Control? {
            item.controls.first { $0.control.name == "Find" } ?? item.items.lazy.compactMap(find).first
        }
        return find(tree.root)?.look
    }

    func testAnEmptySearchEditShowsItsHintInItsColourAndAlignment() throws {
        guard case .search("Quick search", _, _, let hint?)? = try look(hintColour: #"<property name="HintTextColor" value="-9080473"/>"#) else {
            return XCTFail("no hint in an empty SearchEdit")
        }
        XCTAssertEqual(hint.colour, 0xFF75_7167)
        XCTAssertEqual(hint.alignment, .center)
    }

    func testATransparentHintColourShowsNoHint() throws {
        guard case .search(nil, _, _, nil)? = try look(hintColour: #"<property name="HintTextColor" value="0"/>"#) else {
            return XCTFail("a hint drawn where the skin makes it transparent")
        }
    }
}
