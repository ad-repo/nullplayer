import XCTest
import ZIPFoundation
@testable import NullPlayer

/// Phase 83 — the two defects behind Defix's detached visualizer.
///
/// **B16 — the missing `VISCON` container.** `WinampModernContainerTopology.isHidden` read the *live*
/// `visible` attribute to decide whether a container is an SUI-collapsed stub, and
/// `WinampModernScriptRuntime.setVisible` writes that same key when a script calls `hide()`. Defix
/// closes its own detachable visualizer from `onScriptLoaded` — the ordinary thing to do with one —
/// so from `scripts.start()` onward that 406×360 window was classified as a stub that does not exist.
/// `RENDER-DUMP` takes its container list after `start()`, which is why the window had never been
/// listed, rendered or measured. The declared value is now snapshotted at creation.
///
/// **B70 — a XUI wrapper's commands never reached the control inside it.** A `<groupdef xuitag=…
/// embed_xui=…>` wrapper is a `<group>`: no click behaviour of its own, and the object the pointer
/// lands on is the embedded control. Enkera's whole transport and Defix's two button bars declare
/// their command on the wrapper, so every one of those buttons drew, pressed, glowed — and reached
/// nothing. The range (`low`/`high`) and the value accessors already crossed that seam; the commands
/// are the third thing that has to.
final class WinampModernPhase83Tests: XCTestCase {

    // MARK: - B16: declared visibility, not live visibility

    /// The defect exactly: a container the skin declares as a real window, hidden the way a script
    /// hides it, must still be a window.
    func testScriptHidingAContainerDoesNotRemoveItsWindow() throws {
        let loaded = try makeSkin(xml: Self.twoContainers)
        let before = WinampModernContainerTopology.windowContainers(graph: loaded.runtime.graph)
        XCTAssertTrue(before.contains { $0.id == "detached" },
                      "the skin declares a 406×360 window; it is one before anything runs")

        let container = try XCTUnwrap(loaded.runtime.graph.roots.first { $0.xmlID == "detached" })
        // What `setVisible` writes. Going through the runtime would need a MAKI fixture to call
        // `hide()`; the attribute is the whole mechanism and this is the value it lands on.
        _ = container.setAttribute("visible", value: "0")

        let after = WinampModernContainerTopology.windowContainers(graph: loaded.runtime.graph)
        XCTAssertTrue(after.contains { $0.id == "detached" },
                      "a closed window is still a window — B16")
        XCTAssertEqual(before.map(\.id), after.map(\.id),
                       "closing a window changes nothing about the window *list*")
    }

    /// The other half: a container the *markup* declares `visible="0"` starts closed, and is still
    /// a window. Until B481 it was dropped as a stub, with no corpus skin behind that rule; the four
    /// that write it (Wiimote, M3, Opulent_Records_Player, hm_Touch_m_1) each open the window from
    /// a `TOGGLE` button of their own, which found nothing to open.
    func testDeclaredVisibleZeroIsAClosedWindow() throws {
        let loaded = try makeSkin(xml: Self.declaredHidden)
        let windows = WinampModernContainerTopology.windowContainers(graph: loaded.runtime.graph)
        let stub = try XCTUnwrap(windows.first { $0.id == "stub" })
        XCTAssertFalse(stub.opensByDefault)
        XCTAssertTrue(windows.contains { $0.id == "main" })
    }

    /// The snapshot is taken before any script can run, and only for top-level containers.
    func testDeclaredVisibilityIsStampedOnContainersOnly() throws {
        let loaded = try makeSkin(xml: Self.twoContainers)
        let key = WinampModernContainerTopology.declaredVisibleAttribute
        let container = try XCTUnwrap(loaded.runtime.graph.roots.first { $0.xmlID == "detached" })
        XCTAssertEqual(container.attributes[key], "1",
                       "a container that declares nothing is declared visible")
        let layout = try XCTUnwrap(container.children.first { $0.xmlID == "normal" })
        XCTAssertNil(layout.attributes[key], "the stamp is a container's, not every object's")
    }

