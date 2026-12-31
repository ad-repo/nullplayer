import XCTest
@testable import NullPlayer

/// P13, P15, P22: a skin's settings kept per skin, `seekprint` from the waveform, `{albumYear}`.
final class PlexampSkinSettingsTests: XCTestCase {
    private let json: [[String: Any]] = [
        ["key": "finish", "type": "enum", "label": "Finish", "default": 0,
         "options": [["value": 0, "label": "Blue"], ["value": 1, "label": "Green"]]],
        ["key": "glow", "type": "bool", "label": "Glow", "default": true],
        ["key": "size", "type": "double", "label": "Size", "default": 1, "min": 0, "max": 2, "step": 0.5,
         "dependsOn": ["key": "glow", "op": "eq", "value": true, "unmet": "hide"]],
    ]

    func testSettingsParseAndAChoiceIsKeptPerSkin() throws {
        let settings = PlexampSkinSetting.parse(json)
        XCTAssertEqual(settings.map(\.key), ["finish", "glow", "size"])
        XCTAssertEqual(settings[0].options.map(\.label), ["Blue", "Green"])
        XCTAssertEqual(settings[1].initial, 1, "a bool's default is 1 or 0")
        XCTAssertEqual(settings[2].steps, [0, 0.5, 1, 1.5, 2])
        XCTAssertTrue(settings[2].isMet(["glow": 1]))
        XCTAssertFalse(settings[2].isMet(["glow": 0]))
        XCTAssertEqual(settings[2].dependsOn?.hides, true)

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PlexampSkinSettingsTests"))
        defaults.removePersistentDomain(forName: "PlexampSkinSettingsTests")
        let store = PlexampSkinSettingsStore(defaults: defaults)
        store.set(["finish": 1], skin: "Nano")
        func skin(_ name: String) throws -> PlexampSkin {
            try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/\(name).json"), name: name, json: [
                "format": 0, "name": name, "settings": json, "root": ["type": "box"]], root: nil))
        }
        let nano = try skin("Nano"), other = try skin("Wheel")
        store.apply(to: nano)
        XCTAssertEqual(nano.machine["finish"], .float(1), "the kept choice comes back")
        XCTAssertEqual(nano.machine["glow"], .float(1), "an unchosen one keeps the skin's default")
        store.apply(to: other)
        XCTAssertEqual(other.machine["finish"], .float(0), "another skin's choices are its own")
        store.reset(nano.settings, skin: "Nano")
        XCTAssertTrue(store.values(for: "Nano").isEmpty)
    }

    /// skins.md § *Actions*: "whatever a button flips, sets or cycles is still that way after closing the player,
    /// restarting the app or wearing another skin and coming back".
    @MainActor
    func testWhatAKeyChangesIsKeptThroughARestart() throws {
        let suite = "PlexampSkinSettingsTests.keys"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PlexampSkinSettingsStore(defaults: defaults)
        /// The skin as the player wears it after a launch.
        func worn() throws -> PlexampSkinMainView {
            let keys = ["flip:open", "cycle:view=3", "set:finish=1", "flip:panel", "flip:absent", "set:fixed=9"].map {
                ["type": "button", "action": $0, "label": $0, "style": ["width": 20, "height": 20]] as [String: Any]
            }
            let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/keys.json"), name: "Keys", json: [
                "format": 0, "name": "Keys", "settings": json,
                // `panel` is a key's that the program closes again, as Doodle's rating stars.
                "program": """
                state bool open = true; state int view = 1; state float untouched = 4.0; const float fixed = 5.0;
                state float panel, frames;
                void main() { frames = panel > 0.5 ? frames + 1.0 : 0.0; if (frames > 2.0) panel = 0.0; }
                """,
                "root": ["type": "box", "style": ["flex": 1], "children": keys]], root: nil))
            store.apply(to: skin)
            let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
            view.onKept = { skin, values, _ in store.set(values, skin: skin) }
            view.skin = skin
            view.drawFrame(waiting: true)
            return view
        }
        func values(_ view: PlexampSkinMainView) -> [String: Double] {
            var all: [String: Double] = [:]
            view.change { stage in for k in ["open", "view", "finish", "untouched", "panel", "fixed"] { all[k] = stage.machine[k].number } }
            return all
        }
        let first = try worn()
        XCTAssertEqual(values(first), ["open": 1, "view": 1, "finish": 0, "untouched": 4, "panel": 0, "fixed": 5], "the skin's own to begin with")
        let keys = try XCTUnwrap(first.accessibilityChildren() as? [NSAccessibilityElement])
        XCTAssertEqual(keys.count, 6)
        keys.forEach { XCTAssertTrue($0.accessibilityPerformPress()) }
        XCTAssertEqual(store.values(for: "Keys")["panel"], 1)
        // Pressed while a frame is being drawn, a key's change waits for it; `present` settles before it reads the store.
        first.drawFrame()
        XCTAssertTrue(keys[1].accessibilityPerformPress())
        first.settle()
        XCTAssertEqual(store.values(for: "Keys")["view"], 0)
        XCTAssertTrue(keys[1].accessibilityPerformPress())
        first.settle()
        for _ in 0..<4 { first.drawFrame(waiting: true) }
        let changed = ["open": 0.0, "view": 1, "finish": 1, "untouched": 4, "panel": 0, "fixed": 5]
        XCTAssertEqual(values(first), changed)
        XCTAssertEqual(values(try worn()), changed, "as the keys left them")
        XCTAssertEqual(store.values(for: "Keys"), ["open": 0, "view": 1, "finish": 1, "panel": 0], "none the skin hasn't, nor a const")

        store.reset(PlexampSkinSetting.parse(json), skin: "Keys")
        XCTAssertEqual(values(try worn()), ["open": 0, "view": 1, "finish": 0, "untouched": 4, "panel": 0, "fixed": 5], "Reset to Defaults is the settings' alone")
    }

    /// Pressed while a frame is being drawn, a key's change is kept too when the player goes away before the next one.
    @MainActor
    func testAKeyPressedDuringAFrameIsKeptOnQuittingAndOnASwitchOfFamily() throws {
        for (name, goAway) in [("quit", { $0.prepareForTermination() }), ("switch", { $0.prepareForUITeardown() })]
            as [(String, (PlexampSkinMainWindowController) -> Void)] {
            let controller = PlexampSkinMainWindowController()
            defer { controller.close() }
            controller.skinLoad.cancel()
            let view = try XCTUnwrap((controller.window?.contentView as? PlexampWindowContent)?.player)
            var kept: [String: Double] = [:]
            view.onKept = { _, values, _ in kept = values }
            view.skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/key.json"), name: "Key", json: [
                "format": 0, "name": "Key", "program": "state bool open = true; void main() {}",
                "root": ["type": "box", "style": ["flex": 1], "children": [
                    ["type": "button", "action": "flip:open", "label": "Open", "style": ["width": 20, "height": 20]]]]], root: nil))
            view.drawFrame(waiting: true)
            let key = try XCTUnwrap((view.accessibilityChildren() as? [NSAccessibilityElement])?.first)
            view.drawFrame()
            XCTAssertTrue(key.accessibilityPerformPress())
            XCTAssertNil(kept["open"], "\(name): waits for the frame")
            goAway(controller)
            XCTAssertEqual(kept["open"], 0, name)
        }
    }

    func testSeekprintIsTheLoudestOfEachShareOverTheTracksLoudest() {
        var samples = [UInt16](repeating: 100, count: 4096)
        samples[0] = 400
        samples[4095] = 200
        let print = PlexampSkinTrackDetails.seekprint(samples)
        XCTAssertEqual(print.count, 64)
        XCTAssertEqual(print.first, 1)
        XCTAssertEqual(print.last, 0.5)
        XCTAssertEqual(print[30], 0.25)
        XCTAssertEqual(PlexampSkinTrackDetails.seekprint([]), [Double](repeating: 0, count: 64), "flat until it loads")
    }

    func testAlbumYear() {
        XCTAssertEqual(PlexampSkinTrackDetails.albumYear(album: "OK Computer", year: 1997), "OK Computer (1997)")
        XCTAssertEqual(PlexampSkinTrackDetails.albumYear(album: "OK Computer", year: 0), "OK Computer")
        XCTAssertEqual(PlexampSkinTrackDetails.albumYear(album: "", year: 0), "")
    }
}
