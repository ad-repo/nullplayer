import AppKit

extension SkinElements.TextFont {
    /// What text in this font is drawn on: the marquee's display it is authored for, or the skin's list
    /// background (`PlaylistColors.normalBackground`), where the font's own background may show as a box.
    enum Ground { case marquee, list }
}

/// TEXT.BMP drawn on a skin's list background instead of its marquee display: the sheet with the font's
/// own background made transparent, where that background would show as a box behind every label.
final class ListTextSheets {
    /// The lettering in the font's own colours, or `color` where those can't be read without the box.
    let plain: NSImage
    /// The lettering in white, or in a playlist colour where white can't be read.
    let white: NSImage
    /// The colour of `plain`'s lettering.
    let color: NSColor

    private static var key: UInt8 = 0

    /// `skin`'s sheets, or nil when its own sheet is to be drawn as authored. Kept with the text image, so
    /// every renderer of the skin shares them, as `SkinRenderer.whiteTextImage` is.
    static func sheets(for skin: Skin) -> ListTextSheets? {
        guard let text = skin.text else { return nil }
        if let known = objc_getAssociatedObject(text, &key) { return known as? ListTextSheets }
        let sheets = ListTextSheets(text: text, colors: skin.playlistColors)
        // NSNull: looked at, and nothing to remove.
        objc_setAssociatedObject(text, &key, sheets as AnyObject? ?? NSNull(), .OBJC_ASSOCIATION_RETAIN)
        return sheets
    }

    private init?(text: NSImage, colors: PlaylistColors) {
        guard let sheet = text.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let lettering = SkinElements.TextFont.lettering(of: sheet, on: colors) else { return nil }
        plain = NSImage(cgImage: lettering.plain, size: .zero)
        white = NSImage(cgImage: lettering.white, size: .zero)
        color = lettering.color
    }
}

extension SkinElements.TextFont {
    /// The cells of `sheet` with the font's own background made transparent, for text on `colors.normalBackground`:
    /// in the font's own colours (`color` is their main one) and in white, each replaced by a playlist
    /// text colour if it can't be read there without the box. Nil when there is nothing to remove: the
    /// font's background looks like the list's, is already transparent, or isn't one flat colour, and so
    /// can't be told from the lettering. The space cell decides for the whole sheet: in a letter's cell a
    /// pattern can't be told from shading or a halo, and what is left of them in Sony Esprit and Zelda
    /// Amp 3 is, on average, fainter than the box.
    static func lettering(of sheet: CGImage, on colors: PlaylistColors) -> (plain: CGImage, white: CGImage, color: NSColor)? {
        // Only the cells: a skin's sheet can be any size, and this runs during a draw.
        guard let sheet = sheet.cropping(to: cellBounds) else { return nil }
        let width = sheet.width, height = sheet.height
        let space = CGColorSpaceCreateDeviceRGB(), layout = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let list = colors.normalBackground.usingColorSpace(.deviceRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: layout) else { return nil }
        context.draw(sheet, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let pixels = [UInt8](UnsafeBufferPointer(start: data, count: width * height * 4))
        func rgba(_ index: Int) -> [Int] { (0..<4).map { Int(pixels[index * 4 + $0]) } }
        func distance(_ a: [Int], _ b: [Int]) -> Int { (0..<3).reduce(0) { $0 + abs(a[$1] - b[$1]) } }

        let blank = character(" ")
        guard Int(blank.maxX) <= width, Int(blank.maxY) <= height else { return nil }
        let own = rgba(Int(blank.minY) * width + Int(blank.minX))
        let isFlat = (Int(blank.minY)..<Int(blank.maxY)).allSatisfy { y in
            (Int(blank.minX)..<Int(blank.maxX)).allSatisfy { rgba(y * width + $0) == own }
        }
        let target = [list.redComponent, list.greenComponent, list.blueComponent].map { Int(($0 * 255).rounded()) }
        guard isFlat, own[3] == 255, zip(own, target).contains(where: { abs($0 - $1) > visibleDifference }) else { return nil }

        let letter = Array((glyphColor(in: sheet).components ?? [0, 1, 0]).prefix(3))
        let span = distance(letter.map { Int(($0 * 255).rounded()) }, own)
        guard span > 0 else { return nil }
        // Device RGB, as the sheet is drawn: `glyphColor`'s own space would shift the contrast.
        let letterColor = NSColor(deviceRed: letter[0], green: letter[1], blue: letter[2], alpha: 1)
        func legible(_ candidates: NSColor...) -> NSColor {
            SkinnedSurfaceStyle.legible(preferring: candidates, on: colors.normalBackground, threshold: minimumContrast)
        }

        /// The lettering in `ink`, or with the font's own shading.
        func drawn(in ink: NSColor?) -> CGImage? {
            let flat = ink?.usingColorSpace(.deviceRGB).map {
                [$0.redComponent, $0.greenComponent, $0.blueComponent].map { Double($0 * 255) }
            }
            var out = pixels
            for index in 0..<width * height {
                let pixel = rgba(index)
                guard pixel[3] > 0 else { continue }
                let coverage = min(1, Double(distance(pixel, own)) / Double(span))
                for channel in 0..<3 {
                    let value = flat.map { $0[channel] * coverage }
                        ?? Double(pixel[channel]) - Double(own[channel]) * (1 - coverage)
                    out[index * 4 + channel] = UInt8(min(max(value, 0), 255 * coverage).rounded())
                }
                out[index * 4 + 3] = UInt8((255 * coverage).rounded())
            }
            return CGDataProvider(data: Data(out) as CFData).flatMap {
                CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                        space: space, bitmapInfo: CGBitmapInfo(rawValue: layout), provider: $0, decode: nil,
                        shouldInterpolate: false, intent: .defaultIntent)
            }
        }

        let color = legible(letterColor, colors.normalText, colors.currentText)
        guard let plain = drawn(in: color == letterColor ? nil : color),
              let white = drawn(in: legible(.white, colors.currentText, colors.normalText)) else { return nil }
        return (plain, white, color)
    }

    /// Every character's cell, from the sheet's top left.
    private static let cellBounds = cells.keys.reduce(CGRect.null) { $0.union(character($1)) }

    /// How far apart, in one channel of 255, two backgrounds must be for the box to be seen.
    private static let visibleDifference = 16

    /// Below `SkinnedSurfaceStyle.minimumContrast`: skins write their own playlist text at 2.6:1.
    private static let minimumContrast: CGFloat = 2.5
}