    /// cPro Satin Carbon (#1266): `<SC:OneDirectionText>` wraps `<OneDirectionText>`, itself a wrapper
    /// whose script styles the text inside. The size, font and colour stopped at the outer one.
    func testStylingReachesAWrapperInsideAWrapper() throws {
        let loaded = try makeSkin(xml: Self.nestedTextWrappers)
        let inner = try XCTUnwrap(findObject(in: loaded, id: "inner"))
        XCTAssertEqual(inner.attributes["fontsize"], "20", "the inner wrapper's script reads it here")
        XCTAssertEqual(inner.attributes["color"], "1,2,3")
        XCTAssertEqual(inner.attributes["valign"], "top", "what the inner one states, it keeps")
        let line = try XCTUnwrap(findObject(in: loaded, id: "line"))
        XCTAssertEqual(line.attributes["fontsize"], "20")
        XCTAssertEqual(line.attributes["color"], "1,2,3")
        XCTAssertEqual(WasabiTextMetrics.pixelHeight(of: line), 20, "the text that draws takes the outer size")
        XCTAssertEqual(line.attributes["valign"], "center", "what the leaf states, it keeps")
    }

    /// A `<text>` that states no `fontsize` draws, and reports to scripts, as a 14px cell.
    func testATextWithNoFontsizeIsFourteenPixels() throws {
        let loaded = try makeSkin(xml: Self.nestedTextWrappers)
        let plain = try XCTUnwrap(findObject(in: loaded, id: "plain"))
        XCTAssertEqual(WasabiTextMetrics.pixelHeight(of: plain), 14)
        let metrics = WasabiTextMetrics(loadedSkin: loaded)
        XCTAssertEqual(metrics.lineHeight(of: plain), 14, "getAutoHeight() reads the same cell")
    }

    /// A wrapper's size reaches the bare `<Wasabi:Text>` it embeds (B290 follow-up). The 13 is a default
    /// read at draw time, so it must yield to a size the wrapper states and hold where none is stated.
    func testWrapperSizeReachesAnUnsizedWasabiText() throws {
        let loaded = try makeSkin(xml: Self.wasabiTextWrappers)
        let sized = try XCTUnwrap(findObject(in: loaded, id: "sized"))
        let bare = try XCTUnwrap(findObject(in: loaded, id: "bare"))
        let standalone = try XCTUnwrap(findObject(in: loaded, id: "standalone"))
        let sizedLine = try XCTUnwrap(sized.children.first { $0.xmlID == "line" })
        let bareLine = try XCTUnwrap(bare.children.first { $0.xmlID == "line" })

        XCTAssertEqual(WasabiTextMetrics.pixelHeight(of: sizedLine), 20, "the wrapper's size reaches the text")
        XCTAssertEqual(WasabiTextMetrics.pixelHeight(of: bareLine), 13, "no size from anyone is Winamp's 13")
        XCTAssertEqual(WasabiTextMetrics.pixelHeight(of: standalone), 13)
        XCTAssertNil(standalone.attributes["fontsize"], "the default is not written onto the object")
        let own = try XCTUnwrap(findObject(in: loaded, id: "own"))
        let ownLine = try XCTUnwrap(own.children.first { $0.xmlID == "line" })
        XCTAssertEqual(WasabiTextMetrics.pixelHeight(of: ownLine), 30, "a size the text states is not overridden")
    }

    // MARK: - B70: a wrapper's commands are the embedded control's commands

    /// Enkera's transport in miniature: the command on the instance, a bare button inside.
    func testXUIWrapperForwardsItsCommandsToTheEmbeddedControl() throws {
        let loaded = try makeSkin(xml: Self.embeddedCommandButton)
        let wrapper = try XCTUnwrap(findObject(in: loaded, id: "transport.play"))
        let inner = try XCTUnwrap(wrapper.children.first { $0.xmlID == "but" })

        XCTAssertEqual(inner.attributes["action"], "play",
                       "the object the pointer lands on is the one that must carry the command")
        XCTAssertEqual(inner.attributes["param"], "guid:pl")
        XCTAssertEqual(inner.attributes["tooltip"], "Play/Resume")
        XCTAssertEqual(inner.attributes["dblclickaction"], "next")
        XCTAssertEqual(inner.attributes["rightclickaction"], "stop")
    }

