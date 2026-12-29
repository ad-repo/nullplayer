import AppKit
import XCTest
@testable import NullPlayer

/// #1305: the pieces of a classic window's frame meet on whole device pixels. The skin here has one colour
/// everywhere, so any other colour in the frame is what is behind it showing through a seam.
final class ClassicFrameSeamTests: XCTestCase {
    private static let art: [UInt8] = [90, 85, 130, 255]

    private struct Window {
        let name: String
        /// The height of the frame's bottom, in skin pixels.
        let bottom: CGFloat
        let draw: (SkinRenderer, CGContext, NSRect) -> Void
    }

    private let windows = [
        Window(name: "Winamp Classic playlist", bottom: SkinElements.Playlist.Editor.barHeight) {
            $0.drawWinampPlaylistWindow(in: $1, bounds: $2, isActive: true, closePressed: false, scrollPosition: 0,
                                        runningTime: "", trackSeconds: nil)
        },
        Window(name: "NullPlayer playlist", bottom: SkinElements.Playlist.bottomHeight) {
            $0.drawPlaylistWindow(in: $1, bounds: $2, isActive: false, pressedButton: nil, scrollPosition: 0)
        },
        Window(name: "library", bottom: SkinElements.PlexBrowser.Layout.statusBarHeight) {
            $0.drawPlexBrowserWindow(in: $1, bounds: $2, isActive: true, pressedButton: nil, scrollPosition: 0)
        },
        Window(name: "visualizations", bottom: 7 * Skin.scaleFactor) {
            $0.drawProjectMWindow(in: $1, bounds: $2, isActive: true, pressedButton: nil, title: "")
        },
        Window(name: "spectrum", bottom: 7 * Skin.scaleFactor) {
            $0.drawSpectrumAnalyzerWindow(in: $1, bounds: $2, isActive: false, pressedButton: nil, title: "")
        }
    ]

    private func sheet(_ width: Int, _ height: Int) throws -> NSImage {
        let bytes = (0..<width * height).flatMap { _ in Self.art }
        return NSImage(cgImage: try WMPSkinTestSupport.image(premultipliedRGBA: bytes, width: width, height: height),
                       size: NSSize(width: width, height: height))
    }

    private func skin(titlebar: NSImage? = nil, eqmain: NSImage? = nil, pledit: NSImage? = nil, library: NSImage? = nil) -> Skin {
        Skin(main: nil, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil, posbar: nil,
             shufrep: nil, text: nil, titlebar: titlebar, volume: nil, balance: nil, eqmain: eqmain, eqEx: nil,
             pledit: pledit, gen: nil, genFont: nil, libraryWindow: library, nullPlayerLogo: nil,
             playlistColors: .default, visColors: [], regions: nil, cursors: [:])
    }

    private func renderer(library: Bool = false) throws -> SkinRenderer {
        SkinRenderer(skin: skin(pledit: try sheet(280, 186), library: library ? try sheet(500, 348) : nil))
    }

    /// What `draw` leaves in a picture with a window's top-left origin.
    private func context(width: Int, height: Int, scale: CGFloat, _ draw: (CGContext) -> Void) throws -> CGContext {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        draw(context)
        return context
    }

    /// Off-colour pixels on lines across the frame of `window`, `size` points large, on a display with `backing` pixels to a
    /// point. `zoom` is what the window draws its skin pixels at.
    private func seams(in window: Window, size: NSSize, zoom: CGFloat, backing: CGFloat,
                       renderer: SkinRenderer) throws -> Int {
        let width = Int(size.width * backing), height = Int(size.height * backing), scale = zoom * backing
        let context = try context(width: width, height: height, scale: scale) {
            window.draw(renderer, $0, NSRect(x: 0, y: 0, width: size.width / zoom, height: size.height / zoom))
        }

        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func isSeam(_ x: Int, _ y: Int) -> Bool {
            let pixel = (y * width + x) * 4
            return (0..<3).contains { abs(Int(bytes[pixel + $0]) - Int(Self.art[$0])) > 1 }
        }
        // Lines across the joins: along the title bar above the plate its text is on, along the middle and the
        // edge of the bottom, and down the middle and the edge of both sides.
        let rows = [0, Int(scale), height - Int(window.bottom / 2 * scale), height - 1]
        let columns = [0, Int(6 * scale), width - 1 - Int(6 * scale), width - 1]
        let count = rows.map { y in (0..<width).filter { isSeam($0, y) }.count }.reduce(0, +)
            + columns.map { x in (0..<height).filter { isSeam(x, $0) }.count }.reduce(0, +)
        return count
    }

