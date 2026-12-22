import XCTest
@testable import NullPlayer

/// An empty `SearchEdit` shows AIMP's "Quick search" hint in its `HintTextColor`, aligned as its
/// `TextAlign` says (Urania, centred), and shows none where that colour is transparent (Soot, Liada).
final class AIMPSkinSearchHintTests: XCTestCase {
    /// `align` nil writes no `TextAlign`; `linked` writes the `.acs3` `<control link="PlaylistSearch">` instead of a `SearchEdit`.
    private func look(hintColour: String, align: String? = "taCenter", picture: Data? = nil, typed: String = "", linked: Bool = false) throws -> AIMPSkinLayout.Look? {
        let open = linked ? #"<control link="PlaylistSearch" name="Find">"# : #"<control class="SearchEdit" name="Find">"#
        let alignXML = align.map { #"<property name="TextAlign" value="\#($0)"/>"# } ?? ""
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", Data("""
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="300,300"/></properties>
              <controls>
                \(open)<properties>
                  <property name="Bindings"><link Source="Playlist" SourcePin="QuickSearch" TargetPin="Action"/></property>
                  <property name="Font" value="Segoe UI,15395562,17,0"/>
                  \(hintColour)
                  \(alignXML)
                  <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                  \(picture == nil ? "" : #"<property name="Skin" value="Box"/>"#)
                </properties></control>
              </controls>
            </item></items></layout>
            """.utf8)),
        ] + (picture.map { [("Box.img", $0)] } ?? [])))
        var state = AIMPSkinState()
        state.lists.setSearch(.playlist, typed, shown: [])
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state))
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

    /// A `layt` chunk: stacked, one frame, no margins, then the content margins (left first).
    private func boxPicture(contentLeft: Int) -> Data {
        var layt = Data([1]) + AIMPTestProject.u32(1) + Data(count: 16)
        layt += [contentLeft, 0, 0, 0].reduce(Data()) { $0 + AIMPTestProject.u32($1) }
        return AIMPTestProject.picture(60, 20) + Data("layt".utf8) + AIMPTestProject.u32(layt.count) + layt
    }

    /// The indent of a search box whose picture has `contentLeft` as its left content margin.
    private func searchIndent(contentLeft: Int, align: String?, typed: String = "", linked: Bool = false) throws -> CGFloat? {
        // A `layt` chunk: stacked, one frame, no margins, then the content margins (left first).
        let look = try look(hintColour: #"<property name="HintTextColor" value="-9080473"/>"#, align: align, picture: boxPicture(contentLeft: contentLeft), typed: typed, linked: linked)
        guard case .search(_, _, _, _, let indent)? = look else { return nil }
        return indent
    }

    /// A left-aligned hint starts past its picture's left content margin, and never nearer than 4
    /// px: AIMP 5.40 starts A4 Negative's "Quick search" 26 px in, clear of its magnifier.
    func testTheHintStartsPastThePicturesLeftContentMargin() throws {
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: "taLeftJustify"), 26)
        XCTAssertEqual(try searchIndent(contentLeft: 2, align: "taLeftJustify"), 4)
    }

    /// Typed text in a left-aligned box starts past the margin too (the field typed into moves with it),
    /// but a centred or right box's typed text keeps 4 px: AIMP has no measurement for it there.
    func testTypedTextStartsPastTheMarginOnlyInALeftAlignedBox() throws {
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: "taLeftJustify", typed: "abc"), 26)
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: "taCenter", typed: "abc"), 4)
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: "taRightJustify", typed: "abc"), 4)
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: "taCenter"), 4)
    }

    /// A box with no `TextAlign` reads from the left: its text starts past the picture's margin.
    func testAnAbsentTextAlignReadsFromTheLeft() throws {
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: nil), 26)
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: nil, typed: "abc"), 26)
    }

    /// A linked `PlaylistSearch` control aligns as its `TextAlign` says, as a `SearchEdit` does.
    func testALinkedPlaylistSearchKeepsItsTextAlign() throws {
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: "taLeftJustify", linked: true), 26)
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: nil, linked: true), 26)
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: "taCenter", linked: true), 4)
        XCTAssertEqual(try searchIndent(contentLeft: 26, align: "taRightJustify", linked: true), 4)
    }

    /// Two playlist boxes in one frame keep their own indents: each target carries its own, so
    /// activating either types in at its own text's start, whichever box was read last.
    func testEachSearchTargetCarriesItsOwnIndent() throws {
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", Data("""
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="300,300"/></properties>
              <controls>
                <control class="SearchEdit" name="Centred"><properties>
                  <property name="Bindings"><link Source="Playlist" SourcePin="QuickSearch" TargetPin="Action"/></property>
                  <property name="TextAlign" value="taCenter"/>
                  <property name="Skin" value="Box"/>
                  <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                </properties></control>
                <control class="SearchEdit" name="Left"><properties>
                  <property name="Bindings"><link Source="Playlist" SourcePin="QuickSearch" TargetPin="Action"/></property>
                  <property name="TextAlign" value="taLeftJustify"/>
                  <property name="Skin" value="Box"/>
                  <property name="PlaceInfo" margins="0,0,0,0" Size="200,20"/>
                </properties></control>
              </controls>
            </item></items></layout>
            """.utf8)),
            ("Box.img", boxPicture(contentLeft: 26)),
        ]))
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState()))
        let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 300, height: 300)))
        let boxes = tree.offers.targets.compactMap { target -> (name: String, indent: CGFloat)? in
            guard case .search(_, let indent) = target.kind else { return nil }
            return (target.name, indent)
        }
        XCTAssertEqual(boxes.map(\.name), ["Centred", "Left"])
        XCTAssertEqual(boxes.map(\.indent), [4, 26])
    }

    /// The editor starts 22 px further in (at scale 1) for a box indented 26 than for one indented 4.
    @MainActor
    func testTheEditorStartsAtTheActivatedBoxsIndent() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 360, height: 96))
        view.runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist()), player: .probe)
        let rect = CGRect(x: 0, y: 0, width: 100, height: 20)
        func editorMinX(indent: CGFloat) -> CGFloat? {
            view.search.begin(.playlist, in: rect, indent: indent)
            defer { view.search.end() }
            return view.subviews.compactMap { $0 as? NSTextField }.first?.frame.minX
        }
        let at4 = try XCTUnwrap(editorMinX(indent: 4)), at26 = try XCTUnwrap(editorMinX(indent: 26))
        let scale = view.bounds.width / max(1, view.shownRect.width)
        XCTAssertEqual(at26 - at4, 22 * scale, accuracy: 0.01)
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
        guard case .control(let box)? = skin.index.byName["pfeSearch"], case .search(_, let declared?, _, _) = box.kind else {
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

    /// A `SearchEdit`'s `Color` fills it only where it has no picture of its own, as AIMP 5.40 fills
    /// Equinox's and Koyna RN's and leaves Tristania_AIO's and UrbanStyle's textures as they are; read
    /// as ARGB, so `0` is clear (Arc's), and `-1` is no colour (for granny V22's), as an AIMP 3 box's.
    func testASearchBoxsColorFillsItOnlyWithoutAPicture() throws {
        func fill(_ value: String, picture: Data? = nil) throws -> UInt32? {
            guard case .search(_, _, let fill, _, _)? = try look(hintColour: #"<property name="Color" value="\#(value)"/>"#, picture: picture) else {
                XCTFail("no search box"); return nil
            }
            return fill
        }
        XCTAssertEqual(try fill("-16777088"), 0xFF00_0080, "no picture: filled")
        XCTAssertNil(try fill("-16777088", picture: boxPicture(contentLeft: 0)), "its own picture shows instead")
        XCTAssertNil(try fill("0"), "clear")
        XCTAssertNil(try fill("-1"), "no colour")
        XCTAssertEqual(try fill("4294967295"), 0xFFFF_FFFF, "a real white fills; only the integer -1 is no colour")
    }
}
