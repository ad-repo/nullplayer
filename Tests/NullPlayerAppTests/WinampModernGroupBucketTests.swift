import XCTest
import ZIPFoundation
@testable import NullPlayer

/// Bento's Skin Settings (#1345): a `<componentbucket wndtype>` of the skin's own menu entries beside
/// a `<GroupXFade>` whose page the skin's script picks from the button's `action_target`.
final class WinampModernGroupBucketTests: XCTestCase {

    /// Winamp's pitch is the first entry's height, whatever the others declare.
    func testEntriesStackAtTheFirstEntrysPitchAndAreCutToTheBucket() throws {
        let (loaded, renderer, _) = try makeSkin()
        let tops = try (1...4).map { try object("entry.\($0)", loaded).attributes["y"] }
        XCTAssertEqual(tops, ["0", "14", "28", "42"])
        XCTAssertEqual(try frame("entry.2", loaded, renderer).minY, 24)
        XCTAssertEqual(renderer.object(at: CGPoint(x: 5, y: 25))?.parent?.xmlID, "entry.2")
        XCTAssertNotEqual(renderer.object(at: CGPoint(x: 5, y: 55))?.parent?.xmlID, "entry.4", "below the 42-tall box")
    }

    func testABucketOfGroupsIsNotAThinger() throws {
        let (_, renderer, _) = try makeSkin()
        XCTAssertEqual(renderer.componentBuckets().map { $0.object.xmlID }, ["thinger"])
        XCTAssertNil(renderer.componentBucketIcon(at: CGPoint(x: 5, y: 12)))
    }

    func testArrowsTurnTheMenuBesideThemAndStopAtItsEnds() throws {
        let (loaded, renderer, _) = try makeSkin()
        let bucket = try XCTUnwrap(WasabiGroupBucket.beside(object("menu.next", loaded)))
        XCTAssertEqual(bucket.xmlID, "my.bucket")
        XCTAssertNil(WasabiGroupBucket.beside(try object("thinger.next", loaded)), "a thinger's arrow is not the menu's")
        XCTAssertNil(WasabiGroupBucket.beside(try object("config.thinger.next", loaded)),
                     "the nearest bucket decides: a thinger beside the menu takes its arrows")
        let box = try XCTUnwrap(renderer.frame(of: bucket))
        WasabiGroupBucket.scroll(bucket, frame: box, by: 1, page: true)
        XCTAssertEqual(try frame("entry.4", loaded, renderer).minY, 38, "the last entry sits at the bottom, no further")
        WasabiGroupBucket.scroll(bucket, frame: box, by: -1, page: true)
        XCTAssertEqual(try frame("entry.1", loaded, renderer).minY, 10)
    }

    func testAPageNamedOnAGroupXFadeReplacesTheLastAndFillsIt() throws {
        let (loaded, renderer, runtime) = try makeSkin()
        let holder = try object("target", loaded)
        for page in ["page.one", "page.two"] {
            runtime.applyCustomObjectGroup("groupid", value: page, to: holder)
            XCTAssertEqual(holder.children.map(\.xmlID), [page])
        }
        XCTAssertEqual(try frame("page.two", loaded, renderer), CGRect(x: 100, y: 0, width: 80, height: 60))
        // The end of the fade is what fires `onTargetReached`, which a page may show itself from.
        XCTAssertEqual(holder.children.first?.attributes["targeta"], "255")
        XCTAssertEqual(holder.children.first?.attributes["targetspeed"], "0.5")
    }

    /// Winamp Modern's config drawer is built by its frame's script, after load.
    func testABucketInAGroupBuiltAfterLoadIsFilled() throws {
        let (loaded, _, runtime) = try makeSkin()
        runtime.applyCustomObjectGroup("groupid", value: "config", to: try object("target", loaded))
        let buckets = WasabiGroupBucket.buckets(beneath: try object("target", loaded))
        XCTAssertEqual(buckets.first?.children.map { $0.attributes["y"] }, ["0", "14", "28", "42"])
    }

    /// A layout switch's press reaches its target as the mouse's does: the action before `onleftclick`.
    func testAScriptPressOnALayoutSwitchHearsItsTarget() throws {
        let (loaded, _, runtime) = try makeSkin()
        try runtime.start()
        let program = try XCTUnwrap(runtime.programs.first)
        program.variables[5].value = runtime.objectValue(try object("listener", loaded))
        let button = try object("btn.switch", loaded)
        _ = try runtime.invoke(method: "leftclick", on: MakiObjectReference(.gui(button.stableID)),
                               arguments: [], program: program)
        XCTAssertEqual(program.variables[1].value.stringValue, "SWITCH")
    }

