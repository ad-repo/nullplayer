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
        store.set(1, for: "finish", skin: "Nano")
        let machine = try PlexampSkinProgram.makeMachine(program: nil, library: nil,
                                                         settings: PlexampSkinProgram.settings(from: json), published: [])
        store.apply(to: machine, skin: "Nano", settings: settings)
        XCTAssertEqual(machine["finish"], .float(1), "the kept choice comes back")
        XCTAssertEqual(machine["glow"], .float(1), "an unchosen one keeps the skin's default")
        let other = try PlexampSkinProgram.makeMachine(program: nil, library: nil,
                                                       settings: PlexampSkinProgram.settings(from: json), published: [])
        store.apply(to: other, skin: "Wheel", settings: settings)
        XCTAssertEqual(other["finish"], .float(0), "another skin's choices are its own")
        store.reset(skin: "Nano")
        XCTAssertTrue(store.values(for: "Nano").isEmpty)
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
