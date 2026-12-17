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
        var data = Data("ACLIMG32".utf8) + Data(count: 8)
        data += Data("bits".utf8) + u32(12 + pixels.count)
        data += u32(0) + u32(width) + u32(height) + pixels
        if let frames { data += Data("layt".utf8) + u32(5) + Data([1]) + u32(frames) }
        return data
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
