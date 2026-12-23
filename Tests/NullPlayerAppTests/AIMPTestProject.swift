import AppKit
import Compression
import Foundation
import XCTest
@testable import NullPlayer

/// AIMP project files (`ACSJ`, `.acs4proj`) the AIMP tests build their skins from, the byte helpers
/// and pictures they are written with, and the documents they parse: one fixture, rather than a copy
/// per test class.
enum AIMPTestProject {
    /// `value` as four little-endian bytes (a value past `UInt32` cut to its low bits).
    static func u32(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(truncatingIfNeeded: value).littleEndian) { Data($0) } }

    /// `text` as AIMP writes a name: a `u16` count of UTF-16 units, then the units, little-endian.
    static func utf16LE(_ text: String) -> Data {
        Data([UInt8(text.utf16.count & 0xFF), UInt8(text.utf16.count >> 8)]) + (text.data(using: .utf16LittleEndian) ?? Data())
    }

    /// A project file of `entries`: the header (13 bytes), the metadata block (u32 length: name
    /// "Test", author, about, no preview), the entry count (`count` when given) and the entries.
    static func data(_ entries: [(String, Data)], count: Int? = nil) -> Data {
        let meta = utf16LE("Test") + utf16LE("") + utf16LE("") + [0]
        var data = Data("ACSJ".utf8) + Data(count: 9) + u32(meta.count) + meta + u32(count ?? entries.count)
        for (name, bytes) in entries { data += utf16LE(name) + u32(bytes.count) + bytes }
        return data
    }

    /// A project file of text `entries`.
    static func data(_ entries: [(String, String)]) -> Data { data(entries.map { ($0, Data($1.utf8)) }) }

    /// A solid `width`×`height` `ACLIMG32` picture: its 16-byte header, a raw `bits` chunk, and, given
    /// `frames`, a `layt` chunk with that many frames stacked. Given `lit` (frame, x, y within the
    /// frame), only the pixels it picks are opaque white; the rest are clear.
    static func picture(_ width: Int, _ height: Int, frames: Int? = nil, lit: ((Int, Int, Int) -> Bool)? = nil) -> Data {
        var pixels = Data(repeating: 0xFF, count: width * height * 4)
        if let lit {
            let frameHeight = max(1, height / max(1, frames ?? 1))
            for y in 0..<height { for x in 0..<width where !lit(y / frameHeight, x, y % frameHeight) {
                pixels.replaceSubrange(pixels.startIndex + (y * width + x) * 4 ..< pixels.startIndex + (y * width + x + 1) * 4,
                                       with: Data(count: 4))
            } }
        }
        return aclImage(width: width, height: height, pixels: pixels, frames: frames)
    }

    /// An `ACLIMG32` picture of `width`×`height` over `pixels` (BGRA): its 16-byte header, a raw `bits`
    /// chunk, and, given `frames`, a `layt` chunk stacking that many frames.
    static func aclImage(width: Int, height: Int, pixels: Data, frames: Int? = nil) -> Data {
        var data = Data("ACLIMG32".utf8) + Data(count: 8)
        data += Data("bits".utf8) + u32(12 + pixels.count) + u32(0) + u32(width) + u32(height) + pixels
        if let frames { data += Data("layt".utf8) + u32(5) + Data([1]) + u32(frames) }
        return data
    }

    /// The BGRA-to-RGBA colour of the picture's pixel at `x`, `y` (in its own pixels, scaled from the
    /// image's), as bytes; nil where the colour has no sRGB form.
    static func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8]? {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let color = rep.colorAt(x: x * rep.pixelsWide / image.width, y: y * rep.pixelsHigh / image.height)?
            .usingColorSpace(.sRGB) else { return nil }
        return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map { UInt8(($0 * 255).rounded()) }
    }

    /// A `BITMAPINFOHEADER` bitmap of `width`×`height` at `bits` a pixel; `rows` bottom row first, each
    /// padded to four bytes by the caller. `palette` colours (three bytes each) come before the pixels.
    static func bitmap(width: Int, height: Int, bits: Int, rows: [[UInt8]], palette: [[UInt8]] = []) -> Data {
        let colours: [UInt8] = palette.flatMap { $0 + [0] }
        let pixels: [UInt8] = rows.flatMap { $0 }
        let offset = 54 + colours.count
        var data = Data("BM".utf8) + u32(offset + pixels.count) + u32(0) + u32(offset)
        data += u32(40) + u32(width) + u32(height)
        data += Data([1, 0, UInt8(bits), 0]) + u32(0) + u32(pixels.count) + u32(0) + u32(0) + u32(palette.count) + u32(0)
        return data + colours + pixels
    }

    /// An `.acs4` body: a u32 count, `{ name, u32 offset, u32 size }` for each entry sorted by name, then the blob.
    static func toc(_ entries: [String: Data]) -> Data {
        var table = u32(entries.count), blob = Data()
        for (name, bytes) in entries.sorted(by: { $0.key < $1.key }) {
            table += utf16LE(name) + u32(blob.count) + u32(bytes.count)
            blob += bytes
        }
        return table + blob
    }

    /// A zlib stream: a 2-byte header and raw DEFLATE (the checksum is never read).
    static func zlib(_ data: Data) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: data.count + 1_024)
        let count = data.withUnsafeBytes { source in
            compression_encode_buffer(&out, out.count, source.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
        }
        return [0x78, 0x9C] + out.prefix(count)
    }

    /// A project file (`ACSJ`): an empty main form, and a playlist window of the skin's own;
    /// `docked` puts the playlist in a dock site on the main form instead.
    static func skinWithOwnPlaylist(docked: Bool = false) -> Data {
        let entries = [
            ("AIMPMainForm.xml", docked
                ? #"<layout><items><item class="LayoutDockSite" name="Site"><properties><property name="Alignment" value="laClient"/><property name="ControlName" value="PlaylistWindow"/></properties></item></items></layout>"#
                : #"<form name="AIMPMainForm"/>"#),
            ("Schema.xml", #"<schema><forms><form name="PlaylistWindow" master="AIMPMainForm"/></forms></schema>"#),
            ("PlaylistWindow.xml", #"<form name="PlaylistWindow"><control name="List" class="Playlist" link="Playlist"/></form>"#),
        ]
        return AIMPTestProject.data(entries)
    }

    /// A project file of `entries`, loaded.
    static func skin(_ entries: [(String, Data)], languages: [String] = ["en"]) throws -> AIMPSkin {
        try AIMPSkinLoader.load(data: data(entries), languages: languages)
    }

    /// One document's tree, parsed from `xml`.
    static func node(_ xml: String) throws -> AIMPNode {
        try AIMPNode.parse(Data(xml.utf8), name: "test.xml")
    }
}

extension AIMPSkinPlayerSnapshot {
    /// The player the probe draws, and the unit tests run scripts, against: a sample track, the
    /// volume at 0.7, and dark, as the skins' previews show them. `AIMP_RENDER_STATE=playing` plays it.
    static var probe: AIMPSkinPlayerSnapshot {
        var player = AIMPSkinPlayerSnapshot()
        (player.title, player.artist, player.album) = ("Sample Track Title", "Sample Artist", "Sample Album")
        player.volume = 0.7
        player.nightMode = true
        return player
    }
}

extension XCTestCase {
    /// A defaults domain of this test's own, removed when the test ends.
    func scopedDefaults() -> UserDefaults {
        let suite = "\(type(of: self))-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite) ?? .standard
    }
}