    /// Every UI Size and two free sizes, on a normal and on a Retina display, at sizes a drag can leave.
    func testThePlaylistHasNoSeamsAtAnySizeOnAnyDisplay() throws {
        let renderer = try renderer()
        let zooms = UIScaleLevel.levels(for: .classic).map { $0.scaleFactor * Skin.scaleFactor } + [1.24, 1.3777]
        for window in windows.prefix(2) {
            for zoom in zooms {
                for backing in [1, 2] as [CGFloat] {
                    for size in [NSSize(width: 344, height: 290), NSSize(width: 701, height: 333)] {
                        let points = NSSize(width: (size.width * zoom).rounded(), height: (size.height * zoom).rounded())
                        XCTAssertEqual(try seams(in: window, size: points, zoom: zoom, backing: backing, renderer: renderer),
                                       0, "\(window.name), \(size) at \(zoom), \(backing)x")
                    }
                }
            }
        }
    }

    /// The other windows draw their frame unscaled, so their joins are on whole pixels already. This keeps the
    /// pieces themselves where they belong.
    func testTheOtherWindowsHaveNoSeamsOnAnyDisplay() throws {
        for library in [false, true] {
            let renderer = try renderer(library: library)
            for window in windows.dropFirst(2) {
                for backing in [1, 2] as [CGFloat] {
                    for size in [NSSize(width: 344, height: 290), NSSize(width: 701, height: 333)] {
                        XCTAssertEqual(try seams(in: window, size: size, zoom: 1, backing: backing, renderer: renderer),
                                       0, "\(window.name), \(size), \(backing)x")
                    }
                }
            }
        }
    }

    /// A skin without PLEDIT.BMP gets a plain frame, whose title bar and sides meet the same way.
    func testThePlainPlaylistFrameHasNoSeamUnderItsTitleBar() throws {
        let renderer = SkinRenderer(skin: skin()), title = SkinElements.Playlist.titleHeight
        for zoom in [1.25, 1.24, 1.375, 1.875] as [CGFloat] {
            for backing in [1, 2] as [CGFloat] {
                let scale = zoom * backing, width = Int(400 * scale), height = Int(200 * scale)
                let context = try context(width: width, height: height, scale: scale) {
                    renderer.drawPlaylistWindow(in: $0, bounds: NSRect(x: 0, y: 0, width: CGFloat(width) / scale, height: CGFloat(height) / scale),
                                                isActive: false, pressedButton: nil, scrollPosition: 0)
                }
                let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
                let below = Int((title * scale).rounded())
                func red(_ y: Int) -> Int { Int(bytes[(y * width + 1) * 4]) }
                XCTAssertEqual(red(below - 1), red(below - 2), accuracy: 3, "title bar at \(zoom), \(backing)x")
                XCTAssertEqual(red(below), red(below + 1), accuracy: 3, "side at \(zoom), \(backing)x")
            }
        }
    }

