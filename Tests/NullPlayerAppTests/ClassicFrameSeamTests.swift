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

    private func renderer(library: Bool = false) throws -> SkinRenderer {
        func sheet(_ width: Int, _ height: Int) throws -> NSImage {
            let bytes = (0..<width * height).flatMap { _ in Self.art }
            return NSImage(cgImage: try WMPSkinTestSupport.image(premultipliedRGBA: bytes, width: width, height: height),
                           size: NSSize(width: width, height: height))
        }
        let skin = Skin(main: nil, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil, posbar: nil,
                        shufrep: nil, text: nil, titlebar: nil, volume: nil, balance: nil, eqmain: nil, eqEx: nil,
                        pledit: try sheet(280, 186), gen: nil, genFont: nil,
                        libraryWindow: library ? try sheet(500, 348) : nil, nullPlayerLogo: nil,
                        playlistColors: .default, visColors: [], regions: nil, cursors: [:])
        return SkinRenderer(skin: skin)
    }

    /// Off-colour pixels on lines across the frame of `window`, `size` points large, on a display with `backing` pixels to a
    /// point. `zoom` is what the window draws its skin pixels at.
    private func seams(in window: Window, size: NSSize, zoom: CGFloat, backing: CGFloat,
                       renderer: SkinRenderer) throws -> Int {
        let width = Int(size.width * backing), height = Int(size.height * backing), scale = zoom * backing
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        window.draw(renderer, context, NSRect(x: 0, y: 0, width: size.width / zoom, height: size.height / zoom))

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

    /// The other windows draw their frame at its own size, whatever the UI Size is.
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
}
