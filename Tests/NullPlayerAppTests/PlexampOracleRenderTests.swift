import CoreGraphics
import ImageIO
import XCTest
@testable import NullPlayer

/// Headless renders of the state the oracle was captured in (`plexamp-skin-guide/reference/harness.md`
/// § The oracle), at the oracle's window sizes, into `PLEXAMP_ORACLE_RENDER_OUT` as
/// `<skin>@<WxH>.png`, for `oracle_compare.py` beside the Plexamp captures. Only the skins named in
/// `PLEXAMP_ORACLE_SKINS` (comma-separated), or every corpus skin.
final class PlexampOracleRenderTests: XCTestCase {
    func testRenderTheOracleState() throws {
        guard let outPath = ProcessInfo.processInfo.environment["PLEXAMP_ORACLE_RENDER_OUT"] else {
            throw XCTSkip("PLEXAMP_ORACLE_RENDER_OUT not set")
        }
        let out = URL(fileURLWithPath: outPath)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try PlexampFixture.ensureIcons()
        let wanted = ProcessInfo.processInfo.environment["PLEXAMP_ORACLE_SKINS"].map { Set($0.split(separator: ",").map(String.init)) }
        let sizes = (ProcessInfo.processInfo.environment["PLEXAMP_ORACLE_SIZES"] ?? "960x640 1280x800 640x900")
            .split(separator: " ").compactMap { s -> CGSize? in
                let p = s.split(separator: "x").compactMap { Double($0) }
                return p.count == 2 ? CGSize(width: p[0], height: p[1]) : nil
            }
        let shaders = PlexampShaderRuntime()
        var count = 0
        // PLEXAMP_ORACLE_CORPUS: another folder of skins (the probe skins), as oracle_capture.sh takes it.
        let urls = try ProcessInfo.processInfo.environment["PLEXAMP_ORACLE_CORPUS"].map { folder in
            try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)
                .filter { ["json", "plexampskin"].contains($0.pathExtension.lowercased()) }
        } ?? PlexampCorpus.skinURLs()
        for url in urls {
            let name = url.deletingPathExtension().lastPathComponent
            if let wanted, !wanted.contains(name) { continue }
            let skin = try PlexampSkin(url: url)
            let stage = PlexampSkinStage(skin: skin, shaders: shaders)
            PlexampOracleFixture.apply(to: stage)
            // The oracle's timeline (oracle_capture.sh): the skin goes on, 3 s pass, then each size is set and
            // captured 2 s later, at 5, 7 and 9 s. The wall clock runs through it, `changed` from 0 when the skin
            // went on (skins.md § Inputs), so what eases or fades on it is caught where Plexamp's capture was.
            let m = stage.machine, step = 1.0 / 12, base = m.inputs["realTime"].number
            var t = 0.0
            for (i, size) in sizes.enumerated() {
                // As the host grants Side by side, window by window.
                m.inputs["beside"] = .bool(true)
                while t < 5 + 2 * Double(i) - 1e-9 {
                    t += step
                    m.inputs["realTime"] = .float(base + t)
                    m.inputs["realDt"] = .float(step)
                    m.inputs["changed"] = .float(t)
                    _ = stage.frame(window: size, pixelRatio: 2)
                }
                let image = try XCTUnwrap(stage.frame(window: size, pixelRatio: 2))
                try PlexampFixture.writePNG(image, to: out.appendingPathComponent("\(name)@\(Int(size.width))x\(Int(size.height)).png"))
            }
            count += 1
        }
        print("PLEXAMP_ORACLE_RENDER skins=\(count) out=\(out.path)")
    }
}

/// The oracle's capture state: The Cult's *Love* (1985) from the user's Plex library, "Nirvana" paused at
/// 1:30, volume 100, the queue beside the player, Plexamp's dark theme, desktop zoom 0.8. The cover is
/// Plexamp's own, cropped from a capture (`cover-oracle.png`, 513 px): `cover.png` is where a
/// `PLEXAMP_DUMP_COVER` run writes whatever was playing, and one overwrote it with another album's.
enum PlexampOracleFixture {
    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/NullPlayer/PlexampOracle")

    /// The queue as the oracle captures show it (rows 1-11, read from `ipod-nano-4th-generation@1280x800`).
    static let queue: [(String, Double)] = [
        ("Nirvana", 327), ("Big Neon Glitter", 292), ("Love", 330), ("Brother Wolf, Sister Moon", 407), ("Rain", 237),
        ("Phoenix", 307), ("Hollow Man", 286), ("Revolution", 327), ("She Sells Sanctuary", 263), ("She Sells Sanctuary", 335),
        ("Black Angel", 332),
        // Rows 12-15 never show in a capture (11 rows at most): stand-ins, not the album's titles.
        ("Track 12", 240), ("Track 13", 240), ("Track 14", 240), ("Track 15", 240),
    ]