    /// Geometry stays on the wrapper; a bare button's artwork moves to the button, which then draws
    /// and takes the press in the wrapper's place, so it is never painted twice. Tristania's Play
    /// hides its inner button to show Pause, and a disc left drawing on the wrapper covered Pause.
    func testForwardingMovesArtworkButNotGeometryOntoABareButton() throws {
        let loaded = try makeSkin(xml: Self.embeddedCommandButton)
        let wrapper = try XCTUnwrap(findObject(in: loaded, id: "transport.play"))
        let inner = try XCTUnwrap(wrapper.children.first { $0.xmlID == "but" })

        XCTAssertEqual(inner.attributes["image"], "cbuttons.play", "the button draws the artwork")
        XCTAssertTrue(WasabiEmbeddedXUI.wrapsButton(wrapper), "so the wrapper does not")
        XCTAssertEqual(wrapper.attributes["x"], "309")
        XCTAssertNil(inner.attributes["x"], "the child is fitparent; it must not be placed twice")
    }

    /// The instance's artwork replaces a placeholder the groupdef gave the button, whole: Big Bento's
    /// tab mousetrap is `image="wtf"`, and with the wrapper drawing the icon, the active-tab layer
    /// covered it (CPro_iPhone3gv2's intake pass, which first let a tab show as active).
    func testTheWrappersArtworkReplacesTheButtonsPlaceholder() throws {
        let loaded = try makeSkin(xml: Self.embeddedButtonWithOwnImage)
        let wrapper = try XCTUnwrap(findObject(in: loaded, id: "tab"))
        let inner = try XCTUnwrap(wrapper.children.first { $0.xmlID == "trap" })

        XCTAssertEqual(inner.attributes["image"], "tab.icon")
        XCTAssertEqual(inner.attributes["hoverimage"], "tab.icon.hover", "the whole set crosses")
        XCTAssertTrue(WasabiEmbeddedXUI.wrapsButton(wrapper), "so the wrapper does not draw it too")
    }

    /// A control that states its own command keeps it — the wrapper does not overwrite the inside.
    func testEmbeddedControlKeepsItsOwnCommand() throws {
        let loaded = try makeSkin(xml: Self.embeddedControlWithOwnAction)
        let wrapper = try XCTUnwrap(findObject(in: loaded, id: "transport.play"))
        let inner = try XCTUnwrap(wrapper.children.first { $0.xmlID == "but" })
        XCTAssertEqual(inner.attributes["action"], "stop", "the control's own declaration wins")
    }

    // MARK: - Fixtures

    /// A player plus a second real window, neither declaring `visible=`.
    private static let twoContainers = """
    <WinampAbstractionLayer version="1.35">
      <skininfo><name>Phase83</name></skininfo>
      <container id="main" default_visible="1">
        <layout id="normal" w="406" h="355"/>
      </container>
      <container id="detached" default_visible="0" default_x="0" default_y="0">
        <layout id="normal" default_w="406" default_h="360" minimum_w="406" minimum_h="149"/>
      </container>
    </WinampAbstractionLayer>
    """

    private static let declaredHidden = """
    <WinampAbstractionLayer version="1.35">
      <skininfo><name>Phase83</name></skininfo>
      <container id="main" default_visible="1">
        <layout id="normal" w="406" h="355"/>
      </container>
      <container id="stub" visible="0">
        <layout id="normal" default_w="406" default_h="360"/>
      </container>
    </WinampAbstractionLayer>
    """

    private static let nestedTextWrappers = """
    <WinampAbstractionLayer version="1.35">
      <skininfo><name>Phase83</name></skininfo>
      <groupdef id="odt" xuitag="OneDirectionText" embed_xui="line">
        <text id="line" x="0" y="0" w="0" h="0" relatw="1" relath="1" valign="center"/>
      </groupdef>
      <groupdef id="sc.odt" xuitag="SC:OneDirectionText" embed_xui="inner">
        <OneDirectionText id="inner" fitparent="1" valign="top"/>
      </groupdef>
      <container id="main" default_visible="1">
        <layout id="normal" w="406" h="355">
          <SC:OneDirectionText id="title" x="0" y="0" w="100" h="20" fontsize="20" color="1,2,3" valign="bottom"/>
          <text id="plain" x="0" y="30" w="100" h="20"/>
        </layout>
      </container>
    </WinampAbstractionLayer>
    """

