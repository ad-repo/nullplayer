import AppKit
import XCTest
@testable import NullPlayer

/// The MCP server's protocol layer and the cheap-model rules its tools are held to
/// (`skills/mcp-server`). Tool bodies drive the live player and are checked by
/// `skills/mcp-server/scripts/mcp-smoke.sh` instead.
@MainActor
final class MCPServerTests: XCTestCase {

    private func rpc(_ object: [String: Any]) async throws -> [String: Any]? {
        let body = try JSONSerialization.data(withJSONObject: object)
        guard let reply = await MCPProtocol.reply(to: body) else { return nil }
        return try JSONSerialization.jsonObject(with: reply) as? [String: Any]
    }

    // MARK: - Protocol

    func testInitializeEchoesASupportedVersionAndCarriesInstructions() async throws {
        let reply = try await rpc(["jsonrpc": "2.0", "id": 1, "method": "initialize",
                                   "params": ["protocolVersion": "2025-06-18"]])
        let result = try XCTUnwrap(reply?["result"] as? [String: Any])
        XCTAssertEqual(result["protocolVersion"] as? String, "2025-06-18")
        XCTAssertNotNil((result["capabilities"] as? [String: Any])?["tools"])
        XCTAssertFalse((result["instructions"] as? String ?? "").isEmpty)
    }

    func testInitializeOffersItsNewestVersionForAnUnknownOne() async throws {
        let reply = try await rpc(["jsonrpc": "2.0", "id": "a", "method": "initialize",
                                   "params": ["protocolVersion": "1999-01-01"]])
        XCTAssertEqual((reply?["result"] as? [String: Any])?["protocolVersion"] as? String,
                       MCPProtocol.supportedVersions[0])
        XCTAssertEqual(reply?["id"] as? String, "a")
    }

    func testNotificationsGetNoReply() async throws {
        let reply = try await rpc(["jsonrpc": "2.0", "method": "notifications/initialized"])
        XCTAssertNil(reply)
    }

    func testUnknownMethodIsAProtocolError() async throws {
        let reply = try await rpc(["jsonrpc": "2.0", "id": 2, "method": "resources/list"])
        XCTAssertEqual((reply?["error"] as? [String: Any])?["code"] as? Int, -32601)
    }

