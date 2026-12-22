import XCTest
@testable import NullPlayer

/// The size a window opens at, and the way an item's clients share it, as AIMP 5.40 was measured on
/// synthetic forms under Wine (`AIMPOracle/pairs/2026-12-22-shot-list/132`): what Soot's settings
/// window is made of.
final class AIMPSkinInitialSizeTests: XCTestCase {
    private func item(_ name: String, _ properties: [String: String] = [:], class kind: String = "LayoutContainer", _ items: String = "") -> String {
        let written = properties.map { #"<property name="\#($0.key)" value="\#($0.value)"/>"# }.joined()
        return #"<item class="\#(kind)" name="\#(name)"><properties>\#(written)</properties><items>\#(items)</items></item>"#
    }

    private func skin(_ content: String, initial: String? = nil) throws -> AIMPSkin {
        func form(_ content: String) -> String { "<layout><items>\(item("Root", ["Alignment": "laClient"], content))</items></layout>" }
        let size = initial.map { #"<property name="InitialSize" value="\#($0)"/>"# } ?? ""
        let schema = """
        <schema><forms><form name="AIMPMainForm"/><form name="Window" master="AIMPMainForm"><properties>
          <property name="SizingHitTestAreaWidth" value="5"/>\(size)</properties></form></forms></schema>
        """
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", form(item("Deck", ["SizeMinimal": "330,170"]))), ("Schema.xml", schema), ("Window.xml", form(content)),
        ]))
    }

    private func opened(_ content: String, initial: String? = nil) throws -> CGSize {
        var sizing = AIMPSkinSizing()
        sizing.load(try skin(content, initial: initial), form: "Window")
        return sizing.canvas
    }

    /// A 300-px caption bar 45 tall, over `rest`.
    private func captioned(_ rest: String) -> String { item("Caption", ["SizeMinimal": "300,45"]) + rest }
    private var rows: String { (0..<4).map { item("Row\($0)", ["SizeMinimal": "0,100", "AlignmentLevel": "\($0)"]) }.joined() }
    private func scrolled(_ minimal: String? = nil) -> String {
        var properties = ["Alignment": "laClient"]
        properties["SizeMinimal"] = minimal
        return captioned(item("Scroll", properties, class: "LayoutScrollView", rows))
    }

    func testAScrollViewAsksForItsMinimumAndTakesNoMoreThanItScrolls() throws {
        XCTAssertEqual(try opened(scrolled("0,60")).height, 105, "no InitialSize: its own minimum, not its 400 px of rows")
        XCTAssertEqual(try opened(scrolled(), initial: "0,250"), CGSize(width: 300, height: 250))
        XCTAssertEqual(try opened(scrolled(), initial: "0,710"), CGSize(width: 300, height: 445), "all it scrolls")
        XCTAssertEqual(try opened(scrolled("0,60"), initial: "0,710").height, 445)
        XCTAssertEqual(try opened(scrolled("0,500"), initial: "0,710").height, 545, "a minimum taller than its rows")
        XCTAssertEqual(try opened(captioned(item("Scroll", ["Alignment": "laClient"], class: "LayoutScrollView")), initial: "0,710").height,
                       45, "an empty scroll view holds nothing to scroll")
    }

    func testAnInitialSizeTheRendererCannotDrawOpensAtNatural() throws {
        let loaded = try skin(captioned(item("Fill", ["Alignment": "laClient"])), initial: "500,40000")
        XCTAssertNil(AIMPSkinRenderer.initialSize(loaded, form: "Window", natural: CGSize(width: 300, height: 45)))
    }

    func testAnInitialSizeIsHeldToWhatTheWindowCanFill() throws {
        XCTAssertEqual(try opened(captioned(rows), initial: "0,710").height, 445, "bars alone")
        XCTAssertEqual(try opened(captioned(item("Fill", ["Alignment": "laClient"])), initial: "500,300"), CGSize(width: 500, height: 300))
        XCTAssertEqual(try opened(captioned(item("Fill", ["Alignment": "laClient", "SizeMaximal": "0,130"])), initial: "0,710").height, 175)
    }

    /// Which way an item with no `LayoutDirection` sets its clients: down in a left or right panel,
    /// across in any other, and in a client its parent's way, whatever shape it has.
    func testClientsShareAnItemByHowItDocks() throws {
        let clients = item("A", ["Alignment": "laClient"]) + item("B", ["Alignment": "laClient", "AlignmentLevel": "1"])
        func stacked(_ content: String) throws -> Bool {
            let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin(content), size: CGSize(width: 400, height: 400), form: "Window",
                                                             host: AIMPSkinHostState(), state: AIMPSkinState())).namedRects
            let (a, b) = (try XCTUnwrap(rects["A"]), try XCTUnwrap(rects["B"]))
            XCTAssertNotEqual(a, b)
            return a.minX == b.minX
        }
        let client = item("Inner", ["Alignment": "laClient"], clients)
        XCTAssertTrue(try stacked(item("Pane", ["Alignment": "laLeft", "SizeMinimal": "300,0"], clients)), "a left panel, wide as it is")
        XCTAssertTrue(try stacked(item("Pane", ["Alignment": "laRight", "SizeMinimal": "300,0"], clients)))
        XCTAssertTrue(try stacked(item("Pane", ["Alignment": "laLeft", "SizeMinimal": "300,0"], client)), "a client in one")
        XCTAssertTrue(try stacked(item("Pane", ["LayoutDirection": "ldVertical", "SizeMinimal": "0,100"], client)), "a client in one that says so")
        XCTAssertFalse(try stacked(item("Pane", ["Alignment": "laLeft", "SizeMinimal": "300,0", "LayoutDirection": "ldHorizontal"], clients)))
        for dock in ["laTop", "laBottom"] {
            XCTAssertFalse(try stacked(item("Pane", ["Alignment": dock, "SizeMinimal": "0,390"], clients)), dock)
        }
        XCTAssertFalse(try stacked(item("Pane", ["SizeMinimal": "0,390"], client)), "none, tall as it is")
        XCTAssertFalse(try stacked(clients), "a form's root")
    }

    /// Clients share a row in `AlignmentLevel` order (Soot's Prev, PlayPause and Next, written Next
    /// first); a split view's panes go as written (AndroEvolution's playlist pane, level 1, left of its
    /// file-info pane, level 0).
    func testASplitViewsPanesGoAsWrittenOthersByLevel() throws {
        let panes = item("First", ["Alignment": "laClient", "AlignmentLevel": "1"]) + item("Second", ["Alignment": "laClient"])
        func firstIsLeft(_ kind: String) throws -> Bool {
            let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin(item("Pane", ["Alignment": "laClient"], class: kind, panes)),
                                                             size: CGSize(width: 400, height: 400), form: "Window",
                                                             host: AIMPSkinHostState(), state: AIMPSkinState())).namedRects
            return try XCTUnwrap(rects["First"]).minX < XCTUnwrap(rects["Second"]).minX
        }
        XCTAssertTrue(try firstIsLeft("LayoutSplitView"))
        XCTAssertFalse(try firstIsLeft("LayoutContainer"))
    }

    /// M5's top row: beside its full title (`Full`, which grows), a fallback panel 100 px tall at least
    /// whose one control shows only while the full title does not takes no room, as AIMP 5.40 lays it
    /// out; shown, it takes its share.
    func testAClientShowingNoControlTakesNoRoom() throws {
        func fallbackWidth(shown: Bool) throws -> CGFloat {
            let control = #"<controls><control class="TextDisplay" name="Text"><properties><property name="Bindings"><link Source="Given" SourcePin="Value" TargetPin="Visibility" Expression="\#(shown ? 1 : 0)"/></property><property name="Caption" value="x"/></properties></control></controls>"#
            let fallback = item("Fallback", ["Alignment": "laClient", "SizeMinimal": "0,100"])
                .replacingOccurrences(of: "<items></items></item>", with: "<items></items>\(control)</item>")
            let row = item("Row", ["Alignment": "laClient"], item("Full", ["Alignment": "laClient", "AlignmentLevel": "1", "SizeMinimal": "100,0"]) + fallback)
            let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin(row), size: CGSize(width: 400, height: 400), form: "Window",
                                                             host: AIMPSkinHostState(), state: AIMPSkinState())).namedRects
            return try XCTUnwrap(rects["Fallback"]).width
        }
        XCTAssertEqual(try fallbackWidth(shown: false), 0)
        XCTAssertGreaterThan(try fallbackWidth(shown: true), 0)
    }

    /// Soot's side pane: an empty client over its version and credits, each held to a size of its own,
    /// takes the room they leave, so they sit at its foot; beside one that can grow it takes none.
    func testAnEmptyClientTakesWhatSizedOnesLeave() throws {
        func top(of name: String, _ last: [String: String]) throws -> CGFloat {
            let label = #"<controls><control class="TextDisplay" name="Text"><properties><property name="Caption" value="x"/></properties></control></controls>"#
            let filled = { (item: String) in item.replacingOccurrences(of: "<items></items></item>", with: "<items></items>\(label)</item>") }
            let pane = item("Pane", ["Alignment": "laLeft", "SizeMinimal": "200,0"], item("Filler", ["Alignment": "laClient"])
                + filled(item("Version", ["Alignment": "laClient", "AlignmentLevel": "1", "SizeMinimal": "0,19", "SizeMaximal": "0,19"]))
                + filled(item("About", ["Alignment": "laClient", "AlignmentLevel": "2"].merging(last) { $1 })))
            let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin(pane), size: CGSize(width: 400, height: 400), form: "Window",
                                                             host: AIMPSkinHostState(), state: AIMPSkinState()))
            return try XCTUnwrap(frame.namedRects[name]).minY
        }
        XCTAssertEqual(try top(of: "Version", ["SizeMaximal": "0,130"]), 251)
        XCTAssertEqual(try top(of: "About", ["SizeMaximal": "0,130"]), 270)
        XCTAssertEqual(try top(of: "Version", [:]), 0, "the last one can grow")
    }

    /// A wrapping text sized to its lines is measured in the box it is painted in: its picture's
    /// content margins narrow it, and their top and bottom add to its height.
    func testWrappedTextIsMeasuredInsideItsContentMargins() throws {
        let text = "one two three four five six seven eight nine ten"
        let label = #"<controls><control class="TextDisplayEx" name="Text"><properties><property name="Layout" value="MultiLine"/><property name="AutoSize" value="csHeight"/><property name="Caption" value="\#(text)"/></properties></control></controls>"#
        let loaded = try skin(item("Pane", ["Alignment": "laClient"]).replacingOccurrences(of: "<items></items></item>", with: "<items></items>\(label)</item>"))
        let control = try XCTUnwrap(loaded.index.byName["Text"].flatMap { if case .control(let control) = $0 { control } else { nil } })
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: loaded, host: AIMPSkinHostState(), state: AIMPSkinState()))
        func height(_ width: CGFloat, _ margins: AIMPSkinImage.Margins? = nil) -> CGFloat {
            layout.autoSized(CGRect(x: 0, y: 0, width: width, height: 10), control, margins: margins).height
        }
        XCTAssertGreaterThan(height(100), height(1000))
        XCTAssertEqual(height(200, .init(left: 60, top: 3, right: 40, bottom: 4)), height(100) + 7)
    }
}