    /// The compact player's title bar, which nothing is painted behind, and the main window's, which
    /// covers the top of the window's own picture.
    func testATitleBarEndsOnWholePixels() throws {
        let sheet = try sheet(400, 120)
        let renderer = SkinRenderer(skin: skin(titlebar: sheet, eqmain: nil))
        let bars: [(name: String, draw: (CGContext, CGFloat) -> Void)] = [
            ("compact player", { renderer.drawExtendedTitleBar(in: $0, width: $1, isActive: true) }),
            ("main window", { renderer.drawTitleBar(in: $0, bounds: NSRect(x: 0, y: 0, width: $1, height: 116), isActive: false) })
        ]
        for bar in bars {
            for zoom in [1, 1.25, 1.24, 1.875, 2.5] as [CGFloat] {
                for backing in [1, 2] as [CGFloat] {
                    let scale = zoom * backing, width = Int(371 * scale), height = Int(20 * scale)
                    let context = try context(width: width, height: height, scale: scale) { bar.draw($0, CGFloat(width) / scale) }
                    let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
                    let alphas = Set((0..<width * height).map { bytes[$0 * 4 + 3] })
                    XCTAssertEqual(alphas, [0, 255], "\(bar.name) at \(zoom), \(backing)x")
                    let end = Int((14 * scale).rounded())
                    XCTAssertTrue((0..<width * end).allSatisfy { bytes[$0 * 4 + 3] == 255 }, "\(bar.name) at \(zoom), \(backing)x")
                }
            }
        }
    }

    /// The pieces of the compact player's title bar are the right ones: all but the rail are drawn once.
    func testTheExtendedTitleBarOnlyRepeatsItsRail() throws {
        let source = SkinElements.TitleBar.active, width = 320
        var bytes = [UInt8](repeating: 0, count: 400 * 120 * 4)
        for y in 0..<120 {
            for x in 0..<400 {
                let column = x - Int(source.minX)
                bytes.replaceSubrange((y * 400 + x) * 4..<(y * 400 + x) * 4 + 4,
                                      with: [UInt8(max(0, column) % 256), UInt8(max(0, y - Int(source.minY)) % 256), UInt8(max(0, column) / 256), 255])
            }
        }
        let image = try WMPSkinTestSupport.image(premultipliedRGBA: bytes, width: 400, height: 120)
        let renderer = SkinRenderer(skin: skin(titlebar: NSImage(cgImage: image, size: NSSize(width: 400, height: 120)), eqmain: nil))
        let context = try context(width: width, height: 14, scale: 1) { renderer.drawExtendedTitleBar(in: $0, width: CGFloat(width), isActive: true) }
        let drawn = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        // 45 more columns than the bitmap's 275: 238 intact, the rail's 230-237 repeated, then the last 37.
        let expected = Array(0..<238) + (0..<45).map { 230 + $0 % 8 } + Array(238..<275)
        for y in [0, 13] {
            let columns = (0..<width).map { Int(drawn[(y * width + $0) * 4]) + Int(drawn[(y * width + $0) * 4 + 2]) * 256 }
            XCTAssertEqual(columns, expected, "row \(y)")
            XCTAssertEqual(Int(drawn[y * width * 4 + 1]), y)
        }
    }

    /// A row repeats its tile upright and unmirrored, which a tile of one colour can't show.
    func testAFrameRowRepeatsItsTileTheRightWayUp() throws {
        let tileWidth = 4, tileHeight = 3, tiles = 3
        let bytes = (0..<tileWidth * tileHeight).flatMap { pixel -> [UInt8] in
            [UInt8(pixel % tileWidth * 60), UInt8(pixel / tileWidth * 100), 0, 255]
        }
        let tile = try WMPSkinTestSupport.image(premultipliedRGBA: bytes, width: tileWidth, height: tileHeight)
        let renderer = SkinRenderer(skin: skin())
        for scale in [1, 2] {
            let width = tileWidth * tiles * scale, height = tileHeight * scale
            let context = try context(width: width, height: height, scale: CGFloat(scale)) {
                renderer.drawFrameRow(of: tile, in: NSRect(x: 0, y: 0, width: tileWidth * tiles, height: tileHeight), context: $0)
            }
            let drawn = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            for y in 0..<height {
                let pixels = (0..<width).map { (y * width + $0) * 4 }
                XCTAssertEqual(pixels.map { Int(drawn[$0]) }, (0..<width).map { $0 / scale % tileWidth * 60 }, "row \(y) at \(scale)x")
                XCTAssertTrue(pixels.allSatisfy { Int(drawn[$0 + 1]) == y / scale * 100 }, "row \(y) at \(scale)x")
            }
        }
    }
}