    /// Winamp's startup can build a group, which starts a nested startup pass; the outer pass goes on
    /// suppressing the window moves a layout's `onstartup` makes.
    func testANestedStartupPassKeepsTheOuterOneSuppressed() throws {
        let (loaded, _, runtime) = try makeSkin()
        try XCTUnwrap(runtime.programs.first).variables[5].value = runtime.objectValue(try object("normal", loaded))
        var suppressedAfterNesting: Bool?
        runtime.dispatchObserver = { event, _, _ in
            guard event == "onstartup", suppressedAfterNesting == nil else { return }
            runtime.dispatchStartup(to: [])
            suppressedAfterNesting = runtime.isDispatchingStartup
        }
        try runtime.start()
        XCTAssertEqual(suppressedAfterNesting, true)
    }

    func testAPressIsHeardWholeByTheActionTarget() throws {
        let (loaded, _, runtime) = try makeSkin()
        try runtime.start()
        let program = try XCTUnwrap(runtime.programs.first)
        program.variables[5].value = runtime.objectValue(try object("listener", loaded))
        runtime.deliverActionToTarget(of: try object("btn.page", loaded))
        XCTAssertEqual(program.variables[1].value.stringValue, "switchto;page.one;subpage")
    }

    /// B495: the two classes that have the event, each on the object it is bound to.
    func testALayoutAndABucketHearTheirOwnStartup() throws {
        for id in ["normal", "my.bucket"] {
            let (loaded, _, runtime) = try makeSkin()
            let program = try XCTUnwrap(runtime.programs.first)
            program.variables[5].value = runtime.objectValue(try object(id, loaded))
            try runtime.start()
            XCTAssertEqual(program.variables[3].value.stringValue, "played", id)
        }
    }

    /// Winamp Modern's Album Art restores a stored position, 0,0 until it has one, from the event.
    func testAPositionWrittenAtStartupDoesNotMoveTheWindow() throws {
        let (loaded, _, runtime) = try makeSkin()
        let layout = try object("normal", loaded)
        try XCTUnwrap(runtime.programs.first).variables[5].value = runtime.objectValue(layout)
        var moves: [CGPoint] = []
        runtime.hooks.containerMoveRequested = { _, point, _ in moves.append(point) }
        var heard = 0
        runtime.dispatchObserver = { event, _, _ in
            guard event == "onstartup" else { return }
            heard += 1
            runtime.writeGeometry([("x", "0"), ("y", "0")], on: layout)
        }
        try runtime.start()
        XCTAssertEqual(heard, 1)
        XCTAssertEqual(moves, [])
        // The rejected 0,0 is still stored; a size-only write must not send it as a move.
        runtime.writeGeometry([("w", "50")], on: layout)
        XCTAssertEqual(moves, [])
        runtime.writeGeometry([("x", "7"), ("y", "9")], on: layout)
        XCTAssertEqual(moves, [CGPoint(x: 7, y: 9)], "any later write is a move")
        runtime.writeGeometry([("w", "60")], on: layout)
        XCTAssertEqual(moves.count, 2, "a placed window is placed again at its new size")
    }

    /// A margin no Int holds trapped while the skin loaded; the members keep where they were.
    func testAnUnrepresentableMarginLeavesTheMembersWhereTheyAre() throws {
        let (loaded, _, _) = try makeSkin()
        let bucket = try object("my.bucket", loaded)
        let before = try (1...4).map { try object("entry.\($0)", loaded).attributes["y"] }
        _ = bucket.setAttribute("leftmargin", value: "1e20")
        WasabiGroupBucket.layOut(bucket)
        XCTAssertEqual(try (1...4).map { try object("entry.\($0)", loaded).attributes["y"] }, before)
    }

    /// A page of nearly `Int.max` entries overflowed when added to the scroll offset.
    func testAPageLongerThanTheMenuDoesNotOverflow() throws {
        let (loaded, _, _) = try makeSkin()
        let bucket = try object("my.bucket", loaded)
        _ = bucket.setAttribute("leftmargin", value: "-129127208515966832640")
        bucket.bucketScrollOffset = 3000
        WasabiGroupBucket.scroll(bucket, frame: CGRect(x: 0, y: 10, width: 40, height: 42), by: 1, page: true)
        XCTAssertEqual(bucket.bucketScrollOffset, 0)
    }

