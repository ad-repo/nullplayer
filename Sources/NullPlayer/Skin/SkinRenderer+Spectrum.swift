import AppKit

/// The main window's spectrum, full size and rolled up, as Winamp 5.9.2 draws it: on a background of its own, which
/// hides the artwork many skins put there for when nothing plays.
extension SkinRenderer {
    /// - Parameter levels: 0 to 1, typically 75 bands from the FFT.
    func drawSpectrumAnalyzer(levels: [Float], in context: CGContext) {
        typealias Main = SkinElements.Visualization
        let rows = Int(Main.displayArea.height)
        let heights = Self.barLevels(levels, bars: Main.barCount).map { Int($0 * Float(rows)) }
        // Row N has line N, but lines 0 and 1 are the background's: the top three rows share line 2.
        drawSpectrum(heights: heights, barWidth: Int(Main.barWidth), pitch: Int(Main.barWidth + Main.barSpacing),
                     in: Main.displayArea, dotted: true, context: context) { max($0, 2) }
    }

    /// The main window's 19 bars, five rows high.
    func drawWindowshadeSpectrum(_ levels: [Float], in context: CGContext) {
        let area = Windowshade.Main.visualization
        let heights = Self.barLevels(levels, bars: SkinElements.Visualization.barCount).map { Int(($0 * Float(area.height)).rounded()) }
        drawSpectrum(heights: heights, barWidth: 1, pitch: 2, in: area, dotted: false, context: context) { $0 * 3 + 5 }
    }

    /// Averages the bands into bars, or spreads them where there are fewer. No bands are empty bars.
    private static func barLevels(_ levels: [Float], bars: Int) -> [Float] {
        guard !levels.isEmpty else { return Array(repeating: 0, count: bars) }
        guard levels.count < bars else {
            let perBar = levels.count / bars
            return (0..<bars).map { levels[($0 * perBar)..<(($0 + 1) * perBar)].reduce(0, +) / Float(perBar) }
        }
        return (0..<bars).map {
            let source = Float($0) * Float(levels.count - 1) / Float(bars - 1)
            let lower = Int(source), upper = min(lower + 1, levels.count - 1), fraction = source - Float(lower)
            return levels[lower] * (1 - fraction) + levels[upper] * fraction
        }
    }

    /// Drawn as one picture of a pixel each: rows filled one by one let the background through between them
    /// where the UI Size puts their edges inside a device pixel.
    /// - Parameters:
    ///   - dotted: the grid of `viscolor.txt`'s second colour, on every other pixel of every other row.
    ///   - line: the `viscolor.txt` line that colours a row of the bars, rows counted from the top.
    private func drawSpectrum(heights: [Int], barWidth: Int, pitch: Int, in area: NSRect, dotted: Bool,
                              context: CGContext, line: (Int) -> Int) {
        let colors = skin.visColors.map(Self.pixel)
        guard colors.count >= SkinElements.Visualization.colorCount else { return }
        let width = Int(area.width), height = Int(area.height)
        var pixels = (0..<width * height).map { dotted && $0 / width % 2 == 1 && $0 % width % 2 == 0 ? colors[1] : colors[0] }
        for (bar, barHeight) in heights.enumerated() where barHeight > 0 {
            for y in max(0, height - barHeight)..<height {
                for x in (bar * pitch)..<min(bar * pitch + barWidth, width) { pixels[y * width + x] = colors[line(y)] }
            }
        }
        // The sheets' colour space, so a background that matches the artwork around it stays matched.
        let image = pixels.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
        guard let image else { return }
        drawImage(NSImage(cgImage: image, size: area.size), in: area, context: context)
    }

    private static func pixel(_ color: NSColor) -> SIMD4<UInt8> {
        func byte(_ component: CGFloat) -> UInt8 { UInt8((min(max(component, 0), 1) * 255).rounded()) }
        return SIMD4(byte(color.redComponent), byte(color.greenComponent), byte(color.blueComponent), 255)
    }
}
