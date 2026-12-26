import CoreGraphics
import Foundation

/// The cover's colours by place, for `skin.art` and `skin.artArea` (skins.md § *The language's functions*). The
/// cover is read once, the first time a program asks: that is on the thread that draws, and a skin that never asks
/// costs nothing.
final class PlexampCoverSampler {
    private let cover: CGImage?

    init(_ cover: CGImage?) { self.cover = cover }

    /// The cover at up to 512 pixels on its long side, as a summed-area table: entry (x, y) holds the sums of the
    /// stored (sRGB) channels of every pixel above and left of it, so a rectangle's mean is four reads.
    private struct Table {
        let width: Int, height: Int
        let sums: [SIMD4<UInt32>]

        init?(_ image: CGImage) {
            let shrink = min(1, 512 / Double(max(image.width, image.height)))
            width = max(1, Int((Double(image.width) * shrink).rounded())); height = max(1, Int((Double(image.height) * shrink).rounded()))
            guard let c = CGContext.premultipliedSRGB(width: width, height: height), let data = c.data else { return nil }
            c.interpolationQuality = .high
            c.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let bytes = data.assumingMemoryBound(to: UInt8.self), row = width + 1
            var sums = [SIMD4<UInt32>](repeating: .zero, count: row * (height + 1))
            for y in 0..<height {
                var line = SIMD4<UInt32>.zero
                for x in 0..<width {
                    let p = bytes + y * c.bytesPerRow + x * 4
                    line &+= SIMD4(UInt32(p[0]), UInt32(p[1]), UInt32(p[2]), 0)
                    sums[(y + 1) * row + x + 1] = sums[y * row + x + 1] &+ line
                }
            }
            self.sums = sums
        }

        /// The sums up to a point between pixels: a pixel partly above and left of it counts by the share that is.
        private func sum(_ x: Double, _ y: Double) -> SIMD4<Double> {
            let i = min(Int(x), width - 1), j = min(Int(y), height - 1), fx = x - Double(i), fy = y - Double(j), row = width + 1
            func at(_ i: Int, _ j: Int) -> SIMD4<Double> { SIMD4<Double>(sums[j * row + i]) }
            return (at(i, j) * (1 - fx) + at(i + 1, j) * fx) * (1 - fy) + (at(i, j + 1) * (1 - fx) + at(i + 1, j + 1) * fx) * fy
        }

        /// One side of a rectangle, centred on `centre` and `size` long (shares of the cover), in pixels: clipped to
        /// the cover, its nearest edge when wholly outside, and never thinner than a pixel round its middle.
        private static func span(_ centre: Double, _ size: Double, _ pixels: Int) -> (lo: Double, hi: Double) {
            let n = Double(pixels), half = abs(size) / 2
            let lo = ((centre - half) * n).clamped(0, n), hi = ((centre + half) * n).clamped(0, n)
            guard hi - lo < 1 else { return (lo, hi) }
            let from = ((lo + hi) / 2 - 0.5).clamped(0, n - 1)
            return (from, from + 1)
        }

        func mean(_ u: Double, _ v: Double, _ w: Double, _ h: Double) -> UInt32 {
            let x = Self.span(u, w, width), y = Self.span(v, h, height)
            let total = sum(x.hi, y.hi) - sum(x.lo, y.hi) - sum(x.hi, y.lo) + sum(x.lo, y.lo)
            var c = total / ((x.hi - x.lo) * (y.hi - y.lo) * 255)
            c.w = 1
            return PlexampColor.pack(c)
        }
    }

    private lazy var table = cover.flatMap(Table.init)

    private static let cells = 64
    /// The cover's colours averaged over a 64 by 64 grid.
    private lazy var grid: [UInt32] = {
        guard let table else { return [] }
        let n = Self.cells, side = 1 / Double(n)
        return (0..<n * n).map { table.mean((Double($0 % n) + 0.5) * side, (Double($0 / n) + 0.5) * side, side, side) }
    }()

    /// The cover's colour at a point (0 to 1 across and down), its nearest edge outside; black without a cover.
    func color(_ u: Double, _ v: Double) -> UInt32 {
        guard !grid.isEmpty else { return 0xFF00_0000 }
        func cell(_ x: Double) -> Int { min(max(PlexampValue.whole(floor(x * Double(Self.cells))), 0), Self.cells - 1) }
        return grid[cell(v) * Self.cells + cell(u)]
    }

    /// The cover's mean colour over the rectangle `w` by `h` centred on a point, each a share of the cover.
    func area(_ u: Double, _ v: Double, _ w: Double, _ h: Double) -> UInt32 {
        guard let table else { return 0xFF00_0000 }
        return table.mean(PlexampValue.clean(u), PlexampValue.clean(v), PlexampValue.clean(w), PlexampValue.clean(h))
    }
}