    /// A member's own `sendparams` is applied as the bucket fills, not left queued behind the load.
    func testAMembersSendParamsRunWhenTheBucketIsFilled() throws {
        let (loaded, _, _) = try makeSkin()
        XCTAssertEqual(try object("label.text", loaded).attributes["text"], "after")
        XCTAssertEqual(try object("label.second", loaded).attributes["y"], "20", "stacked at the height the command set")
    }

    // MARK: - Fixture

    private static let skinXML: String = {
        let entries = (1...4).map { index in
            """
            <groupdef id="entry.\(index)" windowtype="skin.config" w="40" h="\(index == 1 ? 14 : 18)">
              <layer x="0" y="0" w="40" h="14" rectrgn="1"/>
            </groupdef>
            """
        }.joined()
        return """
        <WasabiXML>
          \(entries)
          <groupdef id="label.entry" windowtype="skin.label" w="40" h="14">
            <text id="label.text" x="0" y="0" w="40" h="14" text="before"/>
            <sendparams target="label.text" text="after"/>
            <sendparams target="label.entry" h="20"/>
          </groupdef>
          <groupdef id="label.second" windowtype="skin.label" w="40" h="14"/>
          <groupdef id="page.one"><layer id="one" x="0" y="0" w="10" h="10"/></groupdef>
          <groupdef id="page.two"><layer id="two" x="0" y="0" w="10" h="10"/></groupdef>
          <groupdef id="listener"><script id="listener.script" file="scripts/listener.maki"/></groupdef>
          <groupdef id="config">
            <componentbucket id="my.bucket" x="0" y="10" w="40" h="42" vertical="1" wndtype="skin.config"/>
            <button id="menu.next" x="50" y="0" w="5" h="5" cbtarget="bucket" action="cb_nextpage"/>
            <componentbucket id="label.bucket" x="200" y="0" w="40" h="14" vertical="1" wndtype="skin.label"/>
            <componentbucket id="config.thinger" x="60" y="60" w="20" h="20"/>
            <button id="config.thinger.next" x="60" y="0" w="5" h="5" action="cb_next"/>
          </groupdef>
          <groupdef id="strip">
            <componentbucket id="thinger" x="0" y="80" w="64" h="16"/>
            <button id="thinger.next" x="70" y="80" w="5" h="5" action="cb_next"/>
          </groupdef>
          <container id="main">
            <layout id="normal" w="200" h="100">
              <group id="config" x="0" y="0" w="60" h="70"/>
              <group id="strip" x="0" y="0" w="100" h="100"/>
              <group id="listener"/>
              <GroupXFade id="target" x="100" y="0" w="80" h="60" speed="0.5"/>
              <button id="btn.page" x="190" y="0" w="5" h="5"
                      action="switchto;page.one;subpage" action_target="listener"/>
              <button id="btn.switch" x="190" y="10" w="5" h="5" action="SWITCH" action_target="listener"/>
            </layout>
          </container>
        </WasabiXML>
        """
    }()

    private func object(_ id: String, _ loaded: WinampModernLoadedSkin) throws -> WasabiObject {
        try XCTUnwrap(loaded.runtime.graph.objects(xmlID: id).first, id)
    }

    private func frame(_ id: String, _ loaded: WinampModernLoadedSkin,
                       _ renderer: WasabiSceneRenderer) throws -> CGRect {
        try XCTUnwrap(renderer.frame(of: object(id, loaded)), id)
    }