    private static let wasabiTextWrappers = """
    <WinampAbstractionLayer version="1.35">
      <skininfo><name>Phase83</name></skininfo>
      <groupdef id="custom.label" xuitag="Skin:Label" embed_xui="line">
        <Wasabi:Text id="line" fitparent="1"/>
      </groupdef>
      <groupdef id="custom.big" xuitag="Skin:Big" embed_xui="line">
        <Wasabi:Text id="line" fitparent="1" fontsize="30"/>
      </groupdef>
      <container id="main" default_visible="1">
        <layout id="normal" w="406" h="355">
          <Skin:Label id="sized" x="0" y="0" w="100" h="30" fontsize="20"/>
          <Skin:Label id="bare" x="0" y="40" w="100" h="30"/>
          <Wasabi:Text id="standalone" x="0" y="80" w="100" h="30"/>
          <Skin:Big id="own" x="0" y="120" w="100" h="30" fontsize="20"/>
        </layout>
      </container>
    </WinampAbstractionLayer>
    """

    private static let embeddedCommandButton = """
    <WinampAbstractionLayer version="1.35">
      <skininfo><name>Phase83</name></skininfo>
      <groupdef id="custom.cbutton" xuitag="Button:Glow" embed_xui="but">
        <button id="but" fitparent="1"/>
        <layer id="glow" fitparent="1" ghost="1"/>
      </groupdef>
      <container id="main" default_visible="1">
        <layout id="normal" w="406" h="355">
          <Button:Glow id="transport.play" x="309" y="29" w="35" h="52" image="cbuttons.play"
                       action="play" param="guid:pl" tooltip="Play/Resume"
                       dblclickaction="next" rightclickaction="stop"/>
        </layout>
      </container>
    </WinampAbstractionLayer>
    """

    private static let embeddedButtonWithOwnImage = """
    <WinampAbstractionLayer version="1.35">
      <skininfo><name>Phase83</name></skininfo>
      <groupdef id="custom.tab" xuitag="Bento:Tab" embed_xui="trap">
        <button id="trap" fitparent="1" image="wtf"/>
      </groupdef>
      <container id="main" default_visible="1">
        <layout id="normal" w="406" h="355">
          <Bento:Tab id="tab" x="0" y="2" w="258" h="60" image="tab.icon" hoverimage="tab.icon.hover"/>
        </layout>
      </container>
    </WinampAbstractionLayer>
    """

    private static let embeddedControlWithOwnAction = """
    <WinampAbstractionLayer version="1.35">
      <skininfo><name>Phase83</name></skininfo>
      <groupdef id="custom.cbutton" xuitag="Button:Glow" embed_xui="but">
        <button id="but" fitparent="1" action="stop"/>
      </groupdef>
      <container id="main" default_visible="1">
        <layout id="normal" w="406" h="355">
          <Button:Glow id="transport.play" x="309" y="29" w="35" h="52" action="play"/>
        </layout>
      </container>
    </WinampAbstractionLayer>
    """

    private func findObject(in loaded: WinampModernLoadedSkin, id: String) -> WasabiObject? {
        func walk(_ object: WasabiObject) -> WasabiObject? {
            if object.xmlID == id { return object }
            for child in object.children {
                if let hit = walk(child) { return hit }
            }
            return nil
        }
        for root in loaded.runtime.graph.roots {
            if let hit = walk(root) { return hit }
        }
        return nil
    }

    private func makeSkin(xml: String) throws -> WinampModernLoadedSkin {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WinampModernPhase83Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Phase83-\(UUID().uuidString).wal")
        let archive = try Archive(url: url, accessMode: .create)
        let payload = Data(xml.utf8)
        try archive.addEntry(with: "skin.xml", type: .file, uncompressedSize: Int64(payload.count),
                             compressionMethod: .none) { position, size in
            let start = Int(position)
            guard start < payload.count else { return Data() }
            return payload.subdata(in: start..<min(payload.count, start + size))
        }
        let loaded = try WinampModernSkinLoader(engineStore: nil).load(from: url)
        addTeardownBlock { loaded.teardown() }
        return loaded
    }
}
