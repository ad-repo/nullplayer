import AppKit

extension SkinElements {
    /// The letters A-Z of a skin's GEN.BMP, for the titles of the windows the skin has no artwork for.
    ///
    /// Each skin draws them at its own widths, in two rows of 7 px: the focused window's, then the others'.
    /// In a row's top line, the colour at the left edge separates the letters. Only there: Winamp's own skin
    /// has a pixel of another shade lower in the gap between its X and Y.
    struct GenFont {
        static let charHeight = 7
        private static let activeY = 88, inactiveY = 96

        private let active: [CGImage], inactive: [CGImage]

        /// Nil when either row lacks a letter that can be read: some skins leave the rows blank, fill them with
        /// one block, or draw empty boxes, and Pioneer HiFi's are dark gray on black.
        init?(sheet: CGImage) {
            guard let active = Self.letters(in: sheet, y: Self.activeY),
                  let inactive = Self.letters(in: sheet, y: Self.inactiveY) else { return nil }
            self.active = active
            self.inactive = inactive
        }

        /// `character`'s letter at one pixel per point, or nil for anything but A-Z in either case.
        func letter(_ character: Character, active isActive: Bool) -> CGImage? {
            guard let ascii = character.uppercased().first?.asciiValue, (65...90).contains(ascii) else { return nil }
            return (isActive ? active : inactive)[Int(ascii) - 65]
        }

        private static func letters(in sheet: CGImage, y: Int) -> [CGImage]? {
            guard y + charHeight <= sheet.height,
                  let row = sheet.cropping(to: CGRect(x: 0, y: y, width: sheet.width, height: charHeight)),
                  let context = CGContext(data: nil, width: row.width, height: charHeight, bitsPerComponent: 8,
                                          bytesPerRow: row.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(row, in: CGRect(x: 0, y: 0, width: row.width, height: charHeight))
            guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            func rgba(_ x: Int, _ y: Int) -> [UInt8] { (0..<4).map { pixels[(y * row.width + x) * 4 + $0] } }

            // Past the first separator, column 0. The last letter may end at the sheet's edge, or where a
            // compressed sheet skips the rest of the line, as Winamp's own does: those pixels are transparent.
            let cells = (1..<row.width).split(maxSplits: 26, omittingEmptySubsequences: false) {
                rgba($0, 0) == rgba(0, 0) || rgba($0, 0)[3] == 0
            }
            guard cells.count >= 26 else { return nil }
            let letters = cells.prefix(26)
            guard !letters.contains(where: \.isEmpty) else { return nil }

            /// Whether some line of the letter has enough contrast between its darkest and lightest pixel.
            func isLegible(_ cell: Range<Int>) -> Bool {
                (0..<charHeight).contains { y in
                    let shades = cell.map { x in
                        let c = rgba(x, y).map { CGFloat($0) / 255 }
                        return NSColor(deviceRed: c[0], green: c[1], blue: c[2], alpha: 1)
                    }.sorted { SkinnedSurfaceStyle.relativeLuminance($0) < SkinnedSurfaceStyle.relativeLuminance($1) }
                    return SkinnedSurfaceStyle.contrastRatio(shades[0], shades[shades.count - 1]) >= TextFont.minimumContrast
                }
            }
            // An `I` may fill its cell.
            guard letters.enumerated().allSatisfy({ $0.offset == 8 || isLegible($0.element) }) else { return nil }
            let images = letters.compactMap { cell in
                row.cropping(to: CGRect(x: cell.lowerBound, y: 0, width: cell.count, height: charHeight))
            }
            return images.count == 26 ? images : nil
        }
    }
}

extension Skin {
    private final class ReadFont { let font: SkinElements.GenFont?; init(_ font: SkinElements.GenFont?) { self.font = font } }
    private static var genFontKey: UInt8 = 0

    /// The letters of the skin's GEN.BMP, or nil without all of them. Kept with the image, as
    /// `UnboxedTextSheets` are: views make a renderer per draw.
    var genFont: SkinElements.GenFont? {
        guard let gen else { return nil }
        if let read = objc_getAssociatedObject(gen, &Self.genFontKey) as? ReadFont { return read.font }
        let font = gen.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(SkinElements.GenFont.init)
        objc_setAssociatedObject(gen, &Self.genFontKey, ReadFont(font), .OBJC_ASSOCIATION_RETAIN)
        return font
    }
}