    /// ```
    /// group.onAction(String action, …) { heard = action; }
    /// group.onPlay(), group.onStartup() { played = "played"; }
    /// ```
    /// Variables: 0 System, 1 `heard`, 2 the literal, 3 `played`, 4 the return value, 5 the group.
    private static func makeScript() -> Data {
        var code = Data()
        appendInstruction(3, variable: 1, to: &code)        // heard = <first argument>
        appendInstruction(1, variable: 4, to: &code)
        appendInstruction(33, to: &code)                    // ret
        let onPlay = code.count
        appendInstruction(1, variable: 2, to: &code)        // push "played"
        appendInstruction(3, variable: 3, to: &code)        // played = …
        appendInstruction(1, variable: 4, to: &code)
        appendInstruction(33, to: &code)                    // ret

        var data = Data([0x46, 0x47])
        appendUInt16(0x0403, to: &data)
        appendUInt32(23, to: &data)
        appendUInt32(1, to: &data)                          // classes
        data.append(contentsOf: repeatElement(UInt8(0), count: 16))
        appendUInt32(3, to: &data)                          // methods
        for name in ["onAction", "onPlay", "onStartup"] {
            appendUInt16(0, to: &data)                      // class index
            appendUInt16(0, to: &data)                      // return type
            appendString(name, to: &data)
        }
        appendUInt32(6, to: &data)                          // variables
        appendVariable(typeOffset: 0, object: true, system: true, to: &data)
        appendVariable(typeOffset: MakiValueKind.string.rawValue, to: &data)
        appendVariable(typeOffset: MakiValueKind.string.rawValue, to: &data)
        appendVariable(typeOffset: MakiValueKind.string.rawValue, to: &data)
        appendVariable(typeOffset: MakiValueKind.integer.rawValue, to: &data)
        appendVariable(typeOffset: 0, object: true, to: &data)
        appendUInt32(1, to: &data)                          // constants
        appendUInt32(2, to: &data)
        appendString("played", to: &data)
        appendUInt32(3, to: &data)                          // bindings
        for (method, offset) in [(0, 0), (1, onPlay), (2, onPlay)] {
            appendUInt32(5, to: &data)                      // variable: the listening group
            appendUInt32(UInt32(method), to: &data)
            appendUInt32(UInt32(offset), to: &data)
        }
        appendUInt32(UInt32(code.count), to: &data)
        data.append(code)
        return data
    }

    private static func appendInstruction(_ opcode: UInt8, variable: Int? = nil, to data: inout Data) {
        data.append(opcode)
        if let variable { appendUInt32(UInt32(variable), to: &data) }
    }

    private static func appendVariable(typeOffset: UInt8, object: Bool = false, system: Bool = false,
                                       to data: inout Data) {
        data.append(typeOffset)
        data.append(object ? 1 : 0)
        appendUInt16(0, to: &data)          // subclass
        appendUInt16(0, to: &data)          // initial
        appendUInt16(0, to: &data)          // initial2
        appendUInt16(0, to: &data)
        appendUInt16(0, to: &data)
        data.append(0)                      // global
        data.append(system ? 1 : 0)
    }

    private static func appendUInt16(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(truncatingIfNeeded: value))
        data.append(UInt8(truncatingIfNeeded: value >> 8))
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
        for shift in stride(from: 0, through: 24, by: 8) {
            data.append(UInt8(truncatingIfNeeded: value >> UInt32(shift)))
        }
    }

    private static func appendString(_ value: String, to data: inout Data) {
        let bytes = Data(value.utf8)
        appendUInt16(UInt16(bytes.count), to: &data)
        data.append(bytes)
    }

    private func makeSkin() throws -> (WinampModernLoadedSkin, WasabiSceneRenderer, WinampModernScriptRuntime) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WinampModernGroupBucketTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Bucket-\(UUID().uuidString).wal")
        let archive = try Archive(url: url, accessMode: .create)
        for (path, payload) in [("skin.xml", Data(Self.skinXML.utf8)),
                                ("scripts/listener.maki", Self.makeScript())] {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(payload.count),
                                 compressionMethod: .none) { position, size in
                let start = Int(position)
                guard start < payload.count else { return Data() }
                return payload.subdata(in: start..<min(payload.count, start + size))
            }
        }
        let loaded = try WinampModernSkinLoader(engineStore: nil).load(from: url)
        addTeardownBlock { loaded.teardown() }
        let host = Host()
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: host)
        addTeardownBlock { renderer.teardown() }
        let runtime = try WinampModernScriptRuntime(loadedSkin: loaded, host: host)
        addTeardownBlock { runtime.teardown() }
        return (loaded, renderer, runtime)
    }

    private final class Host: WinampModernHost {
        var playbackState: PlaybackState = .stopped
        var currentTime: TimeInterval = 0
        var duration: TimeInterval = 0
        var volume: Double = 0.5
        var balance: Double = 0
        var shuffleEnabled = false
        var repeatEnabled = false
        var trackTitle = ""
        var trackInfo = ""
        var spectrumLevels: [Float] = []

        func play() {}
        func pause() {}
        func stop() {}
        func previous() {}
        func next() {}
        func seek(to seconds: TimeInterval) {}
        func openFiles() {}
        func beginVisualizationConsumption() {}
        func endVisualizationConsumption() {}
    }
}
