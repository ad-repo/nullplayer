import AppKit

/// TEXT.BMP drawn on a skin's list background instead of its marquee display.
extension SkinElements.TextFont {
    /// `sheet` with the font's own background made transparent, for text on `background`, where a
    /// background of another colour would show as a box behind every label. Nil when there is nothing
    /// to remove, so the sheet is drawn as authored: the font's background looks like `background`, is
    /// already transparent, or isn't one flat colour, and so can't be told from the lettering.
    ///
    /// The lettering is `tint`, or the font's own colours, unless that can't be read on `background`
    /// without the box: then it is the first of `fallbacks` that can.
    static func lettering(of sheet: CGImage, on background: NSColor, tint: NSColor? = nil,
                          fallbacks: [NSColor]) -> CGImage? {
        let width = sheet.width, height = sheet.height
        guard let list = background.usingColorSpace(.deviceRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(sheet, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        func rgba(_ index: Int) -> [Int] { (0..<4).map { Int(pixels[index * 4 + $0]) } }
        func distance(_ a: [Int], _ b: [Int]) -> Int { (0..<3).reduce(0) { $0 + abs(a[$1] - b[$1]) } }

        let space = character(" ")
        guard Int(space.maxX) <= width, Int(space.maxY) <= height else { return nil }
        let own = rgba(Int(space.minY) * width + Int(space.minX))
        let isFlat = (Int(space.minY)..<Int(space.maxY)).allSatisfy { y in
            (Int(space.minX)..<Int(space.maxX)).allSatisfy { rgba(y * width + $0) == own }
        }
        let target = [list.redComponent, list.greenComponent, list.blueComponent].map { Int(($0 * 255).rounded()) }
        guard isFlat, own[3] == 255, zip(own, target).contains(where: { abs($0 - $1) > visibleDifference }) else { return nil }

        let letter = glyphColor(in: sheet)
        let letterRGB = (letter.components ?? [0, 1, 0]).prefix(3).map { Int(($0 * 255).rounded()) }
        let span = distance(letterRGB, own)
        guard span > 0, let letterColor = NSColor(cgColor: letter) else { return nil }
        let wanted = tint ?? letterColor
        let ink = SkinnedSurfaceStyle.legible(preferring: [wanted] + fallbacks, on: background, threshold: minimumContrast)
        // The font's own shading is kept unless its colour is replaced.
        let flatInk = tint == nil && ink == letterColor ? nil : ink.usingColorSpace(.deviceRGB).map {
            [$0.redComponent, $0.greenComponent, $0.blueComponent].map { Double($0 * 255) }
        }

        for index in 0..<width * height {
            let pixel = rgba(index)
            guard pixel[3] > 0 else { continue }
            let coverage = min(1, Double(distance(pixel, own)) / Double(span))
            for channel in 0..<3 {
                let value = flatInk.map { $0[channel] * coverage }
                    ?? Double(pixel[channel]) - Double(own[channel]) * (1 - coverage)
                pixels[index * 4 + channel] = UInt8(min(max(value, 0), 255 * coverage).rounded())
            }
            pixels[index * 4 + 3] = UInt8((255 * coverage).rounded())
        }
        return context.makeImage()
    }

    /// How far apart, in one channel of 255, two backgrounds must be for the box to be seen.
    private static let visibleDifference = 16

    /// Below `SkinnedSurfaceStyle.minimumContrast`: skins write their own playlist text at 2.6:1.
    private static let minimumContrast: CGFloat = 2.5
}
