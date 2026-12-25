import AppKit
import XCTest
@testable import NullPlayer

/// The library source's playlists in a skin's playlist tabs (ad-repo/nullplayer#1240), as AIMP 5.40
/// draws several playlists: the queue's tab first, the open one lit, only whole tabs, the rest scrolled to.
@MainActor
final class AIMPSkinPlaylistTabsTests: XCTestCase {
    private func player(_ names: [String], open: String? = nil, queue: String = AIMPSkinPlayerSnapshot.defaultPlaylistName) -> AIMPSkinPlayerSnapshot {
        var player = AIMPSkinPlayerSnapshot()
        player.playState = .stopped
        player.playlistName = queue
        player.sourcePlaylists = names.map { .init(id: "id-\($0)", name: $0) }
        player.openPlaylist = open.map { "id-\($0)" }
        return player
    }

    /// A 200×100 form: a 60-px column of `rows`-px-high tabs (`TabControl`), or a row (`PlaylistTabs`), and
    /// the keys that scroll it. The tab's picture is 60×20 in two frames.
    private func skin(_ className: String = "TabControl", vertical: Bool = true, size: String = "60,65", options: String = "",
                      extra: String = "") throws -> AIMPSkin {
        let binding = className == "TabControl"
            ? #"<property name="Bindings"><link Source="prvPlaylistManager" SourcePin="Value" TargetPin="Action"/></property>"# : ""
        let key = { (name: String, pin: String, left: Int) in
            """
            <control class="Button" name="\(name)"><properties><property name="Skin" value="Key"/>
              <property name="PlaceInfo" margins="\(left),80,0,0" Size="10,10"/>
              <property name="Bindings"><link Source="Tabs" SourcePin="\(pin)" TargetPin="Action"/></property></properties></control>
            """
        }
        return try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <controls>\(key("Up", "ScrollUp", 100))
          <control class="\(className)" name="Tabs"><properties>\(binding)
            <property name="PlaceInfo" margins="10,5,0,0" Size="\(size)"/>
            \(vertical ? #"<property name="VerticalLayout" value="True"/>"# : "")\(extra)
            <property name="TabsOptions"><property name="Skin" value="Tab"/>
              <property name="Font" value="Tahoma,255,11,0"/><property name="FontActive" value="Tahoma,65280,11,0"/>
              <property name="FontPlayingActive" value="Tahoma,16711680,11,0"/>\(options)</property></properties></control>
          \(key("Down", "ScrollDown", 120))</controls>
        </item></items></layout>
        """, files: [("Tab.img", AIMPTestProject.picture(60, 40, frames: 2)), ("Key.img", AIMPTestProject.picture(10, 40, frames: 4))])
    }

    /// `first`: the tab the user left the row at ("Queue" for the queue's), else it shows the lit one.
    private func laidOut(_ skin: AIMPSkin, _ player: AIMPSkinPlayerSnapshot, first: String? = nil) throws -> (tabs: [AIMPSkinTab], targets: [AIMPSkinTarget]) {
        var host = AIMPSkinHostState()
        host.player = player
        var state = AIMPSkinState()
        state.lists.playlistTabs = first.map { .init(first: $0 == "Queue" ? nil : "id-\($0)", lit: player.litPlaylist) }
        let size = CGSize(width: 200, height: 100)
        let tree = try XCTUnwrap(AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: state)).tree(size: size))
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, form: nil, host: host, state: state))
        switch layoutControl(named: "Tabs", in: tree.root)?.look {
        case .tabs(let tabs, _, _)?: return (tabs, frame.targets)
        default:
            XCTFail("no tabs drawn")
            return ([], frame.targets)
        }
    }

    /// The tabs' targets, over the bare row's.
    private func tabTargets(_ targets: [AIMPSkinTarget]) -> [AIMPSkinTarget] { Array(targets.filter { $0.name == "Tabs" }.dropFirst()) }

    private func opens(_ targets: [AIMPSkinTarget]) -> [String?] {
        tabTargets(targets).compactMap { if case .playlistTab(let id, _) = $0.kind { .some(id) } else { nil } }
    }

    // MARK: Which tabs

    func testTheQueueHasATabUntilAPlaylistIsOpen() {
        var tabs = player(["Blues", "Rock"], queue: "Mix").playlistTabs
        XCTAssertEqual(tabs.map(\.name), ["Mix", "Blues", "Rock"])
        XCTAssertEqual(tabs.map(\.lit), [true, false, false])
        XCTAssertEqual(tabs.map(\.id), [nil, "id-Blues", "id-Rock"])
        tabs = player(["Blues", "Rock"], open: "Rock", queue: "Rock").playlistTabs
        XCTAssertEqual(tabs.map(\.name), ["Blues", "Rock"], "the queue is Rock")
        XCTAssertEqual(tabs.map(\.lit), [false, true])
        XCTAssertEqual(player(["Blues"]).playlistTabs.map(\.name), ["Queue", "Blues"], "no name to take for a playlist's")
        XCTAssertEqual(player([]).playlistTabs.map(\.name), ["Default"], "AIMP's own, alone")
        XCTAssertEqual(player(["Blues"], open: "Gone").playlistTabs.map(\.lit), [true, false], "a playlist the source no longer has")
    }

    func testAPlaylistOnItsWayIsLitAndLoading() throws {
        var player = player(["Blues", "Rock"], open: "Blues", queue: "Blues")
        player.openingPlaylist = "id-Rock"
        XCTAssertEqual(player.playlistTabs.map(\.isLoading), [false, true])
        XCTAssertEqual(player.playlistTabs.map(\.lit), [false, true])
        player.openPlaylist = nil
        XCTAssertEqual(player.playlistTabs.map(\.lit), [false, false, true], "the queue's, still there")

        // Its tab keeps its place and size, a turning spinner for its name.
        var host = AIMPSkinHostState()
        func pixels(_ clock: Double, opening: String?, options: String = "") throws -> CFData? {
            host.player = player
            host.player.openingPlaylist = opening
            host.feedback.clock = clock
            let frame = try XCTUnwrap(AIMPSkinRenderer.frame(try skin(options: options), size: CGSize(width: 200, height: 100), form: nil, host: host, state: AIMPSkinState()))
            return frame.image.dataProvider?.data
        }
        XCTAssertNotEqual(try pixels(0, opening: "id-Rock"), try pixels(0.1, opening: "id-Rock"), "it turns")
        XCTAssertEqual(try pixels(0, opening: nil), try pixels(0.1, opening: nil))
        let noHeight = #"<property name="TextOffsetsActive" value="4,14,4,12"/>"#
        XCTAssertNotEqual(try pixels(0, opening: "id-Rock", options: noHeight), try pixels(0.1, opening: "id-Rock", options: noHeight), "Bliss Dark's insets")
        XCTAssertEqual(try laidOut(try skin(), player).tabs.map(\.rect).sorted { $0.minY < $1.minY },
                       try laidOut(try skin(), self.player(["Blues", "Rock"])).tabs.map(\.rect).sorted { $0.minY < $1.minY })
    }

    func testTheRowScrollsWholeTabsToTheLitOne() {
        func scroll(_ lengths: [CGFloat], room: CGFloat, spacing: CGFloat = 0, top: Int? = nil, lit: Int = 0) -> [Int] {
            let scroll = AIMPSkinTabScroll(count: lengths.count, spacing: spacing, room: room, top: top, lit: lit) { lengths[$0] }
            return [scroll.shown.lowerBound, scroll.shown.upperBound, scroll.maxTop]
        }
        let five: [CGFloat] = [20, 20, 20, 20, 20]
        XCTAssertEqual(scroll(five, room: 100), [0, 5, 0], "all fit")
        XCTAssertEqual(scroll(five, room: 65), [0, 3, 2], "only whole tabs")
        XCTAssertEqual(scroll(five, room: 65, lit: 3), [1, 4, 2], "the lit one last in view")
        XCTAssertEqual(scroll(five, room: 65, top: 0, lit: 4), [0, 3, 2], "scrolled away from it")
        XCTAssertEqual(scroll(five, room: 65, top: 9), [2, 5, 2], "no further than the last")
        XCTAssertEqual(scroll(five, room: 65, spacing: 5), [0, 2, 3], "gaps take room")
        XCTAssertEqual(scroll(five, room: 65, spacing: -8), [0, 4, 1], "overlaps give it")
        XCTAssertEqual(scroll([20, 90, 20], room: 65, lit: 1), [1, 2, 2], "one longer than the row shows alone")
        let end = AIMPSkinTabScroll(count: 5, room: 65, top: 2, lit: 0) { five[$0] }
        XCTAssertEqual([end.top(movedBy: 1, from: nil), end.top(movedBy: -1, from: nil), end.top(movedBy: -5, from: 2)], [2, 1, 0])
        XCTAssertEqual(end.top(movedBy: 1, from: 0), 1, "scrolled again before a redraw")
        var measured = Set<Int>()
        _ = AIMPSkinTabScroll(count: 1000, room: 65, top: nil, lit: 500) { measured.insert($0); return 20 }
        XCTAssertLessThan(measured.count, 10, "only the tabs near those in view")
    }

    // MARK: Drawn and clicked

    /// CYBERWAVE's column: a tab's height and `IndentBetweenTabs` apart.
    func testAColumnOfTabsInTheirFontsEachClickable() throws {
        let gap = #"<property name="IndentBetweenTabs" value="2"/>"#
        let (tabs, targets) = try laidOut(try skin(options: gap), player(["Blues", "Jazz", "Rock"], open: "Rock", queue: "Rock"))
        XCTAssertEqual(tabs.map(\.caption), ["Blues", "Jazz", "Rock"])
        XCTAssertEqual(tabs.map(\.rect), [5, 27, 49].map { CGRect(x: 10, y: $0, width: 60, height: 20) })
        XCTAssertEqual(tabs.map(\.lit), [false, false, true])
        XCTAssertEqual(tabs[0].font, tabs[1].font)
        XCTAssertNotEqual(tabs[0].font, tabs[2].font, "the lit one's own font")
        XCTAssertEqual(opens(targets), ["id-Blues", "id-Jazz", "id-Rock"])
        XCTAssertEqual(tabTargets(targets).map(\.rect), tabs.map(\.rect))

        // The lit one drawn last.
        var player = player(["Blues"])
        let stopped = try laidOut(try skin(), player).tabs
        player.playState = .playing
        let playing = try laidOut(try skin(), player).tabs
        XCTAssertEqual(playing.map(\.caption), ["Blues", "Queue"])
        XCTAssertEqual(playing[0].font, stopped[0].font, "an idle tab is not the one playing")
        XCTAssertNotEqual(playing[1].font, stopped[1].font, "FontPlayingActive")
    }

    /// The queue alone draws as it always has, and a press on its tab is bare skin.
    func testTheQueuesTabAloneTakesNoClick() throws {
        let (tabs, targets) = try laidOut(try skin(), player([]))
        XCTAssertEqual(tabs.map(\.caption), ["Default"])
        XCTAssertTrue(targets.filter { $0.name == "Tabs" }.isEmpty)
    }

    /// AIMP 5.40 keeps Glass AIMP's tabs their picture's width and grows W10's, `AutoSize`, to `AutoSizeMaxWidth`.
    func testARowsTabsGrowForTheirNamesOnlyWithAutoSize() throws {
        let names = ["A name wider than its tab", "Another name wider than any tab may be here"]
        func widths(_ options: String) throws -> [CGFloat] {
            try laidOut(try skin(vertical: false, size: "190,20", options: options), player(names), first: "Queue").tabs.map(\.rect.width)
        }
        XCTAssertEqual(try widths(""), [60, 60, 60])
        let auto = #"<property name="AutoSize" value="True"/><property name="AutoSizeMaxWidth" value="65"/><property name="TextOffsets" value="4,0,4,0"/>"#
        XCTAssertEqual(try widths(auto), [65, 65, 60], "the queue's own, drawn last, at its picture's")
    }

    /// A4 3.2's script turns it on with a number: `Set('TabsOptions.AutoSize', 1)`.
    func testAScriptTurnsAutoSizeOnWithANumber() throws {
        let skin = try skin(vertical: false, size: "190,20", options: #"<property name="AutoSize" value="1"/>"#)
        let tabs = try laidOut(skin, player(["A name wider than its picture"])).tabs
        XCTAssertGreaterThan(try XCTUnwrap(tabs.first { $0.rect.width > 0 && $0.caption.hasPrefix("A name") }).rect.width, 60)
    }

    /// `PlaylistTabs` in a row, the lit tab over its neighbours where they overlap.
    func testARowOfOverlappingTabsLaysTheLitOneOnTop() throws {
        let overlap = #"<property name="IndentBetweenTabs" value="-10"/>"#
        let (tabs, targets) = try laidOut(try skin("PlaylistTabs", vertical: false, size: "180,20", options: overlap),
                                          player(["Blues", "Rock"]))
        XCTAssertEqual(tabs.map(\.caption), ["Blues", "Rock", "Queue"], "drawn last")
        XCTAssertEqual(tabs.map(\.rect.minX), [60, 110, 10])
        XCTAssertEqual(opens(targets), ["id-Blues", "id-Rock", nil], "and clicked first")
    }

    /// AIMP 3.0's `[TabCtrl]` (Prolux Grey's keys): `CustomTab` is an idle tab; a column runs down its item.
    func testAnAIMP3RowReadsItsIdleTabsAndGap() throws {
        let row = AIMPSkinAIMP3.TabRow.aimp3(INIFile("""
        [TabCtrl]
        ActiveTab=Verdana,255,13,2
        CustomTab=Tahoma,65280,11,0
        ActiveTabTextOffset=6,2,6,0
        CustomTabTextOffset=8,0,8,0
        IndentBetweenTabs=3
        """)["TabCtrl"])
        XCTAssertEqual(row.tabs.activeFont.name, "Verdana")
        XCTAssertEqual(row.tabs.idleFont?.name, "Tahoma")
        XCTAssertEqual(row.tabs.idleOffsets, AIMPSkinImage.Margins("8,0,8,0"))
        XCTAssertEqual(row.tabs.spacing, 3)
        XCTAssertNil(AIMPSkinAIMP3.TabRow.aimp3(INIFile("[TabCtrl]\nActiveTab=Verdana,255,13,2\n")["TabCtrl"]).tabs.idleFont, "the lit tab's then")
    }

    func testAFlippedControlsTabsClickWhereTheyAreDrawn() throws {
        let (tabs, targets) = try laidOut(try skin("PlaylistTabs", vertical: false, size: "180,20",
                                                extra: #"<property name="FlipHorizontally" value="True"/>"#), player(["Blues"]))
        XCTAssertEqual(tabs.map(\.caption), ["Blues", "Queue"])
        XCTAssertEqual(tabTargets(targets).map(\.rect.maxX), [130, 190], "from the control's right end")
    }

    /// The control's `PopupMenu` is a right-click away over every tab and the row beside them.
    func testEveryTabKeepsTheControlsMenu() throws {
        let menu = #"<property name="PopupMenu" value="pmPlaylist"/>"#
        let targets = try laidOut(try skin(extra: menu), player(["Blues"])).targets.filter { $0.name == "Tabs" }
        XCTAssertEqual(targets.count, 3, "the two tabs, over the bare row")
        XCTAssertNotNil(targets.first?.rightClick)
        XCTAssertEqual(Set(targets.map { "\(String(describing: $0.rightClick))" }).count, 1)
    }

    /// The keys that scroll the tabs work once some are out of view, wherever they are laid out.
    func testTheScrollKeysMoveTheTabsOnceSomeAreOutOfView() throws {
        func steps(_ skin: AIMPSkin, _ player: AIMPSkinPlayerSnapshot) throws -> [String: Int] {
            try laidOut(skin, player).targets.reduce(into: [:]) {
                if case .playlistTabStep(let tabs, _) = $1.kind { $0[$1.name] = tabs }
            }
        }
        for className in ["TabControl", "PlaylistTabs"] {
            let skin = try skin(className)
            XCTAssertEqual(try steps(skin, player(["A", "B"])), [:], "\(className): all in view")
            XCTAssertEqual(try steps(skin, player(["A", "B", "C"])), ["Up": -1, "Down": 1], className)
            guard case .control(let key)? = skin.index.byName["Up"] else { return XCTFail("no key") }
            XCTAssertFalse(AIMPSkinLayout.unavailable(key, index: skin.index), "\(className): off while all fit, not \"Not available\"")
        }
    }

    // MARK: The window

    func testADoubleClickOpensAPlaylistAndTheKeysAndWheelScroll() throws {
        let skin = try skin()
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        view.scheduler.timing = .probe(clock: 1000)
        let runtime = AIMPSkinRuntime(skin: skin, player: player(["A", "B", "C", "D"]))
        runtime.scripts.timing = .inline
        var performed: [AIMPSkinCommand] = []
        runtime.onAction = { performed.append($0) }
        view.runtime = runtime
        runtime.start()
        defer { runtime.stop() }
        runtime.tick()
        var place: AIMPSkinState.PlaylistTabsPlace? { runtime.state.lists.playlistTabs }
        func press(_ y: CGFloat, clicks: Int) throws {
            let point = view.convert(NSPoint(x: 40, y: view.isFlipped ? y : 100 - y), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                             context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
                type == .leftMouseDown ? view.mouseDown(with: event) : view.mouseUp(with: event)
            }
        }
        try press(35, clicks: 1)
        XCTAssertEqual(performed, [], "one click replaces nothing")
        try press(35, clicks: 2)
        try press(35, clicks: 3)
        XCTAssertEqual(performed, [.openPlaylist("id-A")], "once")
        XCTAssertEqual(place, .init(first: nil, lit: "id-A"), "the row stays put under the pointer")
        // As the host answers, first with the playlist on its way, then with it in: the row stays.
        var opening = player(["A", "B", "C", "D"])
        opening.openingPlaylist = "id-A"
        runtime.update(player: opening)
        XCTAssertEqual(place, .init(first: nil, lit: "id-A"))
        runtime.update(player: player(["A", "B", "C", "D"]))
        XCTAssertNil(place, "it had no tracks: back to the queue's, in view")
        try press(15, clicks: 2)
        XCTAssertEqual(performed.count, 1, "the queue's own tab is already open")

        let down = try XCTUnwrap(view.drawnFrame?.targets.first { $0.name == "Down" })
        view.activate(down, at: .zero)
        XCTAssertEqual(place?.first, "id-A")
        /// A wheel's notches, or a trackpad's points, over the column.
        func scroll(_ notches: Int32, _ x: Int32 = 0, precise: Bool = false, y: CGFloat = 35) throws {
            let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: precise ? .pixel : .line, wheelCount: 2, wheel1: notches, wheel2: x, wheel3: 0))
            if precise { event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1) }
            let point = view.convert(NSPoint(x: 40, y: view.isFlipped ? y : 100 - y), to: nil)
            event.location = CGPoint(x: point.x, y: CGDisplayBounds(CGMainDisplayID()).height - point.y)
            view.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: event)))
        }
        let sent = performed.count
        try scroll(-1)
        XCTAssertEqual(place?.first, "id-B", "a notch, a tab")
        try scroll(-1)
        XCTAssertEqual(place?.first, "id-B", "no further than the last")
        try scroll(0, 40, precise: true)
        XCTAssertEqual(place?.first, "id-A", "a sideways swipe")
        try scroll(-1, y: 68)
        XCTAssertEqual(place?.first, "id-B", "over the bare part of the column too, with no menu of its own")
        try scroll(1)
        XCTAssertEqual(performed.count, sent, "the wheel over the tabs leaves the volume")
    }

    /// The row stays at the tab the user left it at while the same tab is lit, whatever comes and goes
    /// beside it, and shows another tab once that is lit.
    func testTheRowKeepsItsPlaceUntilAnotherTabIsLit() throws {
        let skin = try skin(), all = ["A", "B", "C", "D", "E"]
        let runtime = AIMPSkinRuntime(skin: skin, player: player(all, open: "E", queue: "E"))
        runtime.scripts.timing = .inline
        runtime.start()
        defer { runtime.stop() }
        func shown() throws -> [String] {
            var host = AIMPSkinHostState()
            host.player = runtime.player
            let tree = try XCTUnwrap(AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: runtime.state)).tree(size: CGSize(width: 200, height: 100)))
            guard case .tabs(let tabs, _, _)? = layoutControl(named: "Tabs", in: tree.root)?.look else { return [] }
            return tabs.sorted { $0.rect.minY < $1.rect.minY }.map(\.caption)
        }
        func scroll(top: Int) -> AIMPSkinTabScroll {
            let count = runtime.player.playlistTabs.count
            return AIMPSkinTabScroll(count: count, room: 65, top: top, lit: 0) { _ in 20 }
        }
        XCTAssertEqual(try shown(), ["C", "D", "E"], "the lit one")
        runtime.scrollPlaylistTabs(scroll(top: 2), by: -1)
        XCTAssertEqual(try shown(), ["B", "C", "D"])
        runtime.update(player: player(["A", "Aa"] + all.dropFirst(), open: "E", queue: "E"))
        XCTAssertEqual(try shown(), ["B", "C", "D"], "a rescan found another before them")

        // A double click on one lights it where it is, and once its tracks are in the queue has its tab again.
        runtime.update(player: player(all, open: "E", queue: "E"))
        runtime.onAction = { [unowned runtime] _ in
            var opening = self.player(all, open: "E", queue: "E")
            opening.openingPlaylist = "id-C"
            runtime.update(player: opening)
        }
        runtime.openPlaylist("id-C", from: scroll(top: 1))
        XCTAssertEqual(try shown(), ["B", "C", "D"])
        runtime.update(player: player(all, open: "C", queue: "C"))
        XCTAssertEqual(try shown(), ["B", "C", "D"])
        runtime.update(player: player(all))
        XCTAssertEqual(try shown(), ["Queue", "A", "B"], "an album played from the library: the queue's tab, lit, is in view")
        runtime.update(player: player(all, open: "C", queue: "C"))
        XCTAssertEqual(try shown(), ["A", "B", "C"], "opened elsewhere: not the place left before")

        runtime.scrollPlaylistTabs(scroll(top: 0), by: 1)
        XCTAssertEqual(try shown(), ["B", "C", "D"])
        runtime.update(player: player(["X", "Y", "Z", "Q"], queue: "C"))
        XCTAssertEqual(try shown(), ["C", "X", "Y"], "another source's playlists, from the lit one")
    }

    /// AIMP 5.40's "Playlists list" key (`pmPlaylistList`): every playlist, those out of view too.
    func testThePlaylistsListKeyListsThemAll() throws {
        XCTAssertEqual(AIMPSkinPopup("pmPlaylistList"), .playlistList)
        let runtime = AIMPSkinRuntime(skin: try skin(), player: player(["A", "B", "C", "D"], open: "B", queue: "B"))
        runtime.scripts.timing = .inline
        var performed: [AIMPSkinCommand] = []
        runtime.onAction = { performed.append($0) }
        runtime.start()
        defer { runtime.stop() }
        runtime.state.lists.playlistTabs = .init(first: "id-A", lit: "id-B")
        let target = AIMPSkinPlaylistMenuTarget()
        target.runtime = runtime
        let menu = try XCTUnwrap(AIMPSkinMainWindowController.popupMenu(.playlistList, playlist: target, clickedRow: nil, perform: { _ in }))
        XCTAssertEqual(menu.items.map(\.title), ["A", "B", "C", "D"])
        XCTAssertEqual(menu.items.map(\.state), [.off, .on, .off, .off])
        menu.performActionForItem(at: 3)
        XCTAssertEqual(performed, [.openPlaylist("id-D")])
        XCTAssertNil(runtime.state.lists.playlistTabs, "the tabs come round to it")
        runtime.update(player: player(["A"]))
        let withQueue = try XCTUnwrap(AIMPSkinMainWindowController.popupMenu(.playlistList, playlist: target, clickedRow: nil, perform: { _ in }))
        XCTAssertEqual(withQueue.items.map(\.title), ["Queue", "A"])
        XCTAssertEqual(withQueue.items.map(\.isEnabled), [false, true], "the queue's own opens nothing")
        runtime.update(player: player([]))
        let queue = try XCTUnwrap(AIMPSkinMainWindowController.popupMenu(.playlistList, playlist: target, clickedRow: nil, perform: { _ in }))
        XCTAssertGreaterThan(queue.items.count, 4, "the playlist's own menu where the source has none")
    }

    // MARK: The source

    /// Which playlist the queue is, by the playlist it was loaded from, not its name; none for a skin without tabs.
    func testTheSourcesPlaylistsAreListedOnlyWhileShownAndTheQueuesIsFound() async throws {
        _ = NSApplication.shared
        let engine = AudioEngine()
        var lists = 0
        let changed = expectation(description: "listed")
        let files = ["one/Rock", "blues 10", "blues 2", "two/Rock"].map { LibraryPlayable.localPlaylist(URL(fileURLWithPath: "/nullplayer-tests/\($0).m3u")) }
        let playlists = AIMPSkinSourcePlaylists(engine: engine, list: { _ in
            lists += 1
            return files.enumerated().map { .init(id: "\($0)", name: $1.queuePlaylist?.name ?? "", playable: $1) }
        }, onChange: { changed.fulfill() })
        XCTAssertEqual(lists, 0)
        XCTAssertNil(playlists.openID)
        playlists.isShown = true
        await fulfillment(of: [changed], timeout: 2)
        XCTAssertEqual(playlists.names.map(\.name), ["blues 2", "blues 10", "Rock", "Rock"])
        engine.queuePlaylist = files[3].queuePlaylist
        XCTAssertEqual(playlists.openID, "3", "not the other of its name")
        let elsewhere = LibraryPlayable.subsonicPlaylist(SubsonicPlaylist(id: "3", name: "Rock", comment: nil, owner: nil, isPublic: false, songCount: 0,
                                                                          duration: 0, created: nil, changed: nil, coverArt: nil))
        engine.queuePlaylist = elsewhere.queuePlaylist
        XCTAssertEqual(engine.queuePlaylist?.name, "Rock")
        XCTAssertNil(playlists.openID, "another source's of that name and id")
        playlists.isShown = false
        XCTAssertEqual(playlists.names, [])
        XCTAssertEqual(lists, 1)
    }

    /// Lit from the double click until its tracks are in, it turned out empty, or another play started.
    func testAPlaylistIsOpeningUntilItsTracksAreIn() async throws {
        _ = NSApplication.shared
        var ended: XCTestExpectation?, changes = 0
        let engine = AudioEngine()
        engine.queuePlaylist = QueuePlaylist(name: "Mix", id: "mix")
        let playlists = AIMPSkinSourcePlaylists(engine: engine, list: { _ in
            ["A", "B"].map { .init(id: $0, name: $0, playable: .tracks([])) }
        }, onChange: { changes += 1; ended?.fulfill() })
        ended = expectation(description: "listed")
        playlists.isShown = true
        await fulfillment(of: [try XCTUnwrap(ended)], timeout: 2)

        ended = expectation(description: "opening, then ended")
        ended?.expectedFulfillmentCount = 2
        playlists.open("A")
        XCTAssertEqual(playlists.openingID, "A")
        let play = TrackVerb.currentPlayEpoch
        playlists.open("A")
        XCTAssertTrue(TrackVerb.isCurrentPlay(play), "a second double click does not start the wait over")
        await fulfillment(of: [try XCTUnwrap(ended)], timeout: 2)
        XCTAssertNil(playlists.openingID, "it is empty")
        XCTAssertEqual(engine.queuePlaylist?.name, "Mix", "and leaves the queue as it is")

        // One after another: the earlier's end is not the later's.
        ended = nil
        playlists.open("A")
        playlists.open("B")
        XCTAssertEqual(playlists.openingID, "B")
        changes = 0
        TrackVerb.supersedePendingPlays()
        XCTAssertNil(playlists.openingID, "a play from the library")
        XCTAssertEqual(changes, 1, "and the skin hears of it at once")
        TrackVerb.supersedePendingPlays()
        XCTAssertEqual(changes, 1)
        playlists.open("A")
        playlists.isShown = false
        XCTAssertNil(playlists.openingID, "a skin without tabs has none to spin")
    }

    /// The queue replaced by its tracks and known as it: what it holds now, though it was listed before
    /// under the same name (a smart playlist's query changed). So it is when the library browser plays it.
    func testOpeningReplacesTheQueueWhichIsThatPlaylist() async throws {
        _ = NSApplication.shared
        let wav = try TestAudioFile.temporaryWAV(seconds: 0.05)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("aimp-tabs-\(UUID().uuidString).m3u")
        try Data().write(to: file)
        defer { [wav, file].forEach { try? FileManager.default.removeItem(at: $0) } }
        let engine = AudioEngine(), volume = engine.volume
        engine.volume = 0
        defer { engine.stop(); engine.volume = volume }
        var lists = 0
        var changed: XCTestExpectation?
        let listed = expectation(description: "listed again")
        let playable = LibraryPlayable.localPlaylist(file)
        let playlists = AIMPSkinSourcePlaylists(engine: engine, list: { _ in
            lists += 1
            if lists == 2 { listed.fulfill() }
            return [.init(id: "A", name: "A", playable: playable)]
        }, onChange: { changed?.fulfill() })
        changed = expectation(description: "listed")
        playlists.isShown = true
        await fulfillment(of: [try XCTUnwrap(changed)], timeout: 2)

        try Data("\(wav.path)\n".utf8).write(to: file)
        changed = expectation(description: "the same names")
        changed?.isInverted = true
        playlists.refresh()
        await fulfillment(of: [listed, try XCTUnwrap(changed)], timeout: 0.3)

        changed = expectation(description: "opening, then ended")
        changed?.expectedFulfillmentCount = 2
        playlists.open("A")
        await fulfillment(of: [try XCTUnwrap(changed)], timeout: 2)
        engine.stop()
        XCTAssertEqual(engine.playlist.map(\.url.lastPathComponent), [wav.lastPathComponent])
        XCTAssertEqual(engine.queuePlaylist?.name, file.deletingPathExtension().lastPathComponent)
        XCTAssertEqual(playlists.openID, "A")
        XCTAssertNil(playlists.openingID)

        TrackVerb.playAndReplaceQueue.perform([], on: engine)
        XCTAssertNil(playlists.openID, "an album from the library")
        let played = expectation(description: "played from the library")
        changed = nil
        TrackVerb.playAndReplaceQueue.run({ [] }, of: playable.queuePlaylist, on: engine) { played.fulfill() }
        await fulfillment(of: [played], timeout: 2)
        XCTAssertEqual(playlists.openID, "A")
    }

    /// The library's source changed while its owner could not list it yet (a WMP skin still loading): the
    /// next defaults write tells it again, and none does once it has.
    func testASourceChangeNotTakenIsToldAgain() async throws {
        let saved = UserDefaults.standard.data(forKey: "BrowserSource"), mark = "LibrarySourceObserverTests"
        defer {
            UserDefaults.standard.set(saved, forKey: "BrowserSource")
            UserDefaults.standard.removeObject(forKey: mark)
        }
        LibraryBrowserSource.local.save()
        var listed = LibraryBrowserSource.local, isReady = false, told = 0
        let observer = LibrarySourceObserver(listed: { listed }, onChange: {
            told += 1
            if isReady { listed = .restored() }
        })
        func write(_ write: () -> Void) async {
            write()
            await withCheckedContinuation { done in DispatchQueue.main.async { DispatchQueue.main.async { done.resume() } } }
        }
        await write { LibraryBrowserSource.radio.save() }
        XCTAssertGreaterThan(told, 0)
        isReady = true
        await write { UserDefaults.standard.set(1, forKey: mark) }
        XCTAssertEqual(listed, .radio)
        told = 0
        await write { UserDefaults.standard.set(2, forKey: mark) }
        XCTAssertEqual(told, 0)
        withExtendedLifetime(observer) {}
    }

    /// Plex sometimes returns a playlist twice under different ids; another source's are as they come.
    func testAPlexPlaylistReturnedTwiceIsListedOnce() {
        let found = ["Rock", "blues", "ROCK"].enumerated().map { LibrarySourcePlaylist(id: "\($0)", name: $1, playable: .tracks([])) }
        XCTAssertEqual(AIMPSkinSourcePlaylists.listed(found, of: .plex(serverId: "s")).map(\.id), ["1", "0"])
        XCTAssertEqual(AIMPSkinSourcePlaylists.listed(found, of: .subsonic(serverId: "s")).count, 3)
    }

    func testOnlyASkinThatDrawsPlaylistTabsShowsThem() throws {
        XCTAssertTrue(try skin().index.showsPlaylists)
        XCTAssertTrue(try skin("PlaylistTabs").index.showsPlaylists)
        XCTAssertFalse(try AIMPScriptFixtures.skin().index.showsPlaylists)
        // A key or display that lists them, by either button, has them looked up, with no tab to spin.
        for (className, button) in [("Button", "left"), ("Label", "right")] {
            let index = try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main"><controls><control class="\(className)" name="List"><properties>
              <property name="PopupMenu" value="pmPlaylistList"/></properties></control></controls></item></items></layout>
            """).index
            XCTAssertTrue(index.showsPlaylists, "on a \(button) click")
            XCTAssertFalse(index.drawsPlaylistTabs)
        }
    }
}
