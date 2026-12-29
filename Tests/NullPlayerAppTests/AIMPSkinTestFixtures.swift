import XCTest
@testable import NullPlayer

/// The synthetic AIMP 3.0 skins the AIMP tests load: a deck built in memory and read through
/// `AIMPSkinLoader`, so a test need not ship a skin file.
enum AIMPSkinTestFixtures {
    struct Missing: Error { let name: String }

    // MARK: - A synthetic AIMP 3.0 skin

    /// A Crysis-like deck: `Main` (a client picture over a `MainDock` of `dockFrames` frames) above a
    /// `PlaylistFrame` dock site; a playlist key and an equalizer key in the client; `EqFrame.xml`
    /// docked in an `EqualizerFrame` site when `equalizerSite`, else floating; `Main` says
    /// `AllowResizeByWidth` False when `fixedWidth`; `objects` more 8x8 objects in the client, each
    /// of its `[CustomObjects]` class, if any, and `objectSettings` more lines in each one's section;
    /// `pictures` more 8x8 pictures by name, each section `pictureSettings` (CRLF lines) names;
    /// `lockedWidth`: the layout says `AllowResizeByWidth` "0" and the form sizes by its edges;
    /// `pictureSizes` the pictures of other sizes than 8x8, by name; `keyColoured` the pictures drawn
    /// all in the key colour (magenta), which draw nothing; `drawnColumns` the pictures, by name, drawn
    /// only in some columns, the rest the key colour; `myimgs` the pictures given as `.myimg` files (`ase`), by name;
    /// `documents` more layout files, by name.
    static func skin(dockFrames: Int = 2, equalizerSite: Bool = false, fixedWidth: Bool = false, lockedWidth: Bool = false,
                             objects: [(name: String, custom: String?)] = [], objectSettings: String = "",
                             pictures: [String] = [], pictureSizes: [String: (width: Int, height: Int)] = [:],
                             pictureSettings: String = "", keyColoured: Set<String> = [],
                             drawnColumns: [String: (Int) -> Bool] = [:], myimgs: [String: Data] = [:],
                             documents: [String: String] = [:]) throws -> AIMPSkin {
        let main = """
        <?xml version="1.0" ?>
        <layout\(lockedWidth ? #" AllowResizeByWidth="0""# : "")>
        <item Class="TAIMPLayoutContainerItem" Name="Main" AlignLevel="1"\(fixedWidth ? #" AllowResizeByWidth="0""# : "")>
        <item Class="TAIMPLayoutTextureItem" Name="MainClient" AlignLevel="1" MinSize="40,20"/>
        <item Class="TAIMPLayoutTextureItem" Name="MainDock" Align="bottom" MinSize="40,4"/>
        </item>
        <item Class="TAIMPLayoutDockSiteItem" Name="PlaylistFrame" Align="client"/>
        \(equalizerSite ? #"<item Class="TAIMPLayoutDockSiteItem" Name="EqualizerFrame" Align="bottom"/>"# : "")
        </layout>
        """
        // Its list in a `Container` dock site, as AIMP 3.0 frames hold it.
        let playlist = #"<?xml version="1.0" ?><layout><item Class="TAIMPLayoutContainerItem" Name="PlsBody" Align="client" MinSize="40,30"><item Class="TAIMPLayoutDockSiteItem" Name="Container" Align="client"/></item></layout>"#
        let equalizer = #"<?xml version="1.0" ?><layout><item Class="TAIMPLayoutContainerItem" Name="EQ" Align="client" MinSize="30,20" AllowResizeByWidth="0" AllowResizeByHeight="0"/></layout>"#
        let ini = """
        [FILE]\r\nSkinName=Test Deck\r\n\
        [MainDock]\r\nSkinFrames=\(dockFrames)\r\nSkinLayout=1\r\n\
        [EquaForm]\r\nExtends=14,11,14,0\r\n\
        \(lockedWidth ? "[MainFrame]\r\nSizingHitTestAreaWidth=4\r\n" : "")\
        [Parents]\r\nPlsBtn=MainClient\r\nEQBtn=MainClient\r\n\(objects.map { "\($0.name)=MainClient\r\n" }.joined())\
        [CustomObjects]\r\n\(objects.compactMap { o in o.custom.map { "\(o.name)=\($0)\r\n" } }.joined())\
        \(objects.map { "[\($0.name)]\r\nPlaceAnchors=1,1,0,0\r\nPlaceMargins=2,10,0,0\r\nPlaceWidth=8\r\nPlaceHeight=8\r\n\(objectSettings)" }.joined())\
        [PlsBtn]\r\nPlaceAnchors=1,1,0,0\r\nPlaceMargins=2,2,0,0\r\nPlaceWidth=8\r\nPlaceHeight=8\r\n\
        [EQBtn]\r\nPlaceAnchors=1,1,0,0\r\nPlaceMargins=20,2,0,0\r\nPlaceWidth=8\r\nPlaceHeight=8\r\n\
        \(pictureSettings)
        """
        var entries: [String: Data] = [
            "main.ini": Data([0xFF, 0xFE]) + Data(ini.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }),
            "MainFrame.xml": Data(main.utf8), "PlaylistFrame.xml": Data(playlist.utf8), "EqFrame.xml": Data(equalizer.utf8),
            "MainClient.bmp": bitmap(width: 40, height: 20), "MainDock.bmp": bitmap(width: 40, height: 4 * dockFrames),
            "PlsBtn.bmp": bitmap(width: 8, height: 8), "EQBtn.bmp": bitmap(width: 8, height: 8),
            "EQ.bmp": bitmap(width: 30, height: 20), "PlsBody.bmp": bitmap(width: 40, height: 30),
        ]
        func drawn(_ name: String) -> (Int) -> Bool { drawnColumns[name] ?? { _ in !keyColoured.contains(name) } }
        for name in objects.map(\.name) + pictures { entries[name + ".bmp"] = bitmap(width: 8, height: 8, drawn: drawn(name)) }
        for (name, size) in pictureSizes { entries[name + ".bmp"] = bitmap(width: size.width, height: size.height, drawn: drawn(name)) }
        for (name, text) in documents { entries[name + ".xml"] = Data(text.utf8) }
        for (name, data) in myimgs { entries[name + ".myimg"] = data }
        var file = Array("ACS3".utf8) + [1] + scrambled(Array("3SCA".utf8), at: 5)
        file += scrambled(AIMPTestProject.zlib(AIMPTestProject.toc(entries)), at: file.count)
        return try AIMPSkinLoader.load(data: Data(file))
    }

    /// An `ASEIMG32` (or `tag`) file whose blue byte at (x, y) is `blue(x, y)`, opaque where it is not 0.
    static func ase(width: Int, height: Int, frames: Int, stacked: Bool = false, margins: [Int] = [0, 0, 0, 0], columns: [Int]? = nil,
                    fill: UInt8 = 0, tag: String = "ASEIMG32", hitTest: (on: UInt8, frame: Int) = (0, 0), blue: (Int, Int) -> UInt8) -> Data {
        var header = [UInt8](repeating: 0, count: 70)
        header.replaceSubrange(0..<8, with: Array(tag.utf8))
        func put(_ value: Int, at: Int) { for i in 0..<4 { header[at + i] = UInt8((value >> (8 * i)) & 0xFF) } }
        put(frames, at: 18)
        header[22] = hitTest.on
        put(hitTest.frame, at: 23)
        header[27] = stacked ? 1 : 0
        for (i, margin) in margins.enumerated() { put(margin, at: 28 + 4 * i) }
        header[44] = fill
        for (i, value) in (columns ?? []).enumerated() { put(value, at: 45 + 4 * i) }
        put(width, at: 62)
        put(height, at: 66)
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                let b = blue(x, y)
                pixels += [b, 0, 0, b == 0 ? 0 : 255]
            }
        }
        return Data(header + pixels)
    }

    /// A 24-bit Windows bitmap, grey in its `drawn` columns and magenta (BGR 255, 0, 255) in the others.
    private static func bitmap(width: Int, height: Int, drawn: (Int) -> Bool = { _ in true }) -> Data {
        let row = (0..<width).flatMap { drawn($0) ? [0x80, 0x80, 0x80] : [0xFF, 0x00, 0xFF] as [UInt8] } + [UInt8](repeating: 0, count: (4 - width * 3 % 4) % 4)
        return AIMPTestProject.bitmap(width: width, height: height, bits: 24, rows: Array(repeating: row, count: height))
    }

    private static let key: [UInt8] = [0x45, 0x24, 0x9A, 0xD9]
    private static func scrambled(_ bytes: [UInt8], at: Int) -> [UInt8] { bytes.enumerated().map { $1 ^ key[($0 + at) % 4] } }
}