    static var cover: CGImage? {
        // PLEXAMP_ORACLE_COVER: another cover, to see a skin's effect on it.
        let url = ProcessInfo.processInfo.environment["PLEXAMP_ORACLE_COVER"].map { URL(fileURLWithPath: $0) }
            ?? folder.appendingPathComponent("cover-oracle.png")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func apply(to stage: PlexampSkinStage) {
        let art = cover ?? PlexampFixture.cover
        var content = PlexampSkinContent()
        content.cover = art
        content.queue = queue.map { .init(title: $0.0, artist: "The Cult", album: "Love", duration: $0.1, rating: -1,
                                          albumID: 1, artistID: 1, cover: art) }
        content.current = 0
        let position = 90.0, duration = 327.0
        content.fields = ["title": "Nirvana", "artist": "The Cult", "album": "Love", "albumYear": "Love (1985)", "year": "1985",
                          "time": "1:30", "end": "5:27", "duration": "5:27", "remaining": "-3:57",
                          "format": "FLAC 44.1 / 16", "codec": "FLAC", "bitrate": "1.1 Mbps", "sampleRate": "44.1 kHz",
                          "bitDepth": "16-bit", "channels": "Stereo", "bitDepthValue": "16", "sampleRateValue": "44.1",
                          "sampleRateUnit": "kHz", "bitrateValue": "1.1", "bitrateUnit": "Mbps", "quality": "Lossless",
                          "queuePosition": "1", "queueLength": "15", "trackNumber": "1", "discNumber": "1",
                          "app": "NullPlayer", "player": "This Mac", "source": "", "label": "Beggars Banquet"]
        stage.content = content
        stage.zoom = 0.8
        // Plexamp's window draws the traffic lights over the skin, a 28-point band a `safe` node keeps clear of.
        stage.topInset = PlexampSkinStage.desktopTopInset
        let m = stage.machine
        m.inputs["playing"] = .bool(false)
        // PLEXAMP_ORACLE_PALETTE: `art0` to `art3` and the accent as `rrggbb`, comma-separated, in place of ours (P30): what is left isn't the palette's.
        let paletteText = ProcessInfo.processInfo.environment["PLEXAMP_ORACLE_PALETTE"] ?? ""
        let palette = paletteText.split(separator: ",").compactMap { UInt32($0, radix: 16) }
        if !paletteText.isEmpty { XCTAssertEqual(palette.count, 5, "PLEXAMP_ORACLE_PALETTE is five hex colours: \(paletteText)") }
        for (name, c) in zip(["0", "1", "2", "3", "Accent"], palette) {
            for whose in ["art", "artist"] { m.inputs[whose + name] = .color(0xFF00_0000 | c) }
        }
        m.inputs["position"] = .float(position)
        m.inputs["duration"] = .float(duration)
        m.inputs["progress"] = .float(position / duration)
        m.inputs["volume"] = .float(1)
        // Nirvana's loudness along its length as Plexamp draws it: 64 heights read off Flurry's seek bar in
        // `run1/flurry@960x640.png` (`seekprint-nirvana.json`; the buckets a snowflake covered interpolated).
        if let data = try? Data(contentsOf: folder.appendingPathComponent("seekprint-nirvana.json")),
           let values = try? JSONDecoder().decode([Double].self, from: data) {
            m.inputs["seekprint"] = .array(values)
        }
        m.inputs["queuePosition"] = .int(1)
        m.inputs["queueLength"] = .int(15)
        m.inputs["queueLoadedAhead"] = .int(14)
        m.inputs["queueLoadedBehind"] = .int(0)
        m.inputs["queueVersion"] = .int(1)
        m.inputs["rating"] = .int(-1)
        m.inputs["ratingStyle"] = .int(1)
        m.inputs["stars"] = .bool(true)
        m.inputs["dark"] = .bool(true)
        m.inputs["beside"] = .bool(true)
        m.inputs["realDt"] = .float(1.0 / 60)
        m.inputs["dt"] = .float(0)
        m.inputs["changed"] = .float(120)
        m.inputs["sampleRate"] = .float(44_100)
        m.inputs["bitDepth"] = .int(16)
        m.inputs["bitrate"] = .float(1100)
        m.inputs["lossless"] = .bool(true)
        m.inputs["quality"] = .int(4)
        m.inputs["qualityColor"] = .color(PlexampSkinHost.qualityColor(4))
        m.inputs["artCurrent"] = .bool(true)
        m.inputs["artistArtCurrent"] = .bool(true)
        m.inputs["artId"] = .int(1)
        m.inputs["skipBackSecs"] = .float(PlexampSkinHost.skipBackSecs); m.inputs["skipForwardSecs"] = .float(PlexampSkinHost.skipForwardSecs)
        m.inputs["awake"] = .float(1)
        m.inputs["track"] = .record(["title": .string("Nirvana"), "artist": .string("The Cult"), "album": .string("Love"),
                                     "addedBy": .string(""), "dj": .string(""), "number": .float(1), "disc": .float(1)])
        m.queueEntry = { content.record($0) }
    }
}