    func testMalformedBodyIsAParseError() async throws {
        let reply = await MCPProtocol.reply(to: Data("not json".utf8))
        let object = try XCTUnwrap(reply.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any])
        XCTAssertEqual((object["error"] as? [String: Any])?["code"] as? Int, -32700)
    }

    func testAnUnknownToolIsAReadableToolErrorListingTheTools() async {
        let (text, isError) = await MCPProtocol.call("teleport", arguments: [:])
        XCTAssertTrue(isError)
        XCTAssertTrue(text.contains("now_playing"))
    }

    func testAMisspelledToolNameStillRuns() async {
        // effects {} reads the engine's EQ and sound effects: no window, no playback.
        let (text, isError) = await MCPProtocol.call("efects", arguments: [:])
        XCTAssertFalse(isError, text)
        XCTAssertTrue(text.contains("Presets:"))
    }

    // MARK: - effects (was eq)

    /// Runs `body` and puts the app's sound effects back as they were.
    @MainActor
    private func keepingSoundEffects(_ body: () async throws -> Void) async rethrows {
        let controller = WindowManager.shared.audioEngine.soundEffectsController
        let saved = controller.settings
        defer { controller.update { $0 = saved } }
        try await body()
    }

    func testTheOldEqNameRunsEffects() async {
        let (text, isError) = await MCPProtocol.call("eq", arguments: [:])
        XCTAssertFalse(isError, text)
        XCTAssertTrue(text.contains("Presets:"))
        XCTAssertTrue(text.contains("Flanger"), "the sound effects are listed with the EQ")
    }

    @MainActor
    func testEffectsSetsAnEffectsSettingClampedAndSwitchesItOn() async throws {
        try await keepingSoundEffects {
            let controller = WindowManager.shared.audioEngine.soundEffectsController
            controller.setOn(.echo, false)
            var (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "echo", "delay": "300"])
            XCTAssertFalse(isError, text)
            XCTAssertEqual(controller.settings.echoDelay, 0.3, accuracy: 1e-9)
            XCTAssertTrue(controller.settings.on.contains(.echo))
            (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "echo", "delay": 5000, "on": false])
            XCTAssertFalse(isError, text)
            XCTAssertEqual(controller.settings.echoDelay, 1, accuracy: 1e-9)
            XCTAssertFalse(controller.settings.on.contains(.echo))
        }
    }

    @MainActor
    func testEffectsPicksAnEffectsPresetByAFuzzyName() async throws {
        try await keepingSoundEffects {
            let (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "flanger", "preset": "jet"])
            XCTAssertFalse(isError, text)
            XCTAssertEqual(WindowManager.shared.audioEngine.soundEffectsController.currentPreset(of: .flanger)?.name, "Jet")
        }
    }

    @MainActor
    func testEffectsRefusesASettingTheEffectLacksAndChangesNothing() async throws {
        try await keepingSoundEffects {
            let controller = WindowManager.shared.audioEngine.soundEffectsController
            let before = controller.settings
            var (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "flanger", "room": "cathedral", "mix": 90])
            XCTAssertTrue(isError)
            XCTAssertTrue(text.contains("Flanger has no room"), text)
            XCTAssertEqual(controller.settings, before)
            (text, isError) = await MCPProtocol.call("effects", arguments: ["mix": 40])
            XCTAssertTrue(isError)
            XCTAssertTrue(text.contains("pass effect"), text)
            // An EQ setting beside an effect is refused too, not silently dropped.
            (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "reverb", "preamp": 3])
            XCTAssertTrue(isError)
            XCTAssertTrue(text.contains("Reverb has no preamp"), text)
            XCTAssertEqual(controller.settings, before)
        }
    }

    func testTheOldEqNameIgnoresCaseAndSpaceAround() async {
        for name in ["EQ", " eq "] {
            let (text, isError) = await MCPProtocol.call(name, arguments: [:])
            XCTAssertFalse(isError, "\(name): \(text)")
            XCTAssertTrue(text.contains("Flanger"), "\(name) runs effects")
        }
    }

    @MainActor
    func testEffectsOffTakesNoOtherSettingAndEndsWithTheStatusLine() async throws {
        try await keepingSoundEffects {
            let controller = WindowManager.shared.audioEngine.soundEffectsController
            controller.setOn(.echo, true)
            let before = controller.settings
            var (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "off", "preamp": 3])
            XCTAssertTrue(isError, text)
            XCTAssertEqual(controller.settings, before, "a refused off changes nothing")
            (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "off", "preset": "Jet"])
            XCTAssertTrue(isError, text)
            XCTAssertEqual(controller.settings, before)
            (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "off"])
            XCTAssertFalse(isError, text)
            XCTAssertFalse(controller.settings.on.contains(.echo))
            XCTAssertTrue(text.hasPrefix("Sound effects off"), text)
            XCTAssertTrue(text.contains("shuffle"), "a change ends with the status line: \(text)")
        }
    }

    @MainActor
    func testAnEffectWriteEndsWithTheStatusLine() async throws {
        try await keepingSoundEffects {
            let (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "chorus", "mix": 30])
            XCTAssertFalse(isError, text)
            XCTAssertTrue(text.contains("shuffle"), "a change ends with the status line: \(text)")
        }
    }

    /// Presets match by exact name, case aside, on fixtures: a saved "Warm Hall 2" is not "Warm Hall",
    /// and a row number is not a preset whatever the user has saved.
    func testAnEffectPresetMatchesItsExactNameOnly() {
        let fixtures = [SoundEffectPreset(name: "Warm Hall 2", settings: SoundEffectSettings()),
                        SoundEffectPreset(name: "2", settings: SoundEffectSettings())]
        XCTAssertNil(MCPTools.presetNamed("Warm Hall", in: fixtures))
        XCTAssertNil(MCPTools.presetNamed("2 ", in: [fixtures[0]]))
        XCTAssertEqual(MCPTools.presetNamed("warm hall 2", in: fixtures)?.name, "Warm Hall 2")
        XCTAssertEqual(MCPTools.presetNamed("2", in: fixtures)?.name, "2")
    }

    /// An EQ argument that does not parse refuses the whole call before the EQ preset is applied.
    @MainActor
    func testAMalformedEqArgumentChangesNoEqSetting() async {
        let engine = WindowManager.shared.audioEngine
        let enabled = engine.isEQEnabled(), preamp = engine.getPreamp()
        defer { engine.setEQEnabled(enabled); engine.setPreamp(preamp) }
        engine.setEQEnabled(false)
        let (text, isError) = await MCPProtocol.call("effects", arguments: ["preset": "I'm Old", "preamp": "loud"])
        XCTAssertTrue(isError, text)
        XCTAssertFalse(engine.isEQEnabled(), "the preset was not applied: \(text)")
    }

    /// A blank effect is a supplied selector that is blank, not an omitted one: it must not reach the EQ.
    @MainActor
    func testABlankEffectIsRefusedAndNeverReachesTheEq() async {
        let engine = WindowManager.shared.audioEngine
        let enabled = engine.isEQEnabled()
        defer { engine.setEQEnabled(enabled) }
        engine.setEQEnabled(false)
        let (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "  ", "preset": "I'm Old"])
        XCTAssertTrue(isError, text)
        XCTAssertTrue(text.contains("effect is blank"), text)
        XCTAssertFalse(engine.isEQEnabled())
    }

    /// A blank preset or room is refused like a blank effect, not dropped.
    @MainActor
    func testABlankPresetOrRoomIsRefusedAndChangesNothing() async throws {
        try await keepingSoundEffects {
            let controller = WindowManager.shared.audioEngine.soundEffectsController
            let before = controller.settings
            var (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "reverb", "room": " ", "mix": 40])
            XCTAssertTrue(isError, text)
            XCTAssertTrue(text.contains("room is blank"), text)
            (text, isError) = await MCPProtocol.call("effects", arguments: ["effect": "echo", "preset": ""])
            XCTAssertTrue(isError, text)
            XCTAssertTrue(text.contains("preset is blank"), text)
            XCTAssertEqual(controller.settings, before)
        }
    }

    // MARK: - The cheap-model rules

    func testToolSurfaceStaysSmallFlatAndExplained() async throws {
        let reply = try await rpc(["jsonrpc": "2.0", "id": 3, "method": "tools/list"])
        let tools = try XCTUnwrap((reply?["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        XCTAssertLessThanOrEqual(tools.count, 15, "small models choose worse from longer lists")
        XCTAssertEqual(Set(tools.compactMap { $0["name"] as? String }).count, tools.count)
        for tool in tools {
            let name = tool["name"] as? String ?? "?"
            let description = tool["description"] as? String ?? ""
            XCTAssertLessThanOrEqual(description.count, 160, "\(name): description too long")
            XCTAssertTrue(description.contains("Example:"), "\(name): description needs an example call")
            let schema = try XCTUnwrap(tool["inputSchema"] as? [String: Any])
            let properties = schema["properties"] as? [String: [String: Any]] ?? [:]
            for (param, spec) in properties {
                XCTAssertTrue(["string", "number", "boolean"].contains(spec["type"] as? String ?? ""),
                              "\(name).\(param) must be flat")
                XCTAssertFalse((spec["description"] as? String ?? "").isEmpty, "\(name).\(param) needs a description")
            }
            XCTAssertLessThanOrEqual((schema["required"] as? [String] ?? []).count, 1, "\(name): at most one required param")
        }
    }

    // MARK: - Forgiving arguments

    func testArgumentsAcceptTheWrongButObviousType() throws {
        let args = MCPArgs(["volume": "50", "shuffle": "on", "repeat": 0, "speed": "1.5", "action": "Next"])
        XCTAssertEqual(try args.int("volume"), 50)
        XCTAssertEqual(try args.bool("shuffle"), true)
        XCTAssertEqual(try args.bool("repeat"), false)
        XCTAssertEqual(try args.double("speed"), 1.5)
        XCTAssertEqual(try args.choice("action", ["play", "next"]), "next")
        XCTAssertEqual(try MCPArgs(["action": "skip"]).choice("action", ["next"], synonyms: ["skip": "next"]), "next")
        XCTAssertNil(try args.int("missing"))
    }

    func testABadValueNamesTheChoices() {
        XCTAssertThrowsError(try MCPArgs(["action": "dance"]).choice("action", ["play", "pause"])) { error in
            XCTAssertTrue((error as? MCPToolError)?.message.contains("play, pause") == true)
        }
        XCTAssertThrowsError(try MCPArgs(["volume": "loud"]).int("volume"))
        // Values that do not fit an Int, or are not finite, are errors, never traps.
        XCTAssertThrowsError(try MCPArgs(["limit": "1e100"]).int("limit"))
        XCTAssertThrowsError(try MCPArgs(["limit": "nan"]).int("limit"))
        XCTAssertThrowsError(try MCPArgs(["position": "inf"]).double("position"))
    }

    func testPositionsAndDecades() throws {
        XCTAssertEqual(try MCPTools.parsePosition("90").seconds, 90)
        XCTAssertEqual(try MCPTools.parsePosition("1:30").seconds, 90)
        XCTAssertEqual(try MCPTools.parsePosition("1:01:00").seconds, 3660)
        XCTAssertEqual(try MCPTools.parsePosition("+30").relative, true)
        XCTAssertEqual(try MCPTools.parsePosition("-10").seconds, -10)
        XCTAssertThrowsError(try MCPTools.parsePosition("soon"))
        XCTAssertThrowsError(try MCPTools.parsePosition("nan"))
        XCTAssertThrowsError(try MCPTools.parsePosition("+inf"))
        XCTAssertEqual(try MCPTools.decadeStart("70s"), 1970)
        XCTAssertEqual(try MCPTools.decadeStart("1994"), 1990)
        XCTAssertEqual(try MCPTools.decadeStart("00s"), 2000)
        // The decade's end (start + 9) must fit an Int, or the radio resolver traps.
        XCTAssertThrowsError(try MCPTools.decadeStart("9223372036854775807"))
    }

    // MARK: - Matching and refs

    func testMatchingForgivesTyposCaseAndArticles() {
        let names = ["Aphex Twin", "Autechre", "The Beatles", "Boards of Canada"]
        XCTAssertEqual(MCPMatch.best("aphex twn", in: names), 0)
        XCTAssertEqual(MCPMatch.best("beatles", in: names), 2)
        XCTAssertEqual(MCPMatch.best("boards", in: names), 3)
        XCTAssertEqual(MCPMatch.best("Björk", in: ["Bjork"]), 0)
        XCTAssertNil(MCPMatch.best("Radiohead", in: names))
        XCTAssertEqual(MCPMatch.suggestions("autecre", in: names).first, "Autechre")
        // A one-letter artist is not a 0.9 match for a longer query it only starts.
        XCTAssertEqual(MCPMatch.best("aphex twn", in: ["A", "Aphex Twin"]), 1)
    }

    func testPagesNumberRowsGloballyAndPointAtTheNextPage() throws {
        let rows = (1...25).map { (label: "row \($0)", target: MCPRefTarget.info) }
        let page = try MCPRefs.list(rows, args: MCPArgs(["offset": 10, "limit": 5]), empty: "")
        XCTAssertTrue(page.hasPrefix("#11 row 11"))
        XCTAssertTrue(page.hasSuffix("… 10 more of 25 (offset=15, or limit up to 50)"))
        XCTAssertEqual(try MCPRefs.target(25).label, "row 25")
        XCTAssertThrowsError(try MCPRefs.target(26))
        XCTAssertThrowsError(try MCPRefs.target(Int.min))  // `ref - 1` would trap
    }

    func testSeveralRefsAtOnce() throws {
        _ = try MCPRefs.list((1...8).map { (label: "row \($0)", target: MCPRefTarget.info) }, args: MCPArgs([:]), empty: "")
        XCTAssertEqual(try MCPRefs.targets("2-4").map(\.label), ["row 2", "row 3", "row 4"])
        XCTAssertEqual(try MCPRefs.targets("#1, 7").map(\.label), ["row 1", "row 7"])
        XCTAssertEqual(try MCPRefs.targets("all").count, 8)
        XCTAssertEqual(try MCPRefs.targets("5").map(\.label), ["row 5"])
        XCTAssertThrowsError(try MCPRefs.targets("6-9"))
        XCTAssertThrowsError(try MCPRefs.targets("4-2"))
        XCTAssertThrowsError(try MCPRefs.targets("first"))
        XCTAssertThrowsError(try MCPRefs.targets("#"))  // names no row
        XCTAssertThrowsError(try MCPRefs.targets("-9223372036854775808"))
    }

    // MARK: - Links and timers

    func testALinkOrPathIsNotAName() {
        XCTAssertEqual(MCPTools.link("https://stream.example/live.mp3")?.host, "stream.example")
        XCTAssertEqual(MCPTools.link("~/Music/a.flac")?.path, NSHomeDirectory() + "/Music/a.flac")
        XCTAssertTrue(MCPTools.link("/tmp/a.mkv")?.isFileURL == true)
        XCTAssertNil(MCPTools.link("Aphex Twin"))
        XCTAssertNil(MCPTools.link("AC/DC"))
        XCTAssertNil(MCPTools.link("http:nohost"))
    }

    func testSleepMinutes() throws {
        XCTAssertEqual(try MCPTools.sleepMinutes("30"), 30)
        XCTAssertEqual(try MCPTools.sleepMinutes("45 min"), 45)
        XCTAssertEqual(try MCPTools.sleepMinutes("1h"), 60)
        XCTAssertEqual(try MCPTools.sleepMinutes("1.5 hours"), 90)
        XCTAssertEqual(try MCPTools.sleepMinutes("1:30"), 90)
        XCTAssertThrowsError(try MCPTools.sleepMinutes("later"))
        // Out of range must be an error: the arithmetic and the Int conversion used to trap.
        XCTAssertThrowsError(try MCPTools.sleepMinutes("999999999999999999999999h"))
        XCTAssertThrowsError(try MCPTools.sleepMinutes("9223372036854775807:00"))
    }

    // MARK: - Saving playlists

    func testAPlaylistHoldsOneSourceAndNoStreams() async {
        let local = Track(url: URL(fileURLWithPath: "/tmp/a.mp3"), title: "A")
        let plex = Track(url: URL(string: "http://plex.invalid/a")!, title: "B", plexRatingKey: "42", plexServerId: "srv1")
        let stream = Track(url: URL(string: "http://radio.invalid/live")!, title: "Live")
        for (tracks, says) in [([], "nothing"), ([local, plex], "one source"), ([stream], "Radio")] {
            do {
                _ = try await PlaylistSaver.save(tracks, name: "never written")
                XCTFail("saved \(tracks.map(\.title))")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains(says), error.localizedDescription)
            }
        }
    }

    // MARK: - The switch

    func testAServerPlaylistTakesEveryTrackOrNone() throws {
        func plex(_ key: String?, on server: String?) -> Track {
            Track(url: URL(string: "http://nas/\(key ?? "x")")!, title: "t", plexRatingKey: key, plexServerId: server)
        }
        func ids(_ tracks: [Track]) throws -> [String] {
            try PlaylistSaver.serverIds(tracks, .plex, id: \.plexRatingKey, server: \.plexServerId, connected: "home")
        }
        XCTAssertEqual(try ids([plex("1", on: "home"), plex("2", on: "home")]), ["1", "2"])
        // Another server's ids would point at other items; an unrecorded one cannot be checked.
        XCTAssertThrowsError(try ids([plex("1", on: "home"), plex("2", on: "other")]))
        XCTAssertThrowsError(try ids([plex("1", on: "home"), plex("2", on: nil)])) {
            XCTAssertTrue($0.localizedDescription.hasPrefix("1 of these 2 tracks"), $0.localizedDescription)
        }
        XCTAssertThrowsError(try ids([plex(nil, on: "home")]))
    }

    func testTheBridgeReportsAFailedAnswerInsteadOfWaiting() {
        guard case .reply = MCPStdioBridge.outcome(status: 200, body: Data("{}".utf8)) else { return XCTFail("200 with a body") }
        guard case .noReply = MCPStdioBridge.outcome(status: 202, body: nil) else { return XCTFail("202 is a notification") }
        guard case .noReply = MCPStdioBridge.outcome(status: 200, body: Data()) else { return XCTFail("empty 200") }
        guard case .failed(403) = MCPStdioBridge.outcome(status: 403, body: Data("x".utf8)) else { return XCTFail("403") }
        guard case .failed(500) = MCPStdioBridge.outcome(status: 500, body: nil) else { return XCTFail("500") }
    }

    func testASkinPickWaitsOnlyForASkinFileAndKnowsItByPathOrName() throws {
        let aimp = NSMenuItem(title: "Black Glass", action: #selector(MenuActions.selectAIMPSkin(_:)), keyEquivalent: "")
        aimp.representedObject = "Black Glass"
        let isAIMP = try XCTUnwrap(MCPSkinLoad.picked(aimp))
        XCTAssertTrue(isAIMP("/Skins/AIMP/black glass.acs5"), "a named family matches the file name, any case")
        XCTAssertFalse(isAIMP("/Skins/AIMP/Black Glass 2.acs5"))
        let plexamp = NSMenuItem(title: "wheel", action: #selector(MenuActions.selectPlexampSkin(_:)), keyEquivalent: "")
        plexamp.representedObject = "wheel"
        let isPlexamp = try XCTUnwrap(MCPSkinLoad.picked(plexamp), "a Plexamp pick waits for its off-main load")
        XCTAssertTrue(isPlexamp("/PlexampSkins/wheel.json"))
        XCTAssertFalse(isPlexamp("/PlexampSkins/wheel-2.json"))
        let dotted = NSMenuItem(title: "corona.wmz", action: #selector(MenuActions.selectWMPSkin(_:)), keyEquivalent: "")
        dotted.representedObject = "corona.wmz"
        let isDotted = try XCTUnwrap(MCPSkinLoad.picked(dotted))
        XCTAssertTrue(isDotted("/Skins/corona.wmz.wmz"), "a file named by its stem is the file that carries the dot")
        XCTAssertFalse(isDotted("/Skins/corona.wmz"), "the first file's own name is not the second file's stem")
        let face = NSMenuItem(title: "BiPolar 1.0", action: #selector(MenuActions.selectAudionFace(_:)), keyEquivalent: "")
        face.representedObject = "BiPolar 1.0"
        XCTAssertTrue(try XCTUnwrap(MCPSkinLoad.picked(face))("/Faces/BiPolar 1.0"), "a face folder's dot is not an extension")

        let wal = NSMenuItem(title: "Bach", action: #selector(MenuActions.selectWinampModernSkin(_:)), keyEquivalent: "")
        wal.representedObject = URL(fileURLWithPath: "/Skins/Bach.wal")
        let isWal = try XCTUnwrap(MCPSkinLoad.picked(wal))
        XCTAssertTrue(isWal("/Skins/Bach.wal"))
        XCTAssertFalse(isWal("/Other/Bach.wal"), "a .wal is known by its archive path")

        let classic = NSMenuItem(title: "aquamp", action: #selector(MenuActions.selectClassicSkin(_:)), keyEquivalent: "")
        classic.representedObject = URL(fileURLWithPath: "/Skins/aquamp.wsz")
        XCTAssertNil(MCPSkinLoad.picked(classic), "a Classic skin has loaded when the click returns")
    }

    func testAllSetsEveryRowOfTheGroupOnceAndLeavesTheRestAlone() async throws {
        _ = NSApplication.shared  // fire sends through NSApp, which exists once the application does
        final class Windows: NSObject {
            var shown: [String: Bool] = ["Playlist": true, "EQ": true, "Stuck": true, "Shadows": true]
            @objc func flip(_ sender: NSMenuItem) { if sender.title != "Stuck" { shown[sender.title]?.toggle() } }
        }
        let windows = Windows()
        let menu: @MainActor () -> NSMenu = {
            let menu = NSMenu()
            for title in ["Playlist", "EQ", "Stuck", "Shadows"] {
                let item = NSMenuItem(title: title, action: #selector(Windows.flip(_:)), keyEquivalent: "")
                item.target = windows
                item.state = windows.shown[title]! ? .on : .off
                item.tag = title == "Shadows" ? 0 : WindowToggleItem.tag
                menu.addItem(item)
            }
            return menu
        }
        let reply = try await MCPMenu.setAll({ WindowToggleItem.isWindowToggle($0.item) }, to: false,
                                             menu: menu, settle: { _ in "" })
        XCTAssertEqual(reply, "Done: hid Playlist, EQ. Not changed: Stuck.",
                       "a row that never changes is fired once, and the reply does not claim it")
        XCTAssertEqual(windows.shown, ["Playlist": false, "EQ": false, "Stuck": true, "Shadows": true])
        let again = try await MCPMenu.setAll({ WindowToggleItem.isWindowToggle($0.item) && $0.item.title != "Stuck" },
                                             to: false, menu: menu, settle: { _ in "" })
        XCTAssertEqual(again, "Nothing to change.")

        // A window a skin draws is greyed out while open: the reply names it rather than claiming success.
        let greyed: @MainActor () -> NSMenu = {
            let menu = NSMenu()
            let item = NSMenuItem(title: "Surface", action: #selector(Windows.flip(_:)), keyEquivalent: "")
            item.target = windows
            item.tag = WindowToggleItem.tag
            item.state = .on
            item.isEnabled = false
            menu.addItem(item)
            return menu
        }
        let stuckReply = try await MCPMenu.setAll({ WindowToggleItem.isWindowToggle($0.item) }, to: false,
                                                  menu: greyed, settle: { _ in "" })
        XCTAssertEqual(stuckReply, "Nothing changed. Not changed: Surface.")
    }

    /// A skin that draws the equalizer in place greys its row while it shows. A request naming it is answered
    /// from that row, never by firing Equalizer Studio, which still answers to its own name.
    func testAGreyedWindowRowIsAnsweredAndNeverStandsForAnother() async throws {
        _ = NSApplication.shared
        final class Windows: NSObject {
            var fired: [String] = []
            var equalizerShows = false
            var greyed = false
            @objc func fire(_ sender: NSMenuItem) {
                fired.append(sender.title)
                if sender.title == "Equalizer" { equalizerShows = true }
            }
        }
        let windows = Windows()
        let menu: @MainActor () -> NSMenu = {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for title in ["Equalizer", "Equalizer Studio"] {
                let item = NSMenuItem(title: title, action: #selector(Windows.fire(_:)), keyEquivalent: "")
                item.target = windows
                menu.addItem(item)
            }
            menu.items[0].state = windows.equalizerShows ? .on : .off
            menu.items[0].isEnabled = !windows.equalizerShows && !windows.greyed
            return menu
        }
        let window = MCPMenu.tool(menu: .init(tool: "window", settle: { _ in "" }, menu: menu),
                                  description: "", noun: "window", toggle: "show")
        let opened = try await window.run(MCPArgs(["name": "equalizer", "show": true]))
        XCTAssertEqual(opened, "Done: Equalizer ✓", "greyed as it opened, and still read back")
        for name in ["equalizer", "eq"] {
            let again = try await window.run(MCPArgs(["name": name, "show": true]))
            XCTAssertEqual(again, "Equalizer is already on.", name)
        }
        for args: [String: Any] in [["name": "equalizer", "show": false], ["name": "equalizer"]] {
            do {
                let reply = try await window.run(MCPArgs(args))
                XCTFail("a greyed row cannot be changed: \(reply)")
            } catch let error as MCPToolError {
                XCTAssertTrue("\(error)".contains("greyed out"), "\(error)")
            }
        }
        XCTAssertEqual(windows.fired, ["Equalizer"])
        // Off and greyed: the already-off answer comes first, as it does on an enabled row.
        windows.equalizerShows = false
        windows.greyed = true
        let alreadyOff = try await window.run(MCPArgs(["name": "equalizer", "show": false]))
        XCTAssertEqual(alreadyOff, "Equalizer is already off.")
        XCTAssertEqual(windows.fired, ["Equalizer"])
        _ = try await window.run(MCPArgs(["name": "equalizer studio", "show": true]))
        XCTAssertEqual(windows.fired, ["Equalizer", "Equalizer Studio"])
    }

    func testMenuRowsSkipDialogsAndFilterByTextOrTick() {
        let menu = NSMenu()
        let skins = NSMenuItem(title: "Skins", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for (title, on) in [("Base Skin", true), ("Bento", false), ("Load Skin…", false), ("Get More...", false)] {
            let item = NSMenuItem(title: title, action: #selector(NSText.selectAll(_:)), keyEquivalent: "")
            item.state = on ? .on : .off
            submenu.addItem(item)
        }
        let face = NSMenuItem(title: "drop...", action: #selector(MenuActions.selectAudionFace(_:)), keyEquivalent: "")
        face.representedObject = "drop..."
        submenu.addItem(face)
        skins.submenu = submenu
        menu.addItem(skins)
        let all = MCPMenu.entries(menu)
        XCTAssertEqual(all.map(\.path), ["Skins › Base Skin", "Skins › Bento", "Skins › drop..."],
                       "a dialog opener is never a row; a skin named with an ellipsis is")
        XCTAssertEqual(MCPMenu.filtered(all, by: "current").map(\.path), ["Skins › Base Skin"])
        XCTAssertEqual(MCPMenu.filtered(all, by: "✓").map(\.path), ["Skins › Base Skin"])
        XCTAssertEqual(MCPMenu.filtered(all, by: "bento").map(\.path), ["Skins › Bento"])
        XCTAssertEqual(MCPMenu.filtered(all, by: nil).count, 3)
    }

    func testOnInADebugBuildUntilSwitchedOff() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: MCPServer.enabledKey)
        defer { defaults.set(saved, forKey: MCPServer.enabledKey) }
        defaults.removeObject(forKey: MCPServer.enabledKey)
        XCTAssertTrue(MCPServer.isEnabledPreference, "tests run a debug build")
        MCPServer.isEnabledPreference = false
        XCTAssertFalse(MCPServer.isEnabledPreference)
    }

    func testTheMenuItemTicksWhileTheServerRuns() {
        let item = ContextMenuBuilder.mcpServerItem()
        XCTAssertEqual(item.title, "MCP Server")
        XCTAssertEqual(item.state, MCPServer.shared.isRunning ? .on : .off)
        XCTAssertEqual(item.action, #selector(MenuActions.toggleMCPServer))
    }

    // MARK: - Transport security

    func testOnlyLoopbackOriginsMayCall() {
        XCTAssertTrue(MCPServer.isLoopbackOrigin("http://localhost:3000"))
        XCTAssertTrue(MCPServer.isLoopbackOrigin("http://127.0.0.1"))
        XCTAssertFalse(MCPServer.isLoopbackOrigin("https://evil.example"))
        XCTAssertFalse(MCPServer.isLoopbackOrigin("http://localhost.evil.example"))
        XCTAssertFalse(MCPServer.isLoopbackOrigin("null"))
    }
}
