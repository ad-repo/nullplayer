import XCTest
@testable import NullPlayer

/// An empty `SearchEdit` shows AIMP's "Quick search" hint in its `HintTextColor`, aligned as its
/// `TextAlign` says (Urania, centred), and shows none where that colour is transparent (Soot, Liada).
final class AIMPSkinSearchHintTests: XCTestCase {
    private func look(hintColour: String, align: String = "taCenter", picture: Data? = nil) throws -> AIMPSkinLayout.Look? {
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", Data("""
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="300,300"/></properties>
              <controls>
                <control class="SearchEdit" name="Find"><properties>
                  <property name="Bindings"><link Source="Playlist" SourcePin="QuickSearch" TargetPin="Action"/></property>
                  <property name="Font" value="Segoe UI,15395562,17,0"/>
                  \(hintColour)
                  <property name="TextAlign" value="\(align)"/>
                  <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                  \(picture == nil ? "" : #"<property name="Skin" value="Box"/>"#)
                </properties></control>
              </controls>
            </item></items></layout>
            """.utf8)),
        ] + (picture.map { [("Box.img", $0)] } ?? [])))
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: .init()))
        let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 300, height: 300)))
        func find(_ item: AIMPSkinLayout.Item) -> AIMPSkinLayout.Control? {
            item.controls.first { $0.control.name == "Find" } ?? item.items.lazy.compactMap(find).first
        }
        return find(tree.root)?.look
    }

    func testAnEmptySearchEditShowsItsHintInItsColourAndAlignment() throws {
        guard case .search("Quick search", _, _, let hint?, _)? = try look(hintColour: #"<property name="HintTextColor" value="-9080473"/>"#) else {
            return XCTFail("no hint in an empty SearchEdit")
        }
        XCTAssertEqual(hint.color, .argb(0xFF75_7167))
        XCTAssertEqual(hint.alignment, .center)
    }

    /// A left-aligned hint starts past its picture's left content margin, and never nearer than 4
    /// px: AIMP 5.40 starts A4 Negative's "Quick search" 26 px in, clear of its magnifier.
    func testTheHintStartsPastThePicturesLeftContentMargin() throws {
        func indent(contentLeft: Int) throws -> CGFloat? {
            // A `layt` chunk: stacked, one frame, no margins, then the content margins (left first).
            var layt = Data([1]) + AIMPTestProject.u32(1) + Data(count: 16)
            layt += [contentLeft, 0, 0, 0].reduce(Data()) { $0 + AIMPTestProject.u32($1) }
            let picture = AIMPTestProject.picture(60, 20) + Data("layt".utf8) + AIMPTestProject.u32(layt.count) + layt
            let look = try look(hintColour: #"<property name="HintTextColor" value="-9080473"/>"#, align: "taLeftJustify", picture: picture)
            guard case .search(_, _, _, _, let indent)? = look else { return nil }
            return indent
        }
        XCTAssertEqual(try indent(contentLeft: 26), 26)
        XCTAssertEqual(try indent(contentLeft: 2), 4)
    }

    func testATransparentHintColourShowsNoHint() throws {
        guard case .search(nil, _, _, nil, _)? = try look(hintColour: #"<property name="HintTextColor" value="0"/>"#) else {
            return XCTFail("a hint drawn where the skin makes it transparent")
        }
    }

    /// A `HintTextColor` that is a resource is the resource's colour: AIMP 5.40 draws Bliss_AIO's
    /// "Quick search" in `Skin.pfeSearch.HintTextColor`'s Light value (row 177).
    func testAResourceHintColourIsTheResourcesColour() throws {
        let skin = try AIMPCorpusSkin.load("Bliss_AIO.acs4")
        guard case .control(let box)? = skin.index.byName["pfeSearch"], case .search(_, _, let declared?) = box.kind else {
            return XCTFail("no pfeSearch box with a hint")
        }
        XCTAssertEqual(declared.color, .resource("Skin.pfeSearch.HintTextColor"))
        XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: .init()).visibleColor(declared.color), 0xFF7B_7B7B)
    }

    /// A skin's hint over its box is a commutator of the box's `Focused` and `Text` pins (Soot's
    /// `SearchStateAIO`, `Focused or Text`): the box reads them from the search it is typing into.
    func testASearchEditsFocusedAndTextPinsReadTheBoxState() throws {
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="300,300"/></properties>
              <controls>
                <control class="SearchEdit" name="Find"><properties>
                  <property name="Bindings"><link Source="Playlist" SourcePin="QuickSearch" TargetPin="Action"/></property>
                  <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                </properties></control>
                <control class="SearchEdit" name="Loose"><properties>
                  <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                </properties></control>
              </controls>
            </item></items></layout>
            """),
        ]))
        let names = skin.index.names
        XCTAssertEqual(AIMPSkinSource("Find", "Focused", names: names), .searchBox(.playlist, .focused))
        XCTAssertEqual(AIMPSkinSource("Find", "Text", names: names), .searchBox(.playlist, .text))
        XCTAssertEqual(AIMPSkinSource("Loose", "Focused", names: names), .value(0), "a box with no QuickSearch link")
        var state = AIMPSkinState()
        XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state).value(.searchBox(.playlist, .focused)), 0)
        state.lists.searchEditing = .playlist
        XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state).value(.searchBox(.playlist, .focused)), 1,
                       "typing into the box")
        state.lists.searchEditing = nil
        state.lists.playlistSearch = "funk"
        let typed = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state)
        XCTAssertEqual(typed.value(.searchBox(.playlist, .text)), 1, "a search set")
        XCTAssertEqual(typed.value(.searchBox(.playlist, .focused)), 0)
    }

    /// A name's first declaration decides, bound or not: a later `SearchEdit` of the same name with
    /// a `QuickSearch` binding does not stand in for an unbound first one. A linked control nested
    /// inside an unbound box is not that box's binding.
    func testTheFirstSearchEditOfAName() throws {
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="300,300"/></properties>
              <controls>
                <control class="SearchEdit" name="Twice"><properties>
                  <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                </properties></control>
                <control class="SearchEdit" name="Twice"><properties>
                  <property name="Bindings"><link Source="Playlist" SourcePin="QuickSearch" TargetPin="Action"/></property>
                  <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                </properties></control>
                <control class="SearchEdit" name="Outer"><properties>
                  <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                </properties>
                <controls>
                  <control class="SearchEdit" name="Inner"><properties>
                    <property name="Bindings"><link Source="Playlist" SourcePin="QuickSearch" TargetPin="Action"/></property>
                    <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                  </properties></control>
                </controls></control>
              </controls>
            </item></items></layout>
            """),
        ]))
        let names = skin.index.names
        XCTAssertEqual(AIMPSkinSource("Twice", "Text", names: names), .value(0), "the unbound first declaration")
        XCTAssertEqual(AIMPSkinSource("Outer", "Text", names: names), .value(0), "a nested box's binding is not the outer box's")
    }
}
